import Cocoa
import Carbon.HIToolbox
import IOKit.hid

enum Engine: String, CaseIterable {
    case external = "外部语音"
    case offline = "本机离线"
}

enum VoicePreset: String, CaseIterable, Codable {
    case weType = "微信输入法"
    case systemDictation = "系统听写"
    case custom = "自定义快捷键"

    var shortName: String {
        switch self {
        case .weType: return "微信输入法"
        case .systemDictation: return "系统听写"
        case .custom: return "自定义语音"
        }
    }

    var shortcutLabel: String {
        switch self {
        case .weType: return "Fn + 空格"
        case .systemDictation: return "双击 Fn"
        case .custom: return "自定义"
        }
    }
}

struct CustomShortcut: Codable, Equatable {
    let keyCode: UInt16
    let modifiers: UInt64

    static let defaultCustom = CustomShortcut(keyCode: UInt16(kVK_Space), modifiers: CGEventFlags.maskAlternate.rawValue)
    static let skydiveDefault = CustomShortcut(keyCode: UInt16(kVK_Space), modifiers: CGEventFlags.maskControl.rawValue)

    var flags: CGEventFlags { CGEventFlags(rawValue: modifiers) }

    var isReserved: Bool {
        let mask: CGEventFlags = [.maskControl, .maskAlternate, .maskShift, .maskCommand, .maskSecondaryFn]
        return flags.intersection(mask) == [.maskControl, .maskAlternate] &&
            [kVK_Space, kVK_Return, kVK_Escape].contains(Int(keyCode))
    }

    var label: String {
        var parts = ""
        let f = flags
        if f.contains(.maskControl) { parts += "⌃" }
        if f.contains(.maskAlternate) { parts += "⌥" }
        if f.contains(.maskShift) { parts += "⇧" }
        if f.contains(.maskCommand) { parts += "⌘" }
        if f.contains(.maskSecondaryFn) { parts += "Fn+" }
        return parts + Self.keyName(keyCode)
    }

    static func keyName(_ code: UInt16) -> String {
        switch Int(code) {
        case kVK_Space: return "空格"
        case kVK_Return: return "↩"
        case kVK_Escape: return "Esc"
        case kVK_Tab: return "Tab"
        case kVK_Delete: return "⌫"
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default: return "Key\(code)"
        }
    }
}

enum Output: String, CaseIterable {
    case local = "只留草稿"
    case insert = "填入光标"
    case send = "填入并发送"
    case global = "全局唤起"
}

enum CursorDelivery {
    private static func snapshotPasteboard(_ pb: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        (pb.pasteboardItems ?? []).map { item in
            var dict = [NSPasteboard.PasteboardType: Data]()
            for type in item.types {
                if let data = item.data(forType: type) { dict[type] = data }
            }
            return dict
        }
    }

