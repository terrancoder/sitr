import SitrCore
import SwiftUI

/// Every user-visible sentence about the DNS filter, in one place so the
/// docs and the store listing can quote them. Sentences used elsewhere in
/// the app are true in every filter state; ones that are not depend on
/// `DnsFilterText.available` (compile time) or the live status.
enum DnsFilterText {
    #if SITR_DNS_FILTER
        static let available = true
    #else
        static let available = false
    #endif

    /// Exactly what safesearch-hosts.json maps.
    static let safeSearchScope = "Google, Bing and DuckDuckGo use SafeSearch, and YouTube uses Restricted Mode"

    static func rowValue(_ s: DnsFilterStatus) -> (text: String, color: Color) {
        switch s {
        case .unavailable, .off: return ("off — optional", Theme.inkSoft)
        case .starting: return ("starting…", Theme.inkSoft)
        case .on: return ("on", Theme.green)
        case .noResolver: return ("on, but this network's DNS server could not be read", Theme.alert)
        case .switchedOff: return ("on, but switched off in iOS Settings", Theme.alert)
        case .removed: return ("removed in iOS Settings", Theme.alert)
        case .otherVPN: return ("off — another VPN is in use", Theme.alert)
        case .stopped: return ("stopped — tap for the reason", Theme.alert)
        }
    }

    /// Why it is not running, for the red status card on Home.
    static func cardReason(_ s: DnsFilterStatus) -> String {
        switch s {
        case .switchedOff: return "it was switched off in iOS Settings"
        case .removed: return "its VPN configuration was removed in iOS Settings"
        case .otherVPN: return "another VPN is in use"
        case .stopped(let reason):
            return "it stopped (\(reason.hasSuffix(".") ? String(reason.dropLast()) : reason))"
        case .unavailable, .off, .starting, .on, .noResolver: return "it is not on"
        }
    }

    static func detail(_ s: DnsFilterStatus) -> String {
        switch s {
        case .unavailable, .off:
            return "Off. Turn it on to filter the sites that other apps on this device look up, not only Safari, and to enforce SafeSearch."
        case .starting:
            return "Starting. iOS is bringing the filter up."
        case .on:
            return "On. Sites that apps on this device look up are filtered. \(safeSearchScope)."
        case .noResolver:
            return "On, but the filter could not read this network's DNS server, so sites will not load on this network: the filter blocks lookups rather than let them through unfiltered, except for about two seconds during each new try. It keeps trying for about 16 minutes, and after that only when the network changes. To use this network without the filter, turn it off."
        case .switchedOff:
            return "The DNS filter was switched off in iOS Settings, so other apps are not filtered and SafeSearch is not enforced. Turn it back on here, or stop using it."
        case .removed:
            return "The DNS filter's VPN configuration was removed in iOS Settings, so other apps are not filtered and SafeSearch is not enforced. Turning it back on asks iOS's permission again."
        case .otherVPN:
            return "Another VPN is in use. iOS allows one VPN at a time, so the DNS filter is off. Turning it back on here switches the other VPN off."
        case .stopped(let reason):
            return "The DNS filter is not running (\(reason.hasSuffix(".") ? String(reason.dropLast()) : reason)). Turn it back on here, or stop using it."
        }
    }

    /// The disclosure shown before iOS's permission prompt and under
    /// "About the DNS filter" (App Review 5.4).
    static let disclosure: [(heading: String, body: String)] = [
        (
            "What it does",
            "The DNS filter extends Sitr beyond Safari. When an app on this device looks up a site's name, the filter checks it against the same lists and settings as Sitr's Safari blocker, and blocked sites don't load. \(safeSearchScope)."
        ),
        (
            "What it sees",
            "The names of the sites that apps on this device look up — names only, never what is on the pages. It decides on this device. It logs and stores none of them, and sends none to Sitr or to any other company; allowed lookups go to your network's DNS server (below)."
        ),
        (
            "Where lookups go",
            "Allowed lookups, and the filter's own lookups of the SafeSearch addresses, go to your network's own DNS server, unencrypted, so your network operator can see the names — as it can whenever a device uses the network's DNS. The filter involves no Sitr server and no other company's server."
        ),
        (
            "Why iOS says VPN",
            "Apple's VPN interface is the only way an app can filter lookups on iOS. So iOS asks your permission to add a VPN configuration, lists the filter under VPN in Settings, and shows a VPN badge in Control Center while the filter is on. Only lookups go through it, and it ends on this device: there is no VPN server."
        ),
    ]

