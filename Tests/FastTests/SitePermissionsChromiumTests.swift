import Foundation
import Testing
import YabCoreClient
@testable import Fast

struct SitePermissionsChromiumTests {
    /// A write of anything to the settings (a window frame, a scroll) reads
    /// them once and stops there when no answer a site was given changed.
    @Test @MainActor func anUnrelatedWriteSaysNothingAgain() {
        let before: [String: Any] = ["notifications.https://example.test": true, "window.frame": "1 2 3 4"]
        var after = before
        after["window.frame"] = "5 6 7 8"
        let said = ChromiumPermissions.wanted(before)
        #expect(!ChromiumPermissions.due(ChromiumPermissions.wanted(after), after: said))
        after["notifications.https://example.test"] = false
        #expect(ChromiumPermissions.due(ChromiumPermissions.wanted(after), after: said))
        // Nothing said yet to this helper: everything is due.
        #expect(ChromiumPermissions.due(said, after: nil))
    }

    /// A call allowed on this visit (register 2319): Chromium holds the
    /// camera and the microphone for the site while the visit lasts, as
    /// Chrome's "Allow this time", so the page lists and picks its speakers.
    /// A remembered no is never turned into a yes, and nothing is held once
    /// the visit is over.
    @Test @MainActor func aVisitsYesIsHeldInChromiumWhileItLasts() {
        let remembered = ChromiumPermissions.wanted(["capture.https://zoom.test:443|0": false])
        let goal = ChromiumPermissions.goal("Default", remembered: remembered,
            visits: [("https://meet.google.com:443", [.cameraAndMicrophone]), ("https://zoom.test:443", [.microphone, .camera])])
        #expect(goal["https://meet.google.com|camera"] == "allow")
        #expect(goal["https://meet.google.com|microphone"] == "allow")
        #expect(remembered["https://zoom.test|camera"] == "block" && goal["https://zoom.test|camera"] == "block")
        #expect(goal["https://zoom.test|microphone"] == "allow")
        let over = ChromiumPermissions.goal("Default", remembered: remembered, visits: [])
        #expect(over["https://meet.google.com|microphone"] == nil)
        #expect(ChromiumPermissions.changes(from: goal, to: over).contains { $0.origin == "https://meet.google.com" && $0.value == "default" })
    }

    /// A private profile's goal holds only its own live visit grants, never
    /// remembered site answers from normal browsing, and clears them back to
    /// default when the visit ends.
    @Test @MainActor func privateProfileGoalUsesOnlyVisitGrants() {
        let remembered = ChromiumPermissions.wanted([
            "capture.https://normal.test:443|0": true,
            "notifications.https://chat.test:443": true,
        ])
        let goal = ChromiumPermissions.goal("private-test", privateMode: true, remembered: remembered,
            visits: [("https://meet.google.com:443", [.cameraAndMicrophone])])
        #expect(goal == [
            "https://meet.google.com|camera": "allow",
            "https://meet.google.com|microphone": "allow",
        ])
        let over = ChromiumPermissions.goal("private-test", privateMode: true, remembered: remembered, visits: [])
        #expect(over.isEmpty)
        let diff = ChromiumPermissions.changes(from: goal, to: over)
        #expect(diff.map(\.kind) == ["camera", "microphone"])
        #expect(diff.allSatisfy { $0.origin == "https://meet.google.com" && $0.value == "default" })
    }

    @Test @MainActor func keepsOnPrivateTabIgnoresRememberedStore() {
        let host = "private-keeps-\(UUID().uuidString.lowercased()).invalid"
        let origin = PageOrigin(scheme: "https", host: host, port: 443)
        let site = Browser.origin(scheme: "https", host: host, port: 443)
        let tab = Tab(shy: true, bench: true, factory: .webKitOnly)
        tab.restore(url: URL(string: "https://\(host)/call")!, title: "Call")
        Store.settings.set(true, forKey: Browser.captureKey(site, .camera))
        defer {
            Store.settings.removeObject(forKey: Browser.captureKey(site, .camera))
            Browser.forgetVisit(tab)
            tab.close()
        }
        let question: [String: JSONValue] = ["kind": .string("capture"), "camera": .bool(true)]
        #expect(!ChromiumPermissions.keeps(question, origin: origin, tab: tab))
        Browser.allowThisVisit(tab, site, .camera)
        #expect(ChromiumPermissions.keeps(question, origin: origin, tab: tab))
    }
}
