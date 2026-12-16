import Foundation

func localizedName(_ names: [String: String], languages: [String] = Locale.preferredLanguages) -> String {
    for language in languages {
        if let exact = names[language] { return exact }
        if let code = Locale(identifier: language).language.languageCode?.identifier,
           let translation = names[code] { return translation }
    }
    return names["en"] ?? names.sorted(by: { $0.key < $1.key }).first?.value ?? ""
}

struct Package {
    let name: String
    let options: [String]
}

struct Formula: Identifiable {
    let id: String
    let symbol: String
    let names: [String: String]
    let preview: String
    let code: String
    let dependencies: [Package]
    var name: String { localizedName(names) }

    func matches(_ query: String) -> Bool {
        query.isEmpty || [name, symbol, preview, code].contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct FormulaGroup: Identifiable {
    let id: String
    let names: [String: String]
    let items: [Formula]
    var title: String { localizedName(names) }
}
