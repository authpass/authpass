import Foundation

/// A text of lib/l10n/app_en.arb in the user's language. Its key there starts with
/// macAutofillWindow. _tools/mac_autofill_texts.py puts the texts into the
/// extension.
///
/// Fills in all placeholders in one go: the name of an entry may look like one.
func autofillText(_ key: String, _ values: [String: String] = [:]) -> String {
  Bundle.main.localizedString(forKey: "macAutofillWindow" + key, value: nil, table: nil)
    .replacing(#/\{(\w+)\}/#) { values[String($0.1)] ?? String($0.0) }
}
