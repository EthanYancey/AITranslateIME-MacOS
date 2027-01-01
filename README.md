# AITranslateIME-MacOS

AITranslateIME 的 macOS 端：以开源输入法水杉（`metasequoiaime/msime`）为基座，保留其原生 InputMethodKit 输入体验，并增加“输入原文 → 选目标语言 → 确认译文 → 下一次回车交给宿主”的连续实时翻译流程。

当前版本：**v0.9.0**，目标能力与 [AITranslateIME Windows v0.9.0](https://github.com/EthanYancey/AITranslateIME/releases/tag/v0.9.0) 对齐。macOS 本机已完成设置窗与 TextEdit 实机闭环验收，详见 [实现与验收记录](docs/AITRANSLATEIME-MACOS.md)。

## 基座与声明

1. 本项目基座为上游水杉输入法（[metasequoiaime/msime](https://github.com/metasequoiaime/msime)）。上游原始 README 保存在 [README.upstream.md](README.upstream.md)，上游许可证与第三方声明一并保留。
2. Dota 2 及其英雄、物品名称归 Valve 所有，本项目与 Valve 无关。

## 实时翻译交互

打开设置 →「AI 翻译」→「启用实时翻译」后：

1. 输入拼音，候选窗仍由水杉引擎显示汉字候选；**第一次回车**确认高亮候选，内容先成为输入法未提交草稿，不写入宿主游戏/聊天发送流程。
2. 草稿完成后再按 **回车** 打开目标语言下拉。默认顺序：English、Français、Русский、Deutsch、日本語、한국어。
3. 用 **↑ / ↓** 循环切换目标语言；**回车**确认后把草稿替换成一次性的译文提交。译文未到达时显示等待状态，重复回车不会重复提交。
4. 译文提交成功后，**下一次回车**原样交给宿主（聊天框/游戏发送键）。下拉中按 **Esc** 关闭下拉并保留草稿，再按 **Esc** 取消草稿。
5. 后台翻译请求绑定当前客户端、焦点、草稿文本与请求代次；焦点切换、文档原文变化、取消或新请求会让旧结果作废，不会写入其他窗口。

## 设置与词库

在输入法菜单打开「更多设置…」：

- **AI 翻译**位于「词库」下方，提供云端与本地后训练模型两个分页。云端支持 OpenAI 兼容接口（DeepSeek / OpenAI / Ollama / 自定义），目标语言可增删、上下调整顺序；本地后训练模型目前仅提供模块说明与禁用占位。
- **词库 → 行业词汇**内置游戏行业 Dota 2 术语表，支持搜索与分类筛选，并作为最终翻译请求的术语提示词注入。词表数据位于 [dota2.tsv](resources/industry/game/dota2.tsv)。
- AI 翻译配置与凭据只保存在本机偏好文档，不进入设置导出文件；README 与界面保留 Valve 声明。

## 安装与实机测试

1. 从仓库 **Releases** 下载 macOS 版本。
2. 安装后在「系统设置 → 键盘 → 文字输入 → 输入法」添加水杉输入法，并在输入法菜单打开「更多设置…」配置「AI 翻译」。
3. 在文本编辑器中输入 `nihao` 验证候选与翻译闭环。

本地开发构建、词库准备、签名与测试命令见 [platforms/macos/README.md](platforms/macos/README.md)。

## 平台边界

macOS 端沿用上游的原生 IMK 宿主与共享 Rust 引擎，最低 macOS 13。与 Windows 共享产品契约、默认语种顺序、Dota 2 行业词表与交互状态机；宿主键码、候选窗和提交接口按 macOS InputMethodKit 实现。

## 许可证

上游水杉输入法及本项目遵循 GPL-3.0，详见 [LICENSE](LICENSE)、[第三方来源说明](docs/third-party.md) 与构建产物内的 Licenses 目录。
