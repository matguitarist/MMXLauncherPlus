import AppKit
import AppTestKit
import ArchiveKit
import Foundation
import LogKit
import MMXLauncherPlusKit
import ProcessKit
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

            await checkROMVerificationAndCrossGameSlots(model: model)
            checkBuildTools()
            checkBuildRecipeAndLinks()
            await checkLiveX1Build()
        }
    }

    private static func checkBuildRecipeAndLinks() {
        let x1 = BuildRecipe.current(for: .x1)
        check("BuildRecipe.current(for: .x1) pins MegaManXSNESRecomp d12988c9",
              x1?.commit.hasPrefix("d12988c9") == true
                  && x1?.snesrecompCommit.hasPrefix("af3c3453") == true
                  && x1?.recompUICommit.hasPrefix("5faf8cdd") == true)
        check("BuildRecipe.current(for: .x2/.x3) is nil in M1",
              BuildRecipe.current(for: .x2) == nil && BuildRecipe.current(for: .x3) == nil)
    }

    private static func checkLiveX1Build() async {
        let env = ProcessInfo.processInfo.environment
        guard let romPath = env["MMX_X1_ROM_PATH"], !romPath.isEmpty else {
            skip("live Mega Man X build: set MMX_X1_ROM_PATH and APP_SELFTEST_BUILD=1")
            return
        }

        let verified: ROMCheck.VerifiedROM
        do {
            verified = try await ROMCheck.verify(url: URL(fileURLWithPath: romPath), expectedGame: .x1)
            check("MMX_X1_ROM_PATH verifies as Mega Man X (USA) (Rev 1)", verified.game == .x1)
        } catch {
            check("MMX_X1_ROM_PATH verifies as Mega Man X (USA) (Rev 1)", false, "\(error)")
            return
        }

        guard env["APP_SELFTEST_BUILD"] == "1" else {
            skip("live Mega Man X build: set APP_SELFTEST_BUILD=1")
            return
        }

        let fm = FileManager.default
        let buildRoot = URL(fileURLWithPath: "/tmp/MMXLauncherPlus-self-build-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: buildRoot) }

        do {
            try fm.createDirectory(at: buildRoot, withIntermediateDirectories: true)
            let toolsRoot = buildRoot.appending(path: "Tools", directoryHint: .isDirectory)
            let startedAt = ContinuousClock.now
            let tools = try await BuildTools.prepare(in: toolsRoot) { line in
                print("[SelfTest/Tools] \(line)")
            }
            let builder = GameBuilder(recipe: .x1, buildRoot: buildRoot, tools: tools)
            let built = try await builder.build(
                rom: GameBuilder.ROMInput(url: verified.url, kind: verified.kind, member: verified.member),
                progress: GameBuilder.Progress(
                    step: { step in print("[SelfTest/Step] \(step)") },
                    compiled: { done, total in
                        if done == total || done % 50 == 0 {
                            print("[SelfTest/Compile] \(done)/\(total)")
                        }
                    },
                    line: { _ in }
                )
            )
            let elapsed = ContinuousClock.now - startedAt

            let execExists = fm.isExecutableFile(atPath: built.executable.path)
            check("MegaManXSNESRecomp executable was built",
                  execExists && built.executable.lastPathComponent == "MegaManXSNESRecomp",
                  built.executable.path)

            var archOK = false
            do {
                try GameBuilder.checkArchitecture(binary: built.executable)
                archOK = true
            } catch {
                archOK = false
            }
            check("MegaManXSNESRecomp targets arm64", archOK)

            let otool = try? Shell.runSync("/usr/bin/otool", ["-L", built.executable.path], options: Shell.Options(timeout: .seconds(20)))
            let otoolText = otool?.text ?? ""
            var linksOK = false
            do {
                try GameBuilder.checkLinks(binary: built.executable)
                linksOK = true
            } catch {
                linksOK = false
            }
            check("MegaManXSNESRecomp has zero /opt/homebrew or /usr/local links", linksOK, otoolText)

            let workLeftovers = (try? fm.contentsOfDirectory(atPath: buildRoot.appending(path: "Work").path)) ?? []
            let romLeftovers = (try? fm.contentsOfDirectory(atPath: builder.temporaryROMRoot.path)) ?? []
            check("build cleans up Work/ and RunROM/ after completion",
                  workLeftovers.isEmpty && romLeftovers.isEmpty,
                  "Work=\(workLeftovers.count) RunROM=\(romLeftovers.count)")

            print("[SelfTest/LiveBuild] completed in \(elapsed)\n\(otoolText.trimmingCharacters(in: .whitespacesAndNewlines))")
        } catch {
            check("live Mega Man X build succeeded", false, "\(error)")
        }
    }

    private static func checkBuildTools() {
        let fm = FileManager.default
        let toolsRoot = URL(fileURLWithPath: "/tmp/MMXLauncherPlus-self-tools-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: toolsRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: toolsRoot) }

        let status = BuildTools.checkStatus(in: toolsRoot)
        check("BuildTools.checkStatus reports missing isolated tools in clean /tmp folder",
              !status.hasCMake && !status.hasNinja && !status.hasPython && !status.isReady)

        let cmakeArgs = BuildTools.cmakeBaseArguments()
        check("BuildTools.cmakeBaseArguments isolates prefix paths and sets arm64",
              cmakeArgs.contains("-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local")
                  && cmakeArgs.contains("-DCMAKE_OSX_ARCHITECTURES=arm64"))
    }

    private static func checkROMVerificationAndCrossGameSlots(model: AppModel) async {
        let fm = FileManager.default
        let folder = URL(fileURLWithPath: "/tmp/MMXLauncherPlus-self-roms-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: folder)
            try? model.context.delete(model: RomSource.self)
            try? model.context.save()
            model.welcomeStates.removeAll()
            model.crossGameNotice = nil
        }

        // Invalid ROM file refusal
        let invalidURL = folder.appending(path: "NotAROM.sfc")
        try? Data(repeating: 0, count: 256 * 1024).write(to: invalidURL)
        model.sidebar = .x1
        await model.choose(invalidURL, on: .x1)
        check("invalid ROM is refused with notROM",
              model.welcomeState(for: .x1) == .failed(.notROM, invalidURL.lastPathComponent),
              "\(model.welcomeState(for: .x1))")
        check("refused ROM is not saved to SwiftData", model.rom(for: .x1) == nil)
        try? await Task.sleep(for: .milliseconds(200))
        check("ROM refusal is logged",
              model.log.entries.contains { $0.source == "ROM" && $0.level == .warning })

        // Synthetic unheadered vs 512-byte SMC headered ROM verification & .zip archive reading
        let x1Data = syntheticLoROM(title: "MEGAMAN X", country: 1, version: 1, fill: 0x11)
        let x1Headered = Data(repeating: 0xAA, count: 512) + x1Data
        let x2Data = syntheticLoROM(title: "MEGAMAN X2", country: 1, version: 0, fill: 0x22)
        let expectedHashes: [Game: String] = [
            .x1: ROMCheck.sha256(of: x1Data),
            .x2: ROMCheck.sha256(of: x2Data),
        ]

        let headerlessResult = try? ROMCheck.verify(data: x1Data, expectedGame: .x1, expectedHashes: expectedHashes)
        let headeredResult = try? ROMCheck.verify(data: x1Headered, expectedGame: .x1, expectedHashes: expectedHashes)
        check("headerless and 512-byte headered ROMs produce matching SHA-256 and CRC32",
              headerlessResult?.hasCopierHeader == false
                  && headeredResult?.hasCopierHeader == true
                  && headerlessResult?.sha256 == headeredResult?.sha256
                  && headerlessResult?.crc32 == headeredResult?.crc32)

        let smcURL = folder.appending(path: "mmx.smc")
        let zipURL = folder.appending(path: "mmx2.zip")
        try? x1Headered.write(to: smcURL)
        let x2SfcURL = folder.appending(path: "mmx2.sfc")
        try? x2Data.write(to: x2SfcURL)
        _ = try? await Zip.pack(files: [x2SfcURL], to: zipURL)

        let verifiedSMC = try? await ROMCheck.verify(url: smcURL, expectedGame: .x1, expectedHashes: expectedHashes)
        let verifiedZip = try? await ROMCheck.verify(url: zipURL, expectedGame: .x1, expectedHashes: expectedHashes)
        check("zip archive ROM is verified in memory with cross-game detection",
              verifiedSMC?.game == .x1 && verifiedSMC?.hasCopierHeader == true
                  && verifiedZip?.game == .x2 && verifiedZip?.kind == .zip && verifiedZip?.member == "mmx2.sfc")

        // Cross-game RomSource persistence on X1's page
        if let verifiedSMC, let verifiedZip {
            model.saveVerifiedROM(verifiedSMC, droppedOn: .x1)
            model.saveVerifiedROM(verifiedZip, droppedOn: .x1)
            check("dropping X2 ROM on X1 page stores X2 without overwriting X1",
                  model.rom(for: .x1)?.sha256 == verifiedSMC.sha256
                      && model.rom(for: .x1)?.hasCopierHeader == true
                      && model.rom(for: .x2)?.sha256 == verifiedZip.sha256
                      && model.rom(for: .x2)?.kind == .zip
                      && model.crossGameNotice?.savedGame == .x2
                      && model.crossGameNotice?.pageGame == .x1)

            model.saveVerifiedROM(verifiedSMC, droppedOn: .x3)
            check("dropping X1 ROM on X3 page updates X1 slot and preserves X2",
                  model.rom(for: .x1)?.sha256 == verifiedSMC.sha256
                      && model.rom(for: .x2)?.sha256 == verifiedZip.sha256
                      && model.crossGameNotice?.savedGame == .x1
                      && model.crossGameNotice?.pageGame == .x3)

            model.removeROM(for: .x2)
            check("removing X2 ROM leaves X1 ROM intact",
                  model.rom(for: .x2) == nil && model.rom(for: .x1)?.sha256 == verifiedSMC.sha256)
        } else {
            check("verified SMC and ZIP results produced", false)
        }
    }

    private static func syntheticLoROM(title: String, country: UInt8, version: UInt8, fill: UInt8) -> Data {
        var data = Data(repeating: fill, count: 256 * 1024)
        let padded = title.padding(toLength: 21, withPad: " ", startingAt: 0)
        for (idx, byte) in padded.utf8.prefix(21).enumerated() {
            data[0x7FC0 + idx] = byte
        }
        data[0x7FD9] = country
        data[0x7FDB] = version
        data[0x7FDC] = 0x34
        data[0x7FDD] = 0x12
        data[0x7FDE] = 0xCB
        data[0x7FDF] = 0xED
        return data
    }
}
