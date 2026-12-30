import Cocoa
import Carbon.HIToolbox

/// Only the input present at the start of this dictation may receive an automatic Return.
struct InputState: Equatable {
    let text: String
    let selection: NSRange

    var atEnd: Bool { selection.length == 0 && selection.location == text.utf16.count }
    var hasBody: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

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
              let match = added.range(of: #"[，、,\s]*确认发送[，。？！、,.!?\s]*$"#, options: .regularExpression)
        else { return nil }
        let body = old.text + added[..<match.lowerBound]
        return body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : String(body)
    }

    func removingSkydiveCommand(since old: Self) -> String? {
        guard old.atEnd, atEnd, let added = insertion(since: old) else { return nil }
        let pattern = #"^[，、,.\s]*(打开|开启|唤醒|呼叫|启动|召唤)\s*sky\s*dive[，。？！、,.!?\s]*$"#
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
            return isEditableInput(el) ? el : nil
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
            return InputState(text: value, selection: NSRange(location: range.location, length: range.length))
        }

        @MainActor static func capture(in window: Window) -> Self? {
            guard window.active, let field = window.field else { return nil }
            return Self(window: window, field: field, initial: read(field))
        }

        @MainActor func pressReturn(matching expected: InputState) throws {
            guard expected.hasBody, expected.selection.length == 0, current == expected else {
                throw Failure("输入框已变化，未发送")
            }
            try postKey(CGKeyCode(kVK_Return), pid: window.pid)
        }

        @MainActor private func deleteTail(from after: InputState, to body: String, errorMessage: String) async throws -> InputState {
            // Validate each deletion. Never overwrite a whole editor if it ignores a key.
            var expected = after
            while expected.text != body {
                guard current == expected, expected.text.count > body.count else {
                    throw Failure(errorMessage)
                }
                try postKey(CGKeyCode(kVK_Delete), pid: window.pid)
                let remaining = String(expected.text.dropLast())
                expected = InputState(text: remaining, selection: NSRange(location: remaining.utf16.count, length: 0))
                for _ in 0..<8 {
                    try await Task.sleep(for: .milliseconds(20))
                    if current == expected { break }
                }
            }
            return expected
        }

        @MainActor func finish(send: Bool, allowSkydiveCommand: Bool = false) async throws -> FinishResult {
            guard let initial, let after = current, after.insertion(since: initial) != nil else {
                throw Failure("未确认新增文字，请检查输入框")
            }
            if allowSkydiveCommand, let body = after.removingSkydiveCommand(since: initial) {
                _ = try await deleteTail(from: after, to: body, errorMessage: "唤醒口令未移除，请检查输入框")
                return .triggeredSkydive
            }
            if send {
                try pressReturn(matching: after)
                return .sentReturn
            }
            guard let body = after.removingCommand(since: initial) else { return .kept }
            let expected = try await deleteTail(from: after, to: body, errorMessage: "口令未移除，请检查输入框")
            try pressReturn(matching: expected)
            return .sentReturn
        }
    }
}
