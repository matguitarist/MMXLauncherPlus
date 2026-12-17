import Foundation
import LauncherKit

/// Output backends supported by `MegaManXSNESRecomp` (`[Graphics] OutputMethod`).
public enum OutputMethod: String, CaseIterable, Identifiable, Sendable {
    case sdl = "SDL"
    case sdlSoftware = "SDL-Software"
    case openGL = "OpenGL"

    public var id: String { rawValue }

    init?(iniValue: String) {
        let trimmed = iniValue.trimmingCharacters(in: .whitespaces)
        guard let match = Self.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame }) else {
            return nil
        }
        self = match
    }
}

/// Aspect ratios supported by `MegaManXSNESRecomp` (`[Graphics] DisplayAspect`).
public enum DisplayAspect: String, CaseIterable, Identifiable, Sendable {
    case fourThree = "4:3"
    case sixteenNine = "16:9"
    case twentyOneNine = "21:9"
    case thirtyTwoNine = "32:9"
    case eightSeven = "8:7"

    public var id: String { rawValue }

    init?(iniValue: String) {
        let trimmed = iniValue.trimmingCharacters(in: .whitespaces)
        guard let match = Self.allCases.first(where: { $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame }) else {
            return nil
        }
        self = match
    }
}

/// Sample rates supported by `MegaManXSNESRecomp` (`[Sound] AudioFreq`).
public enum AudioFrequency: Int, CaseIterable, Identifiable, Sendable {
    case snes32040 = 32040
    case hz44100 = 44100
    case hz48000 = 48000

    public var id: Int { rawValue }
}

/// Audio channel counts supported by `MegaManXSNESRecomp` (`[Sound] AudioChannels`).
public enum AudioChannels: Int, CaseIterable, Identifiable, Sendable {
    case mono = 1
    case stereo = 2

    public var id: Int { rawValue }
}

/// Audio buffer sizes in samples (`[Sound] AudioSamples`).
public enum AudioSamples: Int, CaseIterable, Identifiable, Sendable {
    case s256 = 256
    case s512 = 512
    case s1024 = 1024
    case s2048 = 2048

    public var id: Int { rawValue }
}

/// The 12 SNES controller buttons in `MegaManXSNESRecomp`'s `[GamepadMap] Controls` / `ControlsP2` order:
/// Up, Down, Left, Right, Select, Start, A, B, X, Y, L, R (its kKbdRemap).
public enum SNESButton: String, CaseIterable, Identifiable, Sendable {
    case up
    case down
    case left
    case right
    case select
    case start
    case a
    case b
    case x
    case y
    case l
    case r

    public var id: String { rawValue }

    /// Display order for the Controls tab: D-pad, face buttons, shoulders, then Start and Select.
    public static let displayOrder: [SNESButton] = [
        .up, .down, .left, .right, .b, .a, .y, .x, .l, .r, .start, .select,
    ]
}

/// Keyboard shortcut keys in `MegaManXSNESRecomp`'s `[KeyMap]` section.
public enum HotkeyAction: String, CaseIterable, Identifiable, Sendable {
    case fullscreen = "Fullscreen"
    case reset = "Reset"
    case pause = "Pause"
    case turbo = "Turbo"
    case saveStateMenu = "SaveStateMenu"
    case rewind = "Rewind"
    case openLauncher = "OpenLauncher"
    case toggleWidescreen = "ToggleWidescreen"
    case displayPerf = "DisplayPerf"

    public var id: String { rawValue }

    /// Primary hotkeys highlighted in Settings > Controls.
    public static let primaryControlsOrder: [HotkeyAction] = [
        .openLauncher, .saveStateMenu, .rewind, .fullscreen, .turbo, .reset,
    ]
}

/// Per-profile settings stored in `MegaManXSNESRecomp`'s `config.ini`.
/// Uses `LauncherKit.IniFile` so comments, unknown keys, and unknown sections stay intact.
public struct GameSettings: Equatable, Sendable {
    public static let fileName = "config.ini"
    public static let windowScaleRange = 1...6
    public static let deadzoneRange = 1000...25000

