import Foundation
import Testing
@testable import AppShared

@MainActor
@Suite("Side menu")
struct SideMenuTests {
    private func empty() throws -> UserDefaults {
        let name = "side-menu-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("With room for both, the menu stays after a choice")
    func staysBeside() throws {
        let menu = SideMenu(defaults: try empty())
        #expect(menu.isVisible)
        menu.close()
        #expect(menu.isVisible)
    }

    @Test("Put aside by hand it is gone the next time, too")
    func remembersPutAside() throws {
        let defaults = try empty()
        SideMenu(defaults: defaults).toggle()
        let next = SideMenu(defaults: defaults)
        #expect(!next.isVisible)
        next.toggle()
        #expect(SideMenu(defaults: defaults).isVisible)
    }

    @Test("Without room it comes for one choice")
    func comesOver() throws {
        let menu = SideMenu(defaults: try empty())
        menu.isBeside = false
        #expect(!menu.isVisible)
        menu.toggle()
        #expect(menu.isVisible)
        menu.close()
        #expect(!menu.isVisible)
    }

    @Test("Turning the iPad closes a menu over the page and brings back the one beside it")
    func turns() throws {
        let menu = SideMenu(defaults: try empty())
        menu.isBeside = false
        menu.toggle()
        menu.isBeside = true
        #expect(menu.isVisible)
        menu.isBeside = false
        #expect(!menu.isVisible)
    }
}
