import Foundation

/// A name chosen by a website, without characters which could hide or reorder
/// it. Same rule as `OpenPasskeys.clean` in the app.
func displayName(_ text: String) -> String {
  let clean = String(
    String.UnicodeScalarView(
      text.unicodeScalars.filter { scalar in
        switch scalar.value {
        case 0...0x1f, 0x7f...0x9f, 0x61c, 0x200b, 0x200e, 0x200f, 0x2028...0x202e, 0x2060,
          0x2066...0x2069, 0xfeff:
          false
        default: true
        }
      }))
  let trimmed = clean.trimmingCharacters(in: .whitespacesAndNewlines)
  return String(String.UnicodeScalarView(trimmed.unicodeScalars.prefix(100)))
}

/// A text of lib/l10n/app_en.arb in the user's language. Its key there starts with
/// macAutofillWindow. _tools/mac_autofill_texts.py puts the texts into the
/// extension.
///
/// Fills in all placeholders in one go: the name of an entry may look like one.
func autofillText(_ key: String, _ values: [String: String] = [:]) -> String {
  Bundle.main.localizedString(forKey: "macAutofillWindow" + key, value: nil, table: nil)
    .replacing(#/\{(\w+)\}/#) { values[String($0.1)] ?? String($0.0) }
}
