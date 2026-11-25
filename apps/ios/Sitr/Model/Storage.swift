import Foundation
import Security
import SitrCore

/// Local persistence: settings in the App Group's UserDefaults (mirroring
/// the extension's storage.local keys, docs/data-flow.md), and the secrets
/// in the Keychain: the household key in use, its iCloud copy, and the Sitr
/// Family claim base. The blocker extension never needs any of them, so they
/// deliberately do NOT live in the group container. At-rest hygiene, not a
/// security boundary (threat-model T7).
///
/// iCloud Keychain (docs/sync-protocol.md §iCloud Keychain): the household
/// key IN USE is always this-device-only, so nothing done on another Apple
/// device can change or remove it. With the switch on (the default) a
/// separate synchronizable COPY holds the key and its household id; it is
/// read only to offer "Join this household" on a device in no household and
/// to restore the key of a household this device is in (a restored phone).
/// The claim base is split the same way: a device-only base in use, and a
/// synchronizable copy another device adopts only when it has no base. With
/// the switch off a device neither reads nor writes either copy (turning it
/// off deletes both copies). Device backups never carry
/// a this-device-only item; the settings (lists, PIN record, household id)
/// are in the App Group's defaults, which iOS does include in a backup.
enum Storage {
    static let appGroup = "group.com.sitrshield.sitr"

    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }

    static var groupContainer: URL? {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroup)
    }

    // MARK: - Keychain

    private static let secretAccount = "sitr-household-root-secret"
    private static let copyAccount = "sitr-household-key-icloud"
    private static let claimSecretAccount = "sitr-family-claim-secret"
    private static let baseCopyAccount = "sitr-family-claim-base-icloud"
    private static let iCloudKey = "keychainInICloud"
    /// The id of the household whose key is in use (App Group defaults, so a
    /// backup carries it while the device-only key does not).
    private static let householdIdKey = "householdId"
    /// Set once the single-slot layout (one key item, synchronizable with the
    /// switch on) has been split (upgradeKeyLayout).
    private static let layoutKey = "householdKeyLayout"

    /// "Keep the household key in iCloud Keychain" — on unless turned off.
    static var keychainInICloud: Bool {
        defaults.object(forKey: iCloudKey) as? Bool ?? true
    }

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: account]
    }

    #if DEBUG
    /// Tests: saves to these accounts fail, and the Keychain probe's answer.
    static var failingSaves: Set<String> = []
    static var probeStatusForTests: OSStatus?
    #endif

    /// After first unlock (background refresh needs it): synchronizable, or
    /// this-device-only. Replaces only an item of the same kind.
    @discardableResult
    private static func save(_ data: Data, account: String, synced: Bool) -> Bool {
        #if DEBUG
        if failingSaves.contains(account) { return false }
        #endif
        delete(account: account, synced: synced)
        var add = base(account)
        add[kSecValueData as String] = data
        add[kSecAttrSynchronizable as String] = synced
        add[kSecAttrAccessible as String] =
            synced ? kSecAttrAccessibleAfterFirstUnlock : kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    /// Always one kind: never "synchronizable any", which may return either.
    private static func load(account: String, synced: Bool) -> Data? {
        var query = base(account)
        query[kSecAttrSynchronizable as String] = synced
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    private static func delete(account: String, synced: Bool) {
        var query = base(account)
        query[kSecAttrSynchronizable as String] = synced
        SecItemDelete(query as CFDictionary)
    }

    /// Whether the item exists, whatever it holds (a copy this build cannot
    /// read still counts).
    private static func exists(account: String, synced: Bool) -> Bool {
        var query = base(account)
        query[kSecAttrSynchronizable as String] = synced
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    private static let probeAccount = "sitr-keychain-probe"

    /// Whether the Keychain can be read now; false before the first unlock
    /// (a background launch), when an item's attributes may be readable but
    /// its data is not. Decided by reading the data of a device-only item
    /// kept for this, written if missing: errSecInteractionNotAllowed (or a
    /// failed write) means locked, errSecItemNotFound only that it is new.
    static func keychainReadable() -> Bool {
        #if DEBUG
        if let status = probeStatusForTests { return status == errSecSuccess }
        #endif
        var query = base(probeAccount)
        query[kSecAttrSynchronizable as String] = false
        query[kSecReturnData as String] = true
        var data: AnyObject?
        switch SecItemCopyMatching(query as CFDictionary, &data) {
        case errSecSuccess: return true
        case errSecItemNotFound: return save(Data([1]), account: probeAccount, synced: false)
        default: return false
        }
    }

    /// A device-only key or base this device should have but does not yet
    /// (the upgrade has not found it): the old synchronizable item may be
    /// it, so it is not removed.
    private static var keyNotMigrated: Bool {
        (SettingsStore.load().household != nil || Family.createPending) && loadRootSecret() == nil
    }

    /// The old synchronizable key item exists (a key kept after leaving, on
    /// a device upgraded out of a household, has no copy: only this item).
    static var oldKeyItemExists: Bool {
        exists(account: secretAccount, synced: true)
    }

    /// Off deletes both iCloud copies (the household key's and the claim
    /// base's; the ones in use stay, on every device) and the old
    /// synchronizable items of the single-slot layout, which the upgrade
    /// leaves for devices still on an older build. On writes this device's
    /// base in use as the base copy, and, in a household and not a child
    /// device, its key in use as the key copy.
    static func setKeychainInICloud(_ on: Bool) {
        upgradeKeyLayout()  // before anything old is removed
        defaults.set(on, forKey: iCloudKey)
        if !on {
            deleteICloudCopy()
            delete(account: baseCopyAccount, synced: true)
            // Not while it may be this device's only base (upgrade not done).
            if defaults.bool(forKey: layoutKey) || load(account: claimSecretAccount, synced: false) != nil {
                delete(account: claimSecretAccount, synced: true)
            }
            return
        }
        if let base = load(account: claimSecretAccount, synced: false) {
            save(base, account: baseCopyAccount, synced: true)
        }
        if writesKeyCopy, let key = loadRootSecret() {
            saveICloudCopy(key)
        }
    }

    /// Only a device in a household, and not in the child role, writes the
    /// key copy (the copy is for the buyer's devices to rejoin and renew; a
    /// child device must not spread the key). Not a pending creation either.
    private static var writesKeyCopy: Bool {
        let settings = SettingsStore.load()
        return settings.household != nil && settings.role != "child"
    }

    // MARK: - Household key in use

    /// This device's key, device-only; also records its household id.
    @discardableResult
    static func saveRootSecret(_ secret: Data) -> Bool {
        guard save(secret, account: secretAccount, synced: false) else { return false }
        defaults.set(householdId(secret), forKey: householdIdKey)
        return true
    }

    /// Never a synchronizable item: another device's key is not this one's.
    static func loadRootSecret() -> Data? {
        load(account: secretAccount, synced: false)
    }

    /// The household this device is in, as recorded with its key.
    static var storedHouseholdId: String? {
        defaults.string(forKey: householdIdKey)
    }

    /// Leaving the household, or dropping a key made for a household whose
    /// creation was given up: the key in use goes. The iCloud copy stays
    /// (with the switch on it lets the user's devices rejoin).
    static func clearRootSecret() {
        delete(account: secretAccount, synced: false)
        defaults.removeObject(forKey: householdIdKey)
    }

    static func forgetRootSecret() { clearRootSecret() }

    private static func householdId(_ secret: Data) -> String? {
        if case .success(let keys) = SyncCrypto.deriveKeys(rootSecret: secret) { return keys.householdId }
        return nil
    }

    // MARK: - iCloud copy

    /// Copy encoding, version 1: 0x01 ‖ the 32-byte key ‖ the household id
    /// (32 lowercase hex characters, UTF-8). Read back only if the id is
    /// the one the key derives.
    static func encodeCopy(_ secret: Data) -> Data? {
        guard let id = householdId(secret) else { return nil }
        return Data([1]) + secret + Data(id.utf8)
    }

    static func decodeCopy(_ data: Data) -> (key: Data, householdId: String)? {
        let bytes = [UInt8](data)
        guard bytes.count == 1 + SyncCrypto.rootSecretBytes + 32, bytes[0] == 1 else { return nil }
        let key = Data(bytes[1...SyncCrypto.rootSecretBytes])
        let id = String(decoding: bytes[(1 + SyncCrypto.rootSecretBytes)...], as: UTF8.self)
        guard householdId(key) == id else { return nil }
        return (key, id)
    }

    /// Written when a household is created or joined with the switch on, and
    /// when the switch is turned on in a household. Never touches the key in use.
    @discardableResult
    static func saveICloudCopy(_ secret: Data) -> Bool {
        guard let data = encodeCopy(secret) else { return false }
        return save(data, account: copyAccount, synced: true)
    }

    /// nil with the switch off: such a device never reads a copy.
    static func loadICloudCopy() -> (key: Data, householdId: String)? {
        guard keychainInICloud else { return nil }
        return load(account: copyAccount, synced: true).flatMap(decodeCopy)
    }

    /// Switch off, or "Remove from iCloud Keychain" (also from the user's
    /// other devices), with the old synchronizable key item, unless that may
    /// still be this device's only key. Never touches the key in use.
    static func deleteICloudCopy() {
        delete(account: copyAccount, synced: true)
        if !keyNotMigrated { delete(account: secretAccount, synced: true) }
    }

    /// A device in a household with no key in use (restored from a backup:
    /// device-only items do not travel) takes the iCloud copy only if it is
    /// the copy of that same household. Returns the key adopted.
    static func adoptICloudCopy() -> Data? {
        guard loadRootSecret() == nil, let stored = storedHouseholdId,
            let copy = loadICloudCopy(), copy.householdId == stored,
            save(copy.key, account: secretAccount, synced: false)
        else { return nil }
        return copy.key
    }

    // MARK: - Upgrade from the single-slot layout

    /// Once, before anything reads a key: at launch, on foreground, at the
    /// start of every sync round (cheap once done). The old slots were
    /// `sitr-household-root-secret` and `sitr-family-claim-secret`
    /// themselves, synchronizable with the switch on. The old items are NOT
    /// removed here: a device still on an older build reads them as its key
    /// and base. Only the user removes them (switch off, "Remove from iCloud
    /// Keychain"). Order: the device-only item in use first (never over an
    /// existing one), then the copy, only if there is no copy yet (a newer
    /// one may be another device's new household), and the key copy only by
    /// a device in a household, not a child, with the switch on. Not done,
    /// and tried again later: with the Keychain locked (before the first
    /// unlock), after a failed save, and while the settings say "in a
    /// household" and no key was found (a restore whose old item has not
    /// synced in yet).
    static func upgradeKeyLayout() {
        guard !defaults.bool(forKey: layoutKey), keychainReadable() else { return }
        let inHousehold = SettingsStore.load().household != nil
        if let old = load(account: secretAccount, synced: true) {
            // In a household, or a creation still pending: the old slot was
            // this device's key, unless the household id recorded with the
            // settings (a newer backup) says it is another household's.
            let mine =
                (inHousehold || Family.createPending)
                && (storedHouseholdId.map { $0 == householdId(old) } ?? true)
            if mine, loadRootSecret() == nil, !save(old, account: secretAccount, synced: false) { return }
            if keychainInICloud, writesKeyCopy, loadRootSecret() == old,
                !exists(account: copyAccount, synced: true)
            {
                guard saveICloudCopy(old) else { return }
            }
        }
        if let old = load(account: claimSecretAccount, synced: true) {
            if load(account: claimSecretAccount, synced: false) == nil,
                !save(old, account: claimSecretAccount, synced: false)
            {
                return
            }
            if keychainInICloud, load(account: claimSecretAccount, synced: false) == old,
                !exists(account: baseCopyAccount, synced: true)
            {
                guard save(old, account: baseCopyAccount, synced: true) else { return }
            }
        }
        if inHousehold {
            guard let key = loadRootSecret() else { return }
            defaults.set(householdId(key), forKey: householdIdKey)
        }
        defaults.set(true, forKey: layoutKey)
    }

    // MARK: - Claim base (Sitr Family)

    /// The base in use: 32 bytes, device-only, the only base claim secrets
    /// are derived from. Never sent: each claim sends ClaimSecret.derive(base,
    /// household id). Found in this order: (1) the device-only item, always;
    /// (2) with the switch on, the iCloud copy if it is 32 bytes, adopted as
    /// the device-only item; (3) 32 new random bytes, plus the copy with the switch on.
    static func claimBase() -> Data? {
        if let inUse = load(account: claimSecretAccount, synced: false) { return inUse }
        let on = keychainInICloud
        if on, let copy = load(account: baseCopyAccount, synced: true), copy.count == 32 {
            return save(copy, account: claimSecretAccount, synced: false) ? copy : nil
        }
        let fresh = SyncCrypto.generateRootSecret()
        guard save(fresh, account: claimSecretAccount, synced: false) else { return nil }
        if on { save(fresh, account: baseCopyAccount, synced: true) }
        return fresh
    }
}
