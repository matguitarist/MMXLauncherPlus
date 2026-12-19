import AppKit
import MMXLauncherPlusKit
import SwiftUI

extension AppModel {
    static let showsArtKey = "showsGameArt"
    static let artFolderKey = "gameArtFolder"

    var artRoots: [URL] {
        if Store.isOverridden { return [DataFolder.url.appending(path: "SeedArt/snes", directoryHint: .isDirectory)] }
        return (artFolder.map { [$0] } ?? []) + GameArt.standardRoots()
    }

    func refreshArt() {
        guard showsArt else { gameArt = [:]; return }
        let roots = artRoots
        let romFiles = Dictionary(uniqueKeysWithValues: Game.allCases.map { ($0, rom(for: $0)?.url.lastPathComponent) })
        Task {
            let found = await Task.detached(priority: .utility) {
                Dictionary(uniqueKeysWithValues: Game.allCases.map { ($0, GameArt.find(for: $0, romFile: romFiles[$0] ?? nil, in: roots)) })
            }.value
            gameArt = found
            for (game, art) in found where !art.isEmpty {
                let count = [art.backdrop, art.logo, art.box, art.manual].compactMap { $0 }.count
                log.post(.debug, "Art for \(game.displayName): \(count) files", source: "Art")
            }
        }
    }
}

@MainActor final class ArtCache {
    static let shared = ArtCache()
    private var images: [String: CGImage] = [:]

    func image(_ url: URL, maxPixels: Int) async -> CGImage? {
        let key = "\(maxPixels)|\(url.path)"
        if let image = images[key] { return image }
        let image = await Task.detached(priority: .utility) { GameArt.image(at: url, maxPixels: maxPixels) }.value
        if images.count > 40 { images.removeAll() }
        images[key] = image
        return image
    }
}

struct ArtImage: View {
    let url: URL
    let maxPixels: Int
    var contentMode: ContentMode = .fit
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: contentMode)
            } else {
                Color.clear
            }
        }
        .task(id: url) { image = await ArtCache.shared.image(url, maxPixels: maxPixels) }
    }
}

struct ArtBackdrop: View {
    let url: URL

    var body: some View {
        Color.clear
            .overlay { ArtImage(url: url, maxPixels: 1600, contentMode: .fill).opacity(0.45) }
            .overlay {
                LinearGradient(
                    colors: [Color(nsColor: .windowBackgroundColor).opacity(0.35), Color(nsColor: .windowBackgroundColor)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

struct GameArtSection: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false

    var body: some View {
        @Bindable var model = model
        Section {
            Toggle("Show my game art", isOn: $model.showsArt)
            LabeledContent("Folder") {
                HStack {
                    Text(verbatim: model.artFolder.map { $0.path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~") }
                         ?? String(localized: "Found automatically"))
                        .truncationMode(.middle)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                    Button("Choose…") { choosing = true }
                    if model.artFolder != nil {
                        Button("Automatic") { model.artFolder = nil }
                    }
                }
            }
            .disabled(!model.showsArt)
        } header: {
            Text("Game Art")
        } footer: {
            Text("Box art, logos, fan art, and manuals from your emulation front-end’s SNES and PlayStation media folders, such as ~/Emulation/Media/snes or ES-DE. They are read in place and never copied.")
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.artFolder = url }
        }
    }
}
