import Foundation

/// Parses `snesrecomp` preloaded mod manifests (`mods/preloaded/packages/<pkg>/<ver>/manifest.toml`),
/// enforces `[[plugin]]` mutual exclusivity, detects missing donor ROMs, and reads/writes
/// `[[package]]` / `[[feature]]` / `[feature.values]` entries in `state.toml` without disturbing
/// `[[shared_resource]]` donor ROM bindings.
public enum ModCatalog {
    public struct Choice: Codable, Equatable, Hashable, Identifiable, Sendable {
        public var value: String
        public var label: String
        public var id: String { value }

        public init(value: String, label: String) {
            self.value = value
            self.label = label
        }
    }

    public struct Option: Codable, Equatable, Hashable, Identifiable, Sendable {
        public var featureID: String
        public var id: String
        public var label: String
        public var description: String
        public var type: String
        public var defaultValue: String
        public var choices: [Choice]

        public init(
            featureID: String,
            id: String,
            label: String,
            description: String = "",
            type: String = "choice",
            defaultValue: String = "",
            choices: [Choice] = []
        ) {
            self.featureID = featureID
            self.id = id
            self.label = label
            self.description = description
            self.type = type
            self.defaultValue = defaultValue
            self.choices = choices
        }
    }

    public struct Resource: Codable, Equatable, Hashable, Identifiable, Sendable {
        public var featureID: String
        public var id: String
        public var label: String
        public var description: String
        public var sharedKey: String?
        public var required: Bool

        public init(
            featureID: String,
            id: String,
            label: String,
            description: String = "",
            sharedKey: String? = nil,
            required: Bool = false
        ) {
            self.featureID = featureID
            self.id = id
            self.label = label
            self.description = description
            self.sharedKey = sharedKey
            self.required = required
        }
    }

    public struct FeatureKey: Codable, Equatable, Hashable, Sendable {
        public var packageID: String
        public var featureID: String

        public init(packageID: String, featureID: String) {
            self.packageID = packageID
            self.featureID = featureID
        }
    }

    public struct FeatureState: Codable, Equatable, Hashable, Sendable {
        public var enabled: Bool
        public var values: [String: String]

        public init(enabled: Bool, values: [String: String] = [:]) {
            self.enabled = enabled
            self.values = values
        }
    }

    public struct Feature: Codable, Equatable, Hashable, Identifiable, Sendable {
        public var packageID: String
        public var packageVersion: String
        public var id: String
        public var name: String
        public var description: String
        public var group: String
        public var defaultEnabled: Bool
        public var options: [Option]
        public var resources: [Resource]
        public var pluginIDs: [String]

        public var key: FeatureKey { FeatureKey(packageID: packageID, featureID: id) }

        public init(
            packageID: String,
            packageVersion: String = "0.0.1",
            id: String,
            name: String,
            description: String = "",
            group: String = "Enhancements",
            defaultEnabled: Bool = false,
            options: [Option] = [],
            resources: [Resource] = [],
            pluginIDs: [String] = []
        ) {
            self.packageID = packageID
            self.packageVersion = packageVersion
            self.id = id
            self.name = name
            self.description = description
            self.group = group
            self.defaultEnabled = defaultEnabled
            self.options = options
            self.resources = resources
            self.pluginIDs = pluginIDs
        }
    }

    // MARK: - Discovery & Built-in Fallback

