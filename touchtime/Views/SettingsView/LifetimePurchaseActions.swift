//
//  LifetimePurchaseActions.swift
//  touchtime
//

import SwiftUI
import StoreKit

/// The Lifetime purchase button over the Privacy Policy and Restore Purchases
/// links, shared by the store and the Unlock All Features sheet. While shown,
/// it keeps `hasLifetimeAccess` in step with the App Store, including
/// purchases made outside it, like redeemed offer codes.
struct LifetimePurchaseActions: View {
    private static let productID = "com.time.lifetime"

    /// Runs once Lifetime is unlocked: right away if it already is, or when
    /// it's bought, restored or redeemed while the actions are shown.
    let onUnlock: () -> Void

    @AppStorage("hasLifetimeAccess") private var hasLifetimeAccess = false
    @AppStorage("hapticEnabled") private var hapticEnabled = true
    @State private var product: Product?
    @State private var purchaseState: PurchaseState = .loading
    @State private var isRestoring = false
    @State private var showNoPurchasesFoundAlert = false
    @State private var showRestoreFailedAlert = false

    private enum PurchaseState: Equatable {
        case idle
        case loading
        case purchasing
    }

    var body: some View {
        VStack(spacing: 16) {
            purchaseButton
            footerActions
        }
        .task {
            await refreshLifetimeStatus()
            guard !hasLifetimeAccess else {
                onUnlock()
                return
            }
            await loadProduct()
        }
        .task {
            for await result in Transaction.updates {
                do {
                    let transaction = try checkVerified(result)

                    if transaction.productID == Self.productID {
                        await refreshLifetimeStatus()
                    }

                    await transaction.finish()
                } catch {
                    print("Failed to process transaction update: \(error)")
                }
            }
        }
        .onChange(of: hasLifetimeAccess) { _, newValue in
            if newValue {
                onUnlock()
            }
        }
        // How a restore that didn't unlock Lifetime went
        .alert(String(localized: "No Purchases Found"), isPresented: $showNoPurchasesFoundAlert) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(String(localized: "Make sure you're signed in with the Apple Account you used for the purchase."))
        }
        .alert(String(localized: "Restore Failed"), isPresented: $showRestoreFailedAlert) {
            Button(String(localized: "OK"), role: .cancel) {}
        } message: {
            Text(String(localized: "Please try again later."))
        }
    }

    private var purchaseButton: some View {
        Group {
            if hasLifetimeAccess {
                Text("Thanks for your purchase!")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
                    .glassEffect(.clear.interactive().tint(.white), in: Capsule(style: .continuous))
                
            } else if purchaseState == .purchasing || purchaseState == .loading {
                ProgressView() // Purchasing / Loading Button
                    .frame(maxWidth: .infinity)
                    .padding(.vertical)
                    .glassEffect(.clear.tint(.white.opacity(0.10)), in: Capsule(style: .continuous))
                
            } else if let product {
                Button {
                    if hapticEnabled {
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    }
                    
                    Task {
                        await purchase(product)
                    }
                } label: {
                    Text("Continue for \(product.displayPrice)")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical)
                        .contentShape(Capsule(style: .continuous))
                        .glassEffect(.clear.interactive().tint(.white), in: Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(purchaseState == .purchasing)
            }
        }
    }

    // Footer Actions
    private var footerActions: some View {
        HStack(spacing: 6) {
            Link(String(localized: "Privacy Policy"), destination: URL(string: "https://www.handstime.app/privacy")!)
                .buttonStyle(.plain)

            if !hasLifetimeAccess {
                Text("·")
                    .foregroundStyle(.secondary)

                Button {
                    if hapticEnabled {
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    }

                    Task {
                        await restorePurchases()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(String(localized: "Restore Purchases"))

                        if isRestoring {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(isRestoring)
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .blendMode(.plusLighter)
    }

    @MainActor
    private func loadProduct() async {
        purchaseState = .loading

        do {
            let products = try await Product.products(for: [Self.productID])
            product = products.first
            purchaseState = product == nil
            ? .idle
            : .idle
            if product == nil {
                print("Unable to load lifetime option.")
            }
        } catch {
            print("Failed to load lifetime product: \(error)")
            print("Unable to load lifetime option.")
            purchaseState = .idle
        }
    }

    @MainActor
    private func purchase(_ product: Product) async {
        guard purchaseState != .purchasing else { return }

        purchaseState = .purchasing

        do {
            let result = try await product.purchase()

            switch result {
            case .success(let verification):
                do {
                    let transaction = try checkVerified(verification)
                    await transaction.finish()
                    await refreshLifetimeStatus()
                    purchaseState = .idle
                } catch {
                    print("Transaction verification failed: \(error)")
                    print("Transaction couldn't be verified.")
                    purchaseState = .idle
                }

            case .pending:
                print("Purchase is pending approval.")
                purchaseState = .idle

            case .userCancelled:
                purchaseState = .idle

            @unknown default:
                purchaseState = .idle
            }
        } catch {
            print("Purchase error: \(error)")
            print("Purchase failed. Please try again.")
            purchaseState = .idle
        }
    }

    @MainActor
    private func restorePurchases() async {
        guard !isRestoring else { return }

        isRestoring = true

        do {
            try await AppStore.sync()
            await refreshLifetimeStatus()
            if hasLifetimeAccess {
                // The unlock shows itself: `onUnlock` closes the store, or
                // the store stays and thanks its owner
                if hapticEnabled {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            } else {
                showNoPurchasesFoundAlert = true
            }
        } catch StoreKitError.userCancelled {
            // The user backed out of signing in to the App Store themselves
        } catch {
            print("Failed to restore purchases: \(error)")
            showRestoreFailedAlert = true
        }

        isRestoring = false
    }

    @MainActor
    private func refreshLifetimeStatus() async {
        var isUnlocked = false

        for await result in Transaction.currentEntitlements {
            do {
                let transaction = try checkVerified(result)
                guard transaction.revocationDate == nil else { continue }

                if transaction.productID == Self.productID {
                    isUnlocked = true
                    break
                }
            } catch {
                print("Failed to verify lifetime entitlement: \(error)")
            }
        }

        hasLifetimeAccess = isUnlocked
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified(_, let error):
            throw error
        case .verified(let safe):
            return safe
        }
    }
}