    // MARK: [General]
    public var skipLauncher: Bool = false
    public var autosave: Bool = true
    public var disableFrameDelay: Bool = false

    // MARK: [Graphics]
    public var fullscreen: Bool = false
    public var windowScale: Int = 3
    public var outputMethod: OutputMethod = .sdl
    public var displayAspect: DisplayAspect = .fourThree
    public var widescreen: Bool = false
    public var linearFiltering: Bool = false
    public var ignoreAspectRatio: Bool = false
    public var noSpriteLimits: Bool = false
    public var newRenderer: Bool = true

    // MARK: [Sound]
    public var enableAudio: Bool = true
    public var audioFreq: AudioFrequency = .hz44100
    public var audioChannels: AudioChannels = .stereo
    public var audioSamples: AudioSamples = .s512

    // MARK: [KeyMap]
    public var keyMap: [HotkeyAction: String] = Self.defaultKeyMap

    // MARK: [GamepadMap]
    public var enableGamepad1: Bool = true
    public var enableGamepad2: Bool = true
    public var gamepadDeadzone: Int = 10000
    public var controlsP1: [SNESButton: String] = Self.defaultGamepadControls
    public var controlsP2: [SNESButton: String] = Self.defaultGamepadControls

    public init() {}

    public static let defaultKeyMap: [HotkeyAction: String] = [
        .fullscreen: "Alt+Return",
        .reset: "Ctrl+R",
        .pause: "Shift+P",
        .turbo: "Tab",
        .saveStateMenu: "F1",
        .rewind: "Backspace",
        .openLauncher: "Ctrl+L",
        .toggleWidescreen: "F10",
        .displayPerf: "F",
    ]

    public static let defaultGamepadControls: [SNESButton: String] = [
        .up: "DpadUp",
        .down: "DpadDown",
        .left: "DpadLeft",
        .right: "DpadRight",
        .select: "Back",
        .start: "Start",
        .b: "A",
        .a: "B",
        .y: "X",
        .x: "Y",
        .l: "Lb",
        .r: "Rb",
    ]

    public static func file(in gameFolder: URL) -> URL {
        gameFolder.appending(path: fileName)
    }

    public static func clampWindowScale(_ value: Int) -> Int {
        min(windowScaleRange.upperBound, max(windowScaleRange.lowerBound, value))
    }

    public static func clampDeadzone(_ value: Int) -> Int {
        min(deadzoneRange.upperBound, max(deadzoneRange.lowerBound, value))
    }

    // MARK: Read & Write

