import SitrCore
import SwiftUI

/// The status home — green only when protection is PROVEN active; every
/// red state carries its reason and the fix. SafeSearch is enforced only
/// through the opt-in DNS filter; without it the row says it is not
/// available, stated, not hidden (threat-model T10). Sync state never
/// appears here. The other screens are on the tab bar; About is the
/// header's button.
struct HomeStatusView: View {
    @EnvironmentObject var model: AppModel
    let attempt: (MutationKind, String, @escaping () -> Void) -> Void
    let attemptAction: (DelayAction, String, @escaping () -> Void) -> Void
    let attemptJoin: (@escaping () -> Void) -> Void
    let requirePin: (String, @escaping () -> Void) -> Void
    /// Switches to the Screen Time tab.
    let showScreenTime: () -> Void

    var body: some View {
        let summary = ProtectionSummary(
            blocker: model.blockerStatus, screenTime: model.screenTimeStatus,
            dnsFilter: model.dnsFilterStatus, safariUpdating: model.safariUpdating)
        SitrScreen {
            header.padding(.bottom, 4)
            hero(summary)

            let failing = summary.card == .failing
            SectionLabel(
                failing ? "Not enforced right now" : "Enforced on this device",
                color: failing ? Theme.alert : Theme.inkSoft)
            enforcedCard

            SectionLabel("How this device is filtered")
            safariCard
            #if SITR_DNS_FILTER
            if model.dnsFilterStatus != .unavailable {
                NavCard(
                    icon: "network", title: "DNS filter",
                    subtitle: DnsFilterText.rowValue(model.dnsFilterStatus).text,
                    warning: model.dnsFilterStatus.isFailing || model.dnsFilterStatus == .noResolver
                ) {
                    DnsFilterView(attempt: attempt)
                }
                .accessibilityIdentifier("home.dnsFilter")
            }
            #endif
            screenTimeCard
            // Never "locked": Sitr has no lock on iOS (docs/sync-protocol.md
            // §`policy.child` on iOS); Screen Time's child mode is the
            // nearest thing, and the tab says what it covers.
            if model.settings.role == "child", model.screenTimeStatus == .off || model.screenTimeStatus == .revoked {
                Note(
                    "Sitr cannot lock an iPhone or iPad by itself. Screen Time with Family Sharing, the strongest protection iOS offers, is set up on the Screen Time tab."
                )
                .padding(.horizontal, 4)
            }
        }
        .refreshable { await model.refreshStatus() }
        .task { await model.refreshStatus() }
        .onReceive(NotificationCenter.default.publisher(for: DnsFilterController.statusDidChange)) { note in
            guard DnsFilterController.isOurStatusChange(note) else { return }
            Task { await model.refreshDnsFilter() }
        }
        // iOS posts nothing while a start hangs: look again after the limit.
        .task(id: model.dnsFilterStatus) {
            guard model.dnsFilterStatus == .starting else { return }
            try? await Task.sleep(nanoseconds: UInt64((DnsFilterController.startingLimit + 1) * 1_000_000_000))
            await model.refreshDnsFilter()
        }
    }

    static func activeLine(household: Bool, dnsFilterOn: Bool) -> String {
        switch (household, dnsFilterOn) {
        case (false, false): return "Filtering in Safari on this device. Nothing leaves it."
        case (true, false): return "Filtering in Safari on this device. Your household's settings sync in encrypted form; your browsing never leaves the device."
        case (false, true): return "Filtering in Safari and, through the DNS filter, in other apps on this device. Nothing is sent to Sitr; lookups go, unencrypted, to your network's own DNS."
        case (true, true): return "Filtering in Safari and, through the DNS filter, in other apps on this device. Your household's settings sync in encrypted form; lookups go, unencrypted, to your network's own DNS, never to Sitr."
        }
    }

