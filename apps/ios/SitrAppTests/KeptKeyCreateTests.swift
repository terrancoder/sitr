/// "Create household" on a device out of a household while a copy of
/// another household's key is kept in iCloud Keychain (after leaving it):
/// no longer refused. The new household's key replaces the copy; the copy
/// can still be joined before that. Claim and sync answers are stubbed
/// (SyncScheduler.transport), the hosts are a dead local port, never a real
/// server. Puts the device's state back.
import SitrCore
import StoreKit
import StoreKitTest
import XCTest

@testable import Sitr

@MainActor
final class KeptKeyCreateTests: XCTestCase {
    private var snapshot: DeviceSnapshot!
    private var fake: FakeServers!
    private var keptKey = Data()

    override func setUp() async throws {
        snapshot = DeviceSnapshot()
        fake = DeviceSnapshot.cleanDevice()
        XCTAssertEqual(Endpoints.sync.absoluteString, "http://127.0.0.1:9")
        XCTAssertEqual(Endpoints.claim.absoluteString, "http://127.0.0.1:9")
        // Out of a household, with the copy of the one left in iCloud Keychain.
        keptKey = SyncCrypto.generateRootSecret()
        XCTAssertTrue(Storage.saveICloudCopy(keptKey))
    }

    override func tearDown() async throws {
        snapshot.restore()
    }

    func testCreateWithAKeptCopyCreatesANewHousehold() async throws {
        let model = AppModel()
        await model.refreshFamily()
        XCTAssertTrue(model.iCloudKeyFound, "the screen asks \"Start a new household?\" first")
        await model.createHousehold(credential: "a-credential")
        XCTAssertNil(model.familyMessage, model.familyMessage ?? "")
        XCTAssertNotNil(SettingsStore.load().household, "created")
        let key = try XCTUnwrap(Storage.loadRootSecret())
        XCTAssertNotEqual(key, keptKey, "a new household")
        XCTAssertEqual(fake.claimSecrets, [claimSecret(for: key)])
        XCTAssertEqual(Storage.loadICloudCopy()?.key, key, "the new household's key replaces the copy")
        XCTAssertFalse(model.iCloudKeyFound)
    }

    /// Subscribe with a kept copy: the purchase is made and creates the household.
    func testSubscribeWithAKeptCopyMakesThePurchase() async throws {
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Configs/Sitr.storekit")
        let session = try SKTestSession(contentsOf: config)
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let products = try await Product.products(for: [Entitlement.Products.monthly])
        let product = try XCTUnwrap(products.first)
        let model = AppModel()
        await model.subscribe(product)
        // (Not model.subscribed: StoreKit lists a fresh purchase in
        // currentEntitlements a moment later, and refreshFamily re-reads it.)
        XCTAssertFalse(session.allTransactions().isEmpty, "the purchase was made")
        XCTAssertNil(model.familyMessage, model.familyMessage ?? "")
        XCTAssertNotNil(SettingsStore.load().household)
        XCTAssertNotEqual(Storage.loadRootSecret(), keptKey)
    }

    /// "Start a new household?" is decided at the tap: a copy that synced in
    /// after the screen's last refresh still asks.
    func testACopyThatArrivedSinceTheRefreshStillAsks() async {
        Storage.deleteICloudCopy()
        let model = AppModel()
        await model.refreshFamily()
        XCTAssertFalse(model.iCloudKeyFound)
        XCTAssertFalse(model.iCloudCopyExists())
        Storage.saveICloudCopy(keptKey)  // arrives from another device
        XCTAssertFalse(model.iCloudKeyFound, "the snapshot is stale")
        XCTAssertTrue(model.iCloudCopyExists())
    }

    func testTheKeptCopyCanStillBeJoined() async {
        let model = AppModel()
        await model.joinFromICloudKey(asChild: false)
        XCTAssertNil(model.familyMessage)
        XCTAssertNotNil(SettingsStore.load().household)
        XCTAssertEqual(Storage.loadRootSecret(), keptKey)
        XCTAssertEqual(Storage.loadICloudCopy()?.key, keptKey)
    }
}
