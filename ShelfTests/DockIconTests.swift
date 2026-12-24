@testable import Shelf
import Foundation
import Testing
import UIKit

/// The icon that stays in the Dock once Shelf has quit.
struct DockIconTests {
    @Test func everyChoiceHasAPictureThePlugInCanFind() throws {
        for option in AppIconChoice.Option.allCases {
            for dark in [false, true] {
                for chill in [false, true] {
                    let file = AppIconChoice.file(option, dark: dark, chill: chill)
                    #expect(UIImage(named: try #require(DockIconMessage.picture(file))) != nil, "\(file)")
                }
            }
        }
    }

    @Test(arguments: ["", "../secret", "Teal", "teal dark", String(repeating: "a", count: 40)])
    func anotherAppsMessageIsNotTrusted(file: String) {
        #expect(DockIconMessage.picture(file) == nil)
    }

    /// The Dock finds the plug-in by these two names.
    @Test func thePlugInIsInTheApp() throws {
        let name = try #require(Bundle.main.object(forInfoDictionaryKey: "NSDockTilePlugIn") as? String)
        let plugIns = try #require(Bundle.main.builtInPlugInsURL)
        let plugIn = try #require(Bundle(url: plugIns.appending(path: name)))
        #expect(plugIn.object(forInfoDictionaryKey: "NSPrincipalClass") as? String == "ShelfDockTile")
    }
}
