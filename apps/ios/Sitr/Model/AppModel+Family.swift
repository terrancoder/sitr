import Foundation
import SitrCore
import StoreKit

/// Sitr Family in the app (docs/sync-protocol.md §What each client must
/// do, iOS): subscribe with StoreKit 2, claim, create the household, show
/// the pairing code; renew on Transaction.updates, on foreground and in the
/// background refresh (SyncScheduler.syncNow); restore with AppStore.sync().
/// The app never sets appAccountToken.
extension AppModel {
    /// One purchase/claim/create at a time: the purchase result and
    /// Transaction.updates can deliver the same transaction.
    private func serial(_ op: @escaping @MainActor () async -> Void) async {
        let previous = familyChain
        let task = Task { @MainActor in
            await previous?.value
            await op()
        }
        familyChain = task
        await task.value
    }

    func listenForTransactions() {
        Task.detached { [weak self] in
            for await update in Transaction.updates {
                await self?.handle(update)
            }
        }
    }

    private func handle(_ update: VerificationResult<Transaction>) async {
        let transaction = update.unsafePayloadValue
        guard Entitlement.Products.all.contains(transaction.productID) else { return }
        await serial { [self] in
            await refreshFamily()
            guard settings.household != nil else {
                // Nothing to renew yet: an active purchase waits, unfinished,
                // for "Create household"; anything else is done with.
                if !subscribed { await transaction.finish() }
                return
            }
            await runSync()
            await refreshFamily()
            // Finished once the claim got a token or a final answer; a
            // claim that could not reach the service leaves it for later.
            if Family.loadState().backoff == nil { await transaction.finish() }
        }
    }

    func refreshFamily() async {
        if products.isEmpty {
            products = ((try? await Product.products(for: Entitlement.Products.all)) ?? [])
                .sorted { $0.price < $1.price }
        }
        subscribed = await Family.isSubscribed()
        let state = Family.loadState()
        let now = Family.nowMs
        let inHousehold = settings.household != nil
        familyNotice = inHousehold ? ClaimPlan.notice(state, now: now) : .none
        familyEnd = inHousehold ? state.entExp : nil
        familyStopped = state.stopped
        offersReplace = inHousehold && ClaimPlan.offersReplace(state, now: now)
        iCloudKeyFound = !inHousehold && Storage.loadICloudCopy() != nil
        keychainInICloud = Storage.keychainInICloud
    }

    func subscribe(_ product: Product) async {
        familyMessage = nil
        let result: Product.PurchaseResult
        do {
            result = try await product.purchase()
        } catch {
            familyMessage = "The purchase did not go through: \(error.localizedDescription)"
            return
        }
        switch result {
        case .success(let verification):
            subscribed = true
            purchasedCredential = verification.jwsRepresentation
            if settings.household == nil {
                await createHousehold(credential: verification.jwsRepresentation)
            } else {
                // Subscribed again with a household: renew it (a lapsed one
                // claims with current: true and reopens). A new purchase is a
                // new credential: what this device knew about claims goes.
                Family.update { $0 = ClaimPlan.forgetClaims($0) }
                await retryFamilyClaim()
                if Family.loadState().backoff == nil { await finishUnfinished() }
            }
        case .pending:
            familyMessage = "The purchase is waiting for approval. The household is created once it goes through."
        case .userCancelled:
            break
        @unknown default:
            break
        }
    }

