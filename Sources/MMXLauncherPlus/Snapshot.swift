import AppKit
import AppTestKit
import MMXLauncherPlusKit
import SwiftData
import SwiftUI

enum Snapshot {
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        guard let run = SnapshotRun.requested(layoutData: { GridProbes.shared.layoutData(window: $0) }) else { return }
        Task {
            await run.start()
            await run.shootPages(SidebarItem.allCases.map(\.rawValue)) {
                model.sidebar = SidebarItem(rawValue: $0)!
            }

            // S-002 ROM verification states
            await run.shoot(
                "welcome-error",
                in: "states",
                settle: .seconds(0.8),
                show: {
                    model.sidebar = .x1
                    model.crossGameNotice = nil
                    model.welcomeStates[.x1] = .failed(
                        .wrongRevisionOrPatched(
                            game: .x1,
                            title: "MEGAMAN X",
                            sha256: "e41f821b00000000000000000000000000000000000000000000000000000000",
                            crc32: 0x12345678,
                            reason: .otherRevision
                        ),
                        "Mega Man X (USA).sfc"
                    )
                },
                hide: {
                    model.welcomeStates[.x1] = model.rom(for: .x1) != nil ? .ready : .empty
                }
            )

            await run.shoot(
                "welcome-cross-game",
                in: "states",
                settle: .seconds(0.8),
                show: {
                    model.sidebar = .x1
                    model.crossGameNotice = CrossGameNotice(
                        savedGame: .x2,
                        pageGame: .x1,
                        fileName: "Mega Man X2 (USA).zip"
                    )
                },
                hide: {
                    model.crossGameNotice = nil
                }
            )

            await run.shoot(
                "welcome-x1-verified",
                in: "states",
                settle: .seconds(0.8),
                show: {
                    model.sidebar = .x1
                    model.crossGameNotice = nil
                    if model.rom(for: .x1) == nil {
                        model.context.insert(
                            RomSource(
                                game: .x1,
                                url: URL(fileURLWithPath: "/Users/Shared/ROMs/Mega Man X (USA) (Rev 1).sfc"),
                                kind: .file,
                                sha256: Game.x1.expectedSHA256,
                                crc32: Game.x1.expectedCRC32,
                                hasCopierHeader: false
                            )
                        )
                        try? model.context.save()
                    }
                    model.welcomeStates[.x1] = .ready
                },
                hide: {
                    for old in (try? model.context.fetch(FetchDescriptor<RomSource>())) ?? [] where old.game == .x1 {
                        model.context.delete(old)
                    }
                    try? model.context.save()
                    model.welcomeStates[.x1] = .empty
                }
            )

            if run.wants("settings") {
                await run.shootSettings(
                    tabs: SettingsTab.allCases.map(\.rawValue),
                    open: { openSettings() },
                    select: { model.settingsTab = SettingsTab(rawValue: $0)! }
                )
            }
            run.finish()
        }
    }
}
