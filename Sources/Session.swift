import Foundation

enum Stage: String { case waiting = "待命中", writing = "正在听写", review = "草稿已生成" }
enum Intent: Equatable { case none, started, stopped, cancelled, deliver }

struct Session {
    var stage: Stage = .waiting
    var text = ""
    var undo = ""
    var partial = ""
    var voice = true
    var heard = ""
    var lastEdit = Date.distantPast

    static func cleaned(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"\s+([，。？！、：；])"#, with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func command(_ raw: String) -> String {
        raw.components(separatedBy: CharacterSet.punctuationCharacters.union(.whitespacesAndNewlines)).joined()
    }

    private mutating func appendText(_ line: String) {
        guard !line.isEmpty else { return }
        if text.last?.isASCII == true && line.first?.isASCII == true { text += " " }
        text += line
        lastEdit = Date()
    }

    mutating func commitPartial() {
        let pending = Self.cleaned(partial)
        partial = ""
        if !pending.isEmpty {
            let cmd = Self.command(pending)
            if !(voice && ["开始听写", "结束听写", "确认发送", "取消草稿"].contains(cmd)) {
                appendText(pending)
            }
        }
    }

    mutating func toggle() -> Intent {
        if stage == .writing {
            commitPartial()
            stage = text.isEmpty ? .waiting : .review
            lastEdit = Date()
            return .stopped
        }
        if stage == .review && !text.isEmpty {
            undo = text
            text = ""
        }
        partial = ""
        stage = .writing
        return .started
    }

    mutating func cancel() -> Intent {
        if !text.isEmpty { undo = text }
        stage = .waiting
        text = ""
        partial = ""
        return .cancelled
    }

    mutating func accept(_ raw: String, final: Bool) -> Intent {
        let line = Self.cleaned(raw)
        guard final else {
            partial = stage == .writing ? line : ""
            return .none
        }
        partial = ""
        guard !line.isEmpty else { return .none }
        let cmd = Self.command(line)
        if voice {
            if cmd == "开始听写" {
                heard = cmd
                return stage == .writing ? .none : toggle()
            }
            if cmd == "结束听写" {
                heard = cmd
                return stage == .writing ? toggle() : .none
            }
            if cmd == "取消草稿" && stage != .waiting {
                heard = cmd
                return cancel()
            }
            if cmd == "确认发送" {
                heard = cmd
                return stage == .review && !text.isEmpty ? .deliver : .none
            }
            if cmd == "结束听写确认发送" && stage == .writing {
                heard = "请单独说「确认发送」"
                return toggle()
            }
        }
        if stage == .writing {
            appendText(line)
        }
        return .none
    }
}