    public init(ini: IniFile) {
        self.init()

        // [General]
        if let v = Self.parseBool(ini.value("SkipLauncher", in: "General")) { skipLauncher = v }
        if let v = Self.parseBool(ini.value("Autosave", in: "General")) { autosave = v }
        if let v = Self.parseBool(ini.value("DisableFrameDelay", in: "General")) { disableFrameDelay = v }

        // [Graphics]
        if let v = Self.parseBool(ini.value("Fullscreen", in: "Graphics")) { fullscreen = v }
        if let v = ini.value("WindowScale", in: "Graphics").flatMap(Int.init) {
            windowScale = Self.clampWindowScale(v)
        }
        if let v = ini.value("OutputMethod", in: "Graphics").flatMap(OutputMethod.init(iniValue:)) {
            outputMethod = v
        }
        if let v = ini.value("DisplayAspect", in: "Graphics").flatMap(DisplayAspect.init(iniValue:)) {
            displayAspect = v
        }
        if let v = Self.parseBool(ini.value("Widescreen", in: "Graphics")) { widescreen = v }
        if let v = Self.parseBool(ini.value("LinearFiltering", in: "Graphics")) { linearFiltering = v }
        if let v = Self.parseBool(ini.value("IgnoreAspectRatio", in: "Graphics")) { ignoreAspectRatio = v }
        if let v = Self.parseBool(ini.value("NoSpriteLimits", in: "Graphics")) { noSpriteLimits = v }
        if let v = Self.parseBool(ini.value("NewRenderer", in: "Graphics")) { newRenderer = v }

        // [Sound]
        if let v = Self.parseBool(ini.value("EnableAudio", in: "Sound")) { enableAudio = v }
        if let v = ini.value("AudioFreq", in: "Sound").flatMap(Int.init).flatMap(AudioFrequency.init(rawValue:)) {
            audioFreq = v
        }
        if let v = ini.value("AudioChannels", in: "Sound").flatMap(Int.init).flatMap(AudioChannels.init(rawValue:)) {
            audioChannels = v
        }
        if let v = ini.value("AudioSamples", in: "Sound").flatMap(Int.init).flatMap(AudioSamples.init(rawValue:)) {
            audioSamples = v
        }

        // [KeyMap]
        for action in HotkeyAction.allCases {
            if let v = ini.value(action.rawValue, in: "KeyMap") {
                keyMap[action] = v
            }
        }

        // [GamepadMap]
        if let v = Self.parseBool(ini.value("EnableGamepad1", in: "GamepadMap")) { enableGamepad1 = v }
        if let v = Self.parseBool(ini.value("EnableGamepad2", in: "GamepadMap")) { enableGamepad2 = v }
        if let v = ini.value("GamepadDeadzone", in: "GamepadMap").flatMap(Int.init) {
            gamepadDeadzone = Self.clampDeadzone(v)
        }
        if let raw = ini.value("Controls", in: "GamepadMap") {
            controlsP1 = Self.parseGamepadControls(raw)
        }
        if let raw = ini.value("ControlsP2", in: "GamepadMap") {
            controlsP2 = Self.parseGamepadControls(raw)
        }
    }

    public static func load(from url: URL) -> GameSettings {
        guard FileManager.default.fileExists(atPath: url.path) else { return GameSettings() }
        return GameSettings(ini: IniFile.read(url))
    }

    /// Writes all managed keys into `ini`, preserving comments, unknown keys, and unknown sections.
    public func apply(to ini: inout IniFile) {
        // [General]
        ini.set("SkipLauncher", to: skipLauncher ? "1" : "0", in: "General")
        ini.set("Autosave", to: autosave ? "1" : "0", in: "General")
        ini.set("DisableFrameDelay", to: disableFrameDelay ? "1" : "0", in: "General")

        // [Graphics]
        ini.set("Fullscreen", to: fullscreen ? "1" : "0", in: "Graphics")
        ini.set("WindowScale", to: String(Self.clampWindowScale(windowScale)), in: "Graphics")
        ini.set("OutputMethod", to: outputMethod.rawValue, in: "Graphics")
        ini.set("DisplayAspect", to: displayAspect.rawValue, in: "Graphics")
        ini.set("Widescreen", to: widescreen ? "1" : "0", in: "Graphics")
        ini.set("LinearFiltering", to: linearFiltering ? "1" : "0", in: "Graphics")
        ini.set("IgnoreAspectRatio", to: ignoreAspectRatio ? "1" : "0", in: "Graphics")
        ini.set("NoSpriteLimits", to: noSpriteLimits ? "1" : "0", in: "Graphics")
        ini.set("NewRenderer", to: newRenderer ? "1" : "0", in: "Graphics")

        // [Sound]
        ini.set("EnableAudio", to: enableAudio ? "1" : "0", in: "Sound")
        ini.set("AudioFreq", to: String(audioFreq.rawValue), in: "Sound")
        ini.set("AudioChannels", to: String(audioChannels.rawValue), in: "Sound")
        ini.set("AudioSamples", to: String(audioSamples.rawValue), in: "Sound")

        // [KeyMap]
        for action in HotkeyAction.allCases {
            let val = keyMap[action] ?? Self.defaultKeyMap[action] ?? ""
            ini.set(action.rawValue, to: val, in: "KeyMap")
        }

        // [GamepadMap]
        ini.set("EnableGamepad1", to: enableGamepad1 ? "true" : "false", in: "GamepadMap")
        ini.set("EnableGamepad2", to: enableGamepad2 ? "true" : "false", in: "GamepadMap")
        ini.set("GamepadDeadzone", to: String(Self.clampDeadzone(gamepadDeadzone)), in: "GamepadMap")
        ini.set("Controls", to: Self.formatGamepadControls(controlsP1), in: "GamepadMap")
        ini.set("ControlsP2", to: Self.formatGamepadControls(controlsP2), in: "GamepadMap")
    }

