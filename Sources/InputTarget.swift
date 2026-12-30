import Cocoa
import Carbon.HIToolbox

/// Only the input present at the start of this dictation may receive an automatic Return.
struct InputState: Equatable {
    let text: String
    let selection: NSRange

    var atEnd: Bool { selection.length == 0 && selection.location == text.utf16.count }
    var hasBody: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    static func normalized(value: String, selection: NSRange, placeholders: [String] = []) -> InputState {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if selection.location == 0 && selection.length == 0 && !trimmed.isEmpty {
            let matchesPlaceholder = placeholders.contains { p in
                let tp = p.trimmingCharacters(in: .whitespacesAndNewlines)
                return !tp.isEmpty && tp == trimmed
            }
            if matchesPlaceholder {
                return InputState(text: "", selection: NSRange(location: 0, length: 0))
            }
        }
        // Rich-text / contenteditable composers (Orca, ProseMirror, TipTap, Slack, Notion, ChatGPT)
        // append a synthetic trailing "\n" after the caret while the caret sits at count - 1.
        if selection.length == 0 && value.hasSuffix("\n") && selection.location == value.utf16.count - 1 {
            let stripped = String(value.dropLast())
            return InputState(text: stripped, selection: NSRange(location: stripped.utf16.count, length: 0))
        }
        return InputState(text: value, selection: selection)
    }

    func insertion(since old: Self) -> String? {
        guard selection.length == 0, let original = Range(old.selection, in: old.text),
              let caret = Range(selection, in: text)?.lowerBound,
              old.text != text, selection.location > old.selection.location,
              text[caret...] == old.text[original.upperBound...],
              text[..<caret].hasPrefix(old.text[..<original.lowerBound]),
              let range = Range(NSRange(location: old.selection.location,
                                        length: selection.location - old.selection.location), in: text)
        else { return nil }
        let added = String(text[range])
        return added.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : added
    }

    func removingCommand(since old: Self) -> String? {
        guard old.atEnd, atEnd, let added = insertion(since: old),
              let match = added.range(of: #"[，、,\s]*确认\s*发送[，。？！、,.!?\s]*$"#, options: .regularExpression)
        else { return nil }
        let body = old.text + added[..<match.lowerBound]
        return body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : String(body)
    }

    func removingSkydiveCommand(since old: Self) -> String? {
        guard old.atEnd, atEnd, let added = insertion(since: old) else { return nil }
        let pattern = #"^[，、,.\s]*(打开|开启|唤醒|呼叫|启动|召唤)[，、,\s]*sky\s*dive[，。？！、,.!?\s]*$"#
        guard added.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        return old.text
    }
}

enum FinishResult: Equatable {
    case kept
    case sentReturn
    case triggeredSkydive
}

extension CursorDelivery {
    struct Window {
        let pid: pid_t
        let app: AXUIElement
        let window: AXUIElement

        @MainActor static func current() -> Self? {
            guard AXIsProcessTrusted(), let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
                  pid != ProcessInfo.processInfo.processIdentifier else { return nil }
            let app = AXUIElementCreateApplication(pid)
            guard let window = axAttr(app, "AXFocusedWindow") else { return nil }
            return Self(pid: pid, app: app, window: window as! AXUIElement)
        }

        @MainActor var active: Bool {
            guard let now = Self.current() else { return false }
            return now.pid == pid && CFEqual(now.window, window)
        }

        @MainActor var field: AXUIElement? {
            guard let ref = axAttr(app, "AXFocusedUIElement") else { return nil }
            let el = ref as! AXUIElement
            guard isEditableInput(el) else { return nil }
            let role = axAttr(el, "AXRole") as? String ?? ""
            if !["AXTextArea", "AXTextField", "AXComboBox"].contains(role),
               let ancestor = axAttr(el, "AXEditableAncestor") {
                let host = ancestor as! AXUIElement
                if isEditableInput(host) { return host }
            }
            return el
        }
    }

    struct Target {
        let window: Window
        let field: AXUIElement
        let initial: InputState?

        @MainActor var focused: Bool {
            guard window.active, let now = window.field else { return false }
            return CFEqual(now, field)
        }

        @MainActor var current: InputState? {
            guard focused else { return nil }
            return Self.read(field)
        }

