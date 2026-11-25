/// Joining as a child device clears this device's own "Always allow" list
/// (Android joinHousehold); joining as a guardian keeps it. Sync and claim
/// go to a dead local port, never to a real server. Puts the device's
/// state back.
import SitrCore
import XCTest

@testable import Sitr

@MainActor
final class ChildJoinAllowTests: XCTestCase {
    func testAChildJoinEmptiesTheDeviceAllowListAndAGuardianJoinKeepsIt() async {
        // Joining also writes the iCloud copy: the snapshot puts it back.
        let snapshot = DeviceSnapshot()
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrSyncBaseURL")
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrClaimBaseURL")
        defer { snapshot.restore() }
        XCTAssertEqual(Endpoints.sync.absoluteString, "http://127.0.0.1:9")

        for asChild in [false, true] {
            var s = SettingsStore.load()
            s.household = nil
            s.role = nil
            s.userAllow = ["example.org"]
            s.userBlock = ["example.net"]
            SettingsStore.persist(s)
            Storage.forgetRootSecret()
            Family.createPending = false  // a join never drops a pending creation unasked

            let model = AppModel()
            await model.joinHousehold(secret: SyncCrypto.generateRootSecret(), asChild: asChild)
            let stored = SettingsStore.load()
            XCTAssertNotNil(stored.household, "joined")
            XCTAssertEqual(stored.role, asChild ? "child" : "guardian")
            XCTAssertEqual(stored.userAllow, asChild ? [] : ["example.org"])
            XCTAssertEqual(model.settings.userAllow, stored.userAllow)
            XCTAssertEqual(stored.userBlock, ["example.net"], "the block list stays")
        }
    }
}
