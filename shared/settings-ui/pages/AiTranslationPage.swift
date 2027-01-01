import SwiftUI

struct AiTranslationPage: View {
  @ObservedObject var store: PreferenceDocumentStore
  @State private var tab = 0
  @State private var enabled = false
  @State private var provider = "deepseek"
  @State private var model = "deepseek-v4-flash"
  @State private var endpoint = "https://api.deepseek.com/chat/completions"
  @State private var apiKey = ""
  @State private var revealKey = false
  @State private var languages = AiTranslateLanguageCatalog.defaults
  @State private var status = ""
  @State private var saving = false
  @State private var loaded = false

  private var preset: AiTranslateProviderPreset { AiTranslateProviderPreset.preset(provider) }
  private var availableLanguages: [(code: String, title: String)] {
    AiTranslateLanguageCatalog.supported.filter { !languages.contains($0.code) }
  }

  var body: some View {
    VStack(spacing: 0) {
      Picker("翻译模型来源", selection: $tab) {
        Text("云端翻译").tag(0)
        Text("本地后训练模型").tag(1)
      }
      .pickerStyle(.segmented)
      .padding(.horizontal, 18)
      .padding(.top, 14)
      .padding(.bottom, 4)
      if tab == 0 { cloudForm } else { localForm }
    }
    .onAppear { loadFromStore() }
  }

  private var cloudForm: some View {
    Form {
      Section {
        Toggle("启用实时翻译", isOn: $enabled)
        Picker("服务商", selection: Binding(get: { provider }, set: { newValue in
          provider = newValue
          let next = AiTranslateProviderPreset.preset(newValue)
          model = next.model
          endpoint = next.endpoint
        })) {
          ForEach(AiTranslateProviderPreset.all) { item in Text(item.title).tag(item.id) }
        }
        TextField("模型", text: $model)
        TextField("接口地址", text: $endpoint)
        if preset.usesToken {
          if revealKey {
            TextField("API Key", text: $apiKey)
          } else {
            SecureField("API Key", text: $apiKey)
          }
          Toggle("显示 API Key", isOn: $revealKey)
          if let hint = apiKeyHint { Text(hint).font(.caption).foregroundStyle(.secondary) }
        }
      } header: {
        InfoTitle(title: "云端翻译", info: "开启后，输入法把选中的原文发送到你配置的 OpenAI 兼容接口，并在确认语种后替换原文。未填写新 Key 时保留已保存的 Key。")
      }

      Section {
        ForEach(languages, id: \.self) { code in
          HStack {
            Text(AiTranslateLanguageCatalog.title(code))
            Spacer()
            Button { move(code, by: -1) } label: { Image(systemName: "arrow.up") }
              .buttonStyle(.borderless).disabled(languages.first == code)
              .accessibilityLabel("上移 \(code)")
            Button { move(code, by: 1) } label: { Image(systemName: "arrow.down") }
              .buttonStyle(.borderless).disabled(languages.last == code)
              .accessibilityLabel("下移 \(code)")
            Button { languages.removeAll { $0 == code } } label: { Image(systemName: "minus.circle") }
              .buttonStyle(.borderless).disabled(languages.count <= 1)
              .accessibilityLabel("移除 \(code)")
          }
        }
        if !availableLanguages.isEmpty {
          Menu("添加语言") {
            ForEach(availableLanguages, id: \.code) { item in
              Button("\(item.title) (\(item.code))") { languages.append(item.code) }
            }
          }
        }
      } header: {
        InfoTitle(title: "目标语言与顺序", info: "上下按钮调整语种顺序；实时翻译时第一个语种是默认选项。空列表会回退到 English (en)。")
      }

      Section {
        Button(saving ? "正在保存…" : "保存云端翻译") { Task { await save() } }
          .disabled(saving)
        if !status.isEmpty { Text(status).font(.callout).foregroundStyle(.secondary) }
      }
    }
    .formStyle(.grouped)
  }

  private var localForm: some View {
    Form {
      Section {
        Toggle("启用本地后训练模型", isOn: .constant(false)).disabled(true)
        Button("选择模型…") {}.disabled(true)
        Text("当前阶段仅提供模块说明，不下载或执行本地模型。")
        Text("计划目录：~/Library/Application Support/app.msime.macos/models/ai-translate/")
          .font(.caption).foregroundStyle(.secondary)
      } header: {
        InfoTitle(title: "本地后训练模型", info: "后续会把行业语料后训练模型放在本机推理，原文不离开设备。模型格式、量化方式、CPU/GPU 后端与包体预算将在详细设计阶段确定。")
      }
    }
    .formStyle(.grouped)
  }

  private var apiKeyHint: String? {
    let saved = AiTranslateSettings(preferences: store.preferences).hasStoredToken()
    if !apiKey.isEmpty { return "保存后会用新 Key 替换当前接口地址下的 Key。" }
    return saved ? "API Key 已保存；留空不会修改。" : "尚未保存 API Key。"
  }

  private func loadFromStore() {
    let current = AiTranslateSettings(preferences: store.preferences)
    enabled = current.enabled
    provider = current.provider
    model = current.model
    endpoint = current.endpoint
    languages = current.languages
    apiKey = ""
    status = current.hasStoredToken() ? "API Key 已保存；留空不会修改。" : "修改后点击保存云端翻译。"
    loaded = true
  }

  private func move(_ code: String, by delta: Int) {
    guard let index = languages.firstIndex(of: code) else { return }
    let target = index + delta
    guard target >= 0 && target < languages.count else { return }
    languages.swapAt(index, target)
  }

  @MainActor private func save() async {
    saving = true
    status = "正在保存…"
    let trimmedEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedEndpoint.isEmpty, !trimmedModel.isEmpty else {
      status = "接口地址和模型不能为空，尚未保存。"
      saving = false
      return
    }
    guard AiTranslateEndpointPolicy.isValid(trimmedEndpoint) else {
      status = "接口地址须为 https，或本机 / 局域网的 http；不能带账号、片段。尚未保存。"
      saving = false
      return
    }
    if preset.usesToken && apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !AiTranslateSettings(preferences: store.preferences).hasStoredToken() && enabled {
      status = "启用云端翻译前请填写 API Key，尚未保存。"
      saving = false
      return
    }
    let values: [(String, Any)] = [
      ("ai_translate.enabled", enabled), ("ai_translate.provider", provider),
      ("ai_translate.model", trimmedModel), ("ai_translate.endpoint", trimmedEndpoint),
      ("ai_translate.languages", languages),
    ]
    var saved = true
    for (path, value) in values {
      saved = await store.write(path, value).value
      if !saved { break }
    }
    let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    if saved && !key.isEmpty {
      let origin = AiTranslateEndpointPolicy.origin(trimmedEndpoint)
      var tokens = (store.value("ai_translate.tokens") as? [String: String]) ?? [:]
      if let origin { tokens[origin] = key }
      saved = await store.write("ai_translate.token", key).value
      if saved { saved = await store.write("ai_translate.tokens", tokens).value }
    }
    if saved {
      apiKey = ""
      status = enabled ? "已保存。" : "已保存；实时翻译当前关闭。"
      loadFromStore()
      status = enabled ? "已保存。" : "已保存；实时翻译当前关闭。"
    } else {
      status = store.saveFailure ?? "保存失败，请重试。"
    }
    saving = false
  }
}
