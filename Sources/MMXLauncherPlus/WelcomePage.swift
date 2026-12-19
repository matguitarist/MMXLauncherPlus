import MMXLauncherPlusKit
import SwiftUI
import UniformTypeIdentifiers

struct WelcomePage: View {
    @Environment(AppModel.self) private var model
    let game: Game

    static let romTypes: [UTType] = [
        UTType(filenameExtension: "sfc"),
        UTType(filenameExtension: "smc"),
        .zip,
        UTType(filenameExtension: "7z"),
    ].compactMap { $0 }
    static let discTypes: [UTType] = DiscCheck.extensions.sorted().compactMap { UTType(filenameExtension: $0) }

    var body: some View {
        @Bindable var model = model
        let state = model.welcomeState(for: game)
        let rom = model.rom(for: game)

        ScrollView {
            VStack(spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.lg) {
                    PageHeader(
                        symbol: game.isPlayableInCurrentMilestone ? "play.fill" : "opticaldisc",
                        title: game.displayName,
                        summary: game.romTitle
                    ) {
                        Tag(
                            text: statusLabel,
                            symbol: game.isPlayableInCurrentMilestone ? "checkmark.seal" : "puzzlepiece.extension",
                            style: game.isPlayableInCurrentMilestone ? Palette.accentText : nil
                        )
                        Tag(text: game.mapping.rawValue, symbol: "memorychip")
                        Tag(text: String(localized: "CRC32 \(game.expectedCRC32Hex)"), symbol: "number")
                    }
                    .gridProbe("game-header", area: "game-page", edge: "leading")

                    Divider()
                        .gridProbe("game-divider", area: "game-page", edge: "leading")

                    if let notice = model.crossGameNotice, notice.pageGame == game {
                        CrossGameNoticeBanner(notice: notice)
                            .gridProbe("game-notice", area: "game-page", edge: "leading")
                    }

                    if let rom, state == .ready {
                        VerifiedROMCard(game: game, rom: rom)
                            .gridProbe("game-verified", area: "game-page", edge: "leading")
                    } else {
                        dropZoneSection(state: state, existingROM: rom)
                            .gridProbe("game-drop", area: "game-page", edge: "leading")
                    }

                    if game == .x1 {
                        DonorROMStatusBar(
                            x2ROM: model.rom(for: .x2),
                            x3ROM: model.rom(for: .x3)
                        ) { target in
                            model.sidebar = SidebarItem(target)
                        }
                        .gridProbe("game-donor-pills", area: "game-page", edge: "leading")
                    }

                    if game.isPlayableInCurrentMilestone, model.forceWelcome, model.newestProfile(of: game) != nil {
                        HStack {
                            Button("Back to Play", systemImage: "arrow.left") {
                                model.forceWelcome = false
                            }
                            .buttonStyle(.borderless)
                            Spacer(minLength: 0)
                        }
                        .gridProbe("game-back-to-play", area: "game-page", edge: "leading")
                    }
                }
                .padding(Space.xl)
                .frame(width: 600)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.separator, lineWidth: 1))
                .gridArea("game-page")
            }
            .padding(Space.xl)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .navigationTitle(game.displayName)
        .onChange(of: announcement(for: state)) { _, text in
            AccessibilityNotification.Announcement(text).post()
        }
    }

    @ViewBuilder
    private func dropZoneSection(state: WelcomeState, existingROM: RomSource?) -> some View {
        VStack(spacing: Space.md) {
            RomDropZone(
                verdict: verdict(for: state),
                isChecking: isChecking(state),
                title: dropTitle(for: state),
                detail: dropDetail(for: state),
                detailHelp: existingROM?.url.path,
                accent: Palette.accent,
                cornerRadius: Radius.card,
                padding: Space.xxl,
                choose: { model.showChooser = true },
                drop: { url in Task { await model.choose(url, on: game) } },
                decorate: { AnyView($0.gridProbe("drop-content", area: "drop-zone")) }
            )
            .gridArea("drop-zone", inset: Space.xxl)

            HStack(spacing: Space.md) {
                Button(chooseButtonTitle(for: state)) {
                    model.showChooser = true
                }
                .controlSize(.large)
                .disabled(isChecking(state))

                if existingROM != nil, case .failed = state {
                    Button(game.isDisc ? String(localized: "Keep Current Disc") : String(localized: "Keep Current ROM")) {
                        model.dismissFailedCheck(for: game)
                    }
                    .buttonStyle(.borderless)
                }
            }

            Text(game.isDisc
                ? String(localized: "Expected: \(game.romTitle) (.chd, .cue with its .bin, or .bin). Your disc stays where it is. A CHD is also unpacked into the data folder, about 600 MB, so the game starts quickly.")
                : String(localized: "Expected: \(game.romTitle) (.sfc, .smc, .zip, or .7z). Your ROM stays where it is and is never copied permanently."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }

    private var statusLabel: String {
        if game.sharedResourceKey != nil {
            return String(localized: "Playable & X1 Donor ROM")
        }
        return String(localized: "Playable")
    }

    private func isChecking(_ state: WelcomeState) -> Bool {
        if case .checking = state { return true }
        return false
    }

    private func verdict(for state: WelcomeState) -> RomVerdict? {
        switch state {
        case .ready: .match
        case .failed(let problem, _): problem.recognizedGame != nil ? .wrongCopy : .wrongGame
        case .empty, .checking: nil
        }
    }

    private func dropTitle(for state: WelcomeState) -> String {
        switch state {
        case .empty:
            game.isDisc
                ? String(localized: "Drop your \(game.displayName) disc here, or choose it.")
                : String(localized: "Drop your \(game.displayName) ROM here, or choose it.")
        case .checking:
            game.isDisc ? String(localized: "Checking your disc… This can take half a minute.") : String(localized: "Checking your ROM…")
        case .failed(let problem, _):
            problem.message
        case .ready:
            game.isDisc ? String(localized: "Verified disc: \(game.romTitle)") : String(localized: "\(game.romTitle) verified")
        }
    }

    private func dropDetail(for state: WelcomeState) -> String? {
        switch state {
        case .empty:
            game.isDisc ? String(localized: ".chd, .cue with its .bin, or .bin") : String(localized: ".sfc, .smc, or a .zip or .7z holding one")
        case .checking(let name), .failed(_, let name):
            name
        case .ready:
            model.rom(for: game)?.name
        }
    }

    private func chooseButtonTitle(for state: WelcomeState) -> String {
        if case .failed = state {
            return String(localized: "Choose Another…")
        }
        return game.isDisc ? String(localized: "Choose Disc…") : String(localized: "Choose ROM…")
    }

    private func announcement(for state: WelcomeState) -> String {
        dropTitle(for: state)
    }
}

private struct VerifiedROMCard: View {
    @Environment(AppModel.self) private var model
    let game: Game
    let rom: RomSource
    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack(spacing: Space.sm) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.green)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(game.isDisc ? String(localized: "Verified disc: \(game.romTitle)") : String(localized: "\(game.romTitle) verified"))
                        .font(.headline)
                    Text(displayFileName)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: Space.sm)
                Tag(text: rom.kind.badgeLabel, symbol: game.isDisc ? "opticaldisc" : rom.kind == .file ? "doc" : "doc.zipper")
            }

            Text(rom.url.path)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)

            HStack(spacing: Space.sm) {
                Tag(text: formatLabel, symbol: game.isDisc ? "opticaldisc" : "doc.plaintext")
                Tag(text: String(localized: "SHA-256 \(rom.shortSHA256)"), symbol: "lock.shield")
            }

            HStack(alignment: .top, spacing: Space.sm) {
                Image(systemName: game.isPlayableInCurrentMilestone ? "hammer.fill" : "puzzlepiece.extension.fill")
                    .foregroundStyle(Palette.accentText)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(nextStepTitle)
                        .font(.subheadline.weight(.medium))
                    Text(nextStepSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(Space.md)
            .cardBackground(Radius.control)

            HStack(spacing: Space.md) {
                Button(game.isDisc ? String(localized: "Change Disc…") : String(localized: "Change ROM…")) {
                    model.showChooser = true
                }
                .controlSize(.regular)

                Button(game.isDisc ? String(localized: "Remove Disc") : String(localized: "Remove ROM"), role: .destructive) {
                    model.removeROM(for: game)
                }
                .controlSize(.regular)

                Spacer(minLength: 0)

                if BuildRecipe.current(for: game) != nil {
                    Button(String(localized: "Build \(game.displayName)")) {
                        model.startInstall(for: game)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(model.installTask != nil || model.isCheckingROM)
                }
            }
        }
        .padding(Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground(Radius.banner, highlighted: dropTargeted)
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: Radius.banner, style: .continuous)
                    .strokeBorder(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [8, 4]))
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first, !model.isCheckingROM else { return false }
            Task { await model.choose(url, on: game) }
            return true
        } isTargeted: { dropTargeted = $0 }
    }

    private var formatLabel: String {
        if game.isDisc {
            return rom.kind == .chd ? String(localized: "Unpacked for quick starts") : String(localized: "Played where it is")
        }
        return rom.hasCopierHeader
            ? String(localized: "512-byte SMC header stripped")
            : String(localized: "Unheadered SNES ROM")
    }

    private var displayFileName: String {
        rom.member.isEmpty ? rom.name : "\(rom.name) › \(rom.member)"
    }

    private var nextStepTitle: String {
        if let profile = model.newestProfile(of: game) {
            return String(localized: "Built \(profile.gameVersion)")
        }
        return game.isPlayableInCurrentMilestone
            ? (game.isDisc ? String(localized: "Disc ready to build") : String(localized: "Ready to build"))
            : String(localized: "Ready for X1 mods — playable in M2")
    }

    private var nextStepSubtitle: String {
        if model.newestProfile(of: game) != nil {
            return String(localized: "Your built profile is ready in Profiles. You can build another copy anytime.")
        }
        if game.isDisc {
            return String(localized: "Your disc stays where it is. Click Build \(game.displayName) to compile the native Apple Silicon port.")
        }
        if game.isPlayableInCurrentMilestone {
            if let key = game.sharedResourceKey {
                return String(localized: "Your ROM stays where it is. Click Build \(game.displayName) to compile the native Apple Silicon port (also wired for X1 mods as \(key)).")
            }
            return String(localized: "Your ROM stays where it is. Click Build \(game.displayName) to compile the native Apple Silicon port.")
        }
        return String(localized: "Wired for Mega Man X mods as \(game.sharedResourceKey ?? "").")
    }
}

