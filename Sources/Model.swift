import Cocoa
import AVFoundation
import SwiftUI

@MainActor final class Model: ObservableObject {
    @Published var session = Session()
    @Published var inputs: [AVCaptureDevice] = []
    @Published var chosen = UserDefaults.standard.string(forKey: "chosen") ?? ""
    @Published var live = false
    @Published var busy = false
    @Published var delivering = false
    @Published var finishing = false

    @Published var engine: Engine = {
        if let raw = UserDefaults.standard.string(forKey: "engine"), let val = Engine(rawValue: raw) {
            if val == .offline && !Recognition.isSupported { return .external }
            return val
        }
        return .external
    }() {
        didSet {
            UserDefaults.standard.set(engine.rawValue, forKey: "engine")
            if engine == .external && output == .local { output = .insert }
            if engine == .offline && output == .global { output = .insert }
            hint = ""
            offlineError = false
            stopLearning()
            stopRecordingShortcut()
            stopRecordingSkydiveShortcut()
            onStatus()
        }
    }

    @Published var preset: VoicePreset = {
        if let raw = UserDefaults.standard.string(forKey: "preset"), let val = VoicePreset(rawValue: raw) { return val }
        return CursorDelivery.isWeTypeInstalled() ? .weType : .systemDictation
    }() {
        didSet {
            UserDefaults.standard.set(preset.rawValue, forKey: "preset")
            if preset != .custom && output == .global { output = .insert }
            hint = ""
            checkedShortcut = false
            onStatus()
        }
    }

