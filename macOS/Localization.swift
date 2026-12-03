import Foundation

extension GameTitleLanguage {
  static var current: Self {
    UserDefaults.standard.string(forKey: "gameTitleLanguage").flatMap(Self.init(rawValue:)) ?? .simplified
  }

  private static let bundles = Dictionary(uniqueKeysWithValues: allCases.compactMap { language -> (Self, Bundle)? in
    guard let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
          let bundle = Bundle(path: path) else { return nil }
    return (language, bundle)
  })

  func text(_ key: String, _ arguments: CVarArg...) -> String {
    let format = Self.bundles[self]?.localizedString(forKey: key, value: key, table: nil) ?? key
    return arguments.isEmpty ? format : String(format: format, locale: Locale(identifier: rawValue), arguments: arguments)
  }
}
