import ControllerKit

/// The controller buttons the game knows, by config.ini's names.
public enum PadButton {
    private static let sources: [(name: String, sdl: String)] = [
        ("DpadUp", "dpup"), ("DpadDown", "dpdown"), ("DpadLeft", "dpleft"), ("DpadRight", "dpright"),
        ("A", "a"), ("B", "b"), ("X", "x"), ("Y", "y"), ("Lb", "leftshoulder"), ("Rb", "rightshoulder"),
        ("L2", "lefttrigger+"), ("R2", "righttrigger+"), ("L3", "leftstick"), ("R3", "rightstick"),
        ("Back", "back"), ("Start", "start"), ("Guide", "guide"),
    ]

    public static let all = sources.map(\.name)

    /// The list's name for a value in the file, with the game's aliases (L1 is Lb); nil for a combination.
    public static func match(_ value: String) -> String? {
        let alias = ["l1": "Lb", "r1": "Rb"][value.lowercased()]
        return alias ?? all.first { $0.caseInsensitiveCompare(value) == .orderedSame }
    }

    /// The button a value means; nil for a combination or nothing. The game is built with SDL3, whose names are places:
    /// A is the bottom button on every controller, a Switch's too.
    public static func button(_ value: String) -> ControllerButton? {
        guard let name = match(value), let source = sources.first(where: { $0.name == name }) else { return nil }
        return ControllerButton(sdlSource: source.sdl, byLabel: false)
    }

    public static func name(of button: ControllerButton) -> String? {
        let sdl = button.sdlSource(byLabel: false)
        return sources.first { $0.sdl == sdl }?.name
    }
}