    private static func restorePasteboard(_ pb: NSPasteboard, items: [[NSPasteboard.PasteboardType: Data]]) {
        pb.clearContents()
        guard !items.isEmpty else { return }
        let restored: [NSPasteboardItem] = items.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict { item.setData(data, forType: type) }
            return item
        }
        pb.writeObjects(restored)
    }

    static func postKey(_ code: CGKeyCode, flags: CGEventFlags = [], tap: CGEventTapLocation = .cgSessionEventTap, pid: pid_t? = nil) throws {
        let src = CGEventSource(stateID: pid == nil ? .hidSystemState : .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false) else {
            throw Failure("无法发送键盘事件，请检查辅助功能权限")
        }
        let finalFlags = flags.union(.maskNonCoalesced)
        down.flags = finalFlags
        up.flags = finalFlags
        if let pid { down.postToPid(pid) } else { down.post(tap: tap) }
        usleep(22_000)
        if let pid { up.postToPid(pid) } else { up.post(tap: tap) }
    }

    static func diagLog(_ message: String) {
        guard ProcessInfo.processInfo.environment["ACHA_MIC_DEBUG"] == "1" ||
              UserDefaults.standard.bool(forKey: "debugLog") else { return }
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/AchaMic.log")
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            if (try? handle.seekToEnd()) ?? 0 > 200_000 {
                try? handle.truncate(atOffset: 0)
            }
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func axAttr(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func axSettable(_ element: AXUIElement, _ name: String) -> Bool {
        var flag = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, name as CFString, &flag) == .success && flag.boolValue
    }

    private static func axRect(_ element: AXUIElement) -> CGRect? {
        guard let posVal = axAttr(element, "AXPosition"), let sizeVal = axAttr(element, "AXSize") else { return nil }
        var pt = CGPoint.zero
        var sz = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &pt),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &sz) else { return nil }
        return CGRect(origin: pt, size: sz)
    }

    private static let nonInputLeafRoles: Set<String> = [
        "AXStaticText", "AXImage", "AXListMarker", "AXButton", "AXCheckBox",
        "AXRadioButton", "AXMenuBar", "AXMenu", "AXMenuItem", "AXHeading",
        "AXLink", "AXSplitter", "AXProgressIndicator", "AXSlider",
        "AXIncrementor", "AXColorWell"
    ]

    static func isEditableInput(_ element: AXUIElement) -> Bool {
        let role = axAttr(element, "AXRole") as? String ?? ""
        let sub = axAttr(element, "AXSubrole") as? String ?? ""
        guard sub != "AXSecureTextField" else { return false }
        if (axAttr(element, "AXEnabled") as? Bool) == false { return false }

        // Chromium / Electron web nodes report AXSelectedText/AXValue as settable even on AXGroup/AXButton;
        // AXEditableAncestor is the reliable ground truth for actual editable fields & contenteditable divs.
        if axAttr(element, "ChromeAXNodeId") != nil {
            return axAttr(element, "AXEditableAncestor") != nil
        }
        if ["AXTextArea", "AXTextField", "AXComboBox"].contains(role) {
            return axSettable(element, "AXValue") || axSettable(element, "AXSelectedText")
        }
        return axAttr(element, "AXEditableAncestor") != nil
    }

    private static func findBestInput(in win: AXUIElement, winRect: CGRect) -> (element: AXUIElement, rect: CGRect, score: Double)? {
        var best: (element: AXUIElement, rect: CGRect, score: Double)?
        var visited = 0

        func walk(_ el: AXUIElement, _ depth: Int) {
            guard depth < 42, visited < 5000 else { return }
            visited += 1
            let role = axAttr(el, "AXRole") as? String ?? ""
            if nonInputLeafRoles.contains(role) { return }

            let sub = axAttr(el, "AXSubrole") as? String ?? ""
            let isTextRole = ["AXTextArea", "AXTextField", "AXComboBox"].contains(role)
            let isEditableGroup = role == "AXGroup" && axAttr(el, "AXEditableAncestor") != nil
            if (isTextRole || isEditableGroup) && sub != "AXSecureTextField" && isEditableInput(el) {
                if let r = axRect(el), r.width >= 80, r.height >= 18,
                   winRect.insetBy(dx: 2, dy: 2).contains(CGPoint(x: r.midX, y: r.midY)) {
                    let meta = [
                        axAttr(el, "AXDescription") as? String ?? "",
                        axAttr(el, "AXPlaceholderValue") as? String ?? "",
                        axAttr(el, "AXTitle") as? String ?? ""
                    ].joined(separator: " ").lowercased()
                    let isSearchOrAddress = sub == "AXSearchField" || [
                        "search", "搜索", "查找", "地址", "address", "url", "filter", "筛选"
                    ].contains { meta.contains($0) }

                    let relY = winRect.height > 0 ? max(0, min(1, (r.midY - winRect.minY) / winRect.height)) : 0.5
                    var score = relY * 400
                    if role == "AXTextArea" { score += 1000 }
                    else if isTextRole { score += 600 }
                    else { score += 450 }
                    guard !isSearchOrAddress else { return }
                    if r.width >= 200 { score += 150 }
                    if r.height >= 36 { score += 120 }
                    if axSettable(el, "AXFocused") { score += 80 }
                    if best == nil || score > best!.score {
                        best = (el, r, score)
                    }
                }
                if isTextRole { return }
            }

            // Traverse in reverse order so bottom composers in long chat/web threads are found immediately
            if let children = axAttr(el, "AXChildren") as? [AXUIElement] {
                for child in children.reversed() { walk(child, depth + 1) }
            }
        }

        walk(win, 0)
        return best
    }

    private static func clickAndRestore(at point: CGPoint) -> Bool {
        let savedPointer = CGEvent(source: nil)?.location
        let src = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(mouseEventSource: src, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: src, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left) else {
            return false
        }
        CGWarpMouseCursorPosition(point)
        usleep(12_000)
        down.post(tap: .cghidEventTap)
        usleep(22_000)
        up.post(tap: .cghidEventTap)
        usleep(95_000)
        if let savedPointer { CGWarpMouseCursorPosition(savedPointer) }
        return true
    }

    private static func weChatFallbackPoint(win: AXUIElement, winRect: CGRect) -> CGPoint? {
        let sub = axAttr(win, "AXSubrole") as? String ?? ""
        guard sub.isEmpty || sub == "AXStandardWindow" else { return nil }
        guard winRect.width >= 480, winRect.height >= 400 else { return nil }
        let title = (axAttr(win, "AXTitle") as? String ?? "").lowercased()
        let skipKeywords = ["设置", "settings", "图片", "视频", "预览", "收藏", "朋友圈", "视频号", "搜一搜", "小程序"]
        guard !skipKeywords.contains(where: { title.contains($0) }) else { return nil }
        let x = winRect.width >= 740
            ? winRect.minX + max(340, winRect.width * 0.62)
            : winRect.minX + winRect.width * 0.50
        let y = winRect.maxY - 62
        return CGPoint(x: x, y: y)
    }

    @MainActor @discardableResult
    static func ensureInputFocused() -> Bool {
        guard AXIsProcessTrusted(),
              let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return false
        }
        guard let origin = Window.current(), origin.pid == front.processIdentifier else { return false }
        let appEl = origin.app

        // Already focused on an editable text input — leave user's cursor untouched
        if let focused = axAttr(appEl, "AXFocusedUIElement") {
            let element = focused as! AXUIElement
            if axAttr(element, "AXSubrole") as? String == "AXSecureTextField" { return false }
            if isEditableInput(element) { return true }
        }

        guard let winRef = axAttr(appEl, "AXFocusedWindow") ?? (axAttr(appEl, "AXWindows") as? [AXUIElement])?.first else {
            return false
        }
        let win = winRef as! AXUIElement
        let winRect = axRect(win) ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        var best = findBestInput(in: win, winRect: winRect)

        // Wake up cold Electron / Chromium accessibility trees on demand and retry once
        if best == nil {
            if AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue) == .success {
                usleep(70_000)
                best = findBestInput(in: win, winRect: winRect)
            }
        }

        // WeChat 4.x (Qt) exposes an opaque AXGroup with zero AXTextArea children
        guard origin.active else { return false }
        guard let target = best else {
            if front.bundleIdentifier == "com.tencent.xinWeChat",
               let pt = weChatFallbackPoint(win: win, winRect: winRect) {
                return clickAndRestore(at: pt)
            }
            return false
        }

        // Layer 1: Clean Accessibility focus (no pointer movement)
        if axSettable(target.element, "AXFocused") {
            _ = AXUIElementSetAttributeValue(target.element, "AXFocused" as CFString, kCFBooleanTrue)
            usleep(70_000)
            if let focusedRef = axAttr(appEl, "AXFocusedUIElement") {
                let focused = focusedRef as! AXUIElement
                if isEditableInput(focused) {
                    let isFocusedFlag = (axAttr(focused, "AXFocused") as? Bool) ?? true
                    let hasCaret = axAttr(focused, "AXSelectedTextRange") != nil || axAttr(focused, "AXSelectedTextMarkerRange") != nil
                    if isFocusedFlag && hasCaret {
                        // Let macOS Text Services Manager / WeType sync to the new text input client
                        usleep(40_000)
                        return true
                    }
                }
            }
        }

        // Layer 2: Gentle click fallback inside input box, then restore pointer position
        let clickPoint = CGPoint(x: target.rect.midX, y: target.rect.midY)
        return origin.active && clickAndRestore(at: clickPoint) && origin.field != nil
    }

    @MainActor static func deliver(_ text: String, to target: Target, send: Bool) async throws -> InputState {
        guard !text.isEmpty, let before = target.initial, target.current == before else {
            throw Failure("输入框已变化，草稿已保留")
        }
        let pb = NSPasteboard.general
        let backup = snapshotPasteboard(pb)
        guard target.current == before else { throw Failure("输入框已变化，草稿已保留") }
        pb.clearContents()
        pb.setString(text, forType: .string)
        let stamp = pb.changeCount
        defer {
            if pb.changeCount == stamp { restorePasteboard(pb, items: backup) }
        }
        try postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand, pid: target.window.pid)
        try await Task.sleep(for: .milliseconds(260))
        guard let after = target.current, after.insertion(since: before) == text else {
            throw Failure("请核对输入框，草稿已保留")
        }
        if send { try target.pressReturn(matching: after) }
        return after
    }

    @MainActor static func triggerExternalVoice(preset: VoicePreset, custom: CustomShortcut) throws {
        guard AXIsProcessTrusted() else {
            throw Failure("请先允许「辅助功能」权限，才能唤起外部语音输入")
        }
        switch preset {
        case .weType:
            try triggerFnSpace()
        case .systemDictation:
            try triggerDoubleFn()
        case .custom:
            try postKey(CGKeyCode(custom.keyCode), flags: custom.flags, tap: .cghidEventTap)
        }
    }

    @MainActor static func triggerGlobalShortcut(_ shortcut: CustomShortcut) throws {
        guard AXIsProcessTrusted() else {
            throw Failure("请先允许「辅助功能」权限，才能发送全局快捷键")
        }
        guard !shortcut.isReserved else {
            throw Failure("与内置快捷键冲突，请更换组合键")
        }
        try postGlobalKey(CGKeyCode(shortcut.keyCode), flags: shortcut.flags)
    }

    @MainActor static func triggerDoubleEscape() throws {
        guard AXIsProcessTrusted() else {
            throw Failure("请先允许「辅助功能」权限，才能发送停止快捷键")
        }
        for i in 0..<2 {
            try postKey(CGKeyCode(kVK_Escape), flags: [], tap: .cghidEventTap)
            if i == 0 { usleep(110_000) }
        }
    }

    @MainActor private static func postGlobalKey(_ code: CGKeyCode, flags: CGEventFlags) throws {
        let src = CGEventSource(stateID: .hidSystemState)
        let mods: [(CGEventFlags, CGKeyCode)] = [
            (.maskControl, CGKeyCode(kVK_Control)),
            (.maskAlternate, CGKeyCode(kVK_Option)),
            (.maskShift, CGKeyCode(kVK_Shift)),
            (.maskCommand, CGKeyCode(kVK_Command)),
            (.maskSecondaryFn, CGKeyCode(kVK_Function))
        ].filter { flags.contains($0.0) }

        var activeFlags: CGEventFlags = []
        for (flag, modCode) in mods {
            activeFlags.insert(flag)
            if let modDown = CGEvent(keyboardEventSource: src, virtualKey: modCode, keyDown: true) {
                modDown.type = .flagsChanged
                modDown.flags = activeFlags
                modDown.post(tap: .cghidEventTap)
                usleep(12_000)
            }
        }
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false) else {
            throw Failure("无法发送全局快捷键，请检查辅助功能权限")
        }
        down.flags = flags.union(.maskNonCoalesced)
        up.flags = flags.union(.maskNonCoalesced)
        down.post(tap: .cghidEventTap)
        usleep(25_000)
        up.post(tap: .cghidEventTap)
        usleep(15_000)
        for (flag, modCode) in mods.reversed() {
            activeFlags.remove(flag)
            if let modUp = CGEvent(keyboardEventSource: src, virtualKey: modCode, keyDown: false) {
                modUp.type = .flagsChanged
                modUp.flags = activeFlags
                modUp.post(tap: .cghidEventTap)
                usleep(12_000)
            }
        }
    }

    static func isControlSpaceTakenBySystem() -> Bool {
        CFPreferencesAppSynchronize("com.apple.symbolichotkeys" as CFString)
        guard let dict = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any] else {
            return false
        }
        for key in ["60", "61"] {
            guard let item = dict[key] as? [String: Any],
                  (item["enabled"] as? Bool) == true || (item["enabled"] as? Int) == 1,
                  let val = item["value"] as? [String: Any],
                  let params = val["parameters"] as? [Int],
                  params.count >= 3 else { continue }
            if params[1] == kVK_Space && params[2] == 262144 { return true }
        }
        return false
    }

    static func disableSystemControlSpace() -> Bool {
        CFPreferencesAppSynchronize("com.apple.symbolichotkeys" as CFString)
        guard var dict = CFPreferencesCopyAppValue("AppleSymbolicHotKeys" as CFString, "com.apple.symbolichotkeys" as CFString) as? [String: Any] else {
            return false
        }
        var changed = false
        for key in ["60", "61"] {
            guard var item = dict[key] as? [String: Any],
                  (item["enabled"] as? Bool) == true || (item["enabled"] as? Int) == 1,
                  let val = item["value"] as? [String: Any],
                  let params = val["parameters"] as? [Int],
                  params.count >= 3,
                  params[1] == kVK_Space && params[2] == 262144 else { continue }
            item["enabled"] = false
            dict[key] = item
            changed = true
        }
        guard changed else { return !isControlSpaceTakenBySystem() }
        CFPreferencesSetAppValue("AppleSymbolicHotKeys" as CFString, dict as CFDictionary, "com.apple.symbolichotkeys" as CFString)
        CFPreferencesAppSynchronize("com.apple.symbolichotkeys" as CFString)

        let tool = "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"
        if FileManager.default.isExecutableFile(atPath: tool) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: tool)
            proc.arguments = ["-u"]
            try? proc.run()
            proc.waitUntilExit()
        }
        return !isControlSpaceTakenBySystem()
    }

    static func isChatGPTRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { app in
            let bid = app.bundleIdentifier ?? ""
            return bid == "com.openai.chat" || bid == "com.openai.codex" || app.localizedName == "ChatGPT"
        }
    }

    static func chatGPTAppURL() -> URL? {
        let path = "/Applications/ChatGPT.app"
        return FileManager.default.fileExists(atPath: path) ? URL(fileURLWithPath: path) : nil
    }

    @MainActor private static func triggerFnSpace() throws {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let fnDown = CGEvent(keyboardEventSource: src, virtualKey: 63, keyDown: true),
              let spDown = CGEvent(keyboardEventSource: src, virtualKey: 49, keyDown: true),
              let spUp = CGEvent(keyboardEventSource: src, virtualKey: 49, keyDown: false),
              let fnUp = CGEvent(keyboardEventSource: src, virtualKey: 63, keyDown: false) else {
            throw Failure("无法触发微信输入法快捷键")
        }
        fnDown.type = .flagsChanged; fnDown.flags = .maskSecondaryFn; fnDown.post(tap: .cghidEventTap); usleep(30_000)
        spDown.flags = .maskSecondaryFn; spDown.post(tap: .cghidEventTap); usleep(30_000)
        spUp.flags = .maskSecondaryFn; spUp.post(tap: .cghidEventTap); usleep(30_000)
        fnUp.type = .flagsChanged; fnUp.flags = []; fnUp.post(tap: .cghidEventTap)
    }

    @MainActor private static func triggerDoubleFn() throws {
        let src = CGEventSource(stateID: .hidSystemState)
        for _ in 0..<2 {
            guard let fnDown = CGEvent(keyboardEventSource: src, virtualKey: 63, keyDown: true),
                  let fnUp = CGEvent(keyboardEventSource: src, virtualKey: 63, keyDown: false) else {
                throw Failure("无法触发系统听写快捷键")
            }
            fnDown.type = .flagsChanged; fnDown.flags = .maskSecondaryFn; fnDown.post(tap: .cghidEventTap); usleep(35_000)
            fnUp.type = .flagsChanged; fnUp.flags = []; fnUp.post(tap: .cghidEventTap); usleep(85_000)
        }
    }

    static func isWeTypeInstalled() -> Bool {
        FileManager.default.fileExists(atPath: "/Library/Input Methods/WeType.app") ||
        FileManager.default.fileExists(atPath: (NSHomeDirectory() as NSString).appendingPathComponent("Library/Input Methods/WeType.app"))
    }

    static func isWeTypeVoiceOpen() -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0) as? [[String: Any]] ?? []
        return list.contains { w in
            let owner = w["kCGWindowOwnerName"] as? String ?? ""
            guard owner.contains("微信输入法") || owner.contains("WeType") else { return false }
            let bounds = w["kCGWindowBounds"] as? [String: Any]
            let h = (bounds?["Height"] as? NSNumber)?.doubleValue ?? 0
            return h >= 100
        }
    }
}

