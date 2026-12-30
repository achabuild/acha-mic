import SwiftUI
import AppKit
import ApplicationServices

let canvas = Color(red: 0.078, green: 0.082, blue: 0.092)
let pillTrack = Color.white.opacity(0.05)
let pillActive = Color.white.opacity(0.13)
let hairline = Color.white.opacity(0.07)
let amber = Color(red: 0.98, green: 0.73, blue: 0.27)
let mint = Color(red: 0.36, green: 0.89, blue: 0.70)
let ink = Color(white: 0.93)
let secondaryInk = Color(white: 0.56)
let quietInk = Color(white: 0.38)

enum VoiceMode: String, CaseIterable {
    case weType = "微信输入法"
    case systemDictation = "系统听写"
    case offline = "本机离线"
    case custom = "自定义"
}

struct Wave: View {
    var size: CGFloat = 18
    var body: some View {
        HStack(spacing: size * 0.085) {
            ForEach(Array([0.26, 0.56, 0.92, 0.44, 0.70, 0.30].enumerated()), id: \.offset) { _, v in
                Capsule().frame(width: size * 0.105, height: size * v)
            }
        }.frame(width: size, height: size)
    }
}

struct DeviceDial: View {
    var level: Double
    var active: Bool
    var writing: Bool
    var badge: String

    var body: some View {
        let glow = writing ? mint : amber
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [glow.opacity(active ? 0.14 + level * 0.16 : 0.045), .clear], center: .center, startRadius: 28, endRadius: 84))
            Circle()
                .stroke(.white.opacity(0.05 + level * 0.08))
                .frame(width: 154, height: 154)
            ForEach(0..<48, id: \.self) { i in
                let major = i % 4 == 0
                let lit = active && i < max(writing ? 3 : 1, Int(level * 48))
                Capsule()
                    .fill(lit ? glow : .white.opacity(major ? 0.30 : 0.12))
                    .frame(width: 1.3, height: major ? 5.5 : 2.6)
                    .offset(y: -69)
                    .rotationEffect(.degrees(Double(i) * 7.5))
            }
            Group {
                Capsule()
                    .fill(LinearGradient(colors: [amber, .orange, .brown], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 6.5, height: 18)
                    .offset(x: -54)
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.44), Color(white: 0.10), .black, Color(white: 0.20)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 108, height: 108)
                Circle()
                    .fill(Color(white: 0.062))
                    .frame(width: 104, height: 104)
                Circle()
                    .strokeBorder(AngularGradient(colors: [.gray.opacity(0.65), .black, .gray.opacity(0.65), .black, .gray.opacity(0.65)], center: .center), lineWidth: 2)
                    .frame(width: 102, height: 102)
                Circle()
                    .fill(LinearGradient(colors: [Color(white: 0.18), Color(white: 0.095), Color(white: 0.072)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 96, height: 96)
                Circle()
                    .strokeBorder(.white.opacity(0.075))
                    .frame(width: 88, height: 88)
                Capsule()
                    .fill(writing ? mint : active ? amber : Color(white: 0.32))
                    .frame(width: 10, height: 2.5)
                    .offset(y: -36)
                    .shadow(color: writing ? mint : active ? amber : .clear, radius: 4)
                Wave(size: 25).foregroundStyle(.white.opacity(0.86))
                Text(badge)
                    .font(.system(size: 6.5, weight: .bold, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.46))
                    .lineLimit(1)
                    .offset(y: 25)
            }.shadow(color: .black.opacity(0.45), radius: 6, y: 5)
        }.frame(width: 164, height: 164)
    }
}

// Quiet, custom-crafted segmented pill (no loud yellow bars competing with the primary CTA)
struct QuietSegmented<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    var disabled = false
    var expand = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, title in
                let selected = selection == value
                Button {
                    guard !disabled else { return }
                    selection = value
                } label: {
                    Text(title)
                        .font(.system(size: 12, weight: selected ? .medium : .regular))
                        .foregroundStyle(selected ? ink : secondaryInk)
                        .padding(.horizontal, expand ? 6 : 11)
                        .frame(maxWidth: expand ? .infinity : nil)
                        .frame(height: 28)
                        .background(selected ? pillActive : .clear, in: RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .frame(maxWidth: expand ? .infinity : nil)
        .background(pillTrack, in: RoundedRectangle(cornerRadius: 9))
        .opacity(disabled ? 0.5 : 1)
    }
}