        @MainActor private static func read(_ field: AXUIElement) -> InputState? {
            guard let value = axAttr(field, "AXValue") as? String,
                  let ref = axAttr(field, "AXSelectedTextRange"), CFGetTypeID(ref) == AXValueGetTypeID()
            else { return nil }
            var range = CFRange()
            guard AXValueGetValue(ref as! AXValue, .cfRange, &range), range.location >= 0,
                  range.location <= value.utf16.count, range.length >= 0,
                  range.length <= value.utf16.count - range.location else { return nil }
            let placeholders = [
                axAttr(field, "AXPlaceholderValue") as? String,
                axAttr(field, "AXDescription") as? String
            ].compactMap { $0 }
            return InputState.normalized(
                value: value,
                selection: NSRange(location: range.location, length: range.length),
                placeholders: placeholders
            )
        }

        @MainActor static func capture(in window: Window) -> Self? {
            guard window.active, let field = window.field else { return nil }
            return Self(window: window, field: field, initial: read(field))
        }

        @MainActor func pressReturn(matching expected: InputState) throws {
            guard expected.hasBody, expected.selection.length == 0, current == expected else {
                throw Failure("输入框已变化，未发送")
            }
            try postKey(CGKeyCode(kVK_Return), flags: [], tap: .cghidEventTap)
        }

        @MainActor func pressReturnReliably(matching expected: InputState) async throws {
            guard expected.hasBody, expected.selection.length == 0, window.active, current == expected else {
                diagLog("pressReturnReliably abort: precheck failed active=\(window.active) curLen=\(current?.text.count ?? -1) expLen=\(expected.text.count)")
                throw Failure("输入框已变化，未发送")
            }
            // Attempt 1: HID-level Return (behaves identically to a physical Return keypress in Electron/Chromium/IME).
            try postKey(CGKeyCode(kVK_Return), flags: [], tap: .cghidEventTap)
            var nilTicks = 0
            for _ in 0..<11 {
                try await Task.sleep(for: .milliseconds(20))
                if !window.active { diagLog("pressReturnReliably ok: window changed after HID"); return }
                if let now = current {
                    nilTicks = 0
                    if now != expected { diagLog("pressReturnReliably ok: HID changed len \(expected.text.count)->\(now.text.count)"); return }
                } else {
                    nilTicks += 1
                    if nilTicks >= 4 { diagLog("pressReturnReliably ok: field unmounted after HID"); return }
                }
            }
            // Attempt 2: Direct pid-targeted Return only if exact same window & text are still untouched.
            guard window.active, current == expected else { return }
            diagLog("pressReturnReliably retry: HID untouched, trying postToPid")
            try postKey(CGKeyCode(kVK_Return), pid: window.pid)
            nilTicks = 0
            for _ in 0..<10 {
                try await Task.sleep(for: .milliseconds(20))
                if !window.active { diagLog("pressReturnReliably ok: window changed after pid"); return }
                if let now = current {
                    nilTicks = 0
                    if now != expected { diagLog("pressReturnReliably ok: pid changed len \(expected.text.count)->\(now.text.count)"); return }
                } else {
                    nilTicks += 1
                    if nilTicks >= 4 { diagLog("pressReturnReliably ok: field unmounted after pid"); return }
                }
            }
            if window.active, current == expected {
                diagLog("pressReturnReliably fail: both HID and pid untouched len=\(expected.text.count)")
                throw Failure("口令已移除，但当前应用未响应回车")
            }
        }

        @MainActor func waitForStableInsertion() async -> InputState? {
            guard let initial else { return nil }
            var last: InputState?
            var stableTicks = 0
            for _ in 0..<24 {
                guard focused, let now = current else { return nil }
                if now.insertion(since: initial) != nil {
                    if now == last {
                        stableTicks += 1
                        if stableTicks >= 3 { return now }
                    } else {
                        last = now
                        stableTicks = 0
                    }
                }
                try? await Task.sleep(for: .milliseconds(35))
            }
            return last
        }