    public func save(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let before = try? String(contentsOf: url, encoding: .utf8)
        var ini = IniFile(text: before ?? "")
        apply(to: &ini)
        try ini.write(to: url, unlessSameAs: before)
    }

    // MARK: Section Resets

    public mutating func resetDisplay() {
        let defaults = GameSettings()
        skipLauncher = defaults.skipLauncher
        autosave = defaults.autosave
        disableFrameDelay = defaults.disableFrameDelay
        fullscreen = defaults.fullscreen
        windowScale = defaults.windowScale
        outputMethod = defaults.outputMethod
        displayAspect = defaults.displayAspect
        widescreen = defaults.widescreen
        linearFiltering = defaults.linearFiltering
        ignoreAspectRatio = defaults.ignoreAspectRatio
        noSpriteLimits = defaults.noSpriteLimits
        newRenderer = defaults.newRenderer
    }

    public var isDisplayDefault: Bool {
        let defaults = GameSettings()
        return skipLauncher == defaults.skipLauncher
            && autosave == defaults.autosave
            && disableFrameDelay == defaults.disableFrameDelay
            && fullscreen == defaults.fullscreen
            && windowScale == defaults.windowScale
            && outputMethod == defaults.outputMethod
            && displayAspect == defaults.displayAspect
            && widescreen == defaults.widescreen
            && linearFiltering == defaults.linearFiltering
            && ignoreAspectRatio == defaults.ignoreAspectRatio
            && noSpriteLimits == defaults.noSpriteLimits
            && newRenderer == defaults.newRenderer
    }

    public mutating func resetSound() {
        let defaults = GameSettings()
        enableAudio = defaults.enableAudio
        audioFreq = defaults.audioFreq
        audioChannels = defaults.audioChannels
        audioSamples = defaults.audioSamples
    }

    public var isSoundDefault: Bool {
        let defaults = GameSettings()
        return enableAudio == defaults.enableAudio
            && audioFreq == defaults.audioFreq
            && audioChannels == defaults.audioChannels
            && audioSamples == defaults.audioSamples
    }

    public mutating func resetControls() {
        let defaults = GameSettings()
        enableGamepad1 = defaults.enableGamepad1
        enableGamepad2 = defaults.enableGamepad2
        gamepadDeadzone = defaults.gamepadDeadzone
        controlsP1 = defaults.controlsP1
        controlsP2 = defaults.controlsP2
        keyMap = defaults.keyMap
    }

    public var isControlsDefault: Bool {
        let defaults = GameSettings()
        return enableGamepad1 == defaults.enableGamepad1
            && enableGamepad2 == defaults.enableGamepad2
            && gamepadDeadzone == defaults.gamepadDeadzone
            && controlsP1 == defaults.controlsP1
            && controlsP2 == defaults.controlsP2
            && keyMap == defaults.keyMap
    }

    // MARK: Parsing helpers

    static func parseBool(_ value: String?) -> Bool? {
        guard let value else { return nil }
        switch value.trimmingCharacters(in: .whitespaces).lowercased() {
        case "1", "true", "yes", "on": return true
        case "0", "false", "no", "off": return false
        default: return nil
        }
    }

    /// An empty place in the line is a button nothing plays.
    static func parseGamepadControls(_ raw: String) -> [SNESButton: String] {
        var result = defaultGamepadControls
        guard !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return result }
        let parts = raw.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        for (button, value) in zip(SNESButton.allCases, parts) {
            result[button] = value
        }
        return result
    }

    static func formatGamepadControls(_ controls: [SNESButton: String]) -> String {
        SNESButton.allCases
            .map { controls[$0] ?? defaultGamepadControls[$0]! }
            .joined(separator: ", ")
    }
}