final class KeyControls {
    var action: (Int) -> Void = { _ in }
    var refs: [EventHotKeyRef] = []
    var handler: EventHandlerRef?
    func listen() -> Bool {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard key.signature == 0x41434841 else { return OSStatus(eventNotHandledErr) }
            Unmanaged<KeyControls>.fromOpaque(context).takeUnretainedValue().action(Int(key.id))
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        for (i, key) in [kVK_Space, kVK_Return, kVK_Escape].enumerated() {
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x41434841, id: UInt32(i)), GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) }
        }
        return refs.count == 3
    }
    func stop() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}

struct ReceiverKey: Codable, Equatable {
    let vendor, product, page, usage: Int
    static let larkMixDefault = ReceiverKey(vendor: 0x3547, product: 0x0007, page: 0x0C, usage: 0xE9)

    var label: String { String(format: "%04X:%04X · %02X/%02X", vendor, product, page, usage) }

    var mediaKeyCode: Int? {
        guard page == 0x0C else { return nil }
        switch usage {
        case 0xE9: return 0
        case 0xEA: return 1
        case 0xE2: return 7
        case 0xCD: return 16
        default: return nil
        }
    }

    static func isShutter(_ page: Int, _ usage: Int) -> Bool {
        (page == 12 && [0xe9, 0xea, 0xe2, 0xcd, 0xb0, 0xb1, 0xb2].contains(usage)) ||
        (page == 7 && [0x80, 0x81].contains(usage)) || (page == 11 && usage == 0x20)
    }