    /// SafeSearch and YouTube Restricted Mode: enforced only by the DNS
    /// filter (safesearch-hosts.json). The detail says why when they are not.
    static func safeSearch(_ s: DnsFilterStatus) -> (enforced: Bool, detail: String, failing: Bool) {
        switch s {
        case .unavailable: return (false, "not available on iOS", false)
        case .off: return (false, "not available on iOS without the DNS filter", false)
        case .starting: return (false, "starting with the DNS filter", false)
        case .on, .noResolver: return (true, "Google, Bing, DuckDuckGo", false)
        case .switchedOff, .removed, .otherVPN, .stopped:
            return (false, "not enforced — the DNS filter is off", true)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(decorative: "SitrMark")
                .resizable()
                .scaledToFit()
                .frame(width: 30, height: 30)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Sitr")
                    .font(Theme.serif(.title, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("سِتْر")
                    .font(.title2)
                    .foregroundStyle(Theme.inkSoft)
            }
            Spacer(minLength: 8)
            NavigationLink {
                SettingsAboutView(attemptAction: attemptAction)
            } label: {
                Image(systemName: "info.circle")
                    .font(.title3)
                    .foregroundStyle(Theme.ink)
                    .frame(width: 48, height: 48)
                    .background(Theme.card, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 1))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("About & privacy")
        }
    }

    // MARK: - Hero

    @ViewBuilder private func hero(_ summary: ProtectionSummary) -> some View {
        switch summary.card {
        case .active:
            HeroCard(container: Theme.Hero.green, content: Theme.Hero.onGreen, goldRing: true) {
                IconBadge("lock.fill", tint: Theme.Hero.onGreen, large: true)
                VStack(alignment: .leading, spacing: 10) {
                    HeroText("Protection active", body: "Browse clean. Stay private.", bodyColor: Theme.Hero.onGreenSoft)
                    // In a household the encrypted household blob is synced
                    // (docs/data-flow.md), so "nothing leaves" would be false.
                    // With the DNS filter on, allowed lookups still go to the
                    // network's DNS in the clear, so say where they go and what
                    // Sitr sends. Wanted, not merely running: the card is green
                    // only once it is proven on (or fails closed).
                    Text(Self.activeLine(household: model.settings.household != nil, dnsFilterOn: model.dnsFilterStatus.isWanted))
                        .font(.footnote)
                        .foregroundStyle(Theme.Hero.onGreenSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Stable handle for the smoke test — the assertion must not
            // depend on user-facing wording.
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("status.active")
        case .failing:
            HeroCard(container: Theme.Hero.red, content: Theme.Hero.onRed) {
                IconBadge("lock.open.fill", tint: Theme.Hero.onRed, large: true)
                HeroText("Protection inactive", body: failingReason(summary), bodyColor: Theme.Hero.onRedSoft)
                if model.blockerStatus == .stale, !model.safariUpdating {
                    HeroButton(
                        "Fix — reload rules", icon: "arrow.clockwise",
                        container: Theme.Hero.onRed, content: Theme.Hero.redInk
                    ) {
                        Task { await model.mutate { _ in } }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("status.inactive")
        case .noResolver:
            quietHero(
                icon: "exclamationmark.shield", tint: Theme.gold,
                title: "Sites can't load on this network",
                text: "The DNS filter is on but could not read this network's DNS server, so it blocks lookups rather than let them through unfiltered, except for about two seconds during each new try. It keeps trying for about 16 minutes, and after that only when the network changes. To use this network without it, open the DNS filter row below and turn the filter off.",
                id: "status.noResolver")
        case .dnsStarting:
            quietHero(
                icon: "shield", tint: Theme.inkSoft, title: "DNS filter starting…",
                text: "Safari filtering is on. The DNS filter is starting; this turns green once iOS reports it running.",
                id: "status.starting")
        case .safariUpdating:
            // Saved already; Safari is compiling. Not green (not yet
            // proven), not red (nothing failed).
            quietHero(
                icon: "arrow.triangle.2.circlepath", tint: Theme.inkSoft, title: "Updating Safari rules…",
                text: SafariUpdatingText.line(dnsFilterOn: model.dnsFilterStatus == .on, repair: model.safariRepairing),
                id: "status.updating")
        }
    }

    /// Neither green nor red, and no rings (Android's "Filtering is off").
    private func quietHero(icon: String, tint: Color, title: String, text: String, id: String) -> some View {
        HeroCard(container: Theme.paper2, content: Theme.ink, rings: false) {
            IconBadge(icon, tint: tint, large: true)
            HeroText(title, body: text, bodyColor: Theme.ink)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }

    /// Say which protection failed: with Safari filtering fine and only
    /// Screen Time revoked, this card used to read "PROTECTION INACTIVE —
    /// Safari filtering enforced". A Safari update in progress shows on
    /// the Safari card, not here.
    private func failingReason(_ summary: ProtectionSummary) -> String {
        guard summary.blockerOK else {
            return StatusModel.describe(model.blockerStatus)
                + (model.blockerStatus == .stale
                    ? model.reloadError.map { "\nSafari said: \($0)" } ?? "" : "")
        }
        return model.dnsFilterStatus.isFailing
            ? "The DNS filter is not running: \(DnsFilterText.cardReason(model.dnsFilterStatus)). Open the DNS filter row below to turn it back on or stop using it."
            : "Screen Time access was revoked. Open the Screen Time row below to restore it or stop using it."
    }

    // MARK: - Enforced on this device

    private var enforcedCard: some View {
        // Adult, gambling and dating: whatever the Safari blocker enforces
        // (gambling and dating are always on, like adult).
        let safari = model.blockerStatus == .active
        let search = Self.safeSearch(model.dnsFilterStatus)
        return SitrCard(padding: EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16), spacing: 0) {
            ProtectionRow(icon: "eye.slash", label: "Adult content blocking", enforced: safari)
            RowDivider()
            ProtectionRow(
                icon: "magnifyingglass", label: "SafeSearch", detail: search.detail,
                detailColor: search.failing ? Theme.alert : Theme.inkSoft, enforced: search.enforced)
            RowDivider()
            ProtectionRow(icon: "play.rectangle", label: "YouTube Restricted Mode", enforced: search.enforced)
            RowDivider()
            ProtectionRow(icon: "dice", label: "Gambling", enforced: safari)
            RowDivider()
            ProtectionRow(icon: "heart", label: "Dating", enforced: safari)
        }
    }

    // MARK: - How this device is filtered

    private var safariStatus: (text: String, color: Color, ok: Bool) {
        switch model.blockerStatus {
        case _ where model.safariUpdating && (model.blockerStatus == .active || model.blockerStatus == .stale):
            return ("updating rules…", Theme.inkSoft, true)
        case .active: return ("enforced", Theme.green, true)
        case .stale: return ("needs reload", Theme.alert, false)
        case .disabled: return ("off — enable in Settings", Theme.alert, false)
        case .unknown: return ("unverified", Theme.alert, false)
        }
    }

    private var safariCard: some View {
        let status = safariStatus
        return SitrCard(
            borderColor: status.ok ? Theme.hairline : Theme.alert.opacity(0.45),
            padding: EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
        ) {
            HStack(spacing: 12) {
                IconBadge("safari", tint: status.ok ? Theme.green : Theme.alert)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Safari filtering").font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                    Text(status.text).font(.footnote).foregroundStyle(status.color)
                }
            }
            .frame(minHeight: 40)
            .accessibilityElement(children: .combine)
        }
    }

    private var screenTimeCard: some View {
        let (subtitle, warning): (String, Bool) = {
            switch model.screenTimeStatus {
            case .off: return ("off — optional", false)
            case .active(let mode): return ("enforced (\(mode))", false)
            case .revoked: return ("authorization revoked — tap to fix", true)
            case .unavailable: return ("unavailable in this build", false)
            }
        }()
        return NavCard(
            icon: "hourglass", title: "Screen Time filter", subtitle: subtitle, warning: warning,
            action: showScreenTime)
    }
}

/// One protection: what it is, and whether it is enforced right now. The
/// label wraps; the status word never does.
private struct ProtectionRow: View {
    let icon: String
    let label: String
    var detail: String?
    var detailColor = Theme.inkSoft
    let enforced: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.light))
                .foregroundStyle(Theme.inkSoft)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.body).foregroundStyle(Theme.ink)
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(detailColor)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StatusWord(
                enforced ? "Enforced" : "Off", ok: enforced,
                color: enforced ? Theme.green : Theme.inkSoft)
        }
        .padding(.vertical, 6)
        .frame(minHeight: 48)
        .accessibilityElement(children: .combine)
    }
}

/// "Updating Safari rules…": shown on Home, Filter categories and Allow &
/// block lists while Safari compiles a change that is already saved.
enum SafariUpdatingText {
    /// "Uses them already" only when the filter is actually running.
    /// `repair`: Sitr rewrites its rules on its own (the rules file check
    /// found them missing or changed); the user changed nothing.
    static func line(dnsFilterOn: Bool, repair: Bool = false) -> String {
        (repair
            ? "Sitr is writing its rules again. Safari is loading them, which can take several seconds."
            : "Your change is saved. Safari is loading the new rules, which can take several seconds.")
            + (dnsFilterOn ? " The DNS filter uses them already." : "")
    }
}