    /// Loads preloaded mod manifests from `<gameDir>/mods/preloaded/packages/*/*/manifest.toml`.
    /// Falls back to `builtIn(for: game)` when no staged manifests exist yet.
    public static func load(from gameDir: URL, game: Game) -> [Feature] {
        let packagesDir = gameDir
            .appending(path: "mods", directoryHint: .isDirectory)
            .appending(path: "preloaded", directoryHint: .isDirectory)
            .appending(path: "packages", directoryHint: .isDirectory)

        let fm = FileManager.default
        guard let packageDirs = try? fm.contentsOfDirectory(
            at: packagesDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return builtIn(for: game)
        }

        var features: [Feature] = []
        for pkgDir in packageDirs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            guard let versions = try? fm.contentsOfDirectory(
                at: pkgDir,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            // Pick highest version folder lexicographically.
            guard let latest = versions.sorted(by: { $0.lastPathComponent > $1.lastPathComponent }).first else {
                continue
            }
            let manifestURL = latest.appending(path: "manifest.toml")
            if let text = try? String(contentsOf: manifestURL, encoding: .utf8) {
                features.append(contentsOf: parseManifest(text))
            }
        }

        return features.isEmpty ? builtIn(for: game) : features
    }

    /// Curated fallback catalog mirroring upstream preloaded mods (used before build / in snapshots).
    public static func builtIn(for game: Game) -> [Feature] {
        switch game {
        case .x1:
            return [
                Feature(
                    packageID: "megaman-x.character.zero",
                    id: "zero",
                    name: "Add Zero",
                    description: "Press Select on the ground to switch between X and Zero.",
                    group: "Characters",
                    defaultEnabled: false,
                    options: [
                        Option(
                            featureID: "zero",
                            id: "start",
                            label: "Starting character",
                            defaultValue: "x",
                            choices: [Choice(value: "x", label: "X"), Choice(value: "zero", label: "Zero")]
                        ),
                        Option(
                            featureID: "zero",
                            id: "behavior",
                            label: "Zero behavior",
                            defaultValue: "x1",
                            choices: [
                                Choice(value: "x3", label: "X3 Behavior"),
                                Choice(value: "saber", label: "Saber Zero"),
                                Choice(value: "x1", label: "X1 Zero (Project Zero)"),
                            ]
                        ),
                        Option(
                            featureID: "zero",
                            id: "purple_charge",
                            label: "Purple charge",
                            defaultValue: "half_full",
                            choices: [
                                Choice(value: "half_full", label: "Half then full (X3)"),
                                Choice(value: "two_full", label: "Two full shots"),
                            ]
                        ),
                    ],
                    resources: [
                        Resource(
                            featureID: "zero",
                            id: "x3-rom",
                            label: "Mega Man X3 ROM",
                            sharedKey: "megaman-x.source.x3"
                        )
                    ],
                    pluginIDs: ["megaman-x.zero"]
                ),
                Feature(
                    packageID: "megaman-x.coop",
                    id: "coop",
                    name: "X / Zero Co-op",
                    description: "Play together as X and Zero with separate health and weapons.",
                    group: "Characters",
                    defaultEnabled: false,
                    options: [
                        Option(
                            featureID: "coop",
                            id: "player1",
                            label: "Player 1 character",
                            defaultValue: "x",
                            choices: [Choice(value: "x", label: "X"), Choice(value: "zero", label: "Zero")]
                        ),
                        Option(
                            featureID: "coop",
                            id: "behavior",
                            label: "Zero behavior",
                            defaultValue: "x1",
                            choices: [
                                Choice(value: "x3", label: "X3 Behavior"),
                                Choice(value: "saber", label: "Saber Zero"),
                                Choice(value: "x1", label: "X1 Zero (Project Zero)"),
                            ]
                        ),
                        Option(
                            featureID: "coop",
                            id: "purple_charge",
                            label: "Purple charge",
                            defaultValue: "half_full",
                            choices: [
                                Choice(value: "half_full", label: "Half then full (X3)"),
                                Choice(value: "two_full", label: "Two full shots"),
                            ]
                        ),
                        Option(
                            featureID: "coop",
                            id: "local_cameras",
                            label: "Local co-op display",
                            defaultValue: "unified",
                            choices: [
                                Choice(value: "unified", label: "Unified"),
                                Choice(value: "split", label: "Side by side (Experimental)"),
                            ]
                        ),
                    ],
                    resources: [
                        Resource(
                            featureID: "coop",
                            id: "x3-rom",
                            label: "Mega Man X3 ROM",
                            sharedKey: "megaman-x.source.x3"
                        )
                    ],
                    pluginIDs: ["megaman-x.coop", "megaman-x.zero"]
                ),
                Feature(
                    packageID: "megaman-x.coop.learner",
                    id: "learner",
                    name: "Player 2 Learner Mode",
                    description: "Player 2 cannot lose health or die and beams back beside Player 1.",
                    group: "Characters",
                    defaultEnabled: false
                ),
                Feature(
                    packageID: "megaman-x.weapons.x2",
                    id: "weapons",
                    name: "Mega Man X2 Weapons",
                    description: "All eight X2 boss weapons and charged attacks.",
                    group: "Gameplay",
                    defaultEnabled: false,
                    resources: [
                        Resource(
                            featureID: "weapons",
                            id: "x2-rom",
                            label: "Mega Man X2 ROM",
                            sharedKey: "megaman-x.source.x2",
                            required: true
                        )
                    ]
                ),
                Feature(
                    packageID: "megaman-x.weapons.x3",
                    id: "weapons",
                    name: "Mega Man X3 Weapons",
                    description: "All eight X3 boss weapons and charged attacks.",
                    group: "Gameplay",
                    defaultEnabled: false,
                    resources: [
                        Resource(
                            featureID: "weapons",
                            id: "x3-rom",
                            label: "Mega Man X3 ROM",
                            sharedKey: "megaman-x.source.x3",
                            required: true
                        )
                    ]
                ),
                Feature(
                    packageID: "megaman-x.armor",
                    id: "armor",
                    name: "X2 / X3 Armor (Experimental)",
                    description: "Donor X armor graphics and abilities unlocked through X1 capsules.",
                    group: "Gameplay",
                    defaultEnabled: false,
                    options: [
                        Option(
                            featureID: "armor",
                            id: "game",
                            label: "Armor",
                            defaultValue: "x2",
                            choices: [
                                Choice(value: "x2", label: "Mega Man X2"),
                                Choice(value: "x3", label: "Mega Man X3"),
                            ]
                        )
                    ],
                    resources: [
                        Resource(featureID: "armor", id: "x2-rom", label: "Mega Man X2 ROM", sharedKey: "megaman-x.source.x2"),
                        Resource(featureID: "armor", id: "x3-rom", label: "Mega Man X3 ROM", sharedKey: "megaman-x.source.x3"),
                    ]
                ),
                Feature(
                    packageID: "megaman-x.mode.boss-rush",
                    id: "boss-rush",
                    name: "Boss Rush",
                    description: "Endless fights against two Mavericks, solo or co-op, from the title menu.",
                    group: "Modes",
                    defaultEnabled: false
                ),
                Feature(
                    packageID: "megaman-x.enhancement.widescreen",
                    id: "widescreen",
                    name: "Adaptive Widescreen",
                    description: "Expanded gameplay view with 16:9, 21:9, or 32:9 aspect.",
                    group: "Enhancements",
                    defaultEnabled: false
                ),
                Feature(
                    packageID: "megaman-x.enhancement.password-save",
                    id: "password-save",
                    name: "Password Saves (SRAM)",
                    description: "Remembers the last generated password in mmx-password.srm.",
                    group: "Enhancements",
                    defaultEnabled: true
                ),
                Feature(
                    packageID: "megaman-x.enhancement.msu1",
                    id: "msu1",
                    name: "MSU-1 Audio",
                    description: "Play custom CD-quality soundtrack packs.",
                    group: "Enhancements",
                    defaultEnabled: false
                ),
            ]
        // The PlayStation ports list their mods in their own menu.
        case .x4, .x5, .x6:
            return []
        case .x2, .x3:
            let prefix = game == .x2 ? "megaman-x2" : "megaman-x3"
            return [
                Feature(
                    packageID: "\(prefix).enhancement.widescreen",
                    id: "widescreen",
                    name: "Adaptive Widescreen",
                    description: "Expanded gameplay view with 16:9, 21:9, or 32:9 aspect.",
                    group: "Enhancements",
                    defaultEnabled: false
                ),
                Feature(
                    packageID: "\(prefix).enhancement.password-save",
                    id: "password-save",
                    name: "Password Saves (SRAM)",
                    description: "Remembers the last generated password automatically.",
                    group: "Enhancements",
                    defaultEnabled: true
                ),
            ]
        }
    }