    static func known(_ name: String) -> Bool {
        let s = name.lowercased()
        return ["lark", "hollyland", "moma", "猛玛", "猛犸", "wireless mic", "microphone", "rode", "dji", "boya", "saramonic", "fifine", "maono"].contains { s.contains($0) }
    }
}

final class Hardware {
    var manager: IOHIDManager?
    var action: (ReceiverKey) -> Void = { _ in }
    var suppressVolumeHUD = true
    var lastTrigger = Date.distantPast
    var lastHardwareTime = Date.distantPast
    var lastSuppressedMediaKey: Int?
    var held = Set<String>()
    private var eventTap: CFMachPort?
    private var tapSource: CFRunLoopSource?

    struct Receiver: Equatable {
        let vendor: Int
        let product: Int
        let name: String

        func matches(_ key: ReceiverKey) -> Bool { vendor == key.vendor && product == key.product }
        var displayName: String { matches(.larkMixDefault) ? "LARK MIX" : name }
    }

    static func receivers(binding: ReceiverKey?) -> [Receiver] {
        let probe = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(probe, [kIOHIDTransportKey: "USB"] as CFDictionary)
        let devices = IOHIDManagerCopyDevices(probe) as? Set<IOHIDDevice> ?? []
        return devices.compactMap { device in
            func prop(_ key: String) -> CFTypeRef? { IOHIDDeviceGetProperty(device, key as CFString) }
            guard let v = prop(kIOHIDVendorIDKey) as? Int, let p = prop(kIOHIDProductIDKey) as? Int else { return nil }
            let name = prop(kIOHIDProductKey) as? String ?? "USB Mic"
            let maker = prop(kIOHIDManufacturerKey) as? String ?? ""
            let receiver = Receiver(vendor: v, product: p, name: name)
            guard receiver.matches(.larkMixDefault) || binding.map(receiver.matches) == true ||
                    ReceiverKey.known(name + " " + maker) else { return nil }
            return receiver
        }
    }

