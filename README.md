<img src="docs/icon.png" width="88" alt="EchoDive app icon">

# EchoDive

[简体中文](README.zh-CN.md) · macOS 26 · Swift · [MIT](LICENSE)

**Hear new Skydive replies while you look away from the screen.** EchoDive lives in the Mac menu bar. It reads text bubbles from Skydive’s transparent overlay and speaks them through the current audio output. It runs locally with Apple frameworks and needs no API key.

For a quick test, ask Skydive to “Show one text bubble with a complete English sentence naming the capital of Italy.” When the bubble settles, EchoDive should read the sentence once. It skips bubbles already present when listening starts.

## Build and run

You need a Mac with macOS 26, Xcode Command Line Tools, and a working installation of Skydive. The project has no third-party dependencies.

```sh
git clone https://github.com/datumwell/echodive.git
cd echodive
./build.sh
open build/EchoDive.app
```

The build produces an ad hoc signed app and a diagnostic CLI. It verifies the signature and runs local checks. The app starts paused. The speaker icon in your menu bar opens the same controls as the panel that opens at launch.

1. Choose **Language**, **Voice**, and **Speaker**. Click **Preview** to check your output device before enabling capture.
2. Open Skydive. Click **Start reading** and allow EchoDive in **System Settings → Privacy & Security → Screen & System Audio Recording**. Reopen the app if macOS asks.
3. Wait for **Listening for Skydive replies** and ask a new question. Request a short text bubble in your selected language.
4. Use **Replay last** to repeat the most recent reply. **Stop speaking** clears the speech queue. **Pause reading** also ends capture and clears the replay buffer.

Closing the controls leaves the menu bar app running. Choose **Quit EchoDive** to exit.

## Languages and voices

English (US) is the default. English mode also recognizes Chinese text and switches to Mandarin when it finds Han characters. Choose Mandarin, Japanese, Korean, French, German, Spanish, or Auto from the Language menu. This changes OCR and pronunciation. Ask Skydive for a reply in the desired language if you need a translation.

Choose Female or Male, then select a named installed voice or **Best available**. EchoDive prefers higher-quality voices and saves preferences locally. In Auto mode the speaker picker uses the Mandarin preview. Switch to a specific language to choose its speaker. Short or mixed-language replies can confuse detection.

On macOS 26, go to **System Settings → Accessibility → Read & Speak → System voice** and open the voice details to download more voices. Restart EchoDive after installation. Examples tested on our Mac include Allison and Tom (Enhanced, US English) and Lili and Han (Premium, Mandarin). Availability varies by system. Apple voice assets are not distributed with EchoDive.

## Privacy and limits

- Screen Recording is a broad macOS permission. EchoDive captures only untitled, display-sized overlay windows belonging to `com.openai.sky.dive`. It listens to them in parallel because a reply can appear on a different display from the input box. **Listening · 2 overlays** means both are connected. The app does not capture your microphone, upload content, or save screenshots. The optional Accessibility check only reports the Working state.
- Replies may be sensitive. Use headphones to keep them private and reduce the chance that Skydive hears itself. Check important actions on screen.
- OCR can miss brief bubbles, misread text, or speak unrelated labels drawn on the overlay. Clicking, drawing, or silently finishing a task may produce no speech. There is no task-success signal.
- EchoDive compares normalized lines across two observations. An unchanged frame can count twice. Repeated identical lines are suppressed across displays until you pause or change language. Single ASCII letters are ignored to avoid speaking cursor markers. Switching language rebuilds the baseline and can skip an in-flight reply.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| Preview works but replies are silent | Check the overlay count. Ask for a new text bubble. If **Reply received** appears, try **Replay last** and check your Mac’s selected audio output. |
| macOS still shows permission after a rebuild | Local ad hoc signatures change. Quit the old app, refresh the EchoDive entry in privacy settings and reopen the current build. |
| Wrong language or robotic speech | Match the language to the actual reply, download a higher-quality system voice and use Preview. |
| Waiting for Skydive | Open its composer on the display where replies appear. Hide and reopen the composer if needed. |

## Development

[Voice.swift](Voice.swift) selects the overlay, subscribes to ScreenCaptureKit frames, runs Vision OCR, and filters duplicate lines. [Speech.swift](Speech.swift) resolves languages and installed voices. [Menu.swift](Menu.swift) handles menu commands, preferences, and queued AVSpeechSynthesizer playback.

```sh
./build/skydive-voice --self-test
./build/EchoDive.app/Contents/MacOS/EchoDive --check-menu
./build/skydive-voice --seconds 60 --language en-US --voice female --speak
./build/skydive-voice --seconds 60 --language zh-CN --voice male --audio /tmp/echodive.aiff
```

CLI language codes are `en-US`, `zh-CN`, `ja-JP`, `ko-KR`, `fr-FR`, `de-DE`, `es-ES`, and `auto`. The CLI prints new text by default. `--debug` includes older OCR text. `--audio` writes the first new reply to an unused file path. `--audio-dir` writes numbered files in an existing directory. The CLI uses the system say command and may pause scanning during playback. Its permissions are separate from the menu bar app.

Tested on Apple Silicon with macOS 26.7.3 and Skydive 26.1217.1002610. The menu bar app was tested with a spoken English answer (Allison Enhanced) and a Mandarin answer. Short bubbles can still be missed. This is an independent project by Datumwell. It relies on visible UI behavior that may change between Skydive releases.