    // MARK: - Exclusivity & Donor Requirements

    /// Updates `selections` for `feature`, turning off any other feature that claims a conflicting
    /// `[[plugin]]` ID when `enabled` is true. Returns the features that were turned off.
    @discardableResult
    public static func toggling(
        _ feature: Feature,
        enabled: Bool,
        in catalog: [Feature],
        selections: inout [FeatureKey: FeatureState]
    ) -> [Feature] {
        var current = selections[feature.key] ?? FeatureState(enabled: feature.defaultEnabled)
        current.enabled = enabled
        for option in feature.options where current.values[option.id] == nil && !option.defaultValue.isEmpty {
            current.values[option.id] = option.defaultValue
        }
        selections[feature.key] = current

        guard enabled, !feature.pluginIDs.isEmpty else { return [] }
        let claimed = Set(feature.pluginIDs)
        var disabled: [Feature] = []
        for other in catalog where other.key != feature.key {
            guard !claimed.isDisjoint(with: other.pluginIDs) else { continue }
            let otherEnabled = selections[other.key]?.enabled ?? other.defaultEnabled
            if otherEnabled {
                var state = selections[other.key] ?? FeatureState(enabled: false)
                state.enabled = false
                selections[other.key] = state
                disabled.append(other)
            }
        }
        return disabled
    }