    func start(binding: ReceiverKey? = nil) -> String? {
        stop()
        let matches = Self.receivers(binding: binding).compactMap { device -> [String: Any]? in
            if let binding, !device.matches(binding) { return nil }
            return [kIOHIDVendorIDKey: device.vendor, kIOHIDProductIDKey: device.product, kIOHIDTransportKey: "USB"]
        }
        guard !matches.isEmpty else { return "未找到按键，请插入 USB 接收器" }
        let hid = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        manager = hid
        IOHIDManagerSetDeviceMatchingMultiple(hid, matches as CFArray)
        IOHIDManagerRegisterInputValueCallback(hid, { ctx, status, _, value in
            guard let ctx, status == kIOReturnSuccess else { return }
            Unmanaged<Hardware>.fromOpaque(ctx).takeUnretainedValue().input(value)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)

        let openOpts = suppressVolumeHUD ? IOOptionBits(kIOHIDOptionsTypeSeizeDevice) : IOOptionBits(kIOHIDOptionsTypeNone)
        var status = IOHIDManagerOpen(hid, openOpts)
        let seized = suppressVolumeHUD && status == kIOReturnSuccess
        if status != kIOReturnSuccess && suppressVolumeHUD {
            status = IOHIDManagerOpen(hid, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        guard status == kIOReturnSuccess else {
            stop()
            return "请在隐私设置中允许输入监控"
        }
        if suppressVolumeHUD && !seized {
            installMediaSuppressor()
        }
        return nil
    }

    private func installMediaSuppressor() {
        let mask: CGEventMask = 1 << 14
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let hw = Unmanaged<Hardware>.fromOpaque(userInfo).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = hw.eventTap { CGEvent.tapEnable(tap: tap, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                if type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 {
                    let keyCode = Int((ns.data1 & 0xFFFF0000) >> 16)
                    if hw.suppressVolumeHUD,
                       let expected = hw.lastSuppressedMediaKey,
                       keyCode == expected,
                       Date().timeIntervalSince(hw.lastHardwareTime) < 0.25 {
                        return nil
                    }
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: ctx
        ) else { return }
        eventTap = tap
        let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        tapSource = src
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func input(_ value: IOHIDValue) {
        let e = IOHIDValueGetElement(value)
        let page = Int(IOHIDElementGetUsagePage(e)), usage = Int(IOHIDElementGetUsage(e))
        let d = IOHIDElementGetDevice(e)
        guard ReceiverKey.isShutter(page, usage), IOHIDValueGetLength(value) <= 8,
              let v = IOHIDDeviceGetProperty(d, kIOHIDVendorIDKey as CFString) as? Int,
              let p = IOHIDDeviceGetProperty(d, kIOHIDProductIDKey as CFString) as? Int else { return }
        let key = ReceiverKey(vendor: v, product: p, page: page, usage: usage)
        if let mediaCode = key.mediaKeyCode {
            lastHardwareTime = Date()
            lastSuppressedMediaKey = mediaCode
        }
        if IOHIDValueGetIntegerValue(value) == 0 { held.remove(key.label); return }
        guard held.insert(key.label).inserted, Date().timeIntervalSince(lastTrigger) > 0.35 else { return }
        lastTrigger = Date()
        action(key)
    }

    func stop() {
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .defaultMode) }
        if let eventTap { CFMachPortInvalidate(eventTap) }
        tapSource = nil
        eventTap = nil
        if let manager {
            IOHIDManagerUnscheduleFromRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(manager, 0)
        }
        manager = nil
        held.removeAll()
    }
}
