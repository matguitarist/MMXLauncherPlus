import AppKit
import ControllerKit
import ControllerKitUI
import MMXLauncherPlusKit
import SwiftData
import SwiftUI

struct SettingsLoadKey: Equatable {
    var profile: UUID
    var playing: Bool
}

enum ControlPlayer: String, CaseIterable, Identifiable {
    case player1
    case player2

    var id: String { rawValue }

    var title: String {
        switch self {
        case .player1: String(localized: "Player 1")
        case .player2: String(localized: "Player 2")
        }
    }
}

struct SettingsProfilePicker: View {
    @Environment(AppModel.self) private var model
    let profiles: [Profile]
    let selectedProfile: Profile?

    var body: some View {
        if let selectedProfile {
            Section {
                Picker("Profile", selection: selection) {
                    ForEach(profiles, id: \.uuid) { profile in
                        Text(verbatim: label(for: profile)).tag(profile.uuid)
                    }
                }
            } footer: {
                if model.isPlaying {
                    Text("Quit the game to change these settings.")
                } else {
                    Text("Saved to config.ini for \(selectedProfile.name). Changes apply the next time you play.")
                }
            }
        } else {
            Section {
                HStack(spacing: Space.md) {
                    Image(systemName: "gamecontroller")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("No Built Profiles Yet")
                            .font(.headline)
                        Text("Build Mega Man X from its page to configure per-profile Display, Sound, and Controls settings.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, Space.xs)
            }
        }
    }

    private var selection: Binding<UUID> {
        Binding {
            selectedProfile?.uuid ?? UUID()
        } set: { newID in
            if let picked = profiles.first(where: { $0.uuid == newID }) {
                model.activeGame = picked.game
                model.selection = picked.uuid
            }
        }
    }

    private func label(for profile: Profile) -> String {
        let games = Set(profiles.map(\.game))
        return games.count > 1 ? "\(profile.name) (\(profile.game.shortName))" : profile.name
    }
}

struct SaveErrorSection: View {
    let message: String?

    var body: some View {
        if let message {
            Section {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
            }
        }
    }
}

// MARK: - Display

struct DisplaySettingsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Profile.installedAt, order: .reverse) private var profiles: [Profile]
    @State private var settings = GameSettings()
    @State private var loadedFor: UUID?
    @State private var saveError: String?

    private var selectedProfile: Profile? {
        profiles.first { $0.uuid == model.selection } ?? model.currentProfile ?? profiles.first
    }

    var body: some View {
        SettingsProfilePicker(profiles: profiles, selectedProfile: selectedProfile)
        if let profile = selectedProfile {
            form
                .task(id: SettingsLoadKey(profile: profile.uuid, playing: model.isPlaying)) { load(profile) }
                .onChange(of: settings) { old, new in
                    guard loadedFor == profile.uuid, old != new else { return }
                    save(profile)
                }
        }
    }

    @ViewBuilder private var form: some View {
        Section("Window & Startup") {
            Toggle(isOn: $settings.skipLauncher) {
                Text("Boot straight into the game")
                Text("Press Ctrl+L or Select+L3 mid-game to reopen the in-game menu.")
            }
            Toggle("Auto-save", isOn: $settings.autosave)
            Toggle("Fullscreen", isOn: $settings.fullscreen)
            Picker("Window scale", selection: $settings.windowScale) {
                ForEach(GameSettings.windowScaleRange, id: \.self) { scale in
                    Text(verbatim: "\(scale)× (\(256 * scale) × \(224 * scale))").tag(scale)
                }
            }
            Picker("Output method", selection: $settings.outputMethod) {
                Text(verbatim: "SDL").tag(OutputMethod.sdl)
                Text("SDL Software").tag(OutputMethod.sdlSoftware)
                Text(verbatim: "OpenGL").tag(OutputMethod.openGL)
            }
        }
        .disabled(model.isPlaying)

        Section("Picture") {
            Toggle("Widescreen", isOn: $settings.widescreen)
            Picker("Display aspect", selection: $settings.displayAspect) {
                ForEach(DisplayAspect.allCases) { aspect in
                    Text(verbatim: aspect.rawValue).tag(aspect)
                }
            }
            Toggle("Linear filtering", isOn: $settings.linearFiltering)
            Toggle("Ignore aspect ratio", isOn: $settings.ignoreAspectRatio)
            Toggle("Remove sprite limits", isOn: $settings.noSpriteLimits)
            Toggle("New PPU renderer", isOn: $settings.newRenderer)
            Toggle("Disable frame delay", isOn: $settings.disableFrameDelay)
            HStack {
                Spacer()
                Button("Reset Defaults") {
                    settings.resetDisplay()
                }
                .disabled(settings.isDisplayDefault)
            }
        }
        .disabled(model.isPlaying)

        SaveErrorSection(message: saveError)
    }

