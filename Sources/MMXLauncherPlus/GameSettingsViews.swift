import AppKit
import GameController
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
    @State private var controllers = ControllerMonitor()
    @State private var selectedPlayer: ControlPlayer = .player1
    @State private var listeningHotkey: HotkeyAction?
    @State private var monitor: Any?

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
                    action == nil ? stopListening() : startListening()
                }
                .onDisappear { listeningHotkey = nil }
        }
    }

    @ViewBuilder private var form: some View {
        Section("Controllers") {
            LabeledContent("Connected") {
                Text(connected)
                    .foregroundStyle(controllers.names.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(connected)
            }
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
                    Picker(button.title, selection: padBinding(for: button)) {
                        ForEach(PadButton.all, id: \.self) { name in
                            Text(PadButton.title(name)).tag(name)
                        }
                        let current = currentPadValue(for: button)
                        if !current.isEmpty, PadButton.match(current) == nil {
                            Text("Other (\(current))").tag(current)
                        }
                    }
                    .labelsHidden()
                    .accessibilityLabel(Text("Controller button for \(button.title)"))
                } label: {
                    HStack(spacing: Space.xs) {
                        Text(button.title)
                        if let action = button.action {
                            Text(action)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        } header: {
            Text("Gamepad Mapping")
        } footer: {
            Text("Configure the 12 SNES buttons for Player 1 and Player 2 gamepads.")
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

    private var connected: String {
        controllers.names.isEmpty ? String(localized: "None connected") : controllers.names.formatted(.list(type: .and))
    }

    private var deadzoneBinding: Binding<Double> {
        Binding {
            Double(settings.gamepadDeadzone)
        } set: { newValue in
            let stepped = Int((newValue / 500).rounded()) * 500
            settings.gamepadDeadzone = GameSettings.clampDeadzone(stepped)
        }
    }

    private func currentPadValue(for button: SNESButton) -> String {
        let map = selectedPlayer == .player1 ? settings.controlsP1 : settings.controlsP2
        return map[button] ?? GameSettings.defaultGamepadControls[button]!
    }

    private func padBinding(for button: SNESButton) -> Binding<String> {
        Binding {
            let value = currentPadValue(for: button)
            return PadButton.match(value) ?? value
        } set: { name in
            let current = currentPadValue(for: button)
            guard PadButton.match(current) != name else { return }
            if selectedPlayer == .player1 {
                settings.controlsP1[button] = name
            } else {
                settings.controlsP2[button] = name
            }
        }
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

    private func startListening() {
        stopListening()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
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

enum PadButton {
    static let all = [
        "DpadUp", "DpadDown", "DpadLeft", "DpadRight",
        "A", "B", "X", "Y",
        "Lb", "Rb", "L2", "R2", "L3", "R3",
        "Back", "Start", "Guide",
    ]

    static func match(_ value: String) -> String? {
        let alias = ["l1": "Lb", "r1": "Rb"][value.lowercased()]
        return alias ?? all.first { $0.caseInsensitiveCompare(value) == .orderedSame }
    }

    static func title(_ name: String) -> String {
        switch name {
        case "DpadUp": String(localized: "D-pad Up")
        case "DpadDown": String(localized: "D-pad Down")
        case "DpadLeft": String(localized: "D-pad Left")
        case "DpadRight": String(localized: "D-pad Right")
        case "A": String(localized: "Bottom Button")
        case "B": String(localized: "Right Button")
        case "X": String(localized: "Left Button")
        case "Y": String(localized: "Top Button")
        case "Lb": String(localized: "Left Shoulder")
        case "Rb": String(localized: "Right Shoulder")
        case "L2": String(localized: "Left Trigger")
        case "R2": String(localized: "Right Trigger")
        case "L3": String(localized: "Left Stick Press")
        case "R3": String(localized: "Right Stick Press")
        case "Back": String(localized: "Back (View)")
        case "Start": String(localized: "Start (Menu)")
        case "Guide": String(localized: "Home")
        default: name
        }
    }
}

@MainActor @Observable
final class ControllerMonitor {
    private(set) var names: [String] = []
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    init() {
        refresh()
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    private func refresh() {
        names = Self.connected()
    }

    static func connected() -> [String] {
        GCController.controllers().map { $0.vendorName ?? String(localized: "Controller") }
    }
}
