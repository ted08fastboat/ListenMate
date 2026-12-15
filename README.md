# ListenMate · 英语听力练习助手（macOS）

一个悬浮在屏幕上的小工具，做两件事：

1. **旁听系统声音并实时转写**：用系统自带的 `ScreenCaptureKit` 抓取电脑正在播放的声音（不抓麦克风、不录本应用），交给 macOS 26+ 的 `SpeechAnalyzer / SpeechTranscriber` 在本机离线转写成英文原文，逐句显示。
2. **框选屏幕题目，AI 结合原文作答**：按 `⌥⌘A` 在屏幕上拖动框选题干和选项，本地 `Vision` OCR 识别文字，再把「听力原文 + 题目」发给大模型（OpenAI 兼容接口），给出答案、原文依据和中文解析。

> 仅用于听力练习与自测复盘，请勿在正式考试中使用。

## 下载安装

- 安装包：在 [Releases](https://github.com/ted08fastboat/ListenMate/releases) 页面下载 `ListenMate-1.0.0.dmg`
- 运行要求：**macOS 26 及以上、Apple 芯片（M1 及之后）**

1. 双击打开 DMG，把 **ListenMate** 拖进「应用程序」文件夹。
2. 首次打开时系统可能提示“无法验证开发者”（应用为 ad-hoc 签名、未做公证）：
   在「应用程序」里对 ListenMate **右键 → 打开**，再点弹窗中的「打开」；
   或终端执行 `xattr -dr com.apple.quarantine /Applications/ListenMate.app`。
3. 按下面「首次使用」完成屏幕与系统音频录制授权、大模型配置。

## 功能一览

| 功能 | 入口 | 说明 |
|---|---|---|
| 开始 / 停止旁听 | 主按钮 或 `⌥⌘L` | 实时转写系统输出的所有声音；末尾灰色斜体行是「正在识别」，随后定稿为正常行并带时间戳 |
| 截图答题 | `⌥⌘A` 或按钮 | 全屏变暗后拖动框选题目区域（Esc / 右键取消），自动截屏 → OCR → 调模型 |
| AI 翻译原文 | 按钮 或 `⌥⌘T` | 把当前原文做成中英对照并列出重点词汇表达 |
| 复制 / 清空 / 重做 | 卡片右上角小图标 | 复制原文或答案、清空原文、重新框选或重新翻译 |
| 窗口置顶 | 右上角图钉图标（或设置内勾选） | 一键切换悬浮在所有窗口之上 / 普通窗口，选择会被记住 |
| 设置 | 右上角齿轮 | 服务商预设、Base URL、API Key、模型下拉列表（自动从 `/models` 拉取，也可手输）、测试连接、附带原文开关、窗口置顶开关、权限状态 |

> AI 卡片标题栏会显示本次请求实际带了多少原文，例如「附带原文 2,140 字 · deepseek-chat」；如果设置里关掉了附带原文，会用橙色标出「未附带原文（设置里已关闭）」。每次答题请求的原文/题目字数也会写进 `~/Library/Logs/ListenMate.log`（`answer request: ...`），方便核对。原文上限 24000 字符，超出时保留最近的部分并在提示词中注明。

## 首次使用

1. **授权**：首次打开窗口顶部会出现黄色提示条。点「去授权」，在 系统设置 → 隐私与安全性 → **录屏与系统录音** 中打开 ListenMate，然后点应用内的「重启」（或手动退出重开）。
   - 抓系统声音和截屏共用这一个权限；音频只在本机处理，不上传。
   - 授权是绑定到当前程序指纹的：如果系统设置里开关明明是开的、应用却仍提示未授权（多见于重新编译后），请先用该条目下方的 **「−」删除旧的 ListenMate 记录**，再回到应用点「去授权」重新添加，最后点「重启」。
2. **配置大模型**：点齿轮 → 选择预设（DeepSeek / 通义千问 / OpenAI / Ollama 本地 / 自定义），填 API Key，点「测试连接」确认可用。
   - 预设之外的任何 OpenAI 兼容接口都可以用：Base URL 填到 `/v1` 这一级即可。
   - 本地 Ollama：Base URL `http://localhost:11434/v1`，API Key 留空。
3. **开始练习**：点「开始旁听」（首次使用某种语言会下载本机语音模型，需联网，之后离线可用）→ 播放听力音频 → 需要答题时按 `⌥⌘A` 框选题目。

## 构建

只依赖 macOS 26+ 与命令行工具（Command Line Tools），无需 Xcode 工程：

```bash
cd ListenMate
./scripts/build_app.sh        # 产物：dist/ListenMate.app（ad-hoc 签名）
open dist/ListenMate.app
```

源码结构（`Sources/ListenMate/`）：

| 文件 | 职责 |
|---|---|
| `main.swift` / `AppDelegate.swift` | 入口、程序化菜单、全局快捷键 |
| `MainWindowController.swift` / `MainViewController.swift` | 悬浮主窗口与界面渲染（纯 AppKit） |
| `AppKitUI.swift` | 配色、卡片、按钮、文本视图等 UI 组件 |
| `AppState.swift` | 应用状态与业务编排（旁听、答题、翻译、权限、重启） |
| `SystemAudioCapture.swift` | ScreenCaptureKit 系统音频采集 → `AVAudioPCMBuffer`（48kHz 双声道） |
| `LiveTranscriber.swift` | SpeechAnalyzer 实时转写、重采样、增量/定稿回调 |
| `ScreenGrabber.swift` | 截取指定屏幕（排除本应用窗口）并裁剪框选区域 |
| `RegionSelector.swift` | 全屏遮罩 + 拖动框选 |
| `OCREngine.swift` | Vision OCR（英文 + 中文）按阅读顺序输出 |
| `LLMClient.swift` | OpenAI 兼容 Chat Completions 客户端 |
| `Prompts.swift` | 答题与翻译的提示词 |
| `SettingsWindowController.swift` | 设置面板（以 sheet 呈现） |
| `HotKeyManager.swift` | Carbon 全局快捷键 `⌥⌘A` |
| `Support.swift` / `CLITest.swift` | 日志、配置模型、命令行自检 |

### 命令行自检

```bash
BIN=dist/ListenMate.app/Contents/MacOS/ListenMate
$BIN --ocr-test /tmp/q.png                       # 对图片跑 OCR
$BIN --screen-test                               # 截取主屏并 OCR（需屏幕录制权限）
$BIN --audio-test 15 en-US                       # 真实监听系统声音并转写 15 秒
$BIN --models-test                               # 拉取已配置服务商的模型列表
LM_API_KEY=sk-xxx $BIN --chat-test https://api.deepseek.com/v1 deepseek-chat "只回复OK"
```

运行日志：`~/Library/Logs/ListenMate.log`（同时输出到 stdout 与系统日志）。

## 说明与限制

- 运行环境：macOS 26 及以上、Apple 芯片（SpeechTranscriber 的要求）。
- 语音识别偶尔会把 `C` 听成 `See` 之类，属正常现象，答题时模型会按上下文纠正。
- 若考试系统检测录屏 / 悬浮窗 / 虚拟声卡，本工具的此类行为会被发现；请只在练习场景使用。
- API Key 明文保存在本机 `~/Library/Preferences/com.listenmate.desktop.plist`，不要共享该文件。
- 重新构建会改变 ad-hoc 签名，macOS 会要求重新授予屏幕录制权限。
- 应用为 ad-hoc 签名、未做公证与沙盒，仅适合自用或小范围分享。