    /// Make the household's key (hence its id, which derives the claim
    /// secret), claim, create the household on the sync server, show the
    /// pairing code. The key is saved before the first claim and kept
    /// (Family.createPending) until the household exists: across refusals,
    /// a lost answer, an abandoned attempt and a relaunch, every retry
    /// derives the same claim secret and finds the same household.
    func createHousehold(replace: Bool = false, credential: String? = nil) async {
        await serial { [self] in
            guard SettingsStore.load().household == nil else {
                familyMessage = HouseholdView.alreadyInHousehold
                return
            }
            familyBusy = true
            defer { familyBusy = false }
            familyMessage = nil
            askReplace = false  // a question raised but never shown is not left set
            guard let secret = pendingHouseholdKey(), let id = Family.householdId(secret) else {
                familyMessage = "The household key could not be stored on this device."
                return
            }
            // The claim base, before the claim: a failed write is not "no
            // purchase". Nothing half-made blocks a retry (the pending key is
            // kept; no base was stored).
            guard Storage.claimBase() != nil else {
                familyMessage = HouseholdView.keyNotSaved
                return
            }
            let credential = credential ?? purchasedCredential
            Family.update { $0 = ClaimPlan.userRetry($0) }
            guard
                var outcome = await Family.claim(
                    householdId: id, current: false, replace: replace, credential: credential)
            else {
                familyMessage = "No Sitr Family purchase was found on this Apple Account. Subscribe, or use Restore Purchases."
                return
            }
            for attempt in 0..<2 {
                switch outcome {
                case .refused(.boundToOtherDevice, _) where !replace:
                    askReplace = true
                    // Stays if the question could not be shown (raised while
                    // another alert was closing); Create asks again.
                    familyMessage = HouseholdView.startHereNote
                    return
                case .refused(.replacementUsed, let retryAfter):
                    familyMessage = HouseholdView.replacementUsedAtCreate(retryAfter: retryAfter)
                    await finishUnfinished()  // finally refused
                    return
                case .refused(let reason, let retryAfter):
                    familyMessage = Family.text(reason, retryAfter: retryAfter)
                    await finishUnfinished()  // finally refused
                    return
                case .unavailable(let why):
                    familyMessage = "The subscription service could not be reached (\(why)). Try again in a moment."
                    return
                case .token(let token):
                    let client = SyncClient(
                        transport: SyncScheduler.transport, now: { Family.nowMs }, baseURL: Endpoints.sync)
                    let created = await client.syncOnce(
                        SyncInput(
                            rootSecret: secret,
                            local: Household.emptyState(deviceId: settings.deviceId, now: Family.nowMs),
                            maxSeenRev: 0, deviceId: settings.deviceId, entitlement: token.raw))
                    if created.status.state == .ok {
                        // The new household replaces any copy of another one;
                        // devices still in that one keep their own key.
                        if Storage.keychainInICloud { Storage.saveICloudCopy(secret) }
                        Family.update {
                            $0 = ClaimPlan.created($0, token: token, householdId: id, entExp: created.entExp)
                        }
                        await mutate { next in
                            next.household = created.state
                            next.role = "guardian"
                            next.childPolicy = nil  // never another household's
                            next.maxSeenRev = created.maxSeenRev
                            next.syncStatus = created.status
                        }
                        // Only once the household is stored: a kill before
                        // this leaves it pending, and the retry finds it with
                        // the same key. A leftover true in a household is
                        // harmless (join and create refuse in one; leave
                        // clears it).
                        Family.createPending = false
                        newPairingCode = PairingCode.encode(rootSecret: secret)
                        SyncScheduler.scheduleNext()
                        await finishUnfinished()
                        await refreshFamily()
                        return
                    }
                    guard created.refusal != nil else {
                        // Offline, a timeout, another error: the household may
                        // exist. Keep the key for the next attempt.
                        familyMessage =
                            "The household could not be created yet (\(created.status.error ?? "no answer")). Tap Create household to try again."
                        return
                    }
                    // A definite 402: no household was made with this key. The
                    // key stays pending: the claim may have bound its secret.
                    // token-used / -expired / -invalid / -required: claim
                    // once more, then retry the creation once.
                    if attempt == 0, created.refusal?.retryCreateWithNewClaim == true,
                        let again = await Family.claim(householdId: id, current: false, credential: credential)
                    {
                        outcome = again
                        continue
                    }
                    familyMessage =
                        created.refusal == .tokenUsed
                        ? HouseholdView.tokenUsedRefusal(tokenPer: token.per, now: Family.nowMs)
                        : "The household could not be created: \(created.refusal?.message ?? created.status.error ?? "unknown error")."
                    return
                }
            }
        }
    }

