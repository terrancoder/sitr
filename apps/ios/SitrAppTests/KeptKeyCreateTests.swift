/// "Create household" on a device that kept a household key after leaving
/// (iCloud Keychain on): refused before any claim, so no token is spent;
/// turning the switch off keeps the key (device-only), and the way out the
/// refusal names (join, switch off, leave) removes it. Claim and sync go to
/// a dead local port, never to a real server. Puts the device's state back.
import SitrCore
import StoreKit
import StoreKitTest
import XCTest

@testable import Sitr

@MainActor
final class KeptKeyCreateTests: XCTestCase {
    private var originalSettings: AppSettings!
    private var originalKey: Data?
    private var originalClaimState = ClaimState()
    private var originalPending = false
    private var wasOn = true

    override func setUp() async throws {
        originalSettings = SettingsStore.load()
        originalKey = Storage.loadRootSecret()
        originalClaimState = Family.loadState()
        originalPending = Family.createPending
        wasOn = Storage.keychainInICloud
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrSyncBaseURL")
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrClaimBaseURL")
        XCTAssertEqual(Endpoints.sync.absoluteString, "http://127.0.0.1:9")
        XCTAssertEqual(Endpoints.claim.absoluteString, "http://127.0.0.1:9")
        // Out of a household, with a key kept from it in iCloud Keychain.
        Storage.setKeychainInICloud(true)
        XCTAssertTrue(Storage.saveRootSecret(SyncCrypto.generateRootSecret()))
        Family.createPending = false
        Family.saveState(ClaimState())
        var s = SettingsStore.load()
        s.household = nil
        s.role = nil
        SettingsStore.persist(s)
    }

    override func tearDown() async throws {
        UserDefaults.standard.removeObject(forKey: "SitrSyncBaseURL")
        UserDefaults.standard.removeObject(forKey: "SitrClaimBaseURL")
        Storage.forgetRootSecret()
        if let originalKey { Storage.saveRootSecret(originalKey) }
        SettingsStore.persist(originalSettings)
        Family.saveState(originalClaimState)
        Family.createPending = originalPending
        Storage.setKeychainInICloud(wasOn)
    }

    func testCreateWithAKeptKeyIsRefusedBeforeAnyClaim() async {
        let key = Storage.loadRootSecret()
        let model = AppModel()
        // A credential, so a claim WOULD be sent; to the dead port it would
        // end as "could not be reached" and record a backoff.
        await model.createHousehold(credential: "a-credential")
        XCTAssertEqual(model.familyMessage, HouseholdView.keptKeyRefusal)
        XCTAssertNil(Family.loadState().backoff, "no claim was attempted")
        XCTAssertEqual(Family.loadState(), ClaimState())
        XCTAssertEqual(Storage.loadRootSecret(), key, "the kept key is untouched")
        XCTAssertNil(SettingsStore.load().household)
    }

    /// Subscribe with a kept key: refused before StoreKit is asked, so
    /// nobody pays for a household this device cannot create.
    func testSubscribeWithAKeptKeyIsRefusedBeforeThePurchase() async throws {
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Configs/Sitr.storekit")
        let session = try SKTestSession(contentsOf: config)
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let products = try await Product.products(for: [Entitlement.Products.monthly])
        let product = try XCTUnwrap(products.first)
        let model = AppModel()
        XCTAssertTrue(model.keptKeyBlocksCreate, "the screen disables Subscribe and Create")
        await model.subscribe(product)
        XCTAssertEqual(model.familyMessage, HouseholdView.keptKeyRefusal)
        XCTAssertTrue(try session.allTransactions().isEmpty, "no purchase was made")
        XCTAssertFalse(model.subscribed)
        XCTAssertEqual(Family.loadState(), ClaimState())
        XCTAssertNil(SettingsStore.load().household)
    }

    func testTheRefusalsWayOutRemovesTheKey() async {
        let key = Storage.loadRootSecret()
        let model = AppModel()
        // Turning the switch off alone keeps the key, on this device only.
        await model.setKeychainInICloud(false)
        XCTAssertEqual(Storage.loadRootSecret(), key)
        await model.createHousehold(credential: "a-credential")
        XCTAssertEqual(model.familyMessage, HouseholdView.keptKeyRefusal)

        // Join it (the household is not found at the dead port: a placeholder),
        // switch off, leave: the key goes, so Create's check passes.
        await model.joinFromICloudKey(asChild: false)
        XCTAssertNil(model.familyMessage, "a new Family action clears the message")
        XCTAssertNotNil(SettingsStore.load().household)
        await model.leaveHousehold(asJoinPlaceholder: true)
        XCTAssertNil(Storage.loadRootSecret())
        XCTAssertFalse(model.iCloudKeyFound)
    }
}
