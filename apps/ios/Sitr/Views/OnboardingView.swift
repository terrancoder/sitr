import SwiftUI

/// Three honest steps: what Sitr is; how to enable the Safari blocker
/// (with a live re-check when the app foregrounds); optional household
/// join. No purchase here: the subscription is sold on the Family tab,
/// in the app (never an external link). Android's
/// skeleton: a step bar, then the step's title, text and button.
struct OnboardingView: View {
    @EnvironmentObject var model: AppModel
    @State private var step = 0

    var body: some View {
        SitrScreen(spacing: 14) {
            StepBar(step: step).padding(.bottom, 10)
            switch step {
            case 0:
                EmblemTile().padding(.bottom, 2)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Sitr")
                        .font(Theme.serif(.largeTitle, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("سِتْر")
                        .font(.title)
                        .foregroundStyle(Theme.inkSoft)
                }
                Text("A family content filter whose privacy you can verify, not just trust.")
                    .font(Theme.serif(.title2))
                    .foregroundStyle(Theme.ink)
                Text("Sitr blocks adult, gambling and dating sites in Safari — entirely on this device.")
                    .foregroundStyle(Theme.ink)
                VStack(alignment: .leading, spacing: 8) {
                    Promise("No accounts.")
                    Promise("No analytics.")
                    Promise("No crash reports.")
                }
                Text(
                    """
                    Your browsing never leaves this device, in any tier. The \
                    blocklist is public and identical for every user, and the \
                    app is open source, so this is verifiable — not a promise.
                    """
                )
                .font(.subheadline)
                .foregroundStyle(Theme.inkSoft)
                PrimaryButton("Continue") { step = 1 }.padding(.top, 6)
            case 1:
                ScreenTitle("Enable the blocker")
                Text("Safari needs your permission to use Sitr's rules:")
                    .foregroundStyle(Theme.ink)
                SitrCard(spacing: 12) {
                    NumberedStep(n: 1, text: "Open Settings → Apps → Safari → Extensions")
                    NumberedStep(n: 2, text: "Tap Sitr")
                    NumberedStep(n: 3, text: "Turn on Allow Extension")
                    RowDivider()
                    statusHint
                }
                Text("Come back here — the status updates automatically.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkSoft)
                PrimaryButton("Continue") { step = 2 }.padding(.top, 6)
            default:
                ScreenTitle("Sitr Family (optional)")
                Text(
                    """
                    A household shares its allow/block lists and settings \
                    across devices, end-to-end encrypted — the sync server \
                    cannot read them. Join anytime from the Sitr Family \
                    screen with a pairing code from your family's guardian \
                    device, or create one there with a Sitr Family \
                    subscription.
                    """
                )
                .foregroundStyle(Theme.ink)
                if DnsFilterText.available {
                    Text("To filter other apps too and enforce SafeSearch, you can turn on the optional DNS filter later from the Home screen.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkSoft)
                }
                PrimaryButton("Finish") {
                    Task { await model.mutate { $0.onboarded = true } }
                }
                .padding(.top, 6)
            }
        }
        .task { await model.refreshStatus() }
        .onChange(of: step) { _ in
            Task { await model.refreshStatus() }
        }
    }

    @ViewBuilder private var statusHint: some View {
        switch model.blockerStatus {
        case .active, .stale:
            Label("Blocker enabled", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Theme.green)
        case .disabled:
            Label("Not enabled yet", systemImage: "circle")
                .foregroundStyle(Theme.inkSoft)
        case .unknown:
            Label("Checking…", systemImage: "circle.dotted")
                .foregroundStyle(Theme.inkSoft)
        }
    }
}

/// Where the reader is: one bar per step, the ones reached in green.
private struct StepBar: View {
    let step: Int
    private let steps = 3

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<steps, id: \.self) { i in
                Capsule()
                    .fill(i <= step ? Theme.green : Theme.rule)
                    .frame(height: 4)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(step + 1) of \(steps)")
    }
}

/// The logo as the home screen shows it: the emblem on a white tile. The
/// artwork is drawn for white, so the tile (and the light artwork) stay
/// in the dark appearance too.
private struct EmblemTile: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        Image(decorative: "SitrEmblem")
            .resizable()
            .scaledToFit()
            .frame(width: 64, height: 64)
            .environment(\.colorScheme, .light)
            .frame(width: 96, height: 96)
            .background(Color.white, in: shape)
            .overlay(shape.strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

/// One of the three things the app does not have, with a tick.
private struct Promise: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.green)
                .accessibilityHidden(true)
            Text(text).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
        }
    }
}

/// A numbered instruction inside the card.
private struct NumberedStep: View {
    let n: Int
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)")
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.green)
                .frame(minWidth: 24, minHeight: 24)
                .background(Theme.green.opacity(0.12), in: Circle())
            Text(text).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
