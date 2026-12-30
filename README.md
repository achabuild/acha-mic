# Acha Mic

Turn your wireless mic into a dictation remote for Mac. Double-click the transmitter to start speaking. Double-click again to leave the text in your editor.

[简体中文](README.zh-CN.md) · [English](README.md)

[Download for Mac v0.3.0](https://github.com/achabuild/acha-mic/releases/download/v0.3.0/Acha-Mic-0.3.0-arm64.dmg) · [Release notes and checksums](https://github.com/achabuild/acha-mic/releases/tag/v0.3.0) · [Build from source](#build-from-source)

https://github.com/user-attachments/assets/4ea52d6b-6fe4-4549-81ff-0e826c73e348

## Getting started

Apple Silicon, macOS 14 or later. Tested with a Hollyland LARK MIX USB receiver. Keyboard controls work without a receiver. The interface is in Simplified Chinese.

Open the DMG, drag Acha Mic into Applications, then launch it from there. Quit the previous version before updating.

**First launch** — This build is ad hoc signed and has not been notarized by Apple. macOS may block it. Verify the download source and SHA-256, then see [Apple’s guidance on opening apps safely](https://support.apple.com/en-us/102445). You can also [build from source](#build-from-source).

1. Plug in the receiver. Launch Acha Mic and click **打开系统设置**. Under Privacy & Security → Accessibility, enable Acha Mic. If missing, use **+** to add it from Applications. The main screen appears automatically.
2. Open a blank note. For WeType (微信输入法), try Fn + Space once to start dictation and again to stop. Check the shortcut and microphone in your voice tool if needed. For macOS Dictation (系统听写), enable Dictation in Keyboard settings and set the shortcut to double Fn.
3. Select the corresponding voice tool and **先看再发** (review). Click **开启麦控** (enable), return to Notes and double-click the transmitter. Wait for the chime or dictation panel, then speak. Double-click again and check the text.
4. Before using automatic Return, check what Return does in your app. It may insert a line break, submit a message or run a command.

<details>
<summary>Accessibility setup</summary>

<img src="docs/preview-accessibility.png" alt="Accessibility setup" width="590" />

</details>

## Controls

<img src="docs/preview-external.png" alt="Acha Mic with WeType and review mode selected" width="590" />

| Mode | Behavior |
| --- | --- |
| 先看再发 · Review | Double-click to start and again to finish. With an external voice tool, end your dictation with “确认发送” to remove those newly dictated words and press Return when Acha Mic can verify the text and caret. |
| 说完直发 · Send | Double-click to start, then again to finish. Acha Mic presses Return if it can verify new text in the original field. |
| 全局唤起 · Global | Available under 自定义 (Custom). Fires the configured global shortcut immediately from any screen with no text field or window lock—ideal for ChatGPT Skydive (`⌃Space` one-click preset) or other global voice overlays. Press `⌃⌥Esc` to send double-`Esc` to stop a running task. |
| 仅草稿 · Draft only | On-device mode only. Edit or copy the transcript in Acha Mic. No external paste or Return. |

**Skydive link (联动 Skydive)** lets you stay in your daily WeType / System Dictation mode without switching presets: when no editable field is available (e.g. Desktop, Finder, reading a page), double-clicking the mic immediately fires the Skydive shortcut (`⌃Space` by default, editable inline). Inside an editable field, dictate “打开 Skydive” (or “唤醒 Skydive”) to strip the command and summon Skydive. Press `⌃⌥Esc` while idle to send double-`Esc` to stop a running Skydive task.

**Return without dictation** works in review mode while idle. Focus a field with text and double-click twice, roughly half a second apart. The second double-click must arrive within 780 ms. Once dictation starts, the next double-click ends it. Use ⌃⌥Space to skip the initial delay.

While enabled, ⌃⌥Space toggles dictation, ⌃⌥Return presses Return while idle and ⌃⌥Esc cancels a pending start or stops the current session. External voice tools may keep recognized text. Draft only disables Return.

## Audio and privacy

- **External voice** triggers WeType, macOS Dictation or a custom shortcut (自定义). The voice tool determines the active microphone and audio processing. Choose a shortcut with a modifier that toggles on and off. Avoid the three shortcuts above.
- **On-device mode** (本机离线) requires macOS 26+, a build with offline support and installed Simplified Chinese speech assets. Allow microphone access and add Mandarin to Dictation if prompted. The microphone stays active locally while enabled, including standby, for the voice commands “开始听写”, “结束听写” and “取消草稿”. In review mode, say “确认发送” separately after a successful insertion. Pause to stop capture.
- **Accessibility** lets Acha Mic locate and focus editors, read the current field to verify changes and send shortcuts. On-device insertion temporarily uses the clipboard and attempts to restore it if unchanged. Acha Mic stores no recordings and includes no telemetry. Closing the window leaves the menu bar controls available.

<img src="docs/preview-offline.png" alt="On-device transcription and draft editor" width="590" />

## Troubleshooting

- **Keyboard only (仅快捷键)** — Check the receiver. In external mode Acha Mic attempts to resume button monitoring on reconnect. If prompted, check Input Monitoring and restart mic control. Losing the selected offline microphone pauses capture until you restart it.
- **Other mics** — LARK MIX uses USB 3547:0007, HID 0C/E9. Other receivers need a supported USB HID control. Pause, select an external mode, click 学习按键 at the bottom right and perform the same action twice within 20 seconds, about one second apart. Internal mute switches that emit no USB event cannot be learned. Please include model, VID/PID and button behavior in compatibility reports.
- **Focus or Return** — Acha Mic keeps an existing editable focus or tries to find the main editor. Some apps hide their text or caret. Click the field yourself if needed. Automatic Return is skipped if the target changes or cannot be verified. External dictation tools may still type into a newly focused window, so finish dictation before switching apps.

## Build from source

Use a matching Swift toolchain and macOS SDK (tested with SDK 15.2 and 27.2). Install Command Line Tools with `xcode-select --install` if needed. SDKs older than 26 automatically build external voice only. Offline speech requires a toolchain with SpeechAnalyzer support and a macOS 26+ SDK.

```bash
git clone https://github.com/achabuild/acha-mic.git
cd acha-mic
./build.sh
./install.sh
open "/Applications/Acha Mic.app"
```

For updates, quit Acha Mic, pull the new version in your existing clone, then repeat the build, install and open commands. The build uses a local signing identity when available, otherwise ad hoc signing. Force ad hoc signing with `ADHOC=1 ./build.sh`. You may need to grant permissions again after an update. Run `./test.sh` for regression checks and `./package.sh` to create a local DMG without notarization.

[MIT License](LICENSE) © 2026 [AchaBuild](https://github.com/achabuild)

---

<div align="center">

**AI 野生玩家，偶尔做点小玩意儿。**  
欢迎关注公众号「**阿叉聊AI**」，交流更多 AI 工具与独立造物：

<br />

<img src="docs/wechat-official-account.png" alt="微信搜一搜：阿叉聊AI" width="360" />

</div>
