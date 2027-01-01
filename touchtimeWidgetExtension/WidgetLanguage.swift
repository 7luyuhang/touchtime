//
//  WidgetLanguage.swift
//  touchtimeWidgetExtension
//
//  The widgets show the language the app is shown in. The system hands the
//  extension the app's language too, but from a copy WidgetKit takes as it
//  starts, so one picked in the app's About can take until the phone
//  restarts to reach it. The app shares the language picked for it
//  instead, and the widgets read their strings and formats in that, the
//  way the app does while it shows a language it didn't launch in.
//

import Foundation
import SwiftUI

/// The language the widgets are shown in.
nonisolated enum WidgetLanguage {
    /// The language picked for the app, in its About or in Settings, or
    /// while it follows the system's, the one the extension launched in.
    static var current: Locale.Language {
        Locale.Language(identifier: identifier)
    }

    /// The user's locale with the widgets' language swapped in, so dates
    /// and units keep the user's region, calendar and clock.
    static var locale: Locale {
        var components = Locale.Components(locale: NSLocale.current)
        var languageComponents = Locale.Language.Components(identifier: identifier)
        languageComponents.region = components.languageComponents.region
        components.languageComponents = languageComponents
        return Locale(components: components)
    }

    private static var identifier: String {
        guard let picked = SharedWidgetStore.appLanguages() else {
            return Bundle.main.preferredLocalizations.first ?? "en"
        }
        // English, the strings' own language, has no folder of its own
        let localizations = Bundle.main.localizations + [Bundle.main.developmentLocalization ?? "en"]
        return Bundle.preferredLocalizations(from: localizations, forPreferences: picked).first ?? "en"
    }
}

// MARK: - Strings

extension String {
    /// Stands in for Foundation's `String(localized:)` throughout the
    /// extension, as the app's own does throughout the app: a declaration
    /// in the extension's module is chosen over an imported one with the
    /// same signature. Foundation reads the string in the language the
    /// extension launched in; this reads it in the widgets' language, from
    /// whichever bundle it's in, the app's city names among them.
    ///
    /// `@_semantics` is what Foundation's initializer is marked with. It
    /// keeps Xcode collecting these strings into the String Catalog, with
    /// their comments and tables.
    @_semantics("string.init_localized")
    nonisolated init(
        localized keyAndValue: String.LocalizationValue,
        table: String? = nil,
        bundle: Bundle? = nil,
        locale: Locale = .current,
        comment: StaticString? = nil
    ) {
        // A resource is read in its locale's language, where a bundle
        // would read it in the one the extension launched in
        self.init(localized: LocalizedStringResource(
            keyAndValue,
            table: table,
            locale: locale,
            bundle: .atURL((bundle ?? .main).bundleURL),
            comment: comment
        ))
    }
}

// MARK: - Formats

extension Locale {
    /// Stands in for Foundation's `Locale.current` throughout the
    /// extension, the way `String(localized:)` does above: the user's
    /// locale, in the widgets' language.
    nonisolated static var current: Locale {
        WidgetLanguage.locale
    }
}

// MARK: - Views

extension View {
    /// Shows a widget in the widgets' language: its `Text`, the formats
    /// that follow the environment's locale, and how its lines are laid
    /// out. The Home Screen lays a widget's text out again to draw it, in
    /// the system's language unless the text names its own, and there a
    /// line measured here in another language can come out wider and end
    /// in an ellipsis.
    func widgetLanguage() -> some View {
        environment(\.locale, WidgetLanguage.locale)
            .typesettingLanguage(WidgetLanguage.current)
    }
}
