import Foundation

enum NativeSettingsAiTranslateTest {
  private static func check(_ condition: @autoclosure () -> Bool, _ message: String, line: UInt = #line) {
    if !condition() {
      FileHandle.standardError.write(Data("NativeSettingsAiTranslateTest:\(line): \(message)\n".utf8))
      exit(1)
    }
  }

  static func run() {
    let emptyControls = SettingsControls.decode(Data(#"{"revision":1,"controls":[],"preserve_english_keys":[]}"#.utf8))!
    let pages = NativeSettingsPage.available(in: emptyControls, includesDictionary: true, offersWebDAV: true,
                                             offersAITranslation: true)
    check(pages == [.dictionary, .aiTranslation, .webDAV], "AI 翻译位于词库之后、设置同步之前")
    check(NativeSettingsPage.resolve("ai-translation", in: emptyControls, includesDictionary: true,
                                     offersAITranslation: true) == .aiTranslation, "AI 翻译页可按名称打开")
    check(!NativeSettingsPage.available(in: emptyControls, includesDictionary: true).contains(.aiTranslation),
          "未提供 AI 翻译的旧宿主不显示入口")

    var file = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { file.deleteLastPathComponent() }
    let dataURL = file.appendingPathComponent("resources/industry/game/dota2.tsv")
    let terms = DotaTermCatalog.load(from: dataURL)
    check(terms.count >= 120, "Dota 2 词表至少包含 120 条")
    for code in ["bkb", "aegis", "roshan", "mid", "carry"] {
      check(terms.contains { $0.code == code }, "缺少核心术语 \(code)")
    }
    let bkb = DotaTermCatalog.filter(terms, query: "bkb", category: "item")
    check(bkb.count == 1 && bkb[0].chinese.contains("黑皇杖"), "搜索可按英文/别名定位物品")
    check(DotaTermCatalog.filter(terms, query: "", category: "hero").allSatisfy { $0.category == "hero" },
          "分类筛选保持同类别")

    var preferences: [String: Any] = ["ai_translate": [
      "enabled": true, "provider": "deepseek", "languages": ["ja", "en", "bad", "ja"],
      "tokens": ["https://api.deepseek.com:443": "synthetic-key"],
    ]]
    let parsed = AiTranslateSettings(preferences: preferences)
    check(parsed.enabled && parsed.languages == ["ja", "en"] && parsed.hasStoredToken(),
          "配置解析保留用户语言顺序并识别已存 Key")
    preferences["ai_translate"] = ["languages": ["unknown"]]
    check(AiTranslateSettings(preferences: preferences).languages == ["en"], "空/无效语种回退到英文")
    check(AiTranslateEndpointPolicy.isValid("https://api.example.com/v1/chat/completions"), "HTTPS 接口合法")
    check(AiTranslateEndpointPolicy.isValid("http://127.0.0.1:11434/v1/chat/completions"), "本机 HTTP 合法")
    check(!AiTranslateEndpointPolicy.isValid("http://example.com/v1"), "公网明文 HTTP 被拒绝")
    check(AiTranslateEndpointPolicy.origin("https://api.deepseek.com/chat/completions") == "https://api.deepseek.com:443",
          "凭据按接口 origin 绑定")
  }
}
