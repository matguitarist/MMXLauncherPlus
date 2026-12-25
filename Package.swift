// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MMXLauncherPlus",
    platforms: [.macOS(.v26)],
    dependencies: [
        // Profile names and files, save backups, upstream updates, shared by my game launchers.
        .package(url: "https://github.com/matguitarist/LauncherKit", from: "0.10.0"),
        // Sparkle updates, the language picker and window behavior, shared by my Mac apps. Brings Sparkle.
        .package(url: "https://github.com/matguitarist/AppShellKit", from: "0.5.1"),
        // The Log page's viewer, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/LogKit", from: "0.8.0"),
        // Runs git, cmake, ninja, cargo, snesrecomp, and the games with output read safely.
        .package(url: "https://github.com/matguitarist/ProcessKit", from: "0.5.0"),
        // Save backups, problem report zips, and ROMs read out of a .zip or .7z.
        .package(url: "https://github.com/matguitarist/ArchiveKit", from: "0.4.0"),
        // Build tools (CMake, Ninja, standalone Python) downloaded and verified against SHA-256.
        .package(url: "https://github.com/matguitarist/DownloadKit", from: "0.5.0"),
        // Moving the data folder to another disk without losing a file.
        .package(url: "https://github.com/matguitarist/FileKit", from: "0.5.0"),
        // The self-test's lines and exit code, the snapshots and the /tmp guard.
        .package(url: "https://github.com/matguitarist/AppTestKit", from: "0.4.0"),
        // RetroAchievements sign-in and each game's achievements, shared with Attic.
        .package(url: "https://github.com/matguitarist/AchievementsKit", from: "0.3.0"),
        // Controllers, their buttons' names and icons, shared by my apps.
        .package(url: "https://github.com/matguitarist/ControllerKit", from: "0.9.0"),
        // Game art thumbnails decoded off the main thread, preferring HEIC.
        .package(url: "https://github.com/matguitarist/PictureKit", from: "0.5.0"),
    ],
    targets: [
        // Reads CHD disc images. See Vendor/README.md.
        .target(name: "Cchdr", path: "Vendor/libchdr", sources: ["unity.c"], publicHeadersPath: "include",
                cSettings: [.disableWarning("shorten-64-to-32")]),
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(
            name: "MMXLauncherPlusKit",
            dependencies: [
                "Cchdr",
                .product(name: "LauncherKit", package: "LauncherKit"),
                .product(name: "LogKit", package: "LogKit"),
                .product(name: "ProcessKit", package: "ProcessKit"),
                .product(name: "ArchiveKit", package: "ArchiveKit"),
                .product(name: "DownloadKit", package: "DownloadKit"),
                .product(name: "ControllerKit", package: "ControllerKit"),
                .product(name: "PictureKit", package: "PictureKit"),
            ]
        ),
        .executableTarget(
            name: "MMXLauncherPlus",
            dependencies: [
                "MMXLauncherPlusKit",
                .product(name: "AppShellDesign", package: "AppShellKit"),
                .product(name: "AppShellUpdates", package: "AppShellKit"),
                .product(name: "LauncherKitUI", package: "LauncherKit"),
                .product(name: "LogKitUI", package: "LogKit"),
                .product(name: "ProcessKit", package: "ProcessKit"),
                .product(name: "ArchiveKit", package: "ArchiveKit"),
                .product(name: "DownloadKit", package: "DownloadKit"),
                .product(name: "FileKit", package: "FileKit"),
                .product(name: "AppTestKit", package: "AppTestKit"),
                .product(name: "AchievementsKitUI", package: "AchievementsKit"),
                .product(name: "ControllerKitUI", package: "ControllerKit"),
            ],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)],
            // Sparkle.framework sits in Contents/Frameworks (build.sh copies it).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(
            name: "MMXLauncherPlusKitTests",
            dependencies: [
                "MMXLauncherPlusKit",
                .product(name: "ArchiveKit", package: "ArchiveKit"),
                .product(name: "ProcessKit", package: "ProcessKit"),
                .product(name: "DownloadKit", package: "DownloadKit"),
            ]
        ),
    ]
)
