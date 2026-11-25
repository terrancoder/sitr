/// Sitr Family end to end on the simulator: StoreKit's local test
/// environment (SKTestSession, which reaches the app only from a test
/// hosted in it) → claim → household creation → renewal state, against
/// LOCAL claim and sync servers. Skipped unless they are named:
///
///   TEST_RUNNER_SITR_LOCAL_CLAIM=http://127.0.0.1:8788 \
///   TEST_RUNNER_SITR_LOCAL_SYNC=http://127.0.0.1:8787 \
///   xcodebuild test … -only-testing:SitrAppTests/FamilyFlowTests
///
/// Optional: SITR_PAIRING_FILE, where testSubscribeClaimCreate writes the
/// pairing code and testJoinWithPairingCode (on a second simulator) reads it;
/// without it the join test creates its own household and joins it as a
/// second device (a new device id) on this simulator.
/// SITR_DEV_CLOCK_FILE: the dev server's SITR_DEV_CLOCK_FILE; renewal and
/// lapse move the servers' clock through it and skip without it.
/// Never point these at the live servers.
import StoreKit
import StoreKitTest
import SitrCore
import XCTest

@testable import Sitr

@MainActor
final class FamilyFlowTests: XCTestCase {
    private var session: SKTestSession!
    private var usingLocalServers = false
    private let env = ProcessInfo.processInfo.environment

    override func setUp() async throws {
        guard let claim = env["SITR_LOCAL_CLAIM"], let sync = env["SITR_LOCAL_SYNC"],
            claim.hasPrefix("http://127.0.0.1"), sync.hasPrefix("http://127.0.0.1")
        else { throw XCTSkip("local claim and sync servers not named (SITR_LOCAL_CLAIM, SITR_LOCAL_SYNC)") }
        UserDefaults.standard.set(claim, forKey: "SitrClaimBaseURL")
        UserDefaults.standard.set(sync, forKey: "SitrSyncBaseURL")
        usingLocalServers = true
        XCTAssertEqual(Endpoints.claim.absoluteString, claim, "never the live claim host")
        XCTAssertEqual(Endpoints.sync.absoluteString, sync, "never the live sync host")
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Configs/Sitr.storekit")
        session = try SKTestSession(contentsOf: config)
        session.disableDialogs = true
        session.clearTransactions()
        try serverClock(0)
    }

    override func tearDown() async throws {
        guard usingLocalServers else { return }  // skipped: touch nothing
        try serverClock(0)
        // Leave nothing behind: a household made against the local servers
        // would otherwise sync with the production server at the next
        // normal launch, where no override is set.
        let model = AppModel()
        await model.leaveHousehold()  // its unenroll still goes to the local server
        Storage.forgetRootSecret()
        Storage.deleteICloudCopy()
        Family.saveState(ClaimState())
        Family.createPending = false
        UserDefaults.standard.removeObject(forKey: "SitrClaimBaseURL")
        UserDefaults.standard.removeObject(forKey: "SitrSyncBaseURL")
    }

