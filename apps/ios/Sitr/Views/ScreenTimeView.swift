import SitrCore
import SwiftUI

/// Screen Time opt-in with the two modes plainly compared — individual is
/// friction the owner can undo; child mode is the real tamper story. Laid
/// out like Android's Child lock tab: a status hero, what it covers and
/// what it does not, then the actions.
struct ScreenTimeSetupView: View {
    @EnvironmentObject var model: AppModel
    let attempt: (MutationKind, String, @escaping () -> Void) -> Void
    @State private var working = false

    private var status: ScreenTimeStatus { model.screenTimeStatus }

    var body: some View {
        SitrScreen(title: "Screen Time", spacing: 14) {
            hero

            if status != .unavailable {
                SitrCard {
                    CardTitle("What it covers")
                    ForEach(Self.covers, id: \.self) { BulletLine(icon: "checkmark", text: $0, tint: Theme.green) }
                }
                SitrCard {
                    CardTitle("Not covered")
                    ForEach(Self.notCovered, id: \.self) {
                        BulletLine(icon: "exclamationmark.triangle", text: $0, tint: Theme.inkSoft)
                    }
                }
            }

            SectionLabel("Choose a mode")
            SitrCard(spacing: 12) {
                if case .active = status {
                    SecondaryButton("Protect this device (mine)") { enable(child: false) }
                } else {
                    PrimaryButton("Protect this device (mine)") { enable(child: false) }
                }
                Note("You can revoke this yourself in Settings — it adds friction, not a lock.")
                RowDivider()
                SecondaryButton("Protect a child's device (Family Sharing)") { enable(child: true) }
                Note("Enabling and disabling require parent approval — the strongest protection iOS offers.")
            }

            if case .active("child") = status {
                Note(
                    "To turn this off, remove Sitr's Screen Time access in iOS "
                        + "Settings. On a child's device that needs the parent's approval.")
            }
            // Shown while active AND while revoked: after the user revokes
            // access in iOS Settings this is the only way to tell Sitr the
            // filter is no longer wanted — without it Home stayed red for
            // good. Switching it off loosens protection, so it takes the
            // same gate as switching a category off (refused on a child
            // device, PIN when one is set).
            if canSwitchOffHere {
                SecondaryButton(
                    status == .revoked
                        ? "Stop using Screen Time filtering"
                        : "Turn Screen Time filtering off",
                    role: .destructive
                ) {
                    attempt(.disableCategory, "Turn off Screen Time filtering") {
                        ScreenTimeController.disable()
                        Task { await model.refreshStatus() }
                    }
                }
            }

            // Android's "Open Sitr Family" card; this view has no way to
            // switch tabs, so it only says where to go. A child device cannot set the PIN, and turning off is refused
            // there anyway, so it gets no card.
            if status != .unavailable, let pinNote {
                SitrCard {
                    Text(pinNote)
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .disabled(working)
    }

    // MARK: - Hero

    @ViewBuilder private var hero: some View {
        switch status {
        case .active(let mode):
            HeroCard(container: Theme.Hero.green, content: Theme.Hero.onGreen, goldRing: true) {
                heroBody(
                    icon: "checkmark.shield.fill", badge: Theme.Hero.onGreen, title: "Screen Time filter is on",
                    text: mode == "child"
                        ? "Child mode (Family Sharing): turning it off needs a parent's approval."
                        : "Individual mode: this device's owner can revoke it in Settings.",
                    soft: Theme.Hero.onGreenSoft)
            }
        case .revoked:
            HeroCard(container: Theme.Hero.red, content: Theme.Hero.onRed) {
                heroBody(
                    icon: "exclamationmark.triangle.fill", badge: Theme.Hero.onRed, title: "Screen Time filter is NOT on",
                    text: "Screen Time access was revoked. Choose a mode below to restore it, or stop using it.",
                    soft: Theme.Hero.onRedSoft)
            }
        case .off:
            // Neither green nor red, and no rings (as Home's quiet states).
            HeroCard(container: Theme.paper2, content: Theme.ink, rings: false) {
                heroBody(icon: "hourglass", badge: Theme.inkSoft, title: "Screen Time filter is off", text: Self.intro, soft: Theme.ink)
            }
        case .unavailable:
            HeroCard(container: Theme.paper2, content: Theme.ink, rings: false) {
                heroBody(
                    icon: "hourglass", badge: Theme.inkSoft, title: "Screen Time is unavailable",
                    text: "Screen Time is not available in this build. It is optional — the Safari blocker works without it.",
                    soft: Theme.ink)
            }
        }
    }

    /// Android's Child lock hero: badge and title on one row, then the text.
    private func heroBody(icon: String, badge: Color, title: String, text: String, soft: Color) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                IconBadge(icon, tint: badge, large: true)
                Text(title)
                    .font(Theme.serif(.title2))
                    .accessibilityAddTraits(.isHeader)
            }
            Text(text).font(.body).foregroundStyle(soft)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Copy (docs/mobile.md, "iOS: content blocker, Screen Time and DNS filter")

    static var intro: String {
        """
        Screen Time extends filtering beyond Safari to other \
        browsers, using Apple's adult filter plus the first \
        \(ScreenTimeController.domainCap) sites on your block lists. \
        Sitr's gambling and dating lists are too large for it, so \
        Screen Time does not carry those categories. It is \
        optional — the Safari blocker works without it.
        """
            + (DnsFilterText.available
                ? " Gambling and dating are filtered in Safari, and in other apps while the DNS filter is on."
                : " Those categories are filtered in Safari only.")
    }

    static let covers = [
        "Apple's own adult filter, system-wide in WebKit browsers — not only Safari.",
        "The first \(ScreenTimeController.domainCap) sites on your block lists.",
        "Your allow entries, passed to Apple's filter as exceptions — except sites on Sitr's adult, gambling or dating lists.",
        "In child mode (Family Sharing), turning it off needs a parent's approval.",
    ]

    static var notCovered: [String] {
        [
            "Sitr's gambling, dating and media lists: Screen Time does not carry them. Outside Safari, "
                + "gambling and dating get Apple's filter only."
                + (DnsFilterText.available ? " The DNS filter covers them in other apps while it is on." : ""),
            "In individual mode the device owner can revoke it in Settings: friction, not a lock.",
        ]
    }

    private var pinNote: String? {
        let s = model.settings
        if s.household == nil || s.role == nil {
            return "The guardian PIN is part of Sitr Family. To set one, join a household on the Family tab."
        }
        guard s.role == "guardian", s.household?.pin == nil else { return nil }
        return "Set a guardian PIN on the Family tab: turning Screen Time filtering off here then needs it."
    }

    /// Child mode is ended in iOS Settings, where it needs the parent's
    /// approval — an in-app switch would be a way around exactly that.
    /// Once access HAS been revoked there, the button below only tells
    /// Sitr to stop expecting it.
    private var canSwitchOffHere: Bool {
        switch status {
        case .revoked: return true
        case .active(let mode): return mode != "child"
        case .off, .unavailable: return false
        }
    }

    private func enable(child: Bool) {
        working = true
        Task {
            if let error = await ScreenTimeController.enable(
                child: child, settings: model.settings)
            {
                model.lastError = error
            }
            await model.refreshStatus()
            working = false
        }
    }
}

/// One line of a list inside a card: a small mark, then the text (Android's BulletLine).
private struct BulletLine: View {
    let icon: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