private struct CrossGameNoticeBanner: View {
    @Environment(AppModel.self) private var model
    let notice: CrossGameNotice

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: "arrow.triangle.branch")
                .font(.title3)
                .foregroundStyle(Palette.accentText)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Space.xs) {
                Text(headline)
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Text(notice.fileName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: Space.sm)

            Button(String(localized: "Open \(notice.savedGame.shortName)")) {
                model.sidebar = SidebarItem(notice.savedGame)
            }
            .buttonStyle(.borderless)

            Button {
                model.crossGameNotice = nil
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Dismiss notice")
        }
        .padding(Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardBackground(Radius.banner, highlighted: true)
    }

    private var headline: String {
        if notice.savedGame.isDisc {
            return String(localized: "Saved your \(notice.savedGame.displayName) disc to its own page (\(notice.pageGame.displayName) unchanged).")
        }
        if notice.savedGame == .x1 {
            return String(localized: "Saved \(notice.savedGame.displayName) ROM to its slot (\(notice.pageGame.displayName) unchanged).")
        }
        return String(localized: "Saved \(notice.savedGame.displayName) ROM to its donor slot (\(notice.pageGame.displayName) unchanged).")
    }
}

struct DonorROMStatusBar: View {
    let x2ROM: RomSource?
    let x3ROM: RomSource?
    var centered: Bool = false
    let openGame: (Game) -> Void

