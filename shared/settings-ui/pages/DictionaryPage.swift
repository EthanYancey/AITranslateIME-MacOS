import SwiftUI

struct DictionaryPage: View {
  let openCollections: @MainActor () -> Bool
  @State private var mode = 0
  @State private var openFailed = false
  @State private var terms: [DotaTerm] = []
  @State private var search = ""
  @State private var category = "all"
  @State private var termsMissing = false

  private var filteredTerms: [DotaTerm] {
    DotaTermCatalog.filter(terms, query: search, category: category)
  }

  var body: some View {
    VStack(spacing: 0) {
      Picker("词库类型", selection: $mode) {
        Text("基础词库").tag(0)
        Text("行业词汇").tag(1)
      }
      .pickerStyle(.segmented)
      .padding(.horizontal, 18)
      .padding(.top, 14)
      .padding(.bottom, 4)
      if mode == 0 { basicDictionary } else { industryDictionary }
    }
    .onAppear { loadTermsIfNeeded() }
  }

  private var basicDictionary: some View {
    Form {
      Section("本地词库") {
        Button("词库分组…") { openFailed = !openCollections() }
          .accessibilityIdentifier("openDictionaryCollections")
        if openFailed {
          Text("无法打开词库分组，请重新打开设置后重试。")
            .foregroundStyle(.red)
        }
      }
    }
    .formStyle(.grouped)
  }

  private var industryDictionary: some View {
    Form {
      Section {
        TextField("搜索术语", text: $search)
        Picker("分类", selection: $category) {
          ForEach(DotaTermCatalog.categories, id: \.id) { item in Text(item.title).tag(item.id) }
        }
      } header: {
        InfoTitle(title: "游戏行业 · Dota 2", info: "内置只读术语表，首版用于展示和翻译提示词术语约束。词表优先级与候选调权留待投产前确认。")
      }
      Section {
        if termsMissing {
          Text("未找到随包的行业词汇数据。")
            .foregroundStyle(.secondary)
        } else if filteredTerms.isEmpty {
          Text(terms.isEmpty ? "正在载入…" : "没有匹配的术语。")
            .foregroundStyle(.secondary)
        } else {
          ForEach(filteredTerms) { term in
            VStack(alignment: .leading, spacing: 3) {
              HStack(spacing: 6) {
                Text(term.english).font(.body.weight(.medium))
                Text(term.categoryTitle).font(.caption).foregroundStyle(.secondary)
              }
              if !term.chinese.isEmpty { Text(term.chinese) }
              if !term.russian.isEmpty {
                Text("俄文：\(term.russian)").font(.caption).foregroundStyle(.secondary)
              }
              if !term.aliases.isEmpty {
                Text("别名：\(term.aliases.joined(separator: "、"))")
                  .font(.caption).foregroundStyle(.secondary)
              }
            }
            .padding(.vertical, 2)
          }
        }
      } footer: {
        Text("Dota 2 及其英雄、物品名称归 Valve 所有，本项目与 Valve 无关。")
      }
    }
    .formStyle(.grouped)
  }

  private func loadTermsIfNeeded() {
    guard terms.isEmpty else { return }
    guard let url = DotaTermCatalog.bundledURL() else {
      termsMissing = true
      return
    }
    terms = DotaTermCatalog.load(from: url)
    termsMissing = terms.isEmpty
  }
}
