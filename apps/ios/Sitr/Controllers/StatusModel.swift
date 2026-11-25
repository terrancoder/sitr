import Foundation
import SafariServices

/// Fail-visible protection status — the iOS twin of the extension's
/// badge derivation (status.ts semantics): derived from PROVEN facts,
/// never assumed; any uncertainty is red. Sync state is structurally
/// excluded — this type has no sync inputs.
enum BlockerStatus: Equatable {
    case active
    /// Enabled in Safari but the applied rules don't match the current
    /// settings — "needs reload", with a retry affordance.
    case stale
    case disabled
    /// The API errored — never optimistic.
    case unknown(String)
}

enum ScreenTimeStatus: Equatable {
    /// Never enabled by the user — a protection they didn't ask for
    /// isn't a failure (grey, not red).
    case off
    case active(mode: String)
    /// Was enabled, authorization since revoked — red, tap to fix.
    case revoked
    case unavailable
}

struct ProtectionSummary: Equatable {
    let blocker: BlockerStatus
    let screenTime: ScreenTimeStatus
    var dnsFilter: DnsFilterStatus = .off

    /// Safari stale only because an apply of a saved change is running.
    var safariUpdating = false

    /// Home's one card, by precedence: red (anything failing) > gold (DNS
    /// filter cannot read this network's DNS server) > grey (DNS filter
    /// starting) > grey (Safari loading a saved change) > green.
    enum Card: Equatable { case failing, noResolver, dnsStarting, safariUpdating, active }

    /// The Safari blocker is fine, or merely loading a change already saved.
    var blockerOK: Bool { blocker == .active || (safariUpdating && blocker == .stale) }

    var card: Card {
        if !blockerOK { return .failing }
        if case .revoked = screenTime { return .failing }
        if dnsFilter.isFailing { return .failing }
        if dnsFilter == .noResolver { return .noResolver }
        if dnsFilter == .starting { return .dnsStarting }
        if safariUpdating { return .safariUpdating }
        return .active
    }

    /// Green only when the user-required protections are proven.
    var overallActive: Bool { card == .active }
}

enum StatusModel {
    /// Safari's state query is completion-handler based; wrap it once
    /// here. A nil state is "we cannot verify" — surfaced as red, never
    /// optimistically treated as enabled.
    static func isBlockerEnabled() async -> Bool? {
        await withCheckedContinuation { continuation in
            SFContentBlockerManager.getStateOfContentBlocker(
                withIdentifier: BlockerController.blockerIdentifier
            ) { state, _ in
                continuation.resume(returning: state?.isEnabled)
            }
        }
    }

    /// Query Safari for the blocker's enablement + compare the persisted
    /// applied checksum against what current settings should produce.
    /// The stored checksum is trusted only after this foreground's check of
    /// the real rules file (BlockerController.verifyHeldRules).
    static func blockerStatus(settings: AppSettings) async -> BlockerStatus {
        blockerStatus(enabled: await isBlockerEnabled(), settings: settings)
    }

    static func blockerStatus(enabled: Bool?, settings: AppSettings) -> BlockerStatus {
        guard let enabled else {
            return .unknown("Safari did not report the blocker's state")
        }
        guard enabled else { return .disabled }

        switch BlockerController.expectedChecksum(settings) {
        case .failure(.fragments(let reason)), .failure(.write(let reason)):
            return .unknown(reason)
        case .success(let expected):
            return settings.appliedRulesChecksum == expected ? .active : .stale
        }
    }

    static func describe(_ status: BlockerStatus) -> String {
        switch status {
        case .active:
            return "Safari filtering enforced"
        case .stale:
            return "Safari filtering needs a reload — tap Fix"
        case .disabled:
            return "Blocker is off. Enable it: Settings → Apps → Safari → "
                + "Extensions → Sitr → Allow Extension"
        case .unknown(let reason):
            return "Cannot verify Safari filtering (\(reason))"
        }
    }
}
