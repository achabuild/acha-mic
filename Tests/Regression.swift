import Foundation
import CoreGraphics

@main struct Regression {
    static func main() {
        func state(_ text: String, _ offset: Int? = nil, length: Int = 0) -> InputState {
            InputState(text: text, selection: NSRange(location: offset ?? text.utf16.count, length: length))
        }
        let blank = state("")
        let old = state("好🎤")
        let command = state("好🎤，确认发送。")
        precondition(command.removingCommand(since: old) == old.text)
        precondition(command.removingCommand(since: blank) == old.text)
        precondition(command.removingCommand(since: command) == nil)
        precondition(state("确认发送。").removingCommand(since: blank) == nil)
        precondition(state("好🎤确认发送", 1).removingCommand(since: old) == nil)
        precondition(state("好🎤确认发送？继续").removingCommand(since: old) == nil)
        precondition(state("好🎤确认发送").removingCommand(since: state("好🎤确认")) == nil)
        precondition(state("好🎤，确认发送。").removingCommand(since: state("好🎤，")) == "好🎤，")
        precondition(state("旧文本", 1).insertion(since: state("另一段")) == nil)
        precondition(state("A新B", 2).insertion(since: state("A旧B", 1, length: 1)) == "新")
        precondition(state("   ").insertion(since: blank) == nil)
        precondition(state("有字", 0, length: 2).insertion(since: blank) == nil)
        precondition(!state("\n  ").hasBody)
        var session = Session()
        precondition(session.accept("确认发送", final: true) == .none)
        precondition(session.toggle() == .started)
        precondition(session.accept("确认发送", final: true) == .none)
        precondition(session.accept("一句话", final: true) == .none)
        precondition(session.accept("结束听写", final: true) == .stopped)
        precondition(session.accept("确认发送", final: true) == .deliver)
        precondition(session.cancel() == .cancelled)
        precondition(session.accept("确认发送", final: true) == .none)
        let known = Hardware.Receiver(vendor: 0x3547, product: 7, name: "Wireless microphone")
        let other = Hardware.Receiver(vendor: 0x3547, product: 8, name: "Other mic")
        precondition(known.displayName == "LARK MIX" && known.matches(.larkMixDefault))
        precondition(other.displayName == "Other mic" && !other.matches(.larkMixDefault))
        precondition(CustomShortcut.skydiveDefault.label == "⌃空格")
        precondition(!CustomShortcut.skydiveDefault.isReserved)
        precondition(!CustomShortcut.defaultCustom.isReserved)
        precondition(CustomShortcut(keyCode: 49, modifiers: CGEventFlags([.maskControl, .maskAlternate]).rawValue).isReserved)
        precondition(CustomShortcut(keyCode: 36, modifiers: CGEventFlags([.maskControl, .maskAlternate]).rawValue).isReserved)
        precondition(CustomShortcut(keyCode: 53, modifiers: CGEventFlags([.maskControl, .maskAlternate]).rawValue).isReserved)
        precondition(!CustomShortcut(keyCode: 1, modifiers: CGEventFlags([.maskControl, .maskAlternate]).rawValue).isReserved)
        precondition(Output(rawValue: "全局唤起") == .global)
        print("PASS: input changes, command removal, offline commands, global shortcuts and device identity")
    }
}
