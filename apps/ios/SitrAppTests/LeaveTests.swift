/// "Did the user leave meanwhile?" (SyncScheduler.stillInHousehold): leaving
/// removes the household key in use; the iCloud copy, kept for the user's
/// other devices, is never membership. Needs no server.
import SitrCore
import XCTest

@testable import Sitr

@MainActor
final class LeaveTests: XCTestCase {
    func testTheCopyKeptAfterLeavingIsNotMembership() async throws {
        // Runs on whatever simulator the suite runs on: put back the device's
        // own settings and keys afterwards.
        let snapshot = DeviceSnapshot()
        defer { snapshot.restore() }
        Storage.setKeychainInICloud(true)
        let secret = SyncCrypto.generateRootSecret()
        XCTAssertTrue(Storage.saveRootSecret(secret))
        XCTAssertTrue(Storage.saveICloudCopy(secret))
        var settings = SettingsStore.load()
        settings.household = Household.emptyState(deviceId: settings.deviceId, now: 1)
        SettingsStore.persist(settings)
        XCTAssertTrue(SyncScheduler.stillInHousehold(secret))

        // Leave as AppModel does: the key in use goes, the copy stays.
        Storage.clearRootSecret()
        settings.household = nil
        SettingsStore.persist(settings)
        XCTAssertNil(Storage.loadRootSecret())
        XCTAssertEqual(Storage.loadICloudCopy()?.key, secret, "the copy is kept for the other devices")
        XCTAssertFalse(SyncScheduler.stillInHousehold(secret))
        XCTAssertFalse(SyncScheduler.stillInHousehold(SyncCrypto.generateRootSecret()))
    }
}