        @MainActor private func deleteTail(from after: InputState, to body: String, errorMessage: String) async throws -> InputState {
            // Validate each deletion. Never overwrite a whole editor if it ignores a key.
            var cur = after
            let maxSteps = max(1, after.text.count - body.count + 4)
            var steps = 0
            while cur.text != body {
                guard steps < maxSteps,
                      let now = current,
                      now == cur,
                      now.atEnd,
                      now.text.count > body.count,
                      now.text.hasPrefix(body),
                      after.text.hasPrefix(now.text)
                else {
                    throw Failure(errorMessage)
                }
                steps += 1
                try postKey(CGKeyCode(kVK_Delete), pid: window.pid)
                var next: InputState?
                for _ in 0..<18 {
                    try await Task.sleep(for: .milliseconds(20))
                    if let updated = current,
                       updated.atEnd,
                       updated.text.count < cur.text.count,
                       updated.text.hasPrefix(body),
                       after.text.hasPrefix(updated.text) {
                        next = updated
                        break
                    }
                }
                guard let next else { throw Failure(errorMessage) }
                cur = next
            }
            // Allow Chromium / Electron / IME state to settle before Return or global shortcut.
            try await Task.sleep(for: .milliseconds(65))
            guard let settled = current, settled == cur else {
                throw Failure("输入框已变化，未发送")
            }
            return settled
        }

        @MainActor func finish(send: Bool, allowSkydiveCommand: Bool = false) async throws -> FinishResult {
            guard let initial, let after = await waitForStableInsertion(), after.insertion(since: initial) != nil else {
                diagLog("finish: no stable insertion initialLen=\(initial?.text.count ?? -1) curLen=\(current?.text.count ?? -1)")
                throw Failure("未确认新增文字，请检查输入框")
            }
            let bid = NSRunningApplication(processIdentifier: window.pid)?.bundleIdentifier ?? "?"
            diagLog("finish: app=\(bid) initLen=\(initial.text.count) afterLen=\(after.text.count) atEnd=\(after.atEnd) send=\(send) skyCmd=\(allowSkydiveCommand)")
            if allowSkydiveCommand, let body = after.removingSkydiveCommand(since: initial) {
                diagLog("finish: matched skydive cmd, deleting to bodyLen=\(body.count)")
                _ = try await deleteTail(from: after, to: body, errorMessage: "唤醒口令未移除，请检查输入框")
                return .triggeredSkydive
            }
            if send {
                try await pressReturnReliably(matching: after)
                return .sentReturn
            }
            guard let body = after.removingCommand(since: initial) else {
                diagLog("finish: no command match, keeping text")
                return .kept
            }
            diagLog("finish: matched confirm-send, deleting to bodyLen=\(body.count)")
            let expected = try await deleteTail(from: after, to: body, errorMessage: "口令未移除，请检查输入框")
            try await pressReturnReliably(matching: expected)
            return .sentReturn
        }
    }

    /// Clipboard-bridged target for WeChat 4.x (Qt), whose composer hides AXValue / AXSelectedTextRange.
    struct OpaqueTarget {
        let window: Window
        let initialText: String
        let hasInitialAttachment: Bool

        @MainActor static func capture(in window: Window) -> Self {
            guard window.active else { return Self(window: window, initialText: "", hasInitialAttachment: true) }
            let pb = NSPasteboard.general
            let backup = snapshotPasteboard(pb)
            defer { restorePasteboard(pb, items: backup) }

            let stamp = pb.clearContents()
            do {
                try postKey(CGKeyCode(kVK_ANSI_A), flags: .maskCommand, tap: .cghidEventTap)
                usleep(35_000)
                try postKey(CGKeyCode(kVK_ANSI_C), flags: .maskCommand, tap: .cghidEventTap)
            } catch {
                return Self(window: window, initialText: "", hasInitialAttachment: true)
            }

            var copied = false
            for _ in 0..<5 {
                usleep(20_000)
                if pb.changeCount != stamp { copied = true; break }
            }
            guard copied else {
                diagLog("opaque capture: empty composer")
                return Self(window: window, initialText: "", hasInitialAttachment: false)
            }
            let hasAttachment = pasteboardHasAttachment(pb)
            let text = pb.string(forType: .string) ?? ""
            // Collapse selection back to the end so dictation appends cleanly.
            try? postKey(CGKeyCode(kVK_RightArrow), flags: [], tap: .cghidEventTap)
            usleep(25_000)
            diagLog("opaque capture: initLen=\(text.count) attachment=\(hasAttachment)")
            return Self(window: window, initialText: text, hasInitialAttachment: hasAttachment)
        }