    static let limits = [
        "Apps that use their own encrypted DNS are not covered.",
        "For about half a second when the network changes (for example, from Wi-Fi to mobile data), and for up to a few seconds if the new network is slow to announce its DNS server, lookups are not filtered. The same happens for up to about two seconds each time the filter reads the network's DNS server again on the same network.",
        "iOS allows only one VPN at a time: turning on another VPN app switches this filter off.",
        "Anyone with this device's passcode can switch it off in iOS Settings. Sitr then shows it as off.",
    ]

    static let dohTitle = "Block encrypted-DNS bypass"
    static let dohNote =
        "Some browsers and apps have a \"secure DNS\" setting that sends lookups to an outside encrypted DNS service, which skips the DNS filter. With this on, the DNS filter refuses to look up the addresses of well-known services of that kind, so that setting stops working instead of quietly skipping the filter: pages may then fail to load until it is set back to automatic or off. A connection already open can keep working for some minutes. It cannot stop a service entered as an IP address, or one that is not on the list. Off unless you turn it on; it works only while the DNS filter is on."

    /// Where Safari-blocker lists also apply: appended to notes that used
    /// to say "Safari only".
    static let reach =
        available
        ? "It applies in Safari, and in other apps while the DNS filter is on."
        : "On iOS it works in Safari only."
}

#if SITR_DNS_FILTER
/// The disclosure text: what it does, what it sees, where lookups go, the
/// VPN prompt, and the limits.
struct DnsFilterAboutText: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(DnsFilterText.disclosure, id: \.heading) { part in
                VStack(alignment: .leading, spacing: 4) {
                    CardTitle(part.heading)
                    Text(part.body).font(.subheadline).foregroundStyle(Theme.ink)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                CardTitle("Limits")
                ForEach(DnsFilterText.limits, id: \.self) { limit in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").accessibilityHidden(true)
                        Text(limit)
                    }
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Shown before iOS's VPN permission prompt can appear; only its explicit
/// "Turn on" proceeds.
struct DnsFilterDisclosureSheet: View {
    let onTurnOn: () -> Void
    let onCancel: () -> Void

    var body: some View {
        NavigationStack {
            SitrScreen(title: "DNS filter", spacing: 14) {
                SitrCard(spacing: 0) { DnsFilterAboutText() }
                PrimaryButton("Turn on", action: onTurnOn)
                    .accessibilityIdentifier("dnsfilter.disclosure.turnOn")
                    .accessibilityHint("iOS then asks permission to add the VPN configuration.")
                Note("Next, iOS asks permission to add a VPN configuration named \"Sitr DNS filter\".")
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now", action: onCancel)
                }
            }
        }
    }
}

/// The DNS filter screen: honest status, on/off, the opt-in encrypted-DNS
/// list, and the disclosure. Turning it on is free; turning it off (or
/// "stop using it" after iOS switched it off) and turning the encrypted-
/// DNS list off are loosening changes and go through `attempt`
/// (.disableCategory: refused on a child device, then the wait, then the
/// PIN), exactly like Android's "Turn off protection".
struct DnsFilterView: View {
    @EnvironmentObject var model: AppModel
    let attempt: (MutationKind, String, @escaping () -> Void) -> Void
    @State private var showDisclosure = false
    @State private var working = false
    @State private var aboutOpen = false

    private var status: DnsFilterStatus { model.dnsFilterStatus }