    /// `selections` without option values the catalog no longer has, so the option shows its default again
    /// ("modern" Zero was removed in Mega Man X 2.4.19).
    public static func droppingRemovedChoices(
        from selections: [FeatureKey: FeatureState],
        catalog: [Feature]
    ) -> [FeatureKey: FeatureState] {
        var result = selections
        for feature in catalog {
            for option in feature.options where !option.choices.isEmpty {
                if let value = result[feature.key]?.values[option.id], !option.choices.contains(where: { $0.value == value }) {
                    result[feature.key]?.values[option.id] = nil
                }
            }
        }
        return result
    }

    /// Returns any donor games (`Game.x2` / `Game.x3`) needed by `feature` that are not in `verifiedGames`.
    /// Takes the currently selected option values into account (e.g. `X1 Zero` needs no X3 ROM;
    /// `X2 / X3 Armor` only needs the selected donor game).
    public static func missingDonorGames(
        for feature: Feature,
        values: [String: String] = [:],
        verifiedGames: Set<Game>
    ) -> [Game] {
        var needed: [Game] = []
        let behavior = values["behavior"] ?? feature.options.first(where: { $0.id == "behavior" })?.defaultValue
        let armorDonor = values["game"] ?? feature.options.first(where: { $0.id == "game" })?.defaultValue

        for resource in feature.resources {
            guard let sharedKey = resource.sharedKey else { continue }
            if sharedKey == "megaman-x.source.x3", behavior == "x1" {
                continue
            }
            if feature.packageID == "megaman-x.armor" {
                if sharedKey == "megaman-x.source.x2", armorDonor != "x2" { continue }
                if sharedKey == "megaman-x.source.x3", armorDonor != "x3" { continue }
            }
            if let donor = Game.allCases.first(where: { $0.sharedResourceKey == sharedKey }),
               !verifiedGames.contains(donor),
               !needed.contains(donor) {
                needed.append(donor)
            }
        }
        return needed
    }

    // MARK: - Manifest Parsing (`manifest.toml`)

