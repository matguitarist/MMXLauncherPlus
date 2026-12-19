import AppShellUpdates
import MMXLauncherPlusKit
import SwiftUI

/// Native sheet for configuring a profile's `snesrecomp` preloaded mods (`mods/preloaded/state.toml`).
struct ModsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let profile: Profile

    @State private var catalog: [ModCatalog.Feature] = []
    @State private var selections: [ModCatalog.FeatureKey: ModCatalog.FeatureState] = [:]
    @State private var notice: String?
    @State private var saveError: String?

    private var groupedFeatures: [(group: String, features: [ModCatalog.Feature])] {
        var order: [String] = []
        var map: [String: [ModCatalog.Feature]] = [:]
        for feature in catalog {
            if map[feature.group] == nil { order.append(feature.group) }
            map[feature.group, default: []].append(feature)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    private var verifiedGames: Set<Game> {
        Set(Game.allCases.filter { model.rom(for: $0) != nil })
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Mods for \(profile.name)")
                        .font(.headline)
                    Text("Saved to mods/preloaded/state.toml. Changes apply next launch.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, Space.xl)
            .padding(.vertical, Space.lg)

            Divider()

            if let notice {
                HStack(spacing: Space.sm) {
                    Image(systemName: "info.circle.fill")
                        .foregroundStyle(Palette.accentText)
                    Text(notice)
                        .font(.callout)
                    Spacer()
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.sm)
                .background(.quaternary.opacity(0.4))
                Divider()
            }

            if let saveError {
                HStack(spacing: Space.sm) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(saveError)
                        .font(.callout)
                    Spacer()
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.sm)
                .background(.orange.opacity(0.12))
                Divider()
            }

            Form {
                ForEach(groupedFeatures, id: \.group) { entry in
                    Section(localizedGroupTitle(entry.group)) {
                        ForEach(entry.features) { feature in
                            modRow(for: feature)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: 560, height: 540)
        .noInitialFocus()
        .onAppear(perform: loadMods)
    }

    @ViewBuilder
    private func modRow(for feature: ModCatalog.Feature) -> some View {
        let enabled = selections[feature.key]?.enabled ?? feature.defaultEnabled
        let values = selections[feature.key]?.values ?? [:]
        let missingDonors = ModCatalog.missingDonorGames(
            for: feature,
            values: values,
            verifiedGames: verifiedGames
        )

        VStack(alignment: .leading, spacing: Space.sm) {
            Toggle(
                isOn: Binding(
                    get: { enabled },
                    set: { toggle(feature, to: $0) }
                )
            ) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(feature.name)
                    if !feature.description.isEmpty {
                        Text(feature.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if !missingDonors.isEmpty {
                HStack(spacing: Space.sm) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    Text(missingDonorText(missingDonors))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if let first = missingDonors.first {
                        Button("Add \(first.shortName) ROM") {
                            dismiss()
                            model.sidebar = SidebarItem(first)
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                    }
                }
                .padding(.top, Space.xs)
            }

            if enabled && !feature.options.isEmpty {
                ForEach(feature.options) { option in
                    if !option.choices.isEmpty {
                        Picker(
                            option.label,
                            selection: Binding(
                                get: { values[option.id] ?? option.defaultValue },
                                set: { setOption(option, of: feature, to: $0) }
                            )
                        ) {
                            ForEach(option.choices) { choice in
                                Text(choice.label).tag(choice.value)
                            }
                        }
                        .padding(.leading, Space.lg)
                    }
                }
            }
        }
        .padding(.vertical, Space.xs)
    }

    private func loadMods() {
        catalog = ModCatalog.load(from: profile.gameFolder, game: profile.game)
        let stateFile = ModState.file(in: profile.gameFolder)
        selections = ModCatalog.droppingRemovedChoices(from: ModCatalog.readState(from: stateFile), catalog: catalog)
    }

    private func toggle(_ feature: ModCatalog.Feature, to enabled: Bool) {
        let disabled = ModCatalog.toggling(feature, enabled: enabled, in: catalog, selections: &selections)
        if let first = disabled.first {
            notice = String(localized: "Turned off \(first.name) because it conflicts with \(feature.name).")
        } else {
            notice = nil
        }
        persist()
    }

    private func setOption(_ option: ModCatalog.Option, of feature: ModCatalog.Feature, to value: String) {
        var state = selections[feature.key] ?? ModCatalog.FeatureState(enabled: feature.defaultEnabled)
        state.values[option.id] = value
        selections[feature.key] = state
        persist()
    }

    private func persist() {
        let stateFile = ModState.file(in: profile.gameFolder)
        do {
            try ModCatalog.writeState(selections, catalog: catalog, to: stateFile)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }

    private func missingDonorText(_ games: [Game]) -> String {
        let names = games.map(\.displayName).joined(separator: ", ")
        return String(localized: "Requires verified ROM: \(names)")
    }

    private func localizedGroupTitle(_ group: String) -> String {
        switch group {
        case "Characters": String(localized: "Characters")
        case "Gameplay": String(localized: "Gameplay")
        case "Modes": String(localized: "Modes")
        case "Enhancements": String(localized: "Enhancements")
        case "Accessibility": String(localized: "Accessibility")
        case "Developer": String(localized: "Developer")
        default: group
        }
    }
}
