//
//  AppLanguage.swift
//  touchtime
//
//  The language the app is shown in: picked in About, and switched to
//  there and then, without a trip to Settings or a relaunch.
//

import Foundation
import Observation
import SwiftUI
import Synchronization

/// A language Touch Time is translated into.
nonisolated enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"
    case japanese = "ja"
    case korean = "ko"

    var id: String { rawValue }

    /// The language's name in the language itself, so it reads the same
    /// whichever language the app is in.
    var name: String {
        switch self {
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        case .japanese: "日本語"
        case .korean: "한국어"
        }
    }

    /// The language the app launched in. Foundation and the system's own
    /// screens settle on it at launch and keep it until the app quits.
    private static let launched = Bundle.main.preferredLocalizations.lazy
        .compactMap(AppLanguage.init(rawValue:))
        .first ?? .english

    /// The language the app is showing. Setting it switches the app over
    /// at once, and saves the choice where the system keeps the app's
    /// language, so the app also launches in it from then on.
    static var current: AppLanguage {
        get { LanguageOverride.current?.language ?? launched }
        set {
            // Before the choice is saved, as the launch language is read
            // from where it's saved
            let override = newValue == launched ? nil : LanguageOverride(newValue)
            UserDefaults.standard.set([newValue.rawValue], forKey: "AppleLanguages")
            LanguageOverride.current = override
        }
    }
}

/// What the app's strings and formats are read with while it shows a
/// language other than the one it launched in.
private nonisolated struct LanguageOverride: Sendable {
    let language: AppLanguage
    /// The language's folder in the app, which its strings are read from.
    let bundle: Bundle
    /// The user's locale with the language swapped in, so dates and
    /// units keep the user's region, calendar and clock.
    let locale: Locale

    init?(_ language: AppLanguage) {
        guard let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return nil }
        self.language = language
        self.bundle = bundle

        var components = Locale.Components(locale: NSLocale.current)
        var languageComponents = Locale.Language.Components(identifier: language.rawValue)
        languageComponents.region = components.languageComponents.region
        components.languageComponents = languageComponents
        locale = Locale(components: components)
    }

    /// The override in effect, nil while the app shows the language it
    /// launched in. Reading it inside a view's body makes that view
    /// redraw when the language changes.
    static var current: LanguageOverride? {
        get { Store.shared.value }
        set { Store.shared.value = newValue }
    }

    /// `@Observable` written out, as the override is read from any thread:
    /// the macro's storage isn't safe for that.
    private nonisolated final class Store: Observable, Sendable {
        static let shared = Store()

        private let registrar = ObservationRegistrar()
        private let storage = Mutex<LanguageOverride?>(nil)

        var value: LanguageOverride? {
            get {
                registrar.access(self, keyPath: \.value)
                return storage.withLock { $0 }
            }
            set {
                registrar.withMutation(of: self, keyPath: \.value) {
                    storage.withLock { $0 = newValue }
                }
            }
        }
    }
}

// MARK: - Strings

extension String {
    /// Stands in for Foundation's `String(localized:)` throughout the app:
    /// a declaration in the app's own module is chosen over an imported
    /// one with the same signature. Foundation settles on a language at
    /// launch, so this reads the string from the picked language's folder
    /// instead.
    ///
    /// `@_semantics` is what Foundation's initializer is marked with. It
    /// keeps Xcode collecting these strings into the String Catalog, with
    /// their comments and tables.
    ///
    /// The forms with a `defaultValue` or a `LocalizedStringResource` are
    /// still Foundation's, and keep the launch language: the app uses
    /// neither.
    @_semantics("string.init_localized")
    nonisolated init(
        localized keyAndValue: String.LocalizationValue,
        table: String? = nil,
        bundle: Bundle? = nil,
        locale: Locale = .current,
        comment: StaticString? = nil
    ) {
        var bundle = bundle
        if bundle == nil || bundle == .main, let override = LanguageOverride.current {
            bundle = override.bundle
        }
        // The overload taking `options` is still Foundation's own.
        self.init(
            localized: keyAndValue,
            options: String.LocalizationOptions(),
            table: table,
            bundle: bundle,
            locale: locale,
            comment: comment
        )
    }
}

// MARK: - Formats

extension Locale {
    /// Stands in for Foundation's `Locale.current` throughout the app, the
    /// way `String(localized:)` does above: the user's locale, in the
    /// language the app is showing.
    nonisolated static var current: Locale {
        LanguageOverride.current?.locale ?? NSLocale.current
    }
}

// MARK: - Views

extension View {
    /// Shows the view in the language picked in About: its `Text` and
    /// the formats that follow the environment's locale. For the app's
    /// root, and for whatever SwiftUI draws apart from it, like an image
    /// render or a hosting controller.
    func followsAppLanguage() -> some View {
        modifier(AppLanguageEnvironment())
    }
}

private struct AppLanguageEnvironment: ViewModifier {
    func body(content: Content) -> some View {
        let locale = LanguageOverride.current?.locale
        content.transformEnvironment(\.locale) { environmentLocale in
            if let locale {
                environmentLocale = locale
            }
        }
    }
}
