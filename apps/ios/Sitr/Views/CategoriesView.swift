import SitrCore
import SwiftUI

/// Filter switches, as on Android's Filters screen. Adult, gambling and
/// dating are always on — rendered as fact, not as toggles. Turning a
/// switch off is loosening (PIN-gated via the ladder); turning one on
/// never is. Each section opens and closes; closed, its header says in
/// one line what is on.
struct CategoriesView: View {
    @EnvironmentObject var model: AppModel
    let attempt: (MutationKind, String, @escaping () -> Void) -> Void

    // Social media starts open so its switches are in view without a tap.
    @State private var searchOpen = false
    @State private var socialOpen = true
    @State private var optionalOpen = false

    var body: some View {
        SitrScreen(title: "Filter categories") {
            if model.settings.role == "child" {
                Note("Your guardian can set these from their phone. A change there replaces the switches below.")
                    .padding(.bottom, 6)
            }
            alwaysOnCard
                .padding(.bottom, 6)

            searchSection
            socialSection
            if !Self.availableOptionalLists.isEmpty {
                optionalSection
            }
        }
        .overlay(alignment: .top) {
            if model.safariUpdating { SafariUpdatingCapsule(dnsFilterOn: model.dnsFilterStatus == .on) }
        }
    }

    // MARK: - Always on

