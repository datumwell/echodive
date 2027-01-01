<img src="docs/icon.png" width="88" alt="EchoDive 应用图标">

# EchoDive

[English](README.md) · macOS 26 · Swift · [MIT](LICENSE)

**让 Skydive 在有新文字回复时读给你听。** EchoDive 常驻 Mac 菜单栏，识别 Skydive 透明浮层上出现的文字气泡，通过当前音频设备朗读。文字识别和语音合成都在本机完成，无需 API Key。

## 编译和启动

需要 macOS 26、Xcode 命令行工具和可用的 Skydive。没有第三方依赖。

```sh
git clone https://github.com/datumwell/echodive.git
cd echodive
./build.sh
open build/EchoDive.app
```

脚本生成本地签名的应用与命令行工具，校验签名并运行测试。第一次启动时应用处于暂停状态，菜单栏和控制面板使用同一套操作。

1. 用 **Language** 选择回复语言，**Voice** 切换男女声，**Speaker** 指定已安装的系统音色。点击 **Preview** 试听。
2. 打开 Skydive，点击 **Start reading**。在「系统设置 → 隐私与安全性 → 屏幕与系统音频录制」中允许 EchoDive，按系统提示重开。
3. 看到 **Listening for Skydive replies** 后，用 Skydive 提问。默认是英语，可以试试 “What is the capital of Italy? Show the answer in one English text bubble.”
4. 想听中文时切到 **普通话**，然后问“请在一个气泡里用中文回答，泰国的首都是哪里？”
5. **Replay last** 重播最近一次新增的文字，**Stop speaking** 停止当前朗读并清空队列，**Pause reading** 同时停止采集、清空重播记录。

关闭控制面板后仍可从菜单栏操作。要退出，请选择 **Quit EchoDive**。

## 语言和音色

默认使用美国英语。英语模式会同时识别中文，检测到汉字时自动改用普通话朗读。也可选择普通话、日语、韩语、法语、德语、西班牙语和自动识别。切换语言会改变 OCR 和发音。需要翻译时请直接要求 Skydive 用目标语言回答。

选择 Female 或 Male 后，**Best available** 会优先选择高质量音色，也可指定具体声音。偏好按语言和性别保存在本机。Auto 模式的试听使用普通话，指定其他语言的音色时请先切换到对应语言。短句和混合语言可能识别不准。

在 macOS 26 的「系统设置 → 辅助功能 → 阅读与朗读 → 系统声音」中打开声音详情，可以下载更多音色。下载后重开应用。测试机安装了英语 Allison 和 Tom 增强版，以及普通话 Lili 和 Han 高级版。可用声音因设备而异，仓库不含 Apple 语音资源。

## 隐私、识别原理和局限

- macOS 录屏权限的范围较广。程序同时监听属于 `com.openai.sky.dive`、没有标题且与显示器同尺寸的浮层。输入框和答案在不同显示器上时也能接收。面板显示 Listening · 2 overlays 表示已经同时连接两个浮层。应用不录麦克风，不上传内容，也不保存截图。辅助功能权限仅用于可选的 Working 状态诊断。
- 回复可能含敏感信息。建议戴耳机，减少外放泄露和麦克风回录。重要操作仍需看屏确认。
- ScreenCaptureKit 提供窗口画面，Apple Vision 识别文字。已有气泡会被跳过。连续两次观察文字稳定后，按行去重并朗读新增内容。画面未变化时复用上次的识别结果。
- 同一次监听中跨屏去重。暂停或切换语言会清空记录。单个 ASCII 字母会被忽略，避免把光标当作答案。长回复、短暂显示、换行和纯图形标注可能导致漏读或误读。切换语言会重新记录当前文字。任务结束本身不会触发成功播报。
- 如果试听正常但新回复无声，先核对录屏权限、浮层数量和当前语言。若显示 Reply received，点击 Replay last 并检查 Mac 的音频输出设备。重新编译可能改变本地签名，系统中若保留旧授权，请移除旧版 EchoDive 条目后重新添加当前应用并重开。

## 命令行与开发

[Voice.swift](Voice.swift) 处理浮层采集、识别与去重，[Speech.swift](Speech.swift) 处理语言和音色匹配，[Menu.swift](Menu.swift) 处理菜单、控制面板与朗读队列，[Mark.swift](Mark.swift) 绘制图标。

```sh
./build/skydive-voice --self-test
./build/EchoDive.app/Contents/MacOS/EchoDive --check-menu
./build/skydive-voice --seconds 60 --language en-US --voice female --speak
./build/skydive-voice --seconds 90 --language zh-CN --voice male --audio /tmp/echodive.aiff
```

语言参数支持 `en-US`、`zh-CN`、`ja-JP`、`ko-KR`、`fr-FR`、`de-DE`、`es-ES`、`auto`。命令行工具默认打印新文字，使用 --debug 也会打印历史文字。--audio 将下一条回复保存到尚不存在的文件，--audio-dir 将连续回复写入已有目录。命令行工具使用系统 say 命令，合成时可能暂停扫描。终端和菜单栏应用需要各自的录屏权限。

测试环境为 Apple Silicon、macOS 26.7.3、Skydive 26.1217.1002610。已在菜单栏应用实测英语和普通话自动播报。EchoDive 是 Datumwell 的独立项目，Skydive 界面变化可能影响识别。