    private func load(_ profile: Profile) {
        loadedFor = nil
        settings = GameSettings.load(from: GameSettings.file(in: profile.gameFolder))
        saveError = nil
        loadedFor = profile.uuid
    }

    private func save(_ profile: Profile) {
        guard !model.isPlaying else { return }
        do {
            try settings.save(to: GameSettings.file(in: profile.gameFolder))
            saveError = nil
        } catch {
            saveError = String(localized: "Unable to save the display settings: \(error.localizedDescription)")
            model.log.post(.error, "Unable to save the display settings: \(error.localizedDescription)", source: "Settings")
        }
    }
}

// MARK: - Sound

struct SoundSettingsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Profile.installedAt, order: .reverse) private var profiles: [Profile]
    @State private var settings = GameSettings()
    @State private var loadedFor: UUID?
    @State private var saveError: String?

    private var selectedProfile: Profile? {
        profiles.first { $0.uuid == model.selection } ?? model.currentProfile ?? profiles.first
    }

    var body: some View {
        SettingsProfilePicker(profiles: profiles, selectedProfile: selectedProfile)
        if let profile = selectedProfile {
            form
                .task(id: SettingsLoadKey(profile: profile.uuid, playing: model.isPlaying)) { load(profile) }
                .onChange(of: settings) { old, new in
                    guard loadedFor == profile.uuid, old != new else { return }
                    save(profile)
                }
        }
    }

    @ViewBuilder private var form: some View {
        Section("Audio") {
            Toggle("Enable audio", isOn: $settings.enableAudio)
            Picker("Sample rate", selection: $settings.audioFreq) {
                Text("32040 Hz (Native SNES)").tag(AudioFrequency.snes32040)
                Text(verbatim: "44100 Hz").tag(AudioFrequency.hz44100)
                Text(verbatim: "48000 Hz").tag(AudioFrequency.hz48000)
            }
            .disabled(!settings.enableAudio)
            Picker("Channels", selection: $settings.audioChannels) {
                Text("Mono").tag(AudioChannels.mono)
                Text("Stereo").tag(AudioChannels.stereo)
            }
            .pickerStyle(.segmented)
            .disabled(!settings.enableAudio)
            Picker("Buffer size", selection: $settings.audioSamples) {
                ForEach(AudioSamples.allCases) { sample in
                    Text("\(sample.rawValue) samples").tag(sample)
                }
            }
            .disabled(!settings.enableAudio)
            HStack {
                Spacer()
                Button("Reset Defaults") {
                    settings.resetSound()
                }
                .disabled(settings.isSoundDefault)
            }
        }
        .disabled(model.isPlaying)

        SaveErrorSection(message: saveError)
    }

    private func load(_ profile: Profile) {
        loadedFor = nil
        settings = GameSettings.load(from: GameSettings.file(in: profile.gameFolder))
        saveError = nil
        loadedFor = profile.uuid
    }

    private func save(_ profile: Profile) {
        guard !model.isPlaying else { return }
        do {
            try settings.save(to: GameSettings.file(in: profile.gameFolder))
            saveError = nil
        } catch {
            saveError = String(localized: "Unable to save the sound settings: \(error.localizedDescription)")
            model.log.post(.error, "Unable to save the sound settings: \(error.localizedDescription)", source: "Settings")
        }
    }
}

// MARK: - Controls