        @MainActor func finish(send: Bool, allowSkydiveCommand: Bool = false) async throws -> FinishResult {
            guard window.active else { throw Failure("已切换窗口，未发送") }
            guard !hasInitialAttachment else { throw Failure("输入框含附件，请手动发送") }

            let pb = NSPasteboard.general
            let backup = snapshotPasteboard(pb)
            var keepPasteboardBriefly = false
            defer {
                if keepPasteboardBriefly {
                    let expectedChange = pb.changeCount
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(160))
                        if pb.changeCount == expectedChange {
                            restorePasteboard(pb, items: backup)
                        }
                    }
                } else {
                    restorePasteboard(pb, items: backup)
                }
            }

            func copyCurrent() async throws -> (text: String, hasAttachment: Bool, copied: Bool) {
                let stamp = pb.clearContents()
                try postKey(CGKeyCode(kVK_ANSI_A), flags: .maskCommand, tap: .cghidEventTap)
                try await Task.sleep(for: .milliseconds(45))
                try postKey(CGKeyCode(kVK_ANSI_C), flags: .maskCommand, tap: .cghidEventTap)
                var copied = false
                for _ in 0..<8 {
                    try await Task.sleep(for: .milliseconds(20))
                    if pb.changeCount != stamp { copied = true; break }
                }
                guard copied else { return ("", false, false) }
                return (pb.string(forType: .string) ?? "", pasteboardHasAttachment(pb), true)
            }

            var snap = try await copyCurrent()
            if snap.text == initialText {
                // WeType occasionally finishes committing slightly later into Qt editors.
                try? postKey(CGKeyCode(kVK_RightArrow), flags: [], tap: .cghidEventTap)
                try await Task.sleep(for: .milliseconds(200))
                guard window.active else { throw Failure("已切换窗口，未发送") }
                snap = try await copyCurrent()
            }

            guard snap.copied else {
                diagLog("opaque finish: nothing copied")
                throw Failure("未确认新增文字，请检查输入框")
            }
            guard !snap.hasAttachment else {
                try? postKey(CGKeyCode(kVK_RightArrow), flags: [], tap: .cghidEventTap)
                throw Failure("输入框含附件，请手动发送")
            }

            let before = InputState(text: initialText, selection: NSRange(location: initialText.utf16.count, length: 0))
            let after = InputState(text: snap.text, selection: NSRange(location: snap.text.utf16.count, length: 0))
            diagLog("opaque finish: initLen=\(before.text.count) afterLen=\(after.text.count) send=\(send) skyCmd=\(allowSkydiveCommand)")

            guard after.insertion(since: before) != nil else {
                try? postKey(CGKeyCode(kVK_RightArrow), flags: [], tap: .cghidEventTap)
                throw Failure("未确认新增文字，请检查输入框")
            }

            if allowSkydiveCommand, let body = after.removingSkydiveCommand(since: before) {
                diagLog("opaque finish: matched skydive cmd, bodyLen=\(body.count)")
                if body.isEmpty {
                    try postKey(CGKeyCode(kVK_Delete), flags: [], tap: .cghidEventTap)
                } else {
                    writeTransientString(body, to: pb)
                    keepPasteboardBriefly = true
                    try postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand, tap: .cghidEventTap)
                }
                try await Task.sleep(for: .milliseconds(80))
                return .triggeredSkydive
            }

            if send {
                try postKey(CGKeyCode(kVK_RightArrow), flags: [], tap: .cghidEventTap)
                try await Task.sleep(for: .milliseconds(45))
                guard window.active else { throw Failure("已切换窗口，未发送") }
                try postKey(CGKeyCode(kVK_Return), flags: [], tap: .cghidEventTap)
                return .sentReturn
            }

            guard let body = after.removingCommand(since: before) else {
                try? postKey(CGKeyCode(kVK_RightArrow), flags: [], tap: .cghidEventTap)
                return .kept
            }

            diagLog("opaque finish: matched confirm-send, replacing with bodyLen=\(body.count)")
            writeTransientString(body, to: pb)
            keepPasteboardBriefly = true
            try postKey(CGKeyCode(kVK_ANSI_V), flags: .maskCommand, tap: .cghidEventTap)
            try await Task.sleep(for: .milliseconds(100))
            guard window.active else { throw Failure("已切换窗口，未发送") }
            try postKey(CGKeyCode(kVK_Return), flags: [], tap: .cghidEventTap)
            return .sentReturn
        }
    }
}