    /// A fresh install's state, with a new claim base (each household also
    /// gets its own claim secret derived from it).
    private func freshModel() async -> AppModel {
        let model = AppModel()
        await model.leaveHousehold()
        Storage.forgetRootSecret()
        Storage.deleteICloudCopy()
        for account in ["sitr-family-claim-secret", "sitr-family-claim-base-icloud"] {
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account,
                kSecAttrSynchronizable as String: kSecAttrSynchronizableAny,
            ] as CFDictionary)
        }
        Family.saveState(ClaimState())
        Family.createPending = false
        await model.refreshFamily()
        return model
    }

    private func monthly(_ model: AppModel) throws -> Product {
        try XCTUnwrap(model.products.first { $0.id == Entitlement.Products.monthly })
    }

    /// Moves the local servers' clock `ms` ahead of real time (dev server's
    /// SITR_DEV_CLOCK_FILE). No file named: nothing to move.
    private func serverClock(_ ms: Double) throws {
        guard let file = env["SITR_DEV_CLOCK_FILE"] else { return }
        try String(Int64(ms)).write(toFile: file, atomically: true, encoding: .utf8)
    }

    private func clockFileOrSkip() throws {
        if env["SITR_DEV_CLOCK_FILE"] == nil { throw XCTSkip("SITR_DEV_CLOCK_FILE not set") }
    }

    /// Subscribe monthly and create the household; returns the model and E.
    private func subscribedHousehold() async throws -> (AppModel, Double) {
        let model = await freshModel()
        await model.subscribe(try monthly(model))
        XCTAssertNil(model.familyMessage, model.familyMessage ?? "")
        XCTAssertNotNil(model.settings.household, "household created")
        return (model, try XCTUnwrap(Family.loadState().entExp, "E from the sync server"))
    }

    func testSubscribeClaimCreate() async throws {
        let model = await freshModel()
        XCTAssertEqual(Set(model.products.map(\.id)), Set(Entitlement.Products.all))
        XCTAssertNil(model.settings.household)

        // Subscribe monthly through the app's own Subscribe path, with the
        // sync server unreachable: the claim succeeds, the creation gets no
        // answer, and the key is kept for the retry.
        let sync = try XCTUnwrap(env["SITR_LOCAL_SYNC"])
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrSyncBaseURL")
        await model.subscribe(try monthly(model))
        XCTAssertNil(model.settings.household)
        XCTAssertTrue(Family.createPending)
        let firstId = try XCTUnwrap(Storage.loadRootSecret().flatMap(Family.householdId))
        XCTAssertTrue(model.familyMessage?.contains("try again") == true, model.familyMessage ?? "")

        // Retry ("Create household") with the server back: same key, created.
        UserDefaults.standard.set(sync, forKey: "SitrSyncBaseURL")
        await model.createHousehold()
        XCTAssertNil(model.familyMessage, model.familyMessage ?? "")
        XCTAssertFalse(Family.createPending)
        XCTAssertEqual(Storage.loadRootSecret().flatMap(Family.householdId), firstId, "the retry used the same household")
        let household = try XCTUnwrap(model.settings.household, "household created")
        XCTAssertEqual(model.settings.role, "guardian")
        XCTAssertEqual(household.devices, [model.settings.deviceId])
        let code = try XCTUnwrap(model.newPairingCode, "pairing code shown")
        let state = Family.loadState()
        XCTAssertNotNil(state.entExp, "E from the sync server")
        XCTAssertTrue(state.testHousehold, "an Xcode receipt gives a test token")
        XCTAssertTrue(state.tokens.isEmpty, "the creating token was used")
        XCTAssertEqual(state.appliedHousehold, Storage.loadRootSecret().flatMap(Family.householdId))
        if let file = env["SITR_PAIRING_FILE"] { try code.write(toFile: file, atomically: true, encoding: .utf8) }

        // "Relaunch": a new model from storage is still entitled and in sync.
        let relaunched = AppModel()
        // StoreKit lists a fresh purchase in currentEntitlements a moment later.
        for _ in 0..<10 where !relaunched.subscribed {
            await relaunched.refreshFamily()
            if !relaunched.subscribed { try await Task.sleep(nanoseconds: 500_000_000) }
        }
        XCTAssertTrue(relaunched.subscribed)
        XCTAssertNotNil(relaunched.settings.household)
        await relaunched.runSync()
        XCTAssertEqual(relaunched.settings.syncStatus.state, .ok, relaunched.settings.syncStatus.describe)
        XCTAssertEqual(relaunched.familyNotice, .none)

        // Expire the subscription with StoreKit's test tools. The household
        // runs on to E; this device's own claim now says inactive, so at E
        // the screen says "ended" (the server's clock cannot be moved here).
        try session.expireSubscription(productIdentifier: Entitlement.Products.monthly)
        try await Task.sleep(nanoseconds: 2_000_000_000)
        await relaunched.refreshFamily()
        XCTAssertFalse(relaunched.subscribed)
        Family.update { $0 = ClaimPlan.userRetry($0) }
        let householdId = try XCTUnwrap(Storage.loadRootSecret().flatMap(Family.householdId))
        let refused = await Family.claim(householdId: householdId, current: true)
        XCTAssertEqual(refused, .refused(.inactive, retryAfter: nil))
        let e = try XCTUnwrap(Family.loadState().entExp)
        XCTAssertEqual(ClaimPlan.notice(Family.loadState(), now: e), .ended(lapsed: true))
        XCTAssertEqual(ClaimPlan.notice(Family.loadState(), now: e - 1), .none, "test household: no early notice")

        // Resubscribe, with the household marked lapsed (as after a 402
        // lapsed): the device claims with current: true and writes the
        // token; the lapse clears.
        Family.update { $0.lapsed = true }
        await relaunched.refreshFamily()
        await relaunched.subscribe(try monthly(relaunched))
        XCTAssertTrue(relaunched.subscribed)
        let after = Family.loadState()
        XCTAssertFalse(after.lapsed, "reopened")
        XCTAssertNil(after.lastRefusal)
        XCTAssertEqual(relaunched.settings.syncStatus.state, .ok, relaunched.settings.syncStatus.describe)
        XCTAssertEqual(relaunched.familyNotice, .none)
    }

    /// Second simulator: joins with the code the first one wrote. Without
    /// the file: creates a household here, then joins it as a new device.
    func testJoinWithPairingCode() async throws {
        let code: String
        var creatorId: String?
        if let file = env["SITR_PAIRING_FILE"], let written = try? String(contentsOfFile: file, encoding: .utf8) {
            code = written
        } else {
            let (creator, _) = try await subscribedHousehold()
            code = try XCTUnwrap(creator.newPairingCode, "pairing code shown")
            creatorId = creator.settings.deviceId
            session.clearTransactions()  // the joiner's Apple Account bought nothing
        }
        // A second identity: a new device id and no household state.
        Storage.defaults.removeObject(forKey: "deviceId")
        let model = await freshModel()
        if let creatorId { XCTAssertNotEqual(model.settings.deviceId, creatorId, "a second device") }
        await model.joinHousehold(code: code, asChild: true)
        let household = try XCTUnwrap(model.settings.household)
        XCTAssertEqual(model.settings.syncStatus.state, .ok, model.settings.syncStatus.describe)
        // (The creating device's tearDown left, so it may no longer be listed.)
        XCTAssertTrue(household.devices.contains(model.settings.deviceId))
        XCTAssertNotNil(Family.loadState().entExp, "a joined device learns E from the server")
        XCTAssertFalse(model.subscribed, "no purchase on this device: it only shows E and the lapse state")
    }

    /// Renewal: StoreKit renews the subscription; a day later (the servers'
    /// clock; a test token covers one UTC day) the renewed transaction's
    /// claim moves the household's E. The claim is driven here because the
    /// app's renewal window runs on the device clock, which a test cannot move.
    func testRenewalMovesEnd() async throws {
        try clockFileOrSkip()
        let (model, e1) = try await subscribedHousehold()
        // StoreKit lists a fresh transaction in Transaction.latest a moment later.
        func latest(notId id: UInt64?) async throws -> Transaction? {
            for _ in 0..<20 {
                if let t = await Family.latestTransaction()?.unsafePayloadValue, t.id != id { return t }
                try await Task.sleep(nanoseconds: 250_000_000)
            }
            return nil
        }
        let found = try await latest(notId: nil)
        let first = try XCTUnwrap(found)
        try session.forceRenewalOfSubscription(productIdentifier: Entitlement.Products.monthly)
        let next = try await latest(notId: first.id)
        let renewed = try XCTUnwrap(next, "StoreKit made a renewal transaction")
        XCTAssertEqual(renewed.originalID, first.originalID)
        try serverClock(Entitlement.day)
        let householdId = try XCTUnwrap(Storage.loadRootSecret().flatMap(Family.householdId))
        guard case .token(let token)? = await Family.claim(householdId: householdId, current: false) else {
            return XCTFail("renewal claim: \(String(describing: Family.loadState().lastRefusal))")
        }
        XCTAssertGreaterThan(token.exp, e1)
        await model.runSync()
        XCTAssertEqual(model.settings.syncStatus.state, .ok, model.settings.syncStatus.describe)
        let e2 = try XCTUnwrap(Family.loadState().entExp)
        XCTAssertEqual(e2, token.exp, "the household's E moved to the renewal token's exp")
        XCTAssertGreaterThan(e2, e1)
        XCTAssertTrue(Family.loadState().tokens.isEmpty, "the renewal token was used")
    }

    /// Restore on a fresh install: the purchase is on the Apple Account
    /// (StoreKit's test session), nothing on the device. Restore recognises
    /// it and the restored transaction creates a household.
    func testRestoreOnFreshInstall() async throws {
        let model = await freshModel()
        guard case .success(let verification) = try await monthly(model).purchase() else { return XCTFail("no purchase") }
        await verification.unsafePayloadValue.finish()
        // Wait until StoreKit lists it (a moment after the purchase): the
        // restore below stands for one made long after the purchase.
        for _ in 0..<20 where await Family.latestTransaction() == nil {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        Storage.defaults.removeObject(forKey: "deviceId")
        let fresh = await freshModel()
        await fresh.restorePurchases()
        XCTAssertEqual(fresh.familyMessage, HouseholdView.purchasesRestored)
        XCTAssertTrue(fresh.subscribed, "restored subscription recognised")
        await fresh.createHousehold()
        XCTAssertNil(fresh.familyMessage, fresh.familyMessage ?? "")
        XCTAssertNotNil(fresh.settings.household, "the restored purchase created a household")
        XCTAssertNotNil(Family.loadState().entExp)
    }

    /// Create, leave, create again the same day with the same subscription:
    /// a second household (a new household id derives a new claim secret, so
    /// the claim gives a new token), with the iCloud Keychain switch on (the
    /// first household's copy is kept, then replaced) and off (no copy).
    func testCreateAfterLeavingWithTheKeyKept() async throws {
        let wasOn = Storage.keychainInICloud
        defer { Storage.setKeychainInICloud(wasOn) }
        for on in [true, false] {
            Storage.setKeychainInICloud(on)
            let (model, _) = try await subscribedHousehold()
            let first = try XCTUnwrap(Storage.loadRootSecret())
            XCTAssertEqual(Storage.loadICloudCopy()?.key, on ? first : nil, "on: \(on)")
            await model.leaveHousehold()
            XCTAssertNil(Storage.loadRootSecret(), "the key in use goes")
            XCTAssertEqual(Storage.loadICloudCopy()?.key, on ? first : nil, "on: kept for the other devices")
            XCTAssertEqual(model.iCloudKeyFound, on)

            await model.createHousehold()
            XCTAssertNil(model.familyMessage, "on: \(on): \(model.familyMessage ?? "")")
            XCTAssertNotNil(model.settings.household, "a second household, on: \(on)")
            XCTAssertEqual(model.settings.syncStatus.state, .ok, model.settings.syncStatus.describe)
            let second = try XCTUnwrap(Storage.loadRootSecret())
            XCTAssertNotEqual(Family.householdId(second), Family.householdId(first))
            XCTAssertEqual(Storage.loadICloudCopy()?.key, on ? second : nil, "on: the copy is the new household's")
            XCTAssertFalse(model.iCloudKeyFound)
            await model.leaveHousehold()
            Storage.deleteICloudCopy()
            session.clearTransactions()
        }
    }

    /// Rejoining an existing household on the device that holds the purchase
    /// (leave, then join with its pairing code): its own claim gets a test
    /// token, so it knows the household is a test household and shows no
    /// "Renewal is due. Waiting for renewal…" notice; the pairing code of the
    /// household created is not kept after the leave.
    func testRejoinOnThePurchasingDeviceShowsNoRenewalNotice() async throws {
        let (model, _) = try await subscribedHousehold()
        let code = try XCTUnwrap(model.newPairingCode)
        await model.leaveHousehold()
        XCTAssertNil(model.newPairingCode)
        // A join claims with Transaction.latest, which lists a fresh purchase
        // a moment later (the create used the purchase result itself).
        for _ in 0..<20 where await Family.latestTransaction() == nil {
            try await Task.sleep(nanoseconds: 250_000_000)
        }
        await model.joinHousehold(code: code, asChild: false)
        XCTAssertNotNil(model.settings.household)
        await model.runSync()
        await model.refreshFamily()
        XCTAssertEqual(model.settings.syncStatus.state, .ok, model.settings.syncStatus.describe)
        let state = Family.loadState()
        XCTAssertTrue(state.testHousehold, "the joined device's own claim got a test token: \(state)")
        XCTAssertNotNil(state.entExp)
        XCTAssertEqual(model.familyNotice, .none, Family.text(model.familyNotice) ?? "")
        XCTAssertNil(model.newPairingCode)
    }

    /// Lapse: the subscription expires and the servers' clock passes E. A
    /// write is refused (read-only household), this device's claim comes
    /// back inactive, and the Family screen says it has ended.
    func testLapseMakesHouseholdReadOnly() async throws {
        try clockFileOrSkip()
        let (model, e) = try await subscribedHousehold()
        try session.expireSubscription(productIdentifier: Entitlement.Products.monthly)
        try await Task.sleep(nanoseconds: 2_000_000_000)
        await model.refreshFamily()
        XCTAssertFalse(model.subscribed)
        try serverClock(e - Family.nowMs + 60_000)
        let said = await model.refreshDeviceList()
        XCTAssertNotEqual(model.settings.syncStatus.state, .ok, "a write after E is refused")
        XCTAssertTrue(said.contains("not on the sync server"), said)
        XCTAssertTrue(Family.loadState().lapsed, "402 lapsed seen")
        await model.runSync()  // rule (d): claims with current: true → inactive
        await model.refreshFamily()
        XCTAssertEqual(Family.loadState().lastRefusal, .inactive)
        XCTAssertEqual(model.familyNotice, .ended(lapsed: true))
        XCTAssertNotNil(Family.text(model.familyNotice))
    }
}