struct ControlsSettingsView: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Profile.installedAt, order: .reverse) private var profiles: [Profile]
    @State private var settings = GameSettings()
    @State private var loadedFor: UUID?
    @State private var saveError: String?
    @State private var selectedPlayer: ControlPlayer = .player1
    @State private var listeningHotkey: HotkeyAction?
    /// The button waiting for a press on a controller.
    @State private var listeningButton: SNESButton?
    @State private var monitor: Any?

    private var controllers: ControllerMonitor { model.controllers }

    private var selectedProfile: Profile? {
        profiles.first { $0.uuid == model.selection } ?? model.currentProfile ?? profiles.first
    }

    var body: some View {
        SettingsProfilePicker(profiles: profiles, selectedProfile: selectedProfile)
        if let profile = selectedProfile {
            form
                .task(id: SettingsLoadKey(profile: profile.uuid, playing: model.isPlaying)) { load(profile) }
                .onChange(of: settings) { old, new in
                    guard loadedFor == profile.uuid, old != new else { return }
                    save(profile)
                }
                .onChange(of: listeningHotkey) { _, action in
                    if action != nil { listeningButton = nil }
                    updateListening()
                }
                .onChange(of: listeningButton) { _, button in
                    if button != nil { listeningHotkey = nil }
                    updateListening()
                }
                .onChange(of: selectedPlayer) { listeningButton = nil }
                .onAppear { controllers.startWatchingPresses() }
                .onDisappear {
                    listeningHotkey = nil
                    listeningButton = nil
                    controllers.stopWatchingPresses()
                }
        }
    }

    @ViewBuilder private var form: some View {
        Section("Controllers") {
            ConnectedControllersList(controllers, accent: Palette.accent)
            ControllerIconsPicker(selection: Bindable(controllers).chosenIcons)
            Toggle("Enable Player 1 gamepad", isOn: $settings.enableGamepad1)
            Toggle("Enable Player 2 gamepad", isOn: $settings.enableGamepad2)
            LabeledContent("Deadzone") {
                HStack(spacing: Space.sm) {
                    Slider(
                        value: deadzoneBinding,
                        in: Double(GameSettings.deadzoneRange.lowerBound)...Double(GameSettings.deadzoneRange.upperBound)
                    ) {
                        Text("Deadzone")
                    }
                    .labelsHidden()
                    .accessibilityValue(Text(verbatim: "\(settings.gamepadDeadzone)"))
                    ZStack(alignment: .trailing) {
                        Text(verbatim: "25000").hidden()
                        Text(verbatim: "\(settings.gamepadDeadzone)")
                    }
                    .monospacedDigit()
                    .accessibilityHidden(true)
                }
            }
        }
        .disabled(model.isPlaying)

        Section {
            Picker("Player", selection: $selectedPlayer) {
                ForEach(ControlPlayer.allCases) { player in
                    Text(player.title).tag(player)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ForEach(SNESButton.displayOrder) { button in
                LabeledContent {
                    padCell(button)
                } label: {
                    HStack(spacing: Space.xs) {
                        Text(button.title)
                            .foregroundStyle(isPressed(button) ? AnyShapeStyle(Palette.accentText) : AnyShapeStyle(.primary))
                        if let action = button.action {
                            Text(action)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Button("Swap A/B and X/Y") {
                (pad[.a], pad[.b]) = (pad[.b], pad[.a])
                (pad[.x], pad[.y]) = (pad[.y], pad[.x])
            }
            .help("Trades the controller's buttons for A and B, and for X and Y. On a Super Nintendo controller, A is on the right and X on top.")
        } header: {
            Text("Gamepad Mapping")
        } footer: {
            Text("Choose the 12 SNES buttons for each player. Click one, then press the new button on any controller.")
        }
        .disabled(model.isPlaying)

        Section {
            ForEach(HotkeyAction.primaryControlsOrder) { action in
                LabeledContent(action.title) {
                    hotkeyButton(for: action)
                }
            }
            HStack {
                Spacer()
                Button("Reset Defaults") {
                    listeningHotkey = nil
                    settings.resetControls()
                }
                .disabled(settings.isControlsDefault)
            }
        } header: {
            Text("Keyboard Hotkeys")
        } footer: {
            Text("Click a shortcut, then press a key combination. Press Escape to cancel.")
        }
        .disabled(model.isPlaying)

        SaveErrorSection(message: saveError)
    }

    private var deadzoneBinding: Binding<Double> {
        Binding {
            Double(settings.gamepadDeadzone)
        } set: { newValue in
            let stepped = Int((newValue / 500).rounded()) * 500
            settings.gamepadDeadzone = GameSettings.clampDeadzone(stepped)
        }
    }

    /// The chosen player's buttons.
    private var pad: [SNESButton: String] {
        get { selectedPlayer == .player1 ? settings.controlsP1 : settings.controlsP2 }
        nonmutating set {
            if selectedPlayer == .player1 { settings.controlsP1 = newValue } else { settings.controlsP2 = newValue }
        }
    }

    private func padCell(_ button: SNESButton) -> some View {
        let value = pad[button] ?? ""
        return ControllerButtonPicker(String(localized: "Controller button for \(button.title)"),
                                      selection: Binding { PadButton.button(value) } set: { assign($0, to: button) },
                                      isListening: Binding { listeningButton == button } set: { listeningButton = $0 ? button : nil },
                                      monitor: controllers, choices: PadButton.all.compactMap(PadButton.button),
                                      unknown: value.isEmpty ? nil : String(localized: "Other (\(value))"))
            .pressedHighlight(isPressed(button), accent: Palette.accent, cornerRadius: Radius.control)
    }

    /// The button that had the new one gets this one's old one, so one press never does two things.
    private func assign(_ new: ControllerButton?, to button: SNESButton) {
        pad = pad.mapValues { PadButton.match($0) ?? $0 }
        pad.trade(new.flatMap(PadButton.name) ?? "", to: button, unassigned: "")
    }

    /// Whether what plays this button is held down now. The left stick moves like the d-pad.
    private func isPressed(_ button: SNESButton) -> Bool {
        if let direction = button.direction, controllers.leftStick.contains(direction) { return true }
        return PadButton.button(pad[button] ?? "").map(controllers.pressed.contains) ?? false
    }

    private func hotkeyButton(for action: HotkeyAction) -> some View {
        let value = settings.keyMap[action] ?? GameSettings.defaultKeyMap[action] ?? ""
        let isListening = listeningHotkey == action
        let label = isListening
            ? String(localized: "Press a shortcut…")
            : (value.isEmpty ? String(localized: "Not set") : value)
        return Button {
            listeningHotkey = isListening ? nil : action
        } label: {
            Text(label)
                .foregroundStyle(isListening ? AnyShapeStyle(Palette.accentText) : AnyShapeStyle(.primary))
                .frame(minWidth: 120)
        }
        .buttonStyle(.bordered)
        .contextMenu {
            Button("Clear Shortcut") {
                settings.keyMap[action] = ""
            }
            Button("Restore Default") {
                settings.keyMap[action] = GameSettings.defaultKeyMap[action] ?? ""
            }
        }
        .accessibilityLabel(Text("Shortcut for \(action.title)"))
        .accessibilityValue(Text(label))
    }

    private func updateListening() {
        stopListening()
        guard listeningHotkey != nil || listeningButton != nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            if listeningButton != nil {
                guard event.keyCode == 53 else { return event }
                listeningButton = nil
                return nil
            }
            guard let target = listeningHotkey else { return event }
            if event.keyCode == 53 {
                listeningHotkey = nil
                return nil
            }
            let flags = event.modifierFlags
            if let formatted = SDLKeyName.hotkeyString(
                macKeyCode: event.keyCode,
                control: flags.contains(.control),
                option: flags.contains(.option),
                shift: flags.contains(.shift)
            ) {
                settings.keyMap[target] = formatted
                listeningHotkey = nil
            }
            return nil
        }
    }

    private func stopListening() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func load(_ profile: Profile) {
        loadedFor = nil
        listeningHotkey = nil
        listeningButton = nil
        settings = GameSettings.load(from: GameSettings.file(in: profile.gameFolder))
        saveError = nil
        loadedFor = profile.uuid
    }

    private func save(_ profile: Profile) {
        guard !model.isPlaying else { return }
        do {
            try settings.save(to: GameSettings.file(in: profile.gameFolder))
            saveError = nil
        } catch {
            saveError = String(localized: "Unable to save the controls: \(error.localizedDescription)")
            model.log.post(.error, "Unable to save the controls: \(error.localizedDescription)", source: "Settings")
        }
    }
}

extension SNESButton {
    var title: String {
        switch self {
        case .up: String(localized: "Up")
        case .down: String(localized: "Down")
        case .left: String(localized: "Left")
        case .right: String(localized: "Right")
        case .select: String(localized: "Select")
        case .start: String(localized: "Start")
        case .b: "B"
        case .a: "A"
        case .y: "Y"
        case .x: "X"
        case .l: "L"
        case .r: "R"
        }
    }

    /// The d-pad direction this is, if it's one.
    var direction: ControllerButton? {
        switch self {
        case .up: .dpadUp
        case .down: .dpadDown
        case .left: .dpadLeft
        case .right: .dpadRight
        default: nil
        }
    }

    var action: String? {
        switch self {
        case .b: String(localized: "Jump")
        case .y: String(localized: "Shoot")
        case .a: String(localized: "Dash")
        case .x: String(localized: "Special")
        case .l: String(localized: "Weapon −")
        case .r: String(localized: "Weapon +")
        case .start: String(localized: "Pause")
        case .select: String(localized: "Exit stage")
        default: nil
        }
    }
}

extension HotkeyAction {
    var title: String {
        switch self {
        case .openLauncher: String(localized: "Open in-game menu")
        case .saveStateMenu: String(localized: "Save state menu")
        case .rewind: String(localized: "Rewind")
        case .fullscreen: String(localized: "Fullscreen")
        case .turbo: String(localized: "Turbo")
        case .reset: String(localized: "Reset")
        case .pause: String(localized: "Pause")
        case .toggleWidescreen: String(localized: "Toggle widescreen")
        case .displayPerf: String(localized: "Performance overlay")
        }
    }
}