struct MintSwitch: View {
    @Binding var isOn: Bool
    var disabled = false

    var body: some View {
        Button {
            guard !disabled else { return }
            withAnimation(.easeInOut(duration: 0.16)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? mint : Color.white.opacity(0.14))
                    .frame(width: 30, height: 17)
                Circle()
                    .fill(Color.white)
                    .frame(width: 13, height: 13)
                    .shadow(color: .black.opacity(0.28), radius: 1.5, y: 1)
                    .padding(2)
            }
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .accessibilityLabel("联动 Skydive")
        .accessibilityValue(isOn ? "已开启" : "已关闭")
    }
}

struct ShortcutKeycap: View {
    let label: String
    let recording: Bool
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: recording ? "keyboard" : "pencil")
                    .font(.system(size: 9, weight: .semibold))
                Text(recording ? "按下新快捷键…" : label)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
            }
        }
        .buttonStyle(KeycapButtonStyle(recording: recording))
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }
}

struct KeycapButtonStyle: ButtonStyle {
    let recording: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(recording ? amber : ink.opacity(0.88))
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(
                recording ? amber.opacity(0.14) : Color.white.opacity(configuration.isPressed ? 0.18 : 0.10),
                in: RoundedRectangle(cornerRadius: 5)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(recording ? amber.opacity(0.65) : Color.white.opacity(configuration.isPressed ? 0.30 : 0.18), lineWidth: 1)
            )
    }
}

