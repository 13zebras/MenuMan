import Foundation
@testable import MenuManCore
import Testing

private let gone = "com.example.gone"

/// Requests to show an app that failed. They wait, also across a quit, until a read says that the switch is on.
extension SettingsFileTests {
    private func saved(_ install: SettingsInstall) -> [String]? {
        install.defaults.stringArray(forKey: "appsWaitingToShow")
    }

    @Test(arguments: [false, true])
    func `a request to show an app waits, although its switch was on at the last read`(byImport: Bool) throws {
        let install = try install()
        install.switches.move(timer, to: .alwaysHidden)
        install.switches.setShowingEverything(true)
        // System Settings turns it off, which MenuMan can't see.
        install.store.problem = .noAccess
        install.store.data = fixture(timer: false)
        if byImport {
            install.switches.setLists(hidden: [], alwaysHidden: [])
        } else {
            install.switches.move(timer, to: .visible)
        }
        #expect(install.switches.problem == .noAccess && install.switches.isWaitingToShow(timer))
        install.store.problem = nil
        install.switches.retry()
        #expect(install.switches.problem == nil && !install.switches.isWaitingToShow(timer))
        try install.expectStored(caffeine: true, timer: true)
    }

    @Test
    func `a request to show an app is kept across a quit, which doesn't carry it out`() throws {
        let install = try install()
        install.store.data = fixture(timer: false)
        install.switches.move(timer, to: .alwaysHidden)
        install.store.problem = .noAccess
        install.switches.setLists(hidden: [], alwaysHidden: [])
        #expect(install.switches.restore())
        install.relaunch()
        #expect(install.switches.problem == .noAccess && install.switches.isWaitingToShow(timer))
        install.store.problem = nil
        install.switches.applyLists()
        #expect(install.switches.problem == nil && !install.switches.isWaitingToShow(timer))
        try install.expectStored(caffeine: true, timer: true)
        #expect(install.switches.restore())
        try install.expectStored(caffeine: true, timer: true, "The quit doesn't undo what the user asked for")
    }

    @Test
    func `a request is over once the switch is on, or the app has none`() throws {
        let install = try install()
        install.store.data = fixture(timer: false)
        install.store.problem = .noAccess
        install.switches.move(timer, to: .visible)
        install.switches.move(gone, to: .visible)
        #expect(install.switches.isWaitingToShow(timer) && install.switches.isWaitingToShow(gone))
        #expect(saved(install) == [gone, timer])
        install.store.problem = nil
        install.switches.retry()
        try install.expectStored(caffeine: true, timer: true)
        #expect(!install.switches.isWaitingToShow(gone), "An app without a switch has nothing to wait for")
        #expect(saved(install) == [])

        install.store.changeOutside(fixture(timer: false))
        try install.expectStored(caffeine: true, timer: false, "Turned off on purpose afterwards")
        install.relaunch()
        try install.expectStored(caffeine: true, timer: false)
    }

    @Test(arguments: [false, true])
    func `a request is over when the app goes back to a hidden list`(byImport: Bool) throws {
        let install = try install()
        install.store.data = fixture(timer: false)
        install.store.problem = .noAccess
        install.switches.move(timer, to: .visible)
        #expect(saved(install) == [timer])
        if byImport {
            install.switches.setLists(hidden: [], alwaysHidden: [timer])
        } else {
            install.switches.move(timer, to: .alwaysHidden)
        }
        #expect(saved(install) == [])
        install.store.problem = nil
        install.switches.retry()
        try install.expectStored(caffeine: true, timer: false)
    }

    @Test
    func `damaged saved requests show nothing that is hidden, and leave no problem`() throws {
        let install = try install()
        install.switches.move(caffeine, to: .hidden)
        let damaged: [Any] = ["text", [7], [gone, caffeine]]
        for value in damaged {
            install.defaults.set(value, forKey: "appsWaitingToShow")
            install.relaunch()
            #expect(install.switches.problem == nil)
            #expect(!install.switches.isWaitingToShow(gone) && !install.switches.isWaitingToShow(caffeine))
            try install.expectStored(caffeine: false, timer: true)
        }
        install.defaults.removeObject(forKey: "appsWaitingToShow")
        install.relaunch()
        try install.expectStored(caffeine: false, timer: true, "Also without saved requests")
    }
}