    var body: some View {
        VStack(alignment: centered ? .center : .leading, spacing: Space.sm) {
            Text("Donor ROMs for X1 Mods")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: Space.sm) {
                DonorStatusPill(
                    game: .x2,
                    rom: x2ROM,
                    helpText: String(localized: "Used by X2 Weapons and X2 Armor mods in Mega Man X.")
                ) {
                    openGame(.x2)
                }

                DonorStatusPill(
                    game: .x3,
                    rom: x3ROM,
                    helpText: String(localized: "Used by Playable Zero, Saber Zero, Co-op, X3 Weapons, and X3 Armor mods in Mega Man X.")
                ) {
                    openGame(.x3)
                }

                if !centered {
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(Space.md)
        .frame(maxWidth: centered ? nil : .infinity, alignment: centered ? .center : .leading)
        .cardBackground(Radius.banner)
    }
}

private struct DonorStatusPill: View {
    let game: Game
    let rom: RomSource?
    let helpText: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label {
                Text(
                    rom != nil
                        ? String(localized: "\(game.shortName) ROM verified")
                        : String(localized: "\(game.shortName) ROM not yet added")
                )
            } icon: {
                Image(systemName: rom != nil ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(rom != nil ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(rom != nil ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.xs)
            .background(.quaternary.opacity(rom != nil ? 0.8 : 0.4), in: Capsule())
        }
        .buttonStyle(.plain)
        .help(helpText)
    }
}
