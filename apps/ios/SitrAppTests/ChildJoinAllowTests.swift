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
        let originalSettings = SettingsStore.load()
        let originalKey = Storage.loadRootSecret()
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrSyncBaseURL")
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrClaimBaseURL")
        defer {
            UserDefaults.standard.removeObject(forKey: "SitrSyncBaseURL")
            UserDefaults.standard.removeObject(forKey: "SitrClaimBaseURL")
            Storage.forgetRootSecret()
            if let originalKey { Storage.saveRootSecret(originalKey) }
            SettingsStore.persist(originalSettings)
        }
        XCTAssertEqual(Endpoints.sync.absoluteString, "http://127.0.0.1:9")

        for asChild in [false, true] {
            var s = SettingsStore.load()
            s.household = nil
            s.role = nil
            s.userAllow = ["example.org"]
            s.userBlock = ["example.net"]
            SettingsStore.persist(s)
            Storage.forgetRootSecret()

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
