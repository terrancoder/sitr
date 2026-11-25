/// Two sync rounds of ONE AppModel at once (the foreground sync and the
/// Transaction.updates handler at a launch after a renewal, or "Sync now"):
/// the answer to the earlier request arrives last and carries the older E.
/// It must not be folded in after the newer one (SyncScheduler.oneRoundAtATime).
/// A stub transport; no network.
import SitrCore
import XCTest

@testable import Sitr

/// Every answer is the household as stored, with the server's E at the
/// time the request arrived; the first answer is delayed by a second.
private final class SlowFirstAnswer: SyncTransport, @unchecked Sendable {
    let blob: Data
    let older: Double
    let newer: Double
    private let lock = NSLock()
    private var count = 0
    private(set) var methods: [String] = []

    init(blob: Data, older: Double, newer: Double) {
        self.blob = blob
        self.older = older
        self.newer = newer
    }

    func request(method: String, url: URL, headers: [String: String], body: Data?) async throws -> SyncHTTPResponse {
        lock.lock()
        count += 1
        methods.append(method)
        let n = count
        lock.unlock()
        let e = n == 1 ? older : newer  // the renewal reached the server after the first request
        if n == 1 { try await Task.sleep(nanoseconds: 1_000_000_000) }
        return SyncHTTPResponse(
            status: 200, etagHeader: "\"1\"", body: blob, entitlementExpiresHeader: String(Int64(e)))
    }
}

@MainActor
final class SyncRoundOrderTests: XCTestCase {
    func testAnOlderAnswerDoesNotPutBackTheOlderEnd() async throws {
        let originalSettings = SettingsStore.load()
        let originalKey = Storage.loadRootSecret()
        let originalClaimState = Family.loadState()
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrSyncBaseURL")
        UserDefaults.standard.set("http://127.0.0.1:9", forKey: "SitrClaimBaseURL")
        defer {
            SyncScheduler.transport = URLSessionTransport()
            UserDefaults.standard.removeObject(forKey: "SitrSyncBaseURL")
            UserDefaults.standard.removeObject(forKey: "SitrClaimBaseURL")
            Storage.forgetRootSecret()
            if let originalKey { Storage.saveRootSecret(originalKey) }
            SettingsStore.persist(originalSettings)
            Family.saveState(originalClaimState)
        }

        let secret = SyncCrypto.generateRootSecret()
        XCTAssertTrue(Storage.saveRootSecret(secret))
        guard case .success(let keys) = SyncCrypto.deriveKeys(rootSecret: secret) else { return XCTFail("keys") }
        var settings = SettingsStore.load()
        let household = Household.emptyState(deviceId: settings.deviceId, now: 1)
        settings.household = household
        settings.role = "guardian"
        settings.maxSeenRev = 1
        SettingsStore.persist(settings)
        guard case .success(let blob) = Household.sealState(household, encKey: keys.encKey) else { return XCTFail("seal") }

        // Far from any renewal window, so no round claims.
        let now = Family.nowMs.rounded()  // the header carries whole ms
        let older = now + 20 * Entitlement.day
        let newer = now + 50 * Entitlement.day
        var claim = ClaimState()
        claim.appliedHousehold = keys.householdId
        claim.entExp = older
        Family.saveState(claim)
        let stub = SlowFirstAnswer(blob: blob, older: older, newer: newer)
        SyncScheduler.transport = stub

        let model = AppModel()
        async let first: Void = model.runSync()
        async let second: Void = model.runSync()
        _ = await (first, second)

        XCTAssertEqual(stub.methods, ["GET", "GET"], "two read-only rounds")
        XCTAssertEqual(Family.loadState().entExp, newer, "the newer answer's E stays")
        XCTAssertEqual(model.settings.syncStatus.state, .ok, model.settings.syncStatus.describe)
    }
}
