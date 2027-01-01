//
//  SpaceLock.swift
//  touchtime
//
//  Face ID (or Touch ID) in front of a countdown's Space page. Which
//  spaces are locked is kept by CountdownSpaceStore.
//

import Foundation
import LocalAuthentication

/// Checks that it is the phone's owner who locks a Space or opens a locked
/// one.
enum SpaceLock {
    /// How this phone recognises its owner, which names the lock in the
    /// Space menu and on the locked page.
    enum Biometry {
        case faceID
        case touchID
        case opticID

        var name: String {
            switch self {
            case .faceID: String(localized: "Face ID")
            case .touchID: String(localized: "Touch ID")
            case .opticID: String(localized: "Optic ID")
            }
        }

        var systemImage: String {
            switch self {
            case .faceID: "faceid"
            case .touchID: "touchid"
            case .opticID: "opticid"
            }
        }
    }

    /// Why the lock couldn't be set up, with the alert that says what to
    /// do about it.
    enum SetupIssue {
        /// Touch Time may not use Face ID: its permission alert was
        /// answered Don't Allow, or it was turned off in Settings since.
        case notAllowed(Biometry)
        /// No face or finger is enrolled on the phone.
        case notEnrolled(Biometry)

        var title: String {
            switch self {
            case .notAllowed(let biometry):
                String(format: String(localized: "%@ Disabled"), biometry.name)
            case .notEnrolled(let biometry):
                String(format: String(localized: "%@ Not Set Up"), biometry.name)
            }
        }

        var message: String {
            switch self {
            case .notAllowed(let biometry):
                String(format: String(localized: "Allow %@ in Settings to lock notes and photos."), biometry.name)
            case .notEnrolled(let biometry):
                String(format: String(localized: "Set up %@ in Settings to lock notes and photos."), biometry.name)
            }
        }
    }

    enum SetupResult {
        case locked
        case cancelled
        case unavailable(SetupIssue)
    }

    /// This phone's biometry; nil on one without any, where a Space can't
    /// be locked.
    static let biometry: Biometry? = {
        let context = LAContext()
        // `biometryType` is only filled in by this check, whatever it returns.
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType {
        case .faceID: return .faceID
        case .touchID: return .touchID
        case .opticID: return .opticID
        case .none: return nil
        @unknown default: return nil
        }
    }()

    /// Locking takes Face ID itself, not the passcode: the first time, the
    /// system asks whether Touch Time may use Face ID before it scans.
    static func setUp() async -> SetupResult {
        guard let biometry else { return .cancelled }
        let reason = String(localized: "Lock the notes and photos saved for this countdown.")
        let context = LAContext()
        // A failed scan offers another try, not the passcode.
        context.localizedFallbackTitle = ""
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            switch errorCode(error) {
            case .biometryNotAvailable:
                return .unavailable(.notAllowed(biometry))
            case .biometryNotEnrolled, .passcodeNotSet:
                return .unavailable(.notEnrolled(biometry))
            case .biometryLockout:
                // Too many failed scans: only the passcode turns Face ID back on.
                return await evaluate(.deviceOwnerAuthentication, in: LAContext(), reason: reason) ? .locked : .cancelled
            default:
                return .cancelled
            }
        }
        return await evaluate(.deviceOwnerAuthenticationWithBiometrics, in: context, reason: reason) ? .locked : .cancelled
    }

    /// Opening takes Face ID, or the passcode after failed scans, so a Space
    /// never stays shut because Face ID stopped working or was turned off
    /// for the app.
    static func unlock() async -> Bool {
        await checkOwner(reason: String(localized: "Unlock the notes and photos saved for this countdown."))
    }

    /// Turning the lock off is checked like opening, so someone handed the
    /// phone with the Space open can't take the lock away.
    static func turnOff() async -> Bool {
        await checkOwner(reason: String(localized: "Stop locking the notes and photos saved for this countdown."))
    }

    /// Face ID, or the passcode after failed scans.
    private static func checkOwner(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            // Without a passcode (and so without Face ID) the phone has no
            // owner to check for: nothing is left to hold the Space shut.
            return errorCode(error) == .passcodeNotSet
        }
        return await evaluate(.deviceOwnerAuthentication, in: context, reason: reason)
    }

    /// True once the owner is recognised; false when they cancel, fail or
    /// the check can't run.
    private static func evaluate(_ policy: LAPolicy, in context: LAContext, reason: String) async -> Bool {
        do {
            return try await context.evaluatePolicy(policy, localizedReason: reason)
        } catch {
            return false
        }
    }

    private static func errorCode(_ error: NSError?) -> LAError.Code? {
        guard let error, error.domain == LAErrorDomain else { return nil }
        return LAError.Code(rawValue: error.code)
    }
}
