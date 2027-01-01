# AITranslateIME macOS 实现与验收

版本：v0.9.0

## 范围

macOS 端与 Windows v0.9.0 对齐的产品能力：

- 基于上游水杉原生 IMK 宿主，保留全拼、双拼、五笔、日语、韩语等原有输入方案与候选排序；
- 实时翻译草稿、多语种下拉、上下键选择、回车确认、Esc 保留/取消、下一次回车交还宿主；
- 独立「AI 翻译」设置页，位于「词库」下方；云端配置与本地后训练模型说明占位；
- 词库页新增「行业词汇」，内置 Dota 2 术语，翻译请求注入命中的术语；
- 焦点、客户端、原文或代次变化时丢弃旧译文，禁止跨窗口写入。

## 输入状态边界

`platforms/macos/src/input/AiTranslate.mm` 新增纯状态机与会话层：

1. 实时翻译开启且候选存在时，回车选择高亮候选，而不是把原始拼音直接提交给宿主（未开启时保持上游行为）。
2. 候选提交在 `InputController` 的 `apply:` 中被截获，中文原文累积为未提交 `markedText` 草稿，不调用宿主 `insertText`。
3. 草稿完成后下一次裸回车打开非激活语种面板，一次请求覆盖所有启用语言。
4. 译文确认前校验仍为同一客户端、草稿范围/文本未变、请求代次未过期；通过后才用译文替换 marked text 并提交。
5. 草稿成功后 `insertText` 写入译文，会话复位；下一次回车落入普通上游路径，由宿主处理。
6. 焦点切换、`commitComposition:`、客户端变更或输入路径透传会取消草稿并取消在途请求。

云端请求由共享 Rust Host API 构造与解析：

- `msime_client_ai_realtime_translation_http_request`：一笔 OpenAI 兼容请求覆盖全部目标语言，携带 Dota 2 术语提示；
- `msime_client_parse_ai_realtime_translation_response`：拒绝空译文、未知语种、控制字符与损坏 JSON；
- 传输沿用现有 `MSIMECloudCandidateRequest`：禁止重定向、限制响应大小、只允许 https 或本机/局域网 http。

## 设置与词库

- 原生设置页新增 `AI 翻译` 页，使用 `ai_translate` 独立偏好配置（默认关闭），默认语种顺序 `en, fr, ru, de, ja, ko`；凭据按接口 origin 存储并进入脱敏/本机凭据清单，不随设置文件导出。
- 词库页新增「行业词汇」标签，读取随包 `resources/industry/game/dota2.tsv`；支持搜索与分类筛选，展示俄文与别名。
- Dota 2 行业词表同时编入共享 Rust 提示词约束；首版只用于提示词术语注入，不改变候选排序。

## 验证记录

自动化：

- `cargo test -p msime-client-providers realtime_translation --locked`：请求多语种覆盖、Dota 术语注入、解析器严格性通过；
- `cargo test -p msime-client-core credential --locked`：凭据清单、导出隔离、诊断脱敏与默认恢复通过；
- `ai-translate-session-test`：草稿、上下循环、等待/确认、缓存、取消、80 码元上限、缺译种失败、本机 loopback HTTP 请求与鉴权通过；
- `ai-translate-controller-test`：真实水杉引擎输入 `nihao` 得到「你好」，候选阶段不写宿主，二次回车开语种，确认后只写一次译文，下一次回车透传，取消后迟到结果不写；
- `native-settings-ui`：原生设置页顺序、AI 翻译页与 Dota 词表解析行为通过。

macOS 实机（2027-01-01，macOS 27.3 arm64，TextEdit）：

- 原生「更多设置」窗口显示「词库」下的「AI 翻译」，云端/本地模型两页与六个默认语种顺序正确；
- 词库「行业词汇」显示 Dota 2 条目、类别、俄文与别名，搜索 `bkb` 显示 Black King Bar / 黑皇杖；
- 使用本机 loopback mock OpenAI 兼容接口：输入 `nihao` 显示中文候选“你好”，回车选词进入未提交草稿，第二次回车显示语种下拉（English / Français / Русский / Deutsch / 日本語 / 한국어），下键高亮 Français，回车后 TextEdit 内容变为 `Bonjour`，下一次回车由 TextEdit 插入换行；
- 请求体实机记录包含 `target_languages`、`model=mock-model` 与鉴权头，正文为「你好」。

## 已知边界

- 本轮验证使用 ad-hoc 本地签名，不是 Developer ID 签名/公证发行；从网络分发后 Gatekeeper 可能要求用户手动确认，正式面向公众分发仍需 Apple Developer ID 与公证。
- 本地后训练模型当前仅为说明与禁用占位，不执行推理。
- 实时翻译依赖用户配置的 OpenAI 兼容云端地址与 API Key；未配置时原文可正常输入，打开翻译会显示未配置提示。
- Dota 2 术语表优先级的投产策略尚未确定。