/// Headless export of the certificate chain Xcode's local StoreKit signs
/// with (Xcode's "Editor > Save Public Certificate" needs the GUI). Skipped
/// unless SITR_STOREKIT_CHAIN_OUT names a folder; writes the x5c chain of
/// one test purchase as x5c-0.cer (leaf) … x5c-<n>.cer (root) and the JWS.
///
///   TEST_RUNNER_SITR_STOREKIT_CHAIN_OUT=/some/folder xcodebuild test … \
///     -only-testing:SitrAppTests/StoreKitChainExport
@MainActor
final class StoreKitChainExport: XCTestCase {
    func testExportChain() async throws {
        guard let out = ProcessInfo.processInfo.environment["SITR_STOREKIT_CHAIN_OUT"]
        else { throw XCTSkip("SITR_STOREKIT_CHAIN_OUT not set") }
        // No household is made here; still, nothing may reach a real host.
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrClaimBaseURL")
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrSyncBaseURL")
        defer {
            UserDefaults.standard.removeObject(forKey: "SitrClaimBaseURL")
            UserDefaults.standard.removeObject(forKey: "SitrSyncBaseURL")
        }
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Configs/Sitr.storekit")
        let session = try SKTestSession(contentsOf: config)
        session.disableDialogs = true
        session.clearTransactions()
        let products = try await Product.products(for: [Entitlement.Products.monthly])
        let product = try XCTUnwrap(products.first)
        guard case .success(let verification) = try await product.purchase() else { return XCTFail("no purchase") }
        let jws = verification.jwsRepresentation
        var header = String(try XCTUnwrap(jws.split(separator: ".").first))
            .replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while header.count % 4 != 0 { header += "=" }
        let json = try XCTUnwrap(
            try JSONSerialization.jsonObject(with: try XCTUnwrap(Data(base64Encoded: header))) as? [String: Any])
        let x5c = try XCTUnwrap(json["x5c"] as? [String])
        let dir = URL(fileURLWithPath: out)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (i, cert) in x5c.enumerated() {
            try XCTUnwrap(Data(base64Encoded: cert)).write(to: dir.appendingPathComponent("x5c-\(i).cer"))
        }
        try jws.write(to: dir.appendingPathComponent("transaction.jws"), atomically: true, encoding: .utf8)
        session.clearTransactions()
    }
}
