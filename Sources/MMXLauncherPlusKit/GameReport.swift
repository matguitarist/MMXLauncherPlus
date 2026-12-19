import Foundation
import LauncherKit

/// Collects crash and exit diagnostics for a built `snesrecomp` profile via `LauncherKit.ProblemReport`,
/// automatically excluding ROMs, archives, and generated C/C++ files.
public enum GameReport {
    /// `ProblemReport` configured to refuse SNES ROMs (`.sfc`, `.smc`, `.swc`, `.fig`), archives (`.zip`, `.7z`, `.rar`),
    /// and generated C/C++ sources.
    public static let report = ProblemReport(
        excluded: ProblemReport.standardExcluded.union(["swc", "fig", "c", "cc", "cxx", "chd", "cue", "bin", "img", "iso", "mcd"])
    )

    /// Returns diagnostics files to bundle in a problem report zip:
    /// the session log, runtime `logs/` files, `last_run_report.json`, `config.ini`,
    /// and any crash reports/minidumps in `game`, filtered through `report.mayInclude`.
    public static func files(game: URL, sessionLog: URL?, pid: Int32? = nil) -> [URL] {
        let fm = FileManager.default
        var collected: [URL] = []

        if let sessionLog, fm.fileExists(atPath: sessionLog.path) {
            collected.append(sessionLog)
        }

        let logsDir = game.appending(path: "logs", directoryHint: .isDirectory)
        let logNames = ((try? fm.contentsOfDirectory(atPath: logsDir.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted()
        if let pid, pid > 0 {
            let marker = "-\(pid)-"
            let matching = logNames.filter { $0.contains(marker) }
            let chosen = matching.isEmpty ? logNames : matching
            collected.append(contentsOf: chosen.map { logsDir.appending(path: $0) })
        } else {
            collected.append(contentsOf: logNames.map { logsDir.appending(path: $0) })
        }

        for name in ((try? fm.contentsOfDirectory(atPath: game.path)) ?? []).sorted()
        where ["last_run_report.json", "config.ini", "psx_last_run_report.json", "settings.toml"].contains(name) || report.isCrashFile(name) {
            collected.append(game.appending(path: name))
        }

        return collected.filter(report.mayInclude)
    }

    /// Parses `snesrecomp` stdout/stderr lines (`[host +0.083s] …`, `[mods] …`, plain lines) for `GameLogSheet`.
    public static let parser = GameLog.Parser()
}
