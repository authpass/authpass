import Foundation

/// A text of lib/l10n/app_en.arb in the user's language. Its key there starts with
/// iosAutofillWindow. _tools/mac_autofill_texts.py puts the texts into the
/// extension.
///
/// Fills in all placeholders in one go: the name of a vault may look like one.
func autofillText(_ key: String, _ values: [String: String] = [:]) -> String {
  Bundle.main.localizedString(forKey: "iosAutofillWindow" + key, value: nil, table: nil)
    .replacing(#/\{(\w+)\}/#) { values[String($0.1)] ?? String($0.0) }
}

/// A name which a website chose, so it may contain anything. Leaves out what
/// could hide or reorder a part of it.
func displayName(_ text: String) -> String {
  let scalars = text.unicodeScalars.filter {
    switch $0.properties.generalCategory {
    case .control, .format, .lineSeparator, .paragraphSeparator: false
    default: true
    }
  }
  return String(String.UnicodeScalarView(scalars.prefix(100)))
    .trimmingCharacters(in: .whitespaces)
}

/// The website of an address, or [identifier] itself, as passkeys and apps have
/// only a domain.
func displaySite(_ identifier: String) -> String {
  URLComponents(string: identifier)?.host ?? identifier
}