struct PrimaryCTA: ButtonStyle {
    var active = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(active ? ink : Color.black)
            .frame(width: 148, height: 36)
            .background(
                active ? AnyShapeStyle(Color.white.opacity(0.10)) : AnyShapeStyle(amber),
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(active ? Color.white.opacity(0.14) : Color.clear, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct Home: View {
    @ObservedObject var m: Model
    let onPermissionScreenChange: (Bool) -> Void

    private var voiceModeBinding: Binding<VoiceMode> {
        Binding(
            get: {
                if m.engine == .offline { return .offline }
                switch m.preset {
                case .weType: return .weType
                case .systemDictation: return .systemDictation
                case .custom: return .custom
                }
            },
            set: { mode in
                switch mode {
                case .weType: m.engine = .external; m.preset = .weType
                case .systemDictation: m.engine = .external; m.preset = .systemDictation
                case .custom: m.engine = .external; m.preset = .custom
                case .offline: m.engine = .offline
                }
            }
        )
    }

    private var voiceOptions: [(VoiceMode, String)] {
        var list: [(VoiceMode, String)] = [(.weType, "微信输入法"), (.systemDictation, "系统听写")]
        if m.offlineAvailable { list.append((.offline, "本机离线")) }
        list.append((.custom, "自定义"))
        return list
    }

    private var actionOptions: [(Output, String)] {
        if m.engine == .external {
            if m.preset == .custom {
                return [(.global, "全局唤起"), (.insert, "先看再发"), (.send, "说完直发")]
            }
            return [(.insert, "先看再发"), (.send, "说完直发")]
        }
        return [(.local, "仅草稿"), (.insert, "先看再发"), (.send, "说完直发")]
    }

    private var needsAccessibility: Bool {
        (m.engine == .external || m.output != .local) && !m.allowed
    }

    private var gestureWhisper: String {
        if m.engine == .offline && (!m.hint.isEmpty || !m.ready || m.shortcutConflict) { return m.feedback }
        if m.isGlobalTrigger {
            return m.ready
                ? "任意界面双击侧键直接触发 \(m.customShortcut.label) · ⌃⌥Esc 停止"
                : "任意界面按 ⌃⌥空格 触发 \(m.customShortcut.label) · ⌃⌥Esc 停止"
        }
        if m.skydiveActive {
            return m.ready
                ? "有框听写 · 无框或说「打开 Skydive」唤起 \(m.skydiveShortcut.label)"
                : "⌃⌥空格 听写 · 无框或说「打开 Skydive」唤起 \(m.skydiveShortcut.label)"
        }
        let key = m.ready ? "双击侧键" : "⌃⌥空格"
        if m.output == .local { return "\(key)听写 · 仅存入下方草稿" }
        if m.output == .send { return m.ready ? "双击开始 · 再双击结束并发送" : "⌃⌥空格 开始 · 再按结束并发送" }
        return m.ready ? "双击开始或结束 · 说「确认发送」发出" : "⌃⌥空格 听写 · ⌃⌥回车 发送"
    }

    var body: some View {
        Group {
            if needsAccessibility {
                AccessibilityGuide()
            } else {
                dashboard
            }
        }
        .onChange(of: needsAccessibility, initial: true) { _, showingGuide in
            onPermissionScreenChange(showingGuide)
        }
    }

    private var dashboard: some View {
        VStack(spacing: 0) {
            // Unified 38pt top bar — same single background color, zero dividers, zero extra icons
            HStack(spacing: 7) {
                Wave(size: 15).foregroundStyle(amber)
                Text("Acha Mic").font(.system(size: 13.5, weight: .semibold, design: .rounded)).foregroundStyle(ink.opacity(0.92))
                Spacer()
            }
            .padding(.leading, 62) // Sits right beside the 2 visible traffic lights (Close + Minimize)
            .padding(.trailing, 18)
            .frame(height: 38)

            // Unified Monolithic Main Stage
            HStack(alignment: .center, spacing: 24) {
                // Left: Tactile Hardware Hero
                VStack(spacing: 0) {
                    DeviceDial(level: m.level, active: m.running, writing: m.stage == .writing || m.globalPulse, badge: m.deviceBadge)

                    HStack(spacing: 6) {
                        Circle()
                            .fill((m.stage == .writing || m.globalPulse) ? mint : m.running ? amber : Color(white: 0.42))
                            .frame(width: 6, height: 6)
                        Text(m.status).font(.system(size: 13.5, weight: .medium)).foregroundStyle(ink.opacity(0.9))
                    }
                    .padding(.top, 2)

                    if m.engine == .offline && m.inputs.count > 1 {
                        Picker("麦克风", selection: $m.chosen) {
                            ForEach(m.inputs, id: \.uniqueID) { dev in Text(dev.localizedName).tag(dev.uniqueID) }
                        }
                        .labelsHidden()
                        .disabled(m.running)
                        .frame(maxWidth: 156)
                        .padding(.top, 6)
                    }

                    Button {
                        if m.running { m.stop() } else { m.start() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: m.running ? "stop.fill" : "mic.fill").font(.system(size: 11))
                            Text(m.running ? "暂停麦控" : "开启麦控")
                        }
                    }
                    .buttonStyle(PrimaryCTA(active: m.running))
                    .disabled(m.delivering)
                    .padding(.top, m.engine == .offline && m.inputs.count > 1 ? 10 : 16)
                }
                .frame(width: 184)

                // Right: Ultra-Clean Control Column
                VStack(alignment: .leading, spacing: 14) {
                    // Block 1: Voice source
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("语音").font(.system(size: 11.5, weight: .medium)).foregroundStyle(quietInk)
                            Spacer()
                            if m.engine == .external {
                                if m.preset == .custom {
                                    HStack(spacing: 8) {
                                        Button {
                                            m.applySkydivePreset()
                                        } label: {
                                            Text("Skydive")
                                                .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                                .foregroundStyle(m.isSkydivePreset ? mint : secondaryInk)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2)
                                                .background(m.isSkydivePreset ? mint.opacity(0.14) : pillTrack, in: Capsule())
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(m.running)
                                        .help("一键设为 ChatGPT Skydive 默认配置（全局唤起 ⌃空格）")

                                        ShortcutKeycap(
                                            label: m.customShortcut.label,
                                            recording: m.recordingShortcut,
                                            disabled: m.running
                                        ) {
                                            if m.recordingShortcut { m.stopRecordingShortcut() } else { m.startRecordingShortcut() }
                                        }
                                        .help("点击修改自定义语音快捷键")
                                    }
                                } else {
                                    Text(m.externalShortcutDisplay)
                                        .font(.system(size: 11, design: .rounded))
                                        .foregroundStyle(quietInk)
                                }
                            }
                        }
                        QuietSegmented(options: voiceOptions, selection: voiceModeBinding, disabled: m.running, expand: true)
                    }

                    // Block 2: Delivery rhythm
                    VStack(alignment: .leading, spacing: 7) {
                        Text(m.engine == .external && m.preset == .custom ? "方式" : "发送")
                            .font(.system(size: 11.5, weight: .medium)).foregroundStyle(quietInk)
                        QuietSegmented(options: actionOptions, selection: $m.output, disabled: m.stage == .writing || m.delivering || m.finishing || m.pending)
                        if !(m.engine == .external && !m.isGlobalTrigger) {
                            Text(gestureWhisper)
                                .font(.system(size: 11.5))
                                .foregroundStyle(m.engine == .offline && !m.hint.isEmpty ? amber : secondaryInk)
                                .lineLimit(2)
                                .help(m.ready && m.output == .insert ? "待命时连续双击两次，间隔约半秒，单独发送回车。" : gestureWhisper)
                                .padding(.top, 2)
                        }
                    }

                    // Block 2.5: Clean left-aligned Skydive link bar (external dictation modes)
                    if m.engine == .external && !m.isGlobalTrigger {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text("联动 Skydive")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(m.skydiveLink ? ink : secondaryInk)

                                if m.skydiveLink {
                                    ShortcutKeycap(
                                        label: m.skydiveShortcut.label,
                                        recording: m.recordingSkydiveShortcut,
                                        disabled: m.running
                                    ) {
                                        if m.recordingSkydiveShortcut { m.stopRecordingSkydiveShortcut() }
                                        else { m.startRecordingSkydiveShortcut() }
                                    }
                                    .help("点击修改 Skydive 唤起快捷键（右键可恢复默认 ⌃空格）")
                                    .contextMenu {
                                        Button("恢复默认 ⌃空格") { m.skydiveShortcut = .skydiveDefault }
                                            .disabled(m.running)
                                    }
                                }

                                Spacer()

                                MintSwitch(
                                    isOn: $m.skydiveLink,
                                    disabled: m.stage == .writing || m.delivering || m.finishing || m.pending
                                )
                            }
                            .padding(.horizontal, 11)
                            .frame(height: 34)
                            .background(pillTrack, in: RoundedRectangle(cornerRadius: 9))
                            .help("无需切换模式：无输入框时双击侧键直接唤起 Skydive；在输入框内说「打开 Skydive」也可直接唤醒。")

                            Text(gestureWhisper)
                                .font(.system(size: 11.5))
                                .foregroundStyle(secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.9)
                                .help(m.ready && m.output == .insert ? "待命时连续双击两次，间隔约半秒，单独发送回车。" : gestureWhisper)
                        }
                    }

                    // Block 3: Offline draft OR subtle hardware button line
                    if m.engine == .offline {
                        offlineDraft
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            hairline.frame(height: 1)
                            HStack(spacing: 7) {
                                if m.learning {
                                    Text(m.feedback)
                                        .font(.system(size: 12)).foregroundStyle(amber).lineLimit(1)
                                    Spacer()
                                    Button("取消") { m.stopLearning(); m.hidInfo = "" }
                                        .buttonStyle(.plain).font(.system(size: 11.5)).foregroundStyle(secondaryInk)
                                } else {
                                    Circle().fill(m.hasCtrlSpaceConflict ? amber : (m.ready ? mint : quietInk)).frame(width: 6, height: 6)
                                    Text(m.feedback)
                                        .font(.system(size: 12))
                                        .foregroundStyle((!m.hint.isEmpty || m.hasCtrlSpaceConflict) ? amber : secondaryInk)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.88)
                                        .help(m.feedback)
                                    Spacer()
                                    if m.hasCtrlSpaceConflict {
                                        Menu {
                                            Button("一键关闭系统「⌃空格 切输入法」（立刻可用）") {
                                                m.fixCtrlSpaceConflict()
                                            }
                                            Divider()
                                            Button("保留系统键 · 打开 ChatGPT 改 Skydive 键…") {
                                                m.openChatGPTForShortcut()
                                            }
                                            Button("打开系统键盘设置…") {
                                                m.openKeyboardSettings()
                                            }
                                        } label: {
                                            HStack(spacing: 3) {
                                                Text("处理冲突")
                                                Image(systemName: "chevron.down")
                                                    .font(.system(size: 8.5, weight: .bold))
                                            }
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(Color.black)
                                            .padding(.horizontal, 8)
                                            .frame(height: 22)
                                            .background(amber, in: RoundedRectangle(cornerRadius: 6))
                                        }
                                        .menuStyle(.borderlessButton)
                                        .menuIndicator(.hidden)
                                        .fixedSize()
                                        .help("可一键关闭系统 ⌃空格 切输入法（立刻可用），或保留系统键并去 ChatGPT 修改快捷键")
                                    } else {
                                        Button("学习按键") { m.learn() }
                                            .buttonStyle(.plain)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(quietInk)
                                            .disabled(m.running)
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 26)
            .padding(.top, 4)
            .padding(.bottom, 22)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 590, height: 324)
        .foregroundStyle(ink)
        .background(canvas)
        .preferredColorScheme(.dark)
        .tint(amber)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var offlineDraft: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(m.stage == .writing ? "实时识别" : "草稿")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(m.stage == .writing ? mint : quietInk)
                Spacer()
                if m.session.text.isEmpty && !m.session.undo.isEmpty && !m.running {
                    Button("恢复") { m.restore() }.buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(amber)
                }
                Button { m.copy() } label: { Image(systemName: "doc.on.doc").font(.system(size: 11)) }
                    .buttonStyle(.plain).disabled(m.session.text.isEmpty).foregroundStyle(m.session.text.isEmpty ? quietInk : ink)
                Button { m.cancel() } label: { Image(systemName: "trash").font(.system(size: 11)) }
                    .buttonStyle(.plain).disabled(m.session.text.isEmpty || m.delivering).foregroundStyle(m.session.text.isEmpty ? quietInk : ink)
            }
            .padding(.horizontal, 11).padding(.vertical, 6)
            hairline.frame(height: 1)
            ZStack(alignment: .topLeading) {
                if m.stage == .writing {
                    ScrollViewReader { proxy in
                        ScrollView {
                            Text("\(Text(m.session.text).foregroundStyle(ink))\(Text(m.session.partial).foregroundStyle(amber))")
                                .lineSpacing(4).frame(maxWidth: .infinity, alignment: .leading).padding(9).textSelection(.enabled)
                            Color.clear.frame(height: 1).id("last")
                        }
                        .onChange(of: m.session.partial) { proxy.scrollTo("last", anchor: .bottom) }
                        .onChange(of: m.session.text) { proxy.scrollTo("last", anchor: .bottom) }
                    }
                } else if !m.session.text.isEmpty {
                    TextEditor(text: Binding(get: { m.session.text }, set: { value in
                        m.session.text = value
                        if value.isEmpty { m.cancel() }
                    })).scrollContentBackground(.hidden).padding(5).disabled(m.delivering)
                }
                if m.session.text.isEmpty && m.session.partial.isEmpty {
                    Text(m.stage == .writing ? "正在听…" : "开始听写后在这里显示文字")
                        .foregroundStyle(quietInk).padding(9).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).allowsHitTesting(false)
                }
            }.font(.system(size: 12.5))
        }
        .frame(height: 82)
        .background(pillTrack, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct AccessibilityGuide: View {
    var body: some View {
        VStack(spacing: 0) {
            Text("Acha Mic")
                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                .padding(.leading, 62)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)

            Spacer()
            HStack(spacing: 16) {
                waveform.scaleEffect(x: -1, y: 1)
                Image(systemName: "accessibility")
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .background(
                        LinearGradient(colors: [Color(red: 0.32, green: 0.68, blue: 1), .blue],
                                       startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                    .shadow(color: .blue.opacity(0.18), radius: 10, y: 5)
                waveform
            }
            .accessibilityHidden(true)
            .padding(.top, 20)

            Text("开启辅助功能")
                .font(.system(size: 22, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 22)
            Text("在列表中开启 Acha Mic，找不到时点「+」添加。")
                .font(.system(size: 13))
                .foregroundStyle(.primary.opacity(0.68))
                .padding(.top, 8)

            Button {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            } label: {
                HStack(spacing: 6) {
                    Text("打开系统设置")
                    Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                }
                .padding(.horizontal, 10)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .tint(.blue)
            .keyboardShortcut(.defaultAction)
            .help("打开“隐私与安全性”中的“辅助功能”。若列表中没有 Acha Mic，请点“+”从“应用程序”添加。")
            .padding(.top, 24)
            Spacer()
        }
        .frame(width: 590, height: 324)
        .ignoresSafeArea(.container, edges: .top)
    }

    private var waveform: some View {
        let heights: [CGFloat] = [7, 13, 24, 14, 32, 44, 24, 11, 17, 30, 19, 10, 6, 12, 18, 10, 5, 3]
        return HStack(spacing: 3) {
            ForEach(heights.indices, id: \.self) { index in
                Capsule()
                    .fill(.blue.opacity(0.52 - 0.46 * Double(index) / Double(heights.count - 1)))
                    .frame(width: 2.5, height: heights[index])
            }
        }
    }
}
