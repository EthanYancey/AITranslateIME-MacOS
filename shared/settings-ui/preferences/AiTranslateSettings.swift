import Foundation

struct AiTranslateProviderPreset: Identifiable, Hashable {
  let id: String
  let title: String
  let model: String
  let endpoint: String
  let usesToken: Bool

  static let all: [AiTranslateProviderPreset] = [
    AiTranslateProviderPreset(id: "deepseek", title: "DeepSeek", model: "deepseek-v4-flash",
                              endpoint: "https://api.deepseek.com/chat/completions", usesToken: true),
    AiTranslateProviderPreset(id: "openai", title: "OpenAI", model: "gpt-4o-mini",
                              endpoint: "https://api.openai.com/v1/chat/completions", usesToken: true),
    AiTranslateProviderPreset(id: "ollama", title: "Ollama（本机）", model: "qwen2.5:7b",
                              endpoint: "http://127.0.0.1:11434/v1/chat/completions", usesToken: false),
    AiTranslateProviderPreset(id: "custom", title: "自定义 OpenAI 兼容接口", model: "",
                              endpoint: "http://127.0.0.1:8080/v1/chat/completions", usesToken: true),
  ]

  static func preset(_ id: String) -> AiTranslateProviderPreset {
    all.first { $0.id == id } ?? all[0]
  }
}

enum AiTranslateLanguageCatalog {
  static let supported: [(code: String, title: String)] = [
    ("en", "English"), ("zh", "中文"), ("fr", "Français"), ("ru", "Русский"),
    ("de", "Deutsch"), ("ja", "日本語"), ("ko", "한국어"), ("es", "Español"),
    ("it", "Italiano"), ("pt", "Português"), ("th", "ไทย"), ("vi", "Tiếng Việt"),
  ]
  static let defaults = ["en", "fr", "ru", "de", "ja", "ko"]

  static func title(_ code: String) -> String {
    guard let item = supported.first(where: { $0.code == code }) else { return code }
    return "\(item.title) (\(code))"
  }

  static func normalized(_ raw: Any?) -> [String] {
    let codes = Set(supported.map(\.code))
    var result: [String] = []
    if let values = raw as? [Any] {
      for value in values {
        guard let string = value as? String else { continue }
        let code = string.trimmingCharacters(in: .whitespaces).lowercased()
        if codes.contains(code) && !result.contains(code) { result.append(code) }
      }
    }
    return result.isEmpty ? ["en"] : result
  }
}

struct AiTranslateSettings {
  var enabled = false
  var provider = "deepseek"
  var model = "deepseek-v4-flash"
  var endpoint = "https://api.deepseek.com/chat/completions"
  var token = ""
  var tokens: [String: String] = [:]
  var languages = AiTranslateLanguageCatalog.defaults

  init() {}

  init(preferences: [String: Any]) {
    guard let raw = preferences["ai_translate"] as? [String: Any] else { return }
    enabled = raw["enabled"] as? Bool ?? false
    if let value = raw["provider"] as? String, !value.isEmpty { provider = value }
    if let value = raw["model"] as? String { model = value }
    if let value = raw["endpoint"] as? String, !value.isEmpty { endpoint = value }
    if let value = raw["token"] as? String { token = value }
    if let value = raw["tokens"] as? [String: String] { tokens = value }
    else if let value = raw["tokens"] as? [String: Any] {
      tokens = value.compactMapValues { $0 as? String }
    }
    if let value = raw["languages"] { languages = AiTranslateLanguageCatalog.normalized(value) }
  }

  func hasStoredToken() -> Bool {
    if !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
    return tokens.values.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  }
}

enum AiTranslateEndpointPolicy {
  static func origin(_ endpoint: String) -> String? {
    guard let components = URLComponents(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
          let scheme = components.scheme?.lowercased(), let host = components.host?.lowercased(),
          !host.isEmpty else { return nil }
    let port = components.port ?? (scheme == "https" ? 443 : scheme == "http" ? 80 : 0)
    return port > 0 ? "\(scheme)://\(host):\(port)" : "\(scheme)://\(host)"
  }

  static func isValid(_ endpoint: String) -> Bool {
    guard let components = URLComponents(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)),
          let scheme = components.scheme?.lowercased(), let host = components.host?.lowercased(),
          !host.isEmpty, components.user == nil, components.password == nil, components.fragment == nil else { return false }
    if scheme == "https" { return true }
    guard scheme == "http" else { return false }
    return host == "localhost" || host == "127.0.0.1" || host == "::1"
  }

  static func isLoopbackHost(_ host: String) -> Bool {
    host == "localhost" || host == "127.0.0.1" || host == "::1"
  }
}
