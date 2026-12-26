import AppKit
import AppTestKit
import LauncherKit
import MMXLauncherPlusKit

extension SelfTest {
    /// A page taller than the smallest window pushes the sidebar under the toolbar. Every page as it opens, then the
    /// welcome, install and Play pages with the most they can show.
    static func checkSidebar(model: AppModel) async {
        let page = model.sidebar
        let profile = Profile(name: "Sidebar", gameVersion: "2026.12.01.1", game: .x1)
        model.context.insert(profile)
        try? model.context.save()
        model.selection = profile.uuid
        for item in SidebarItem.allCases {
            model.sidebar = item
            await checkSidebar(with: "the \(item.rawValue) page")
        }

        model.sidebar = .x1
        let (welcome, notice) = (model.welcomeStates[.x1], model.crossGameNotice)
        model.forceWelcome = true
        model.welcomeStates[.x1] = .failed(.notROM, "Mega Man X (USA).zip")
        model.crossGameNotice = CrossGameNotice(savedGame: .x2, pageGame: .x1, fileName: "Mega Man X2 (USA).sfc")
        await checkSidebar(with: "a refused file on the welcome page")
        model.welcomeStates[.x1] = welcome
        model.crossGameNotice = notice
        model.forceWelcome = false

        var install = InstallState()
        install.game = .x1
        install.missingTools = [.commandLineTools, .cargo]
        install.failure = GameBuilder.Failure.buildFailed(.compile, "Sample").message
        model.install = install
        await checkSidebar(with: "a build that needs tools")
        model.install = nil

        model.lastGameFailure = GameFailure(profile: profile.uuid, log: Store.logURL, status: 134, pid: 1,
                                            gameFolder: profile.gameFolder, newCrashFiles: ["crash_report_20261212.json"])
        model.playFailure = .gameMissing
        await checkSidebar(with: "the Play page with a new recipe and a game that stopped")
        let checked = model.recipeUpdateCache
        SeedData.offerEngineUpdate(model: model)
        await checkSidebar(with: "the Play page with a new release and a game that stopped")
        model.recipeUpdateCache = checked
        model.lastGameFailure = nil
        model.playFailure = nil

        model.context.delete(profile)
        try? model.context.save()
        model.selection = nil
        model.sidebar = page
    }

    private static func checkSidebar(with what: String) async {
        let sidebar = await SidebarFit.atSmallestSize()
        check("\(what) leaves the sidebar in place", sidebar.fits, sidebar.detail)
    }
}
