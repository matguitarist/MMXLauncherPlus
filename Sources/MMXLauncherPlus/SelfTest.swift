import AppKit
import AppTestKit
import Foundation
import LogKit
import MMXLauncherPlusKit
import SwiftData

extension SelfTest {
    static func runIfRequested(model: AppModel) {
        run {
            // Store location & /tmp guard
            check("Store.isOverridden is true", Store.isOverridden)
            check("the database file is in /tmp",
                  FileManager.default.fileExists(atPath: Store.url.path) && Store.url.path.hasPrefix("/tmp/"),
                  Store.url.path)
            let beforeProfiles = (try? model.context.fetchCount(FetchDescriptor<Profile>())) ?? -1
            check("the database opens empty", beforeProfiles == 0, "\(beforeProfiles) profiles")

            // Refusal checks via TestRun
            let refusedNoStore: Bool = {
                do {
                    _ = try TestRun.storeURL(env: [:], arguments: ["--selftest"])
                    return false
                } catch TestRun.Refusal.noTestStore {
                    return true
                } catch {
                    return false
                }
            }()
            check("TestRun refuses --selftest without APP_STORE", refusedNoStore)

            let refusedOutsideTmp: Bool = {
                do {
                    _ = try TestRun.storeURL(env: ["APP_STORE": "/Users/nobody/bad.store"], arguments: [])
                    return false
                } catch TestRun.Refusal.outsideTemporaryFolder("/Users/nobody/bad.store") {
                    return true
                } catch {
                    return false
                }
            }()
            check("TestRun refuses APP_STORE outside /tmp", refusedOutsideTmp)

            // SwiftData round-trip (Profile + RomSource)
            let profile = Profile(name: "Self-test X1", gameVersion: "0.1.0", game: .x1)
            let romURL = URL(fileURLWithPath: "/tmp/mmx.sfc")
            let rom = RomSource(game: .x1, url: romURL, kind: .file, sha256: Game.x1.expectedSHA256)
            model.context.insert(profile)
            model.context.insert(rom)
            try? model.context.save()
            check("a profile is saved and read back",
                  (try? model.context.fetch(FetchDescriptor<Profile>()))?.map(\.name) == ["Self-test X1"])
            check("a RomSource is saved and read back",
                  model.rom(for: .x1)?.sha256 == Game.x1.expectedSHA256)
            try? model.context.delete(model: Profile.self)
            try? model.context.delete(model: RomSource.self)
            try? model.context.save()

            // Log store write check
            let marker = "Self-test log marker \(UUID().uuidString)"
            model.log.post(.info, marker, source: "SelfTest")
            try? await Task.sleep(for: .milliseconds(200))
            check("the log receives a written line",
                  model.log.entries.contains { $0.source == "SelfTest" && $0.message == marker })

            // Kit metadata & SaveLayout.mmx
            check("Game.allCases lists X1, X2, X3", Game.allCases == [.x1, .x2, .x3])
            check("only X1 is playable in M1",
                  Game.x1.isPlayableInCurrentMilestone && !Game.x2.isPlayableInCurrentMilestone && !Game.x3.isPlayableInCurrentMilestone)
            check("donor shared resource keys match",
                  Game.x1.sharedResourceKey == nil && Game.x2.sharedResourceKey == "megaman-x.source.x2" && Game.x3.sharedResourceKey == "megaman-x.source.x3")
            check("SaveLayout.mmx keeps config.ini and mmx-password.srm",
                  SaveLayout.mmx.settings.contains("config.ini") && SaveLayout.mmx.settings.contains("mmx-password.srm"))

            // About credits
            let about = AboutCredits.make(versions: [.x1: "0.1.0"])
            var links = Set<URL>()
            about.enumerateAttribute(.link, in: NSRange(location: 0, length: about.length)) { value, _, _ in
                if let url = value as? URL { links.insert(url) }
            }
            check("About links to upstream projects and PolyForm license",
                  links == Set([Credits.megaManXRecomp, Credits.snesrecomp, Credits.upstreamLicenseURL, Credits.upstreamPermissionsURL]),
                  "\(links)")
            check("About credits mention mstan, RetroPortingToolKit, RaphaelAzev, and Project Zero",
                  about.string.contains(Credits.recompAuthor)
                      && about.string.contains(Credits.engineGroup)
                      && about.string.contains(Credits.saberZeroAuthor)
                      && about.string.contains(Credits.projectZeroName),
                  about.string)
        }
    }
}
