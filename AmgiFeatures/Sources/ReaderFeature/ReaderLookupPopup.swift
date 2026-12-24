//
//  ReaderLookupPopup.swift
//  ReaderFeature
//
//  Created by Vladimir Gusev on 29.08.2026.
//

import AppShared
import Dependencies
import Reader
import ReaderDictionary
package import SwiftUI

/// The concrete `LookupPopupProviding` the app root injects.
///
/// Deliberately has no stored properties: SwiftUI compares environment values
/// field-by-field, so a fieldless struct always compares equal and readers of
/// `\.lookupPopup` never invalidate spuriously. Adding `Equatable` here would
/// be inert — the environment stores the boxed `any LookupPopupProviding`
/// existential, so SwiftUI reflects on that box either way, never on this
/// concrete type's own conformance.
package struct ReaderLookupPopup: LookupPopupProviding {
    package init() {}

    package func hasDictionary() async -> Bool {
        @Dependency(\.dictionaryLookupClient) var dictionaries
        let installed = try? await dictionaries.loadState().termDictionaries
        return installed?.contains(where: \.isEnabled) == true
    }

    package func popup(query: String, onMatched: @escaping (String) -> Void, onDismiss: @escaping () -> Void) -> AnyView {
        AnyView(LookupPopupView(initialQuery: query, onMatched: onMatched, onDismiss: onDismiss))
    }
}

package struct ReaderDictionarySettings: DictionarySettingsProviding {
    package init() {}

    package func settings() -> AnyView {
        AnyView(ReaderDictionarySettingsView())
    }
}