    /// Parses a single `recomp-mod-core` `manifest.toml` into `Feature` descriptors.
    public static func parseManifest(_ text: String) -> [Feature] {
        enum Section { case root, feature, option, choice, resource, plugin, other }

        var packageID = ""
        var packageVersion = "0.0.1"
        var section: Section = .root

        var features: [Feature] = []
        var options: [Option] = []
        var resources: [Resource] = []
        var plugins: [(featureID: String, pluginID: String)] = []

        var curFeature: Feature?
        var curOption: Option?
        var curChoiceValue = ""
        var curChoiceLabel = ""
        var curResource: Resource?
        var curPluginFeature = ""
        var curPluginID = ""

        func flushSection() {
            switch section {
            case .feature:
                if let f = curFeature, !f.id.isEmpty { features.append(f) }
                curFeature = nil
            case .option:
                if let o = curOption, !o.id.isEmpty { options.append(o) }
                curOption = nil
            case .choice:
                if !curChoiceValue.isEmpty, var o = curOption {
                    o.choices.append(Choice(value: curChoiceValue, label: curChoiceLabel.isEmpty ? curChoiceValue : curChoiceLabel))
                    curOption = o
                }
                curChoiceValue = ""
                curChoiceLabel = ""
            case .resource:
                if let r = curResource, !r.id.isEmpty { resources.append(r) }
                curResource = nil
            case .plugin:
                if !curPluginFeature.isEmpty, !curPluginID.isEmpty {
                    plugins.append((curPluginFeature, curPluginID))
                }
                curPluginFeature = ""
                curPluginID = ""
            case .root, .other:
                break
            }
        }

        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = stripComment(String(rawLine)).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }

            if line.hasPrefix("[[") && line.hasSuffix("]]") {
                let name = String(line.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                if name == "option.choice" {
                    if section == .choice { flushSection() }
                    section = .choice
                    curChoiceValue = ""
                    curChoiceLabel = ""
                    continue
                }
                if section == .choice {
                    flushSection()
                    section = .option
                }
                flushSection()
                switch name {
                case "feature":
                    section = .feature
                    curFeature = Feature(packageID: packageID, packageVersion: packageVersion, id: "", name: "")
                case "option":
                    section = .option
                    curOption = Option(featureID: "", id: "", label: "")
                case "resource":
                    section = .resource
                    curResource = Resource(featureID: "", id: "", label: "")
                case "plugin":
                    section = .plugin
                    curPluginFeature = ""
                    curPluginID = ""
                default:
                    section = .other
                }
                continue
            }

            if line.hasPrefix("[") && line.hasSuffix("]") {
                if section == .choice {
                    flushSection()
                    section = .option
                }
                flushSection()
                section = .other
                continue
            }

            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let rawValue = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)