    var body: some View {
        SitrScreen(title: "DNS filter", spacing: 14) {
            statusHero

            switch status {
            case .unavailable, .off:
                PrimaryButton("Turn on the DNS filter…") { beginTurnOn() }
                    .accessibilityHint("Shows what the filter does before iOS asks permission.")
            case .on, .starting, .noResolver:
                SecondaryButton("Turn off the DNS filter", role: .destructive) { turnOff() }
            case .switchedOff, .removed, .otherVPN, .stopped:
                PrimaryButton("Turn the DNS filter back on") { beginTurnOn() }
                // Someone who switched it off on purpose must be able to
                // tell Sitr so, with the same gate as turning it off.
                SecondaryButton("Stop using the DNS filter", role: .destructive) { turnOff() }
            }

            if status.isWanted {
                SectionLabel("Encrypted DNS")
                SitrCard(padding: EdgeInsets(top: 6, leading: 16, bottom: 16, trailing: 16)) {
                    SwitchRow(
                        DnsFilterText.dohTitle,
                        isOn: .init(
                            get: { model.settings.optionalOn.contains("doh") },
                            set: { on in
                                let set: () -> Void = {
                                    Task {
                                        await model.mutate {
                                            if on { $0.optionalOn.insert("doh") } else { $0.optionalOn.remove("doh") }
                                        }
                                    }
                                }
                                if on {
                                    attempt(.enableCategory, "", set)
                                } else {
                                    attempt(.disableCategory, "Turn off \(DnsFilterText.dohTitle)", set)
                                }
                            }),
                        strong: true)
                    Note(DnsFilterText.dohNote)
                }
            }

            SectionLabel("About")
            SectionToggle(
                icon: "info.circle", title: "About the DNS filter",
                summary: "What it does, what it sees, and its limits", isExpanded: $aboutOpen)
            if aboutOpen {
                SitrCard(spacing: 0) { DnsFilterAboutText() }
            }

            #if DEBUG
                SectionLabel("Debug builds only")
                NavCard(icon: "stethoscope", title: "Diagnostics", subtitle: "The tunnel's diagnostics file") {
                    DnsFilterDebugView()
                }
            #endif
        }
        .disabled(working)
        .task { await model.refreshDnsFilter() }
        .onReceive(NotificationCenter.default.publisher(for: DnsFilterController.statusDidChange)) { note in
            guard DnsFilterController.isOurStatusChange(note) else { return }
            Task { await model.refreshDnsFilter() }
        }
        .sheet(isPresented: $showDisclosure) {
            DnsFilterDisclosureSheet(
                onTurnOn: {
                    showDisclosure = false
                    turnOn()
                },
                onCancel: { showDisclosure = false }
            )
            .sitrAppearance()
            .tint(Theme.green)
        }
    }

    /// On: green hero. Not running although wanted: red. Otherwise quiet
    /// (no rings); a network whose DNS server cannot be read gets a gold
    /// badge and Home's wording for it.
    @ViewBuilder private var statusHero: some View {
        Group {
            if status == .on {
                HeroCard(container: Theme.Hero.green, content: Theme.Hero.onGreen, goldRing: true) {
                    IconBadge("checkmark.shield.fill", tint: Theme.Hero.onGreen, large: true)
                    HeroText("DNS filter is on", body: heroBody, bodyColor: Theme.Hero.onGreenSoft)
                }
            } else if status.isFailing {
                HeroCard(container: Theme.Hero.red, content: Theme.Hero.onRed) {
                    IconBadge("exclamationmark.shield.fill", tint: Theme.Hero.onRed, large: true)
                    HeroText("DNS filter is not running", body: DnsFilterText.detail(status), bodyColor: Theme.Hero.onRedSoft)
                }
            } else {
                let title: String = {
                    switch status {
                    case .starting: return "DNS filter starting…"
                    case .noResolver: return "Sites can't load on this network"
                    default: return "DNS filter is off"
                    }
                }()
                HeroCard(container: Theme.paper2, content: Theme.ink, rings: false) {
                    IconBadge(
                        status == .noResolver ? "exclamationmark.shield" : "network",
                        tint: status == .noResolver ? Theme.gold : Theme.inkSoft, large: true)
                    HeroText(title, body: heroBody, bodyColor: Theme.ink)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dnsfilter.status")
    }

    /// The hero's title already says "on" / "off" / "starting", so the
    /// detail's opening one-word sentence would only repeat it.
    private var heroBody: String {
        let d = DnsFilterText.detail(status)
        for word in ["Off. ", "On. ", "Starting. "] where d.hasPrefix(word) {
            return String(d.dropFirst(word.count))
        }
        return d
    }

    /// The disclosure comes first whenever iOS would ask permission.
    private func beginTurnOn() {
        Task {
            if await DnsFilterController.needsPermission() {
                showDisclosure = true
            } else {
                turnOn()
            }
        }
    }

    private func turnOn() {
        working = true
        Task {
            await model.turnDnsFilterOn()
            working = false
        }
    }

    private func turnOff() {
        attempt(.disableCategory, "Turn off the DNS filter") {
            working = true
            Task {
                await model.turnDnsFilterOff()
                working = false
            }
        }
    }
}
#endif
