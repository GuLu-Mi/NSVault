import Foundation

enum PurchaseCurrency: String, CaseIterable, Codable {
  case cny = "CNY", hkd = "HKD", usd = "USD", jpy = "JPY", krw = "KRW"

  static func preferred(for language: GameTitleLanguage) -> Self {
    switch language {
    case .simplified: return .cny
    case .traditional: return .hkd
    case .english: return .usd
    case .japanese: return .jpy
    case .korean: return .krw
    }
  }

  var wholeUnits: Bool { self == .jpy || self == .krw }

  func accepts(_ cents: Int) -> Bool {
    (0...999_999_999).contains(cents) && (!wholeUnits || cents.isMultiple(of: 100))
  }

  func label(in language: GameTitleLanguage) -> String {
    let name = Locale(identifier: language.rawValue).localizedString(forCurrencyCode: rawValue) ?? rawValue
    return "\(rawValue) · \(name)"
  }

  // Collection files always use hundredths of the recorded currency, including yen and won.
  func parse(_ input: String) -> Int? {
    let text = input.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
    let pattern = #"^(?:[0-9]{1,7}|[0-9]{1,3}(?:,[0-9]{3}){1,2})(?:\.[0-9]{1,2})?$"#
    guard text.range(of: pattern, options: .regularExpression) != nil,
          let value = Decimal(string: text.replacingOccurrences(of: ",", with: ""), locale: Locale(identifier: "en_US_POSIX")) else { return nil }
    let hundredths = NSDecimalNumber(decimal: value * 100).intValue
    guard accepts(hundredths) else { return nil }
    return hundredths
  }

  func inputText(_ hundredths: Int) -> String {
    let remainder = hundredths % 100
    return remainder == 0 ? String(hundredths / 100) : String(format: "%lld.%02lld", Int64(hundredths / 100), Int64(remainder))
  }

  func amount(_ hundredths: Int, in language: GameTitleLanguage) -> String {
    let value = Decimal(hundredths) / 100
    let digits = hundredths.isMultiple(of: 100) ? 0 : 2
    return value.formatted(.number.locale(Locale(identifier: language.rawValue)).precision(.fractionLength(digits)))
  }

  func price(_ hundredths: Int, in language: GameTitleLanguage) -> String {
    "\(rawValue) \(amount(hundredths, in: language))"
  }

  static func totals(for rows: [CopyRecord], in language: GameTitleLanguage) -> String {
    let sums = rows.filter { $0.paidUnrecorded != true }.reduce(into: [Self: Int]()) { $0[$1.currency, default: 0] += $1.cents }
    return allCases.compactMap { currency in sums[currency].map { currency.price($0, in: language) } }.joined(separator: " · ")
  }
}