    /// The pending creation's key, or a new one saved as pending.
    private func pendingHouseholdKey() -> Data? {
        if Family.createPending, let pending = Storage.loadRootSecret() { return pending }
        let fresh = SyncCrypto.generateRootSecret()
        guard Storage.saveRootSecret(fresh) else { return nil }
        Family.createPending = true
        return fresh
    }

    private func finishUnfinished() async {
        for await result in Transaction.unfinished {
            let transaction = result.unsafePayloadValue
            if Entitlement.Products.all.contains(transaction.productID) { await transaction.finish() }
        }
    }

    func restorePurchases() async {
        familyMessage = nil
        do {
            try await AppStore.sync()
        } catch {
            familyMessage = "Restore did not complete: \(error.localizedDescription)"
        }
        Family.update { $0 = ClaimPlan.userRetry($0) }
        await refreshFamily()
        if settings.household != nil {
            await runSync()
            await refreshFamily()
        } else {
            familyMessage =
                familyMessage
                ?? (subscribed
                    ? HouseholdView.purchasesRestored
                    : "No active Sitr Family subscription was found on this Apple Account.")
        }
    }

    /// "Try again" after a refusal that waits for the user.
    func retryFamilyClaim() async {
        familyMessage = nil
        Family.update { $0 = ClaimPlan.userRetry($0) }
        await runSync()
        await refreshFamily()
    }

    /// Move the renewal to this device (replace: true). Asked first by the
    /// view: a rebind can be made only once in 180 days.
    func renewOnThisDevice() async {
        familyMessage = nil
        let lapsed = ClaimPlan.isLapsed(Family.loadState(), now: Family.nowMs)
        // No key in use: no claim; runSync adopts the copy or says so.
        if let id = Storage.loadRootSecret().flatMap(Family.householdId),
            case .refused(let reason, let retryAfter)? = await Family.claim(
                householdId: id, current: lapsed, replace: true)
        {
            familyMessage = Family.text(reason, retryAfter: retryAfter)
        }
        await runSync()
        await refreshFamily()
    }

    func setKeychainInICloud(_ on: Bool) async {
        familyMessage = nil
        Storage.setKeychainInICloud(on)
        await refreshFamily()
    }

    func joinFromICloudKey(asChild: Bool, givingUpPending: Bool = false) async {
        guard let copy = Storage.loadICloudCopy() else { return }
        await joinHousehold(secret: copy.key, asChild: asChild, givingUpPending: givingUpPending)
    }

    /// Read at the moment of a tap, not from the last refresh: a copy that
    /// synced in since is not missed. False with the switch off.
    func iCloudCopyExists() -> Bool {
        Storage.loadICloudCopy() != nil
    }

    /// Switching off out of a household removes a kept key: the copy, or
    /// the old synchronizable item of the single-slot layout.
    func keptKeyExists() -> Bool {
        iCloudCopyExists() || (Storage.keychainInICloud && Storage.oldKeyItemExists)
    }

    /// The copy in iCloud Keychain is this household's and this device is
    /// not a child device: after leaving, the user's devices can rejoin.
    func keepsRejoinableCopy() -> Bool {
        guard settings.role != "child", let id = Storage.storedHouseholdId else { return false }
        return Storage.loadICloudCopy()?.householdId == id
    }

    /// "Remove from iCloud Keychain" (asked first): the copy, with the old
    /// synchronizable item of the single-slot layout (from the user's other
    /// devices too); no key in use changes.
    func removeICloudKey() async {
        familyMessage = nil
        Storage.deleteICloudCopy()
        await refreshFamily()
    }
}