    private var alwaysOnCard: some View {
        SitrCard(borderColor: Theme.green.opacity(0.35)) {
            HStack(alignment: .top, spacing: 12) {
                IconBadge("lock.fill", tint: Theme.green)
                VStack(alignment: .leading, spacing: 2) {
                    CardTitle("Always on")
                    Text("Adult, gambling and dating blocking are always on. No allow entry opens them. \(Self.safeSearchLine)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// SafeSearch is not always on on iOS: only the DNS filter enforces it.
    static let safeSearchLine =
        DnsFilterText.available
        ? "While the DNS filter is on, \(DnsFilterText.safeSearchScope); without it, SafeSearch is not enforced."
        : "SafeSearch is \(HomeStatusView.safeSearch(.unavailable).detail)."

    // MARK: - Search results

    private var searchSection: some View {
        let strict = BlockerController.strictSearchHosts
        let strictOn = model.settings.strictSearch && strict != nil
        return Group {
            SectionToggle(
                icon: "magnifyingglass", title: "Search results",
                summary: strict == nil
                    ? "Strict Search is unavailable." : strictOn ? "Strict Search is on." : "Strict Search is off.",
                isExpanded: $searchOpen, warning: strict == nil)
            if searchOpen {
                SitrCard(padding: EdgeInsets(top: 6, leading: 16, bottom: 16, trailing: 16)) {
                    SwitchRow(
                        "Strict Search",
                        isOn: .init(
                            get: { strictOn },
                            set: { on in
                                let set: () -> Void = { Task { await model.setStrictSearch(on) } }
                                if on {
                                    attempt(.enableCategory, "", set)
                                } else {
                                    attempt(.disableCategory, "Turn off Strict Search", set)
                                }
                            }),
                        strong: true
                    )
                    .disabled(strict == nil)
                    if strict == nil {
                        Note(
                            "Unavailable: this list failed its integrity check, so Sitr will not use it. Reinstalling Sitr restores it.",
                            color: Theme.alert)
                    }
                    // The disclosure is part of the feature: it must not read
                    // as "hides everything about betting and adult content".
                    Text(Self.strictDisclosure(strict))
                        .font(.footnote)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    RowDivider()
                    Note(
                        Self.strictLeftAlone
                            + "\n\nText results are untouched everywhere. A search for a gambling or adult site still lists it — Sitr blocks the site itself, so the link will not open. Removing result text would mean reading the pages you visit, which Sitr is built never to do."
                    )
                }
            }
        }
    }

    static func strictDisclosure(_ strict: StrictSearchHosts?) -> String {
        let engines = strict?.enginesWithoutSafeMode ?? []
        return "Some search engines offer no SafeSearch setting"
            + (engines.isEmpty ? "" : " (\(engines.joined(separator: ", ")))")
            + ". This blocks the servers they load result images from, so explicit pictures do not appear. Image results on those engines will look broken — that is this setting working."
            // Mojeek serves its pages and its images from one host.
            + (strict?.hosts.contains("www.mojeek.com") == true
                ? " Mojeek loads its pages and images from the same server, so this blocks Mojeek completely." : "")
            + " \(DnsFilterText.reach)"
    }

    /// Android says SafeSearch is already forced on these; on iOS only the
    /// DNS filter forces it.
    static let strictLeftAlone =
        DnsFilterText.available
        ? "Google, Bing and DuckDuckGo are left alone: while the DNS filter is on, they use SafeSearch, so breaking their image search would filter nothing extra; without it, their image results are not filtered."
        : "Google, Bing and DuckDuckGo are left alone. SafeSearch is \(HomeStatusView.safeSearch(.unavailable).detail), so their image results are not filtered."

    // MARK: - Social media

    private var socialSection: some View {
        let broken = Self.unavailableMedia
        let on = Self.mediaSites.filter { model.settings.mediaOff.contains($0.key) && !broken.contains($0.key) }.count
        return Group {
            SectionToggle(
                icon: "eye.slash", title: "Social media",
                summary: "Images and video off on \(on) of \(Self.mediaSites.count) sites."
                    + (broken.isEmpty ? "" : " A list is unavailable."),
                isExpanded: $socialOpen, warning: !broken.isEmpty)
            if socialOpen {
                SitrCard(padding: EdgeInsets(top: 6, leading: 16, bottom: 16, trailing: 16), spacing: 0) {
                    ForEach(Self.mediaSites.indices, id: \.self) { i in
                        let site = Self.mediaSites[i]
                        SwitchRow(
                            "Images and video off on \(site.label)",
                            isOn: .init(
                                get: { model.settings.mediaOff.contains(site.key) && !broken.contains(site.key) },
                                set: { on in
                                    let set: () -> Void = {
                                        Task {
                                            await model.mutate {
                                                if on { $0.mediaOff.insert(site.key) } else { $0.mediaOff.remove(site.key) }
                                            }
                                        }
                                    }
                                    if on {
                                        attempt(.enableCategory, "", set)
                                    } else {
                                        attempt(.disableCategory, "Turn on images and video on \(site.label)", set)
                                    }
                                }))
                        .disabled(broken.contains(site.key))
                        if broken.contains(site.key) {
                            Note(
                                "Unavailable: this list failed its integrity check, so Sitr will not use it. Reinstalling Sitr restores it.",
                                color: Theme.alert)
                        }
                        RowDivider()
                    }
                    // Say what it is: all of a site's media, in Safari (and in
                    // its app through the DNS filter, which blocks the same
                    // <site>-media hosts by name).
                    Note(
                        (DnsFilterText.available
                            ? "Each switch blocks every picture and video on that site in Safari, and in its app too while the DNS filter is on — Sitr cannot tell which ones are explicit. Posts and text still load."
                            : "Each switch blocks every picture and video on that site in Safari — Sitr cannot tell which ones are explicit, and it cannot reach the sites' apps. Posts and text still load.")
                            + "\n\nTo hide only media X marks as sensitive, use X's own setting: Settings and privacy → Privacy and safety → Content you see."
                    )
                    .padding(.top, 12)
                }
                // Facebook, Instagram and TikTok get no switch (threat-model T12).
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "info.circle")
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkSoft)
                        .accessibilityHidden(true)
                    Note(
                        "Facebook, Instagram and TikTok aren't filtered inside their apps: Sitr only sees site names. Use Instagram Teen Accounts, TikTok Family Pairing, or app limits in Screen Time. Their websites can be blocked in Allow & block lists."
                    )
                }
                .padding(.horizontal, 4)
            }
        }
    }

    // MARK: - Optional lists

    private var optionalSection: some View {
        let lists = Self.availableOptionalLists
        let on = lists.filter { model.settings.optionalOn.contains($0.key) }.count
        return Group {
            SectionToggle(
                icon: "list.bullet", title: "Optional lists",
                summary: "\(on) of \(lists.count) on.",
                isExpanded: $optionalOpen)
            if optionalOpen {
                ForEach(lists, id: \.key) { list in
                    SitrCard(padding: EdgeInsets(top: 6, leading: 16, bottom: 16, trailing: 16)) {
                        SwitchRow(
                            list.label,
                            isOn: .init(
                                get: { model.settings.optionalOn.contains(list.key) },
                                set: { on in
                                    let set: () -> Void = {
                                        Task {
                                            await model.mutate {
                                                if on { $0.optionalOn.insert(list.key) } else { $0.optionalOn.remove(list.key) }
                                            }
                                        }
                                    }
                                    if on {
                                        attempt(.enableCategory, "", set)
                                    } else {
                                        attempt(.disableCategory, "Turn off \(list.label)", set)
                                    }
                                }),
                            strong: true)
                        Note("\(list.note) \(DnsFilterText.reach)")
                    }
                }
            }
        }
    }

    /// The "images and video off" sites — keys match the compiler's
    /// SITE_MEDIA_HOSTS and the bundled <key>-media.safari.json files.
    static let mediaSites: [(key: String, label: String)] = [
        ("x", "X"), ("reddit", "Reddit"), ("tumblr", "Tumblr"),
        ("pinterest", "Pinterest"), ("imgur", "Imgur"),
    ]

    /// Media sites whose <key>-media fragment is missing or fails verification:
    /// their switch is off and disabled (Android: the same). Checked once.
    static let unavailableMedia = Set(
        mediaSites.map(\.key).filter { !BlockerController.fragmentAvailable("\($0)-media") })

    /// Opt-in lists the compiler emits for Safari (blocklist/optional/
    /// lists.json) — keys match the bundled <key>.safari.json files. A new
    /// optional list needs only a row here; it is shown only when its
    /// fragment is bundled and verifies. Titles and notes match Android's
    /// OptionalLists.
    static let optionalLists: [(key: String, label: String, note: String)] = [
        (
            "violence", "Violent and hateful sites",
            "Blocks a list of gore sites and extremist hate sites. The list is old and incomplete: plenty of such sites are not on it. Off by default."
        )
    ]

    static let availableOptionalLists = optionalLists.filter {
        BlockerController.fragmentAvailable($0.key)
    }
}