            switch section {
            case .root:
                if key == "id", let v = parseTOMLString(rawValue) { packageID = v }
                else if key == "version", let v = parseTOMLString(rawValue) { packageVersion = v }
            case .feature:
                if key == "id", let v = parseTOMLString(rawValue) { curFeature?.id = v }
                else if key == "name", let v = parseTOMLString(rawValue) { curFeature?.name = v }
                else if key == "description", let v = parseTOMLString(rawValue) { curFeature?.description = v }
                else if key == "group", let v = parseTOMLString(rawValue) { curFeature?.group = v }
                else if key == "default_enabled", let b = parseTOMLBool(rawValue) { curFeature?.defaultEnabled = b }
            case .option:
                if key == "feature", let v = parseTOMLString(rawValue) { curOption?.featureID = v }
                else if key == "id", let v = parseTOMLString(rawValue) { curOption?.id = v }
                else if key == "label", let v = parseTOMLString(rawValue) { curOption?.label = v }
                else if key == "description", let v = parseTOMLString(rawValue) { curOption?.description = v }
                else if key == "type", let v = parseTOMLString(rawValue) { curOption?.type = v }
                else if key == "default", let v = parseTOMLString(rawValue) { curOption?.defaultValue = v }
            case .choice:
                if key == "value", let v = parseTOMLString(rawValue) { curChoiceValue = v }
                else if key == "label", let v = parseTOMLString(rawValue) { curChoiceLabel = v }
            case .resource:
                if key == "feature", let v = parseTOMLString(rawValue) { curResource?.featureID = v }
                else if key == "id", let v = parseTOMLString(rawValue) { curResource?.id = v }
                else if key == "label", let v = parseTOMLString(rawValue) { curResource?.label = v }
                else if key == "description", let v = parseTOMLString(rawValue) { curResource?.description = v }
                else if key == "shared_key", let v = parseTOMLString(rawValue) { curResource?.sharedKey = v }
                else if key == "required", let b = parseTOMLBool(rawValue) { curResource?.required = b }
            case .plugin:
                if key == "feature", let v = parseTOMLString(rawValue) { curPluginFeature = v }
                else if key == "id", let v = parseTOMLString(rawValue) { curPluginID = v }
            case .other:
                break
            }
        }

        if section == .choice {
            flushSection()
            section = .option
        }
        flushSection()

        for index in features.indices {
            let fid = features[index].id
            features[index].packageID = packageID
            features[index].packageVersion = packageVersion
            features[index].options = options.filter { $0.featureID == fid }
            features[index].resources = resources.filter { $0.featureID == fid }
            features[index].pluginIDs = plugins.filter { $0.featureID == fid }.map(\.pluginID)
        }
        return features
    }

    // MARK: - State Persistence (`state.toml`)

    /// Reads `[[feature]]` and `[feature.values]` selections from `state.toml`.
    public static func readState(from url: URL) -> [FeatureKey: FeatureState] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        return readState(from: text)
    }

    /// Parses `[[feature]]` and `[feature.values]` selections from TOML `text`.
    public static func readState(from text: String) -> [FeatureKey: FeatureState] {
        enum Section { case other, feature, values }
        var section: Section = .other
        var curPkg = ""
        var curFeat = ""
        var result: [FeatureKey: FeatureState] = [:]

        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let line = stripComment(String(rawLine)).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line == "[[feature]]" {
                section = .feature
                curPkg = ""
                curFeat = ""
                continue
            }
            if line == "[feature.values]" {
                section = .values
                continue
            }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                section = .other
                continue
            }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            let rawValue = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)

            switch section {
            case .feature:
                if key == "package_id", let v = parseTOMLString(rawValue) { curPkg = v }
                else if key == "id", let v = parseTOMLString(rawValue) { curFeat = v }
                else if key == "enabled", let b = parseTOMLBool(rawValue), !curPkg.isEmpty, !curFeat.isEmpty {
                    let fk = FeatureKey(packageID: curPkg, featureID: curFeat)
                    var state = result[fk] ?? FeatureState(enabled: b)
                    state.enabled = b
                    result[fk] = state
                }
            case .values:
                if !curPkg.isEmpty, !curFeat.isEmpty, let v = parseTOMLString(rawValue) {
                    let fk = FeatureKey(packageID: curPkg, featureID: curFeat)
                    var state = result[fk] ?? FeatureState(enabled: false)
                    state.values[key] = v
                    result[fk] = state
                }
            case .other:
                break
            }
        }
        return result
    }

    /// Writes `[[package]]`, `[[feature]]`, and `[feature.values]` blocks to `state.toml`,
    /// preserving all `[[shared_resource]]` and `[[resource]]` blocks verbatim.
    public static func writeState(
        _ selections: [FeatureKey: FeatureState],
        catalog: [Feature],
        to url: URL
    ) throws {
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let updated = updatingState(selections, catalog: catalog, in: existing)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(updated.utf8).write(to: url, options: .atomic)
    }

    /// Pure string helper returning updated `state.toml` preserving `[[shared_resource]]` and `[[resource]]`.
    public static func updatingState(
        _ selections: [FeatureKey: FeatureState],
        catalog: [Feature],
        in text: String
    ) -> String {
        // Keep everything that is NOT [[package]], [[feature]], or [feature.values].
        let preserved = strippingFeatureBlocks(from: text)

        var out: [String] = []
        var seenPackages = Set<String>()
        var packageVersions: [String: String] = [:]
        for feature in catalog {
            packageVersions[feature.packageID] = feature.packageVersion
        }

        let sortedKeys = selections.keys.sorted {
            ($0.packageID, $0.featureID) < ($1.packageID, $1.featureID)
        }

        for key in sortedKeys {
            if seenPackages.insert(key.packageID).inserted {
                let version = packageVersions[key.packageID] ?? "0.0.1"
                out.append("[[package]]")
                out.append("id = \"\(escapeTOML(key.packageID))\"")
                out.append("version = \"\(escapeTOML(version))\"")
                out.append("")
            }
        }

        for key in sortedKeys {
            guard let state = selections[key] else { continue }
            out.append("[[feature]]")
            out.append("package_id = \"\(escapeTOML(key.packageID))\"")
            out.append("id = \"\(escapeTOML(key.featureID))\"")
            out.append("enabled = \(state.enabled ? "true" : "false")")
            if !state.values.isEmpty {
                out.append("")
                out.append("[feature.values]")
                for optKey in state.values.keys.sorted() {
                    if let val = state.values[optKey] {
                        out.append("\(optKey) = \"\(escapeTOML(val))\"")
                    }
                }
            }
            out.append("")
        }

        let trimmedPreserved = preserved.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedPreserved.isEmpty {
            out.append(trimmedPreserved)
            out.append("")
        }

        return out.joined(separator: "\n")
    }

    // MARK: - TOML Helpers

    private static func strippingFeatureBlocks(from text: String) -> String {
        var kept: [String] = []
        var skipping = false
        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            let str = String(rawLine)
            let trimmed = stripComment(str).trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("[") && trimmed.hasSuffix("]") {
                skipping = (trimmed == "[[package]]" || trimmed == "[[feature]]" || trimmed == "[feature.values]")
            }
            if !skipping {
                kept.append(str)
            }
        }
        return kept.joined(separator: "\n")
    }

    private static func stripComment(_ line: String) -> String {
        var inBasic = false
        var inLiteral = false
        var escaped = false
        for idx in line.indices {
            let ch = line[idx]
            if inBasic {
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inBasic = false }
            } else if inLiteral {
                if ch == "'" { inLiteral = false }
            } else {
                if ch == "\"" { inBasic = true }
                else if ch == "'" { inLiteral = true }
                else if ch == "#" { return String(line[..<idx]) }
            }
        }
        return line
    }

    private static func parseTOMLString(_ raw: String) -> String? {
        if raw.hasPrefix("\"") && raw.hasSuffix("\"") && raw.count >= 2 {
            let inner = raw.dropFirst().dropLast()
            var out = ""
            var esc = false
            for ch in inner {
                if esc {
                    switch ch {
                    case "n": out.append("\n")
                    case "r": out.append("\r")
                    case "t": out.append("\t")
                    case "\\": out.append("\\")
                    case "\"": out.append("\"")
                    default: out.append(ch)
                    }
                    esc = false
                } else if ch == "\\" {
                    esc = true
                } else {
                    out.append(ch)
                }
            }
            return out
        }
        if raw.hasPrefix("'") && raw.hasSuffix("'") && raw.count >= 2 {
            return String(raw.dropFirst().dropLast())
        }
        return nil
    }

    private static func parseTOMLBool(_ raw: String) -> Bool? {
        switch raw {
        case "true": true
        case "false": false
        default: nil
        }
    }

    private static func escapeTOML(_ value: String) -> String {
        var out = ""
        for ch in value {
            switch ch {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default: out.append(ch)
            }
        }
        return out
    }
}
