import Foundation
import Testing
@testable import MMXLauncherPlusKit

@Suite("GameSettings")
struct GameSettingsTests {
    @Test("Missing config.ini returns sensible defaults")
    func defaultsWhenMissing() {
        let missingURL = URL(fileURLWithPath: "/tmp/mmx-missing-\(UUID().uuidString)/config.ini")
        let settings = GameSettings.load(from: missingURL)

        #expect(settings == GameSettings())
        #expect(settings.skipLauncher == false)
        #expect(settings.autosave == true)
        #expect(settings.disableFrameDelay == false)
        #expect(settings.fullscreen == false)
        #expect(settings.windowScale == 3)
        #expect(settings.outputMethod == .sdl)
        #expect(settings.displayAspect == .fourThree)
        #expect(settings.widescreen == false)
        #expect(settings.linearFiltering == false)
        #expect(settings.ignoreAspectRatio == false)
        #expect(settings.noSpriteLimits == false)
        #expect(settings.newRenderer == true)
        #expect(settings.enableAudio == true)
        #expect(settings.audioFreq == .hz44100)
        #expect(settings.audioChannels == .stereo)
        #expect(settings.audioSamples == .s512)
        #expect(settings.enableGamepad1 == true)
        #expect(settings.enableGamepad2 == true)
        #expect(settings.gamepadDeadzone == 10000)
        #expect(SNESButton.allCases == [.up, .down, .left, .right, .select, .start, .a, .b, .x, .y, .l, .r])
        // The game's own line: A is on the right, B at the bottom, as on a Super Nintendo controller.
        #expect(GameSettings.formatGamepadControls(GameSettings.defaultGamepadControls)
                == "DpadUp, DpadDown, DpadLeft, DpadRight, Back, Start, B, A, Y, X, Lb, Rb")
        #expect(GameSettings.parseGamepadControls("DpadUp, , DpadLeft")[.down] == "")
    }

    @Test("Round-trip preserves comments, unknown keys, and unknown sections")
    func roundTripPreservesCommentsAndUnknowns() throws {
        let dir = URL(fileURLWithPath: "/tmp/mmx-settings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let configURL = GameSettings.file(in: dir)
        let original = """
        # MegaManXSNESRecomp user configuration
        [General]
        # Boot straight into game
        SkipLauncher = 0
        Autosave = 1
        CustomGeneralOption = keep-me

        [Graphics]
        ; Display options
        Fullscreen = 0
        WindowScale = 3
        OutputMethod = OpenGL
        DisplayAspect = 16:9
        Widescreen = 1
        LinearFiltering = 1
        IgnoreAspectRatio = 0
        NoSpriteLimits = 1
        NewRenderer = 0
        CustomShader = crt-royale.glslp

        [Sound]
        EnableAudio = 1
        AudioFreq = 32040
        AudioChannels = 1
        AudioSamples = 1024
        ExtraAudioFlag = 99

        [KeyMap]
        Fullscreen = F11
        Reset = Ctrl+R
        Pause = P
        Turbo = Tab
        SaveStateMenu = F5
        Rewind = Backspace
        OpenLauncher = Ctrl+L
        ToggleWidescreen = F10
        DisplayPerf = F
        CustomHotkey = F12

        [GamepadMap]
        EnableGamepad1 = true
        EnableGamepad2 = false
        GamepadDeadzone = 12500
        Controls = DpadUp, DpadDown, DpadLeft, DpadRight, Back, Start, A, B, X, Y, Lb, Rb
        ControlsP2 = DpadUp, DpadDown, DpadLeft, DpadRight, Back, Start, B, A, Y, X, L2, R2
        CustomPadNote = untouched

        [CustomPlugin]
        PluginEnabled = true
        """
        try original.write(to: configURL, atomically: true, encoding: .utf8)

        var loaded = GameSettings.load(from: configURL)
        #expect(loaded.skipLauncher == false)
        #expect(loaded.autosave == true)
        #expect(loaded.outputMethod == .openGL)
        #expect(loaded.displayAspect == .sixteenNine)
        #expect(loaded.widescreen == true)
        #expect(loaded.linearFiltering == true)
        #expect(loaded.noSpriteLimits == true)
        #expect(loaded.newRenderer == false)
        #expect(loaded.audioFreq == .snes32040)
        #expect(loaded.audioChannels == .mono)
        #expect(loaded.audioSamples == .s1024)
        #expect(loaded.keyMap[.fullscreen] == "F11")
        #expect(loaded.keyMap[.openLauncher] == "Ctrl+L")
        #expect(loaded.enableGamepad1 == true)
        #expect(loaded.enableGamepad2 == false)
        #expect(loaded.gamepadDeadzone == 12500)
        #expect(loaded.controlsP1[.b] == "B")
        #expect(loaded.controlsP2[.b] == "A")
        #expect(loaded.controlsP2[.l] == "L2")
        #expect(loaded.controlsP2[.r] == "R2")

        // Mutate settings and save back in place.
        loaded.skipLauncher = true
        loaded.disableFrameDelay = true
        loaded.fullscreen = true
        loaded.windowScale = 5
        loaded.outputMethod = .sdlSoftware
        loaded.displayAspect = .twentyOneNine
        loaded.ignoreAspectRatio = true
        loaded.audioFreq = .hz48000
        loaded.audioChannels = .stereo
        loaded.audioSamples = .s2048
        loaded.keyMap[.saveStateMenu] = "Shift+F1"
        loaded.keyMap[.rewind] = "Ctrl+Z"
        loaded.enableGamepad2 = true
        loaded.gamepadDeadzone = 8000
        loaded.controlsP1[.a] = "R3"
        loaded.controlsP2[.start] = "Guide"
        try loaded.save(to: configURL)

        let savedText = try String(contentsOf: configURL, encoding: .utf8)
        #expect(savedText.contains("# MegaManXSNESRecomp user configuration"))
        #expect(savedText.contains("# Boot straight into game"))
        #expect(savedText.contains("; Display options"))
        #expect(savedText.contains("CustomGeneralOption = keep-me"))
        #expect(savedText.contains("CustomShader = crt-royale.glslp"))
        #expect(savedText.contains("ExtraAudioFlag = 99"))
        #expect(savedText.contains("CustomHotkey = F12"))
        #expect(savedText.contains("CustomPadNote = untouched"))
        #expect(savedText.contains("[CustomPlugin]"))
        #expect(savedText.contains("PluginEnabled = true"))
        #expect(savedText.contains("SkipLauncher = 1"))
        #expect(savedText.contains("DisableFrameDelay = 1"))
        #expect(savedText.contains("EnableGamepad2 = true"))
        #expect(savedText.contains("ControlsP2 = DpadUp, DpadDown, DpadLeft, DpadRight, Back, Guide, B, A, Y, X, L2, R2"))

        let reloaded = GameSettings.load(from: configURL)
        #expect(reloaded == loaded)
    }

    @Test("SkipLauncher toggles cleanly between 0 and 1")
    func skipLauncherToggle() throws {
        let dir = URL(fileURLWithPath: "/tmp/mmx-skip-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = GameSettings.file(in: dir)

        var settings = GameSettings()
        settings.skipLauncher = true
        try settings.save(to: url)
        #expect(try String(contentsOf: url, encoding: .utf8).contains("SkipLauncher = 1"))
        #expect(GameSettings.load(from: url).skipLauncher == true)

        settings.skipLauncher = false
        try settings.save(to: url)
        #expect(try String(contentsOf: url, encoding: .utf8).contains("SkipLauncher = 0"))
        #expect(GameSettings.load(from: url).skipLauncher == false)
    }

    @Test("WindowScale and GamepadDeadzone clamp out-of-range values")
    func clampingAndResets() throws {
        let dir = URL(fileURLWithPath: "/tmp/mmx-clamp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = GameSettings.file(in: dir)

        let raw = """
        [Graphics]
        WindowScale = 99
        [GamepadMap]
        GamepadDeadzone = 500
        """
        try raw.write(to: url, atomically: true, encoding: .utf8)

        var settings = GameSettings.load(from: url)
        #expect(settings.windowScale == 6)
        #expect(settings.gamepadDeadzone == 1000)

        settings.windowScale = 0
        settings.gamepadDeadzone = 50000
        try settings.save(to: url)

        let clamped = GameSettings.load(from: url)
        #expect(clamped.windowScale == 1)
        #expect(clamped.gamepadDeadzone == 25000)

        var resetCheck = clamped
        resetCheck.enableAudio = false
        resetCheck.audioFreq = .snes32040
        resetCheck.resetDisplay()
        #expect(resetCheck.isDisplayDefault)
        #expect(resetCheck.enableAudio == false)
        #expect(resetCheck.audioFreq == .snes32040)

        resetCheck.resetSound()
        #expect(resetCheck.isSoundDefault)

        resetCheck.keyMap[.turbo] = "Space"
        resetCheck.controlsP2[.up] = "L3"
        #expect(!resetCheck.isControlsDefault)
        resetCheck.resetControls()
        #expect(resetCheck.isControlsDefault)
    }
}