    @Published var customShortcut: CustomShortcut = {
        if let data = UserDefaults.standard.data(forKey: "customShortcut"),
           let saved = try? JSONDecoder().decode(CustomShortcut.self, from: data) {
            return saved
        }
        return .defaultCustom
    }() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(customShortcut), forKey: "customShortcut") }
    }

    @Published var recordingShortcut = false
    @Published var skydiveLink = UserDefaults.standard.bool(forKey: "skydiveLink") {
        didSet {
            UserDefaults.standard.set(skydiveLink, forKey: "skydiveLink")
            if !skydiveLink { stopRecordingSkydiveShortcut() }
            hint = ""
            onStatus()
        }
    }
    @Published var skydiveShortcut: CustomShortcut = {
        if let data = UserDefaults.standard.data(forKey: "skydiveShortcut"),
           let saved = try? JSONDecoder().decode(CustomShortcut.self, from: data) {
            return saved
        }
        return .skydiveDefault
    }() {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(skydiveShortcut), forKey: "skydiveShortcut") }
    }
    @Published var recordingSkydiveShortcut = false
    @Published var output: Output = {
        if let raw = UserDefaults.standard.string(forKey: "output"), let val = Output(rawValue: raw) { return val }
        return .insert
    }() {
        didSet { UserDefaults.standard.set(output.rawValue, forKey: "output"); onStatus() }
    }
    @Published var chimes = UserDefaults.standard.object(forKey: "chimes") as? Bool ?? true {
        didSet { UserDefaults.standard.set(chimes, forKey: "chimes") }
    }
    @Published var suppressVolume = UserDefaults.standard.object(forKey: "suppressVolume") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(suppressVolume, forKey: "suppressVolume")
            hid.suppressVolumeHUD = suppressVolume
        }
    }
    @Published var hint = ""
    @Published var offlineError = false
    @Published var level = 0.0
    @Published var learning = false
    @Published var hidInfo = ""
    @Published var receiver: Hardware.Receiver?
    @Published var listening = false
    @Published var shortcutConflict = false
    @Published var globalPulse = false
    private var reconnect: Task<Void, Never>?
    private var globalPulseTask: Task<Void, Never>?
    private var globalDispatchTask: Task<Void, Never>?
    private var target: CursorDelivery.Target?
    private var opaqueTarget: CursorDelivery.OpaqueTarget?
    private var origin: CursorDelivery.Window?
    private var pendingTarget: CursorDelivery.Target?
    private var reviewState: InputState?
    private var pendingSince: TimeInterval = 0
    private var panelSeen = false
    private var deliveryTask: Task<Void, Never>?
    private var checkedShortcut = UserDefaults.standard.bool(forKey: "verifiedWeType")
    @Published var binding: ReceiverKey? = {
        if UserDefaults.standard.bool(forKey: "bindingCleared") { return nil }
        if let data = UserDefaults.standard.data(forKey: "binding"),
           let saved = try? JSONDecoder().decode(ReceiverKey.self, from: data) {
            return saved
        }
        return .larkMixDefault
    }()
    @Published var allowed = AXIsProcessTrusted()
    @Published var weTypeInstalled = CursorDelivery.isWeTypeInstalled()
    @Published var ctrlSpaceConflict = CursorDelivery.isControlSpaceTakenBySystem()

    let offlineAvailable = Recognition.isSupported
    let keys = KeyControls()
    let hid = Hardware()
    private var generation = UUID()
    private var audio: Task<Void, Never>?
    private var learningTimeout: Task<Void, Never>?
    private var finishTask: Task<Void, Never>?
    @Published private var pendingStartTask: Task<Void, Never>?
    var pending: Bool { pendingStartTask != nil }
    private var flushSpeech: () -> Void = {}
    private var writingStartedAt = Date.distantPast
    private var pendingKey: ReceiverKey?
    private var shortcutMonitor: Any?
    private var observers = [NSObjectProtocol]()
    var onStatus: () -> Void = {}

    var input: AVCaptureDevice? { inputs.first { $0.uniqueID == chosen } }
    var running: Bool { live || busy }
    var stage: Stage { session.stage }
    var isGlobalTrigger: Bool { engine == .external && preset == .custom && output == .global }
    var isSkydivePreset: Bool { isGlobalTrigger && customShortcut == .skydiveDefault }
    var skydiveActive: Bool { engine == .external && !isGlobalTrigger && skydiveLink }
    var hasCtrlSpaceConflict: Bool {
        ctrlSpaceConflict && ((skydiveActive && skydiveShortcut == .skydiveDefault) || isSkydivePreset)
    }

    var deviceBadge: String {
        if engine == .external {
            return receiver.map { String($0.displayName.prefix(12)).uppercased() } ?? "KEYBOARD"
        }
        guard let dev = input else { return "NO MIC" }
        if dev.modelID.lowercased().hasSuffix(":3547:0007") { return "LARK MIX" }
        return String(dev.localizedName.prefix(12)).uppercased()
    }

    var matched: Bool { binding.map { receiver?.matches($0) == true } ?? false }
    var ready: Bool { live ? listening : matched }
    var feedback: String {
        if learning { return hidInfo }
        if !hint.isEmpty { return hint }
        if shortcutConflict { return "全局快捷键被占用，请检查冲突" }
        if !hidInfo.isEmpty { return hidInfo }
        if engine == .offline && input == nil { return "请连接麦克风" }
        if engine == .offline && !ready { return "⌃⌥空格 开始或结束听写" }
        if engine == .external && preset == .weType && !weTypeInstalled { return "未安装微信输入法，可选系统听写" }
        if receiver == nil { return "未检测到 USB 接收器" }
        if !matched { return engine == .offline ? "可用 ⌃⌥空格 开始听写" : "请先学习麦克风按键" }
        if isGlobalTrigger {
            if isSkydivePreset && ctrlSpaceConflict { return "系统输入法占用了 ⌃空格" }
            if live { return "双击侧键直接唤起 \(customShortcut.label)" }
            return isSkydivePreset ? "Skydive 预设 · 任意界面直接唤起" : "任意界面直接触发 \(customShortcut.label)"
        }
        if skydiveActive && skydiveShortcut == .skydiveDefault && ctrlSpaceConflict {
            return "系统输入法占用了 ⌃空格"
        }
        if engine == .external && (preset != .weType || !checkedShortcut) && !live {
            return "先试 \(externalShortcutDisplay) 能否唤起听写"
        }
        return live ? "双击侧键即可听写" : "双击侧键已绑定"
    }

    var externalShortcutDisplay: String {
        preset == .custom ? customShortcut.label : preset.shortcutLabel
    }

    var status: String {
        if delivering { return "正在输入" }
        if finishing { return "正在收尾" }
        if busy { return "正在准备" }
        if live {
            if globalPulse { return "已触发" }
            if stage == .writing { return "正在听写" }
            return listening ? "待命中" : "仅快捷键"
        }
        if engine == .offline { return input == nil ? "等待连接" : (offlineError ? "需要设置" : "已就绪") }
        if preset == .weType && !weTypeInstalled { return "请选择语音" }
        return matched ? "已就绪" : (receiver == nil ? "仅快捷键" : "待绑定")
    }

    init() {
        if engine == .external && output == .local { output = .insert }
        if (engine == .offline || preset != .custom) && output == .global { output = .insert }
        hid.suppressVolumeHUD = suppressVolume
        refresh()
        keys.action = { [weak self] id in
            guard let self, self.live else { return }
            if id == 0 { self.toggle() }
            if id == 1 { self.deliverOrSendReturn() }
            if id == 2 { self.cancel() }
        }
        hid.action = { [weak self] key in self?.keyPressed(key) }
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification, NSApplication.didBecomeActiveNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.refresh()
                    // USB audio and HID interfaces can become visible in either order.
                    self.reconnect?.cancel()
                    self.reconnect = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(850))
                        if !Task.isCancelled { self?.refresh() }
                    }
                }
            })
        }
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self else { break }
                let now = AXIsProcessTrusted()
                if now != self.allowed {
                    self.allowed = now
                    if !now && (self.engine == .external || self.output != .local) { self.stop() }
                }
                if self.live && self.engine == .external && self.preset == .weType && self.stage == .writing {
                    let open = CursorDelivery.isWeTypeVoiceOpen()
                    if open { self.panelSeen = true; self.verifyShortcut() }
                    if !open && !self.delivering &&
                        Date().timeIntervalSince(self.writingStartedAt) > 2.5 {
                        self.session.stage = .waiting
                        self.target = nil
                        self.opaqueTarget = nil
                        self.origin = nil
                        self.hint = self.panelSeen ? "" : "请检查微信输入法的 Fn + 空格"
                        self.onStatus()
                    }
                }
            }
        }
    }

    private func verifyShortcut() {
        if !checkedShortcut {
            checkedShortcut = true
            UserDefaults.standard.set(true, forKey: "verifiedWeType")
        }
    }

    private func chime(_ name: String) {
        guard chimes, let sound = NSSound(named: NSSound.Name(name)) else { return }
        sound.volume = 0.35
        sound.play()
    }

    func refresh() {
        allowed = AXIsProcessTrusted()
        ctrlSpaceConflict = CursorDelivery.isControlSpaceTakenBySystem()
        if !allowed && running && (engine == .external || output != .local) { stop() }
        weTypeInstalled = CursorDelivery.isWeTypeInstalled()
        let devices = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified).devices
        let devicesChanged = devices.map(\.uniqueID) != inputs.map(\.uniqueID)
        inputs = devices
        if input == nil {
            if running && engine == .offline { stop(); hint = "麦克风已断开，已暂停" }
            chosen = devices.first { ReceiverKey.known($0.localizedName + " " + $0.manufacturer) }?.uniqueID ?? devices.first?.uniqueID ?? ""
        }
        refreshReceiver(force: devicesChanged)
        onStatus()
    }

    func refreshReceiver(force: Bool = false) {
        let candidates = Hardware.receivers(binding: binding)
        let next = candidates.first { device in binding.map(device.matches) == true } ?? candidates.first
        guard next != receiver || force else { return }
        if learning { stopLearning() }
        if next != receiver { clearPending() }
        receiver = next
        hidInfo = ""
        if engine == .external && stage != .writing { hint = "" }
        if engine == .offline && input != nil && hint == "请先连接麦克风" { hint = "" }
        if live { listenToReceiver() }
    }

    private func listenToReceiver() {
        hid.stop()
        listening = false
        guard matched, let binding else { return }
        hid.suppressVolumeHUD = suppressVolume
        if let error = hid.start(binding: binding) { hidInfo = error }
        else { listening = true; hidInfo = "" }
    }

    func startRecordingShortcut() {
        stopRecordingShortcut()
        stopRecordingSkydiveShortcut()
        recordingShortcut = true
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Esc cancels recording
                self.stopRecordingShortcut()
                return nil
            }
            var cgFlags: CGEventFlags = []
            let m = event.modifierFlags
            if m.contains(.control) { cgFlags.insert(.maskControl) }
            if m.contains(.option) { cgFlags.insert(.maskAlternate) }
            if m.contains(.shift) { cgFlags.insert(.maskShift) }
            if m.contains(.command) { cgFlags.insert(.maskCommand) }
            if m.contains(.function) { cgFlags.insert(.maskSecondaryFn) }
            guard !cgFlags.isEmpty else { return nil }
            let candidate = CustomShortcut(keyCode: event.keyCode, modifiers: cgFlags.rawValue)
            guard !candidate.isReserved else {
                self.hint = "与内置快捷键冲突，请换一个组合键"
                self.chime("Basso")
                return nil
            }
            self.customShortcut = candidate
            self.preset = .custom
            self.hint = ""
            self.stopRecordingShortcut()
            return nil
        }
    }

    func applySkydivePreset() {
        guard !running else { return }
        stopRecordingShortcut()
        engine = .external
        preset = .custom
        customShortcut = .skydiveDefault
        output = .global
        hint = "已预设 Skydive（⌃空格）"
        onStatus()
    }

    func stopRecordingShortcut() {
        recordingShortcut = false
        if let monitor = shortcutMonitor { NSEvent.removeMonitor(monitor) }
        shortcutMonitor = nil
    }

    func startRecordingSkydiveShortcut() {
        stopRecordingShortcut()
        stopRecordingSkydiveShortcut()
        recordingSkydiveShortcut = true
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 {
                self.stopRecordingSkydiveShortcut()
                return nil
            }
            var cgFlags: CGEventFlags = []
            let m = event.modifierFlags
            if m.contains(.control) { cgFlags.insert(.maskControl) }
            if m.contains(.option) { cgFlags.insert(.maskAlternate) }
            if m.contains(.shift) { cgFlags.insert(.maskShift) }
            if m.contains(.command) { cgFlags.insert(.maskCommand) }
            if m.contains(.function) { cgFlags.insert(.maskSecondaryFn) }
            guard !cgFlags.isEmpty else { return nil }
            let candidate = CustomShortcut(keyCode: event.keyCode, modifiers: cgFlags.rawValue)
            guard !candidate.isReserved else {
                self.hint = "与内置快捷键冲突，请换一个组合键"
                self.chime("Basso")
                return nil
            }
            self.skydiveShortcut = candidate
            self.hint = ""
            self.stopRecordingSkydiveShortcut()
            return nil
        }
    }

    func stopRecordingSkydiveShortcut() {
        recordingSkydiveShortcut = false
        if !recordingShortcut, let monitor = shortcutMonitor {
            NSEvent.removeMonitor(monitor)
            shortcutMonitor = nil
        }
    }

    func learn() {
        guard !running else { return }
        stopLearning()
        hid.suppressVolumeHUD = suppressVolume
        hint = ""
        if let error = hid.start() { hidInfo = error; return }
        learning = true
        hidInfo = "请按下无线麦按键（如双击侧键）"
        learningTimeout = Task {
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            stopLearning()
            hidInfo = "未收到两次相同按键信号"
        }
    }

    func stopLearning() {
        learningTimeout?.cancel()
        learning = false
        pendingKey = nil
        if !live { hid.stop() }
    }

    func forget() {
        stopLearning()
        binding = nil
        UserDefaults.standard.removeObject(forKey: "binding")
        UserDefaults.standard.set(true, forKey: "bindingCleared")
        hidInfo = "已解除按键绑定"
    }

    func bindDefaultLarkMix() {
        stopLearning()
        binding = .larkMixDefault
        UserDefaults.standard.removeObject(forKey: "bindingCleared")
        UserDefaults.standard.set(try? JSONEncoder().encode(ReceiverKey.larkMixDefault), forKey: "binding")
        hidInfo = "已恢复默认按键绑定（3547:0007）"
    }

    func keyPressed(_ key: ReceiverKey) {
        if learning {
            if key == pendingKey {
                binding = key
                UserDefaults.standard.removeObject(forKey: "bindingCleared")
                UserDefaults.standard.set(try? JSONEncoder().encode(key), forKey: "binding")
                stopLearning()
                refreshReceiver(force: true)
                hidInfo = "已记住按键信号"
            } else {
                pendingKey = key
                hidInfo = "已收到一次，停顿一秒再按一次确认"
            }
        } else if live && key == binding {
            toggle(fromHardware: true)
        }
    }

    func start() {
        guard !running, !delivering else { return }
        stopLearning()
        stopRecordingShortcut()
        stopRecordingSkydiveShortcut()
        refresh()
        hint = ""
        hidInfo = ""
        shortcutConflict = false

        if engine == .external {
            if preset == .weType && !weTypeInstalled {
                hint = "未安装微信输入法，可选系统听写"
                return
            }
            guard AXIsProcessTrusted() else {
                hint = "请在辅助功能中开启 Acha Mic"
                return
            }
            live = true
            session.stage = .waiting
            shortcutConflict = !keys.listen()
            listenToReceiver()
            onStatus()
            return
        }

        guard offlineAvailable else {
            hint = "本机离线引擎需要 macOS 26+，请使用外部语音模式"
            return
        }
        offlineError = false
        guard let device = input else { hint = "请先连接麦克风"; return }
        session.heard = ""
        UserDefaults.standard.set(chosen, forKey: "chosen")
        busy = true
        onStatus()
        let token = UUID()
        generation = token
        audio = Task { [weak self] in
            guard let self else { return }
            let ok = await AVCaptureDevice.requestAccess(for: .audio)
            guard generation == token else { return }
            guard ok else { stop(); offlineError = true; hint = "请在隐私设置中允许麦克风访问"; return }
            do {
                try await Recognition.run(device: device, meter: { [weak self] level in
                    DispatchQueue.main.async { [weak self] in
                        if let self, self.generation == token { self.level = level }
                    }
                }, onFlush: { [weak self] flush in
                    DispatchQueue.main.async { [weak self] in
                        if let self, self.generation == token { self.flushSpeech = flush }
                    }
                }, ready: { [weak self] in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.generation == token else { return }
                        self.busy = false
                        self.live = true
                        self.shortcutConflict = !self.keys.listen()
                        self.listenToReceiver()
                        self.onStatus()
                    }
                }, hear: { [weak self] text, final in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.generation == token else { return }
                        guard !self.delivering else { return }
                        let action = self.session.accept(text, final: final)
                        self.perform(action)
                    }
                })
                await Task.yield()
                guard generation == token else { return }
                stop()
            } catch {
                guard generation == token else { return }
                stop()
                offlineError = true
                hint = error.localizedDescription
            }
        }
    }

    func stop() {
        generation = UUID()
        audio?.cancel()
        audio = nil
        flushSpeech = {}
        finishTask?.cancel()
        globalPulseTask?.cancel()
        globalDispatchTask?.cancel()
        globalPulse = false
        clearPending()
        deliveryTask?.cancel()
        target = nil
        opaqueTarget = nil
        origin = nil
        reviewState = nil
        listening = false
        shortcutConflict = false
        hint = ""
        hidInfo = ""
        finishing = false
        keys.stop()
        stopLearning()
        hid.stop()
        if engine == .external {
            session.stage = .waiting
        } else if stage == .writing {
            _ = session.toggle()
        }
        live = false
        busy = false
        level = 0
        onStatus()
    }

    func toggle(fromHardware: Bool = false) {
        guard live, !delivering, !finishing else { return }
        if isGlobalTrigger {
            triggerGlobalAction(fromHardware: fromHardware)
            return
        }
        if pendingStartTask != nil {
            let pending = pendingTarget
            let elapsed = ProcessInfo.processInfo.systemUptime - pendingSince
            clearPending()
            if fromHardware {
                guard elapsed <= 0.78, output == .insert else { return }
                sendStandaloneReturn(to: pending)
            } else {
                beginDictation()
            }
            return
        }
        if stage != .writing {
            if fromHardware && output == .insert {
                guard let window = CursorDelivery.Window.current() else {
                    if skydiveActive {
                        triggerSkydive(fromHardware: true, message: "无输入框 · 已唤起 Skydive（\(skydiveShortcut.label)）")
                    } else {
                        hint = "请先切到目标窗口"
                    }
                    return
                }
                let existing = CursorDelivery.Target.capture(in: window)
                if existing?.initial?.hasBody == true {
                    pendingSince = ProcessInfo.processInfo.systemUptime
                    pendingTarget = existing
                    pendingStartTask = Task { [weak self] in
                        try? await Task.sleep(for: .milliseconds(780))
                        guard !Task.isCancelled, let self, self.live else { return }
                        self.clearPending()
                        guard window.active else { self.hint = "窗口已切换，未启动听写"; return }
                        self.beginDictation(fromHardware: true)
                    }
                } else {
                    beginDictation(fromHardware: true)
                }
            } else { beginDictation(fromHardware: fromHardware) }
            return
        }
        if engine == .external { endExternalDictation(); return }
        finishing = true
        onStatus()
        flushSpeech()
        finishTask = Task {
            for _ in 0..<10 {
                try? await Task.sleep(for: .milliseconds(90))
                guard !Task.isCancelled else { return }
                if session.partial.isEmpty && Date().timeIntervalSince(session.lastEdit) > 0.25 { break }
            }
            finishing = false
            onStatus()
            guard stage == .writing else { return }
            perform(session.toggle())
        }
    }

    private func clearPending() {
        pendingStartTask?.cancel()
        pendingStartTask = nil
        pendingTarget = nil
    }

    private func triggerGlobalAction(fromHardware: Bool) {
        let shortcut = customShortcut
        globalDispatchTask?.cancel()
        let fire = { [weak self] in
            guard let self, self.live, self.isGlobalTrigger else { return }
            do {
                try CursorDelivery.triggerGlobalShortcut(shortcut)
                self.chime("Tink")
                self.hint = "已触发 \(shortcut.label)"
                self.pulseGlobal()
            } catch {
                self.chime("Basso")
                self.hint = error.localizedDescription
            }
        }
        if fromHardware {
            fire()
        } else {
            globalDispatchTask = Task {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                fire()
            }
        }
    }

    private func pulseGlobal() {
        globalPulse = true
        onStatus()
        globalPulseTask?.cancel()
        globalPulseTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, let self else { return }
            self.globalPulse = false
            self.onStatus()
        }
    }

    private func sendStandaloneReturn(to field: CursorDelivery.Target?, expected: InputState? = nil) {
        do {
            guard let field, let value = expected ?? field.initial else { throw Failure("请先聚焦有内容的输入框") }
            try field.pressReturn(matching: value)
            reviewState = nil
            chime("Glass")
            hint = "已发送回车"
        } catch {
            chime("Basso")
            hint = error.localizedDescription
        }
    }

    @discardableResult private func captureInput() -> Bool {
        reviewState = nil
        origin = CursorDelivery.Window.current()
        target = nil
        opaqueTarget = nil
        guard let origin, CursorDelivery.ensureInputFocused(), origin.active else { return false }
        target = CursorDelivery.Target.capture(in: origin)
        if target == nil && CursorDelivery.isWeChat(pid: origin.pid) {
            opaqueTarget = CursorDelivery.OpaqueTarget.capture(in: origin)
        }
        return true
    }

    func openChatGPTForShortcut() {
        stopRecordingShortcut()
        stopRecordingSkydiveShortcut()
        if let url = CursorDelivery.chatGPTAppURL() {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            hint = "在 ChatGPT 改好键后，点上方 ✎ 录成同键"
        } else {
            hint = "未找到 ChatGPT，请安装后修改快捷键"
        }
        onStatus()
    }

    func openKeyboardSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
        hint = "请在键盘快捷键中查看输入法切换键"
    }

    func fixCtrlSpaceConflict() {
        if CursorDelivery.disableSystemControlSpace() {
            ctrlSpaceConflict = false
            chime("Glass")
            hint = "已关闭系统 ⌃空格 切输入法"
        } else {
            openKeyboardSettings()
        }
        onStatus()
    }

    private func fireSkydiveOrLaunch(shortcut: CustomShortcut, message: String) throws {
        if shortcut == .skydiveDefault && CursorDelivery.isControlSpaceTakenBySystem() {
            ctrlSpaceConflict = true
            CursorDelivery.diagLog("skydive: blocked by macOS Ctrl+Space input source shortcut")
            throw Failure("系统输入法占用了 ⌃空格")
        }
        if !CursorDelivery.isChatGPTRunning() {
            if let url = CursorDelivery.chatGPTAppURL() {
                CursorDelivery.diagLog("skydive: ChatGPT not running, launching app")
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                chime("Tink")
                hint = "正在启动 ChatGPT，就绪后再试"
                pulseGlobal()
                return
            }
            throw Failure("请先打开 ChatGPT 桌面端")
        }
        CursorDelivery.diagLog("skydive: firing global shortcut \(shortcut.label)")
        try CursorDelivery.triggerGlobalShortcut(shortcut)
        chime("Tink")
        hint = message
        pulseGlobal()
    }

    private func triggerSkydive(fromHardware: Bool, message: String) {
        let shortcut = skydiveShortcut
        globalDispatchTask?.cancel()
        let fire = { [weak self] in
            guard let self, self.live else { return }
            do {
                try self.fireSkydiveOrLaunch(shortcut: shortcut, message: message)
            } catch {
                self.chime("Basso")
                self.hint = error.localizedDescription
            }
        }
        if fromHardware {
            fire()
        } else {
            globalDispatchTask = Task {
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                fire()
            }
        }
    }

    private func beginDictation(fromHardware: Bool = false) {
        if engine == .offline { perform(session.toggle()); return }
        do {
            guard captureInput(), let origin, origin.active, target != nil || opaqueTarget != nil else {
                target = nil
                opaqueTarget = nil
                origin = nil
                if skydiveActive {
                    triggerSkydive(fromHardware: fromHardware, message: "无输入框 · 已唤起 Skydive（\(skydiveShortcut.label)）")
                    return
                }
                throw Failure("请先点入目标输入框")
            }
            panelSeen = preset == .weType && CursorDelivery.isWeTypeVoiceOpen()
            if !panelSeen { try CursorDelivery.triggerExternalVoice(preset: preset, custom: customShortcut) }
            writingStartedAt = Date()
            session.stage = .writing
            chime("Tink")
            hint = "说完再双击结束"
            onStatus()
        } catch {
            target = nil
            opaqueTarget = nil
            origin = nil
            chime("Basso")
            hint = error.localizedDescription
        }
    }

    private func endExternalDictation() {
        let isWeType = preset == .weType
        let shouldSend = output == .send
        let field = target
        let opaque = opaqueTarget
        let window = origin
        target = nil
        opaqueTarget = nil
        origin = nil
        session.stage = .waiting
        delivering = true
        onStatus()
        deliveryTask = Task {
            defer { delivering = false; onStatus() }
            do {
                try Task.checkCancellation()
                if isWeType && !CursorDelivery.isWeTypeVoiceOpen() && !panelSeen {
                    try await Task.sleep(for: .milliseconds(250))
                }
                if isWeType {
                    let open = CursorDelivery.isWeTypeVoiceOpen()
                    guard open || panelSeen else { throw Failure("请检查微信输入法的 Fn + 空格") }
                    verifyShortcut()
                    if open {
                        try CursorDelivery.triggerExternalVoice(preset: preset, custom: customShortcut)
                        for _ in 0..<15 {
                            try await Task.sleep(for: .milliseconds(70))
                            if !CursorDelivery.isWeTypeVoiceOpen() { break }
                        }
                        guard !CursorDelivery.isWeTypeVoiceOpen() else { throw Failure("请先结束微信听写") }
                    }
                } else {
                    guard window?.active == true else { throw Failure("已切换窗口，请手动结束听写") }
                    try CursorDelivery.triggerExternalVoice(preset: preset, custom: customShortcut)
                }
                chime("Pop")
                try await Task.sleep(for: .milliseconds(isWeType ? 140 : 320))
                let allowSkydive = skydiveActive
                let result: FinishResult
                if let field, field.focused {
                    result = try await field.finish(send: shouldSend, allowSkydiveCommand: allowSkydive)
                } else if let opaque {
                    result = try await opaque.finish(send: shouldSend, allowSkydiveCommand: allowSkydive)
                } else {
                    throw Failure("无法确认输入框，未发送")
                }
                switch result {
                case .sentReturn:
                    chime("Glass")
                    hint = "已发送回车"
                case .triggeredSkydive:
                    try await Task.sleep(for: .milliseconds(80))
                    try fireSkydiveOrLaunch(shortcut: skydiveShortcut, message: "已唤起 Skydive（\(skydiveShortcut.label)）")
                case .kept:
                    hint = "已填入，请检查文字"
                }
            } catch is CancellationError {
                return
            } catch {
                chime("Basso")
                hint = error.localizedDescription
            }
        }
    }

    func cancel() {
        guard !delivering else { return }
        if pendingStartTask != nil { clearPending(); hint = "已取消启动"; return }
        reviewState = nil
        if (isGlobalTrigger || (skydiveActive && stage != .writing)) && live {
            globalDispatchTask?.cancel()
            globalDispatchTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self, self.live,
                      self.isGlobalTrigger || (self.skydiveActive && self.stage != .writing) else { return }
                do {
                    try CursorDelivery.triggerDoubleEscape()
                    self.chime("Bottle")
                    self.hint = "已发送双击 Esc 停止"
                    self.pulseGlobal()
                } catch {
                    self.chime("Basso")
                    self.hint = error.localizedDescription
                }
            }
            return
        }
        if engine == .external && live {
            if stage == .writing && (preset == .weType ? CursorDelivery.isWeTypeVoiceOpen() : origin?.active == true) {
                try? CursorDelivery.triggerExternalVoice(preset: preset, custom: customShortcut)
            }
            session.stage = .waiting
            origin = nil
            target = nil
            opaqueTarget = nil
            chime("Bottle")
            hint = "已取消听写"
            onStatus()
            return
        }
        finishTask?.cancel()
        finishing = false
        perform(session.cancel())
    }

    func deliverOrSendReturn() {
        guard live, !delivering else { return }
        if isGlobalTrigger {
            hint = "全局唤起模式不自动发送回车"
            return
        }
        if engine == .offline && output == .local {
            hint = "仅草稿模式不会发送回车"
            return
        }
        clearPending()
        guard stage != .writing, !finishing, let window = CursorDelivery.Window.current() else { return }
        sendStandaloneReturn(to: CursorDelivery.Target.capture(in: window))
    }

    func deliverCurrentDraft(send: Bool) {
        guard live, !delivering, !session.text.isEmpty else { return }
        guard let field = target else { hint = "未确认输入框，已保留草稿"; return }
        let text = session.text
        delivering = true
        onStatus()
        deliveryTask = Task {
            defer { delivering = false; onStatus() }
            do {
                try Task.checkCancellation()
                let after = try await CursorDelivery.deliver(text, to: field, send: send)
                reviewState = send ? nil : after
                chime("Pop")
                hint = send ? "已填入并发送" : "已填入当前光标"
            } catch {
                chime("Basso")
                hint = error.localizedDescription
            }
        }
    }

    func perform(_ action: Intent) {
        guard action != .none, !delivering else { return }
        defer { onStatus() }
        switch action {
        case .started:
            clearPending()
            if output != .local { captureInput() }
            else { target = nil; reviewState = nil; origin = nil }
            hint = ""
            if live { chime("Tink") }
        case .stopped:
            if session.text.isEmpty {
                hint = "没有识别到内容，可重新开始"
            } else if live {
                switch output {
                case .local, .global:
                    chime("Pop")
                    hint = "已存入草稿箱"
                case .insert:
                    deliverCurrentDraft(send: false)
                case .send:
                    deliverCurrentDraft(send: true)
                }
            }
        case .cancelled:
            if live { chime("Bottle") }
            hint = "已清空草稿"
        case .deliver:
            guard live else { return }
            guard output == .insert, stage == .review, let reviewState else { return }
            sendStandaloneReturn(to: target, expected: reviewState)
        case .none: break
        }
    }

    func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(session.text, forType: .string)
        hint = "草稿已复制"
    }

    func restore() {
        session.text = session.undo
        session.undo = ""
        session.stage = .review
        hint = "已恢复上一条草稿"
        onStatus()
    }
}
