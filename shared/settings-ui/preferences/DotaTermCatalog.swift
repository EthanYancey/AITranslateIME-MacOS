import Foundation

struct DotaTerm: Identifiable, Equatable {
  let category: String
  let code: String
  let english: String
  let chinese: String
  let russian: String
  let aliases: [String]
  var id: String { code }

  var categoryTitle: String {
    switch category {
    case "mechanic": return "游戏机制"
    case "role": return "位置"
    case "item": return "物品"
    case "hero": return "英雄"
    case "chat": return "聊天"
    default: return category
    }
  }
}

enum DotaTermCatalog {
  static let categories: [(id: String, title: String)] = [
    ("all", "全部"), ("mechanic", "游戏机制"), ("role", "位置"), ("item", "物品"),
    ("hero", "英雄"), ("chat", "聊天"),
  ]

  static func load(from url: URL) -> [DotaTerm] {
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
    return parse(text)
  }

  static func parse(_ text: String) -> [DotaTerm] {
    var terms: [DotaTerm] = []
    for line in text.components(separatedBy: .newlines) {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("category\t") { continue }
      let fields = line.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
      guard fields.count == 6, !fields[1].isEmpty, !fields[2].isEmpty, !fields[3].isEmpty else { continue }
      let aliases = fields[5].split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      terms.append(DotaTerm(category: fields[0], code: fields[1], english: fields[2], chinese: fields[3],
                            russian: fields[4], aliases: aliases))
    }
    return terms
  }

  static func bundledURL(bundle: Bundle = .main) -> URL? {
    bundle.url(forResource: "dota2", withExtension: "tsv", subdirectory: "industry/game")
  }

  static func filter(_ terms: [DotaTerm], query: String, category: String) -> [DotaTerm] {
    let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
    return terms.filter { term in
      if category != "all" && term.category != category { return false }
      if needle.isEmpty { return true }
      let haystack = ([term.code, term.english, term.chinese, term.russian, term.categoryTitle] + term.aliases)
        .joined(separator: " ").lowercased()
      return haystack.contains(needle)
    }
  }
}
