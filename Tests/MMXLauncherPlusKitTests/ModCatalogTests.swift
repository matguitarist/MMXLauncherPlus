import Foundation
import Testing
@testable import MMXLauncherPlusKit

@Suite("ModCatalog")
struct ModCatalogTests {
    @Test("Parses upstream manifest.toml with features, options, choices, resources, and plugins")
    func parseManifest() {
        let zeroManifest = """
        format_version = 1
        id = "megaman-x.character.zero"
        version = "0.0.1"
        name = "Add Zero"

        [[feature]]
        id = "zero"
        name = "Add Zero"
        description = "Switch between X and Zero."
        group = "Characters"
        default_enabled = false

        [[option]]
        feature = "zero"
        id = "behavior"
        label = "Zero behavior"
        type = "choice"
        default = "x3"
        [[option.choice]]
        value = "x3"
        label = "X3 Behavior"
        [[option.choice]]
        value = "saber"
        label = "Saber Zero"

        [[resource]]
        feature = "zero"
        id = "x3-rom"
        label = "Mega Man X3 ROM"
        shared_key = "megaman-x.source.x3"
        required = false

        [[plugin]]
        feature = "zero"
        id = "megaman-x.zero"
        """

        let features = ModCatalog.parseManifest(zeroManifest)
        #expect(features.count == 1)
        let zero = features[0]
        #expect(zero.packageID == "megaman-x.character.zero")
        #expect(zero.id == "zero")
        #expect(zero.group == "Characters")
        #expect(zero.options.count == 1)
        #expect(zero.options[0].choices.map(\.value) == ["x3", "saber"])
        #expect(zero.resources.first?.sharedKey == "megaman-x.source.x3")
        #expect(zero.pluginIDs == ["megaman-x.zero"])
    }

    @Test("Toggling mutually exclusive mods via shared [[plugin]] disables the conflicting feature")
    func mutualExclusivity() throws {
        let catalog = ModCatalog.builtIn(for: .x1)
        let zero = try #require(catalog.first { $0.packageID == "megaman-x.character.zero" })
        let coop = try #require(catalog.first { $0.packageID == "megaman-x.coop" })

        var selections: [ModCatalog.FeatureKey: ModCatalog.FeatureState] = [:]
        let turnedOff1 = ModCatalog.toggling(zero, enabled: true, in: catalog, selections: &selections)
        #expect(turnedOff1.isEmpty)
        #expect(selections[zero.key]?.enabled == true)

        let turnedOff2 = ModCatalog.toggling(coop, enabled: true, in: catalog, selections: &selections)
        #expect(turnedOff2.map(\.packageID) == ["megaman-x.character.zero"])
        #expect(selections[coop.key]?.enabled == true)
        #expect(selections[zero.key]?.enabled == false)
    }

    @Test("Missing donor ROM detection respects Zero behavior and Armor donor choice")
    func missingDonorGames() throws {
        let catalog = ModCatalog.builtIn(for: .x1)
        let zero = try #require(catalog.first { $0.packageID == "megaman-x.character.zero" })
        let armor = try #require(catalog.first { $0.packageID == "megaman-x.armor" })

        #expect(ModCatalog.missingDonorGames(for: zero, values: ["behavior": "saber"], verifiedGames: [.x1]) == [.x3])
        #expect(ModCatalog.missingDonorGames(for: zero, values: ["behavior": "x1"], verifiedGames: [.x1]).isEmpty)
        #expect(ModCatalog.missingDonorGames(for: zero, values: ["behavior": "saber"], verifiedGames: [.x1, .x3]).isEmpty)

        #expect(ModCatalog.missingDonorGames(for: armor, values: ["donor": "x2"], verifiedGames: [.x1]) == [.x2])
        #expect(ModCatalog.missingDonorGames(for: armor, values: ["donor": "x3"], verifiedGames: [.x1, .x2]) == [.x3])
    }

    @Test("Writing feature selections to state.toml preserves [[shared_resource]] entries")
    func stateRoundTripPreservesSharedResources() throws {
        let existing = """
        [[shared_resource]]
        key = "megaman-x.source.x3"
        path = "/Users/player/ROMs/mmx3.sfc"
        """
        let catalog = ModCatalog.builtIn(for: .x1)
        let zero = try #require(catalog.first { $0.packageID == "megaman-x.character.zero" })
        var selections: [ModCatalog.FeatureKey: ModCatalog.FeatureState] = [:]
        ModCatalog.toggling(zero, enabled: true, in: catalog, selections: &selections)
        selections[zero.key]?.values["behavior"] = "saber"

        let updated = ModCatalog.updatingState(selections, catalog: catalog, in: existing)
        #expect(ModState.sharedResources(in: updated)["megaman-x.source.x3"] == "/Users/player/ROMs/mmx3.sfc")

        let reloaded = ModCatalog.readState(from: updated)
        #expect(reloaded[zero.key]?.enabled == true)
        #expect(reloaded[zero.key]?.values["behavior"] == "saber")
    }

    @Test("A saved choice the new version removed goes back to the default")
    func removedChoice() throws {
        let catalog = ModCatalog.builtIn(for: .x1)
        let zero = try #require(catalog.first { $0.id == "zero" })
        let saved = [zero.key: ModCatalog.FeatureState(enabled: true, values: ["behavior": "modern", "start": "zero"])]
        let kept = ModCatalog.droppingRemovedChoices(from: saved, catalog: catalog)
        #expect(kept[zero.key] == ModCatalog.FeatureState(enabled: true, values: ["start": "zero"]))
    }
}
