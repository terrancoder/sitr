import SwiftUI

// The shared pieces of the app's look, one-to-one with the Android app's
// ui/Components.kt: screen container and titles, section labels, cards,
// the status hero, rows and buttons. Layout and colour only: nothing here
// reads settings or changes anything.

private let cardShape = RoundedRectangle(cornerRadius: 20, style: .continuous)
private let heroShape = RoundedRectangle(cornerRadius: 28, style: .continuous)

/// The screen container: a paper ScrollView, 20 pt sides / 16 pt top and bottom, readable width on iPad. With a `title` it starts with a `ScreenTitle`. On a tab root the navigation bar is hidden; on a pushed screen it stays (untitled) for the back button.
struct SitrScreen<Content: View>: View {
    var title: String?
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content
    @Environment(\.isPresented) private var isPushed

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: spacing) {
                    if let title { ScreenTitle(title).padding(.bottom, 2) }
                    content
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .environment(\.sitrScrollTo) { id in withAnimation { reader.scrollTo(id) } }
        }
        .sitrReadableScroll()
        .scrollDismissesKeyboard(.interactively)
        // With no navigation bar, paper behind the status bar so content
        // does not scroll under the clock.
        .safeAreaInset(edge: .top, spacing: 0) {
            if !isPushed { Color.clear.frame(height: 0).background(Theme.paper) }
        }
        .background(Theme.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(isPushed ? .automatic : .hidden, for: .navigationBar)
    }
}

/// Scrolls the enclosing SitrScreen to the view with this id (nil outside one):
/// a focused `sitrField()` brings its row above the keyboard.
private struct SitrScrollToKey: EnvironmentKey {
    static let defaultValue: ((AnyHashable) -> Void)? = nil
}

extension EnvironmentValues {
    var sitrScrollTo: ((AnyHashable) -> Void)? {
        get { self[SitrScrollToKey.self] }
        set { self[SitrScrollToKey.self] = newValue }
    }
}

/// The screen's own heading, in the display serif.
struct ScreenTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Theme.serif(.largeTitle))
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Small mono capitals over a group of cards; VoiceOver reads the text as written. Carries its own 10 pt top gap (22 pt with `SitrScreen`'s spacing).
struct SectionLabel: View {
    let text: String
    var color: Color = Theme.inkSoft
    init(_ text: String, color: Color = Theme.inkSoft) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(Theme.label)
            .tracking(0.9)
            .foregroundStyle(color)
            .padding(.leading, 4)
            .padding(.top, 10)
            .accessibilityLabel(text)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A paper card with a hairline: the container for every group (20 pt radius, 16 pt padding, 10 pt spacing).
struct SitrCard<Content: View>: View {
    var borderColor: Color = Theme.hairline
    var padding = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
    var spacing: CGFloat = 10
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: cardShape)
            .overlay(cardShape.strokeBorder(borderColor, lineWidth: 1))
    }
}

/// A card's own title.
struct CardTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Explanatory text under a control, in soft ink.
struct Note: View {
    let text: String
    var color: Color = Theme.inkSoft
    init(_ text: String, color: Color = Theme.inkSoft) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The hairline between rows inside a card.
struct RowDivider: View {
    var body: some View {
        Rectangle().fill(Theme.hairline.opacity(0.7)).frame(height: 1)
    }
}

/// A label with a switch, at least 48 pt tall; `strong` gives the label title weight. Pass the same (possibly gated) Binding a Toggle would take.
struct SwitchRow: View {
    let label: String
    @Binding var isOn: Bool
    var strong = false
    init(_ label: String, isOn: Binding<Bool>, strong: Bool = false) {
        self.label = label
        self._isOn = isOn
        self.strong = strong
    }

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(label)
                .font(strong ? .callout.weight(.semibold) : .body)
                .foregroundStyle(Theme.ink)
        }
        .tint(Theme.green)
        .frame(minHeight: 48)
    }
}

/// A status word with its mark: a tick when `ok`, a dash otherwise, so the two differ by shape as well as colour.
struct StatusWord: View {
    let text: String
    let ok: Bool
    let color: Color
    init(_ text: String, ok: Bool, color: Color) {
        self.text = text
        self.ok = ok
        self.color = color
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: ok ? "checkmark" : "minus")
                .font(.footnote.weight(.semibold))
                .accessibilityHidden(true)
            Text(text).font(.subheadline.weight(.semibold)).lineLimit(1)
        }
        .foregroundStyle(color)
    }
}

/// The status hero: a 28 pt block of one colour with fine rings in the corner (one gold when `goldRing`). Everything inside takes `content` as its colour.
struct HeroCard<Body: View>: View {
    let container: Color
    let content: Color
    var rings = true
    var goldRing = false
    @ViewBuilder var body_: Body

    init(
        container: Color, content: Color, rings: Bool = true, goldRing: Bool = false,
        @ViewBuilder body: () -> Body
    ) {
        self.container = container
        self.content = content
        self.rings = rings
        self.goldRing = goldRing
        self.body_ = body()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) { body_ }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(content)
            .background {
                if rings {
                    Canvas { ctx, size in
                        for i in 0..<6 {
                            let r = CGFloat(58 + 14 * i)
                            let rect = CGRect(x: size.width - 48 - r, y: 32 - r, width: 2 * r, height: 2 * r)
                            let color = goldRing && i == 2
                                ? Theme.Hero.gold.opacity(0.5) : content.opacity(0.16 - 0.016 * Double(i))
                            ctx.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: 1)
                        }
                    }
                    .accessibilityHidden(true)
                }
            }
            .background(container)
            .clipShape(heroShape)
    }
}

/// The round badge at the top of a hero or card: an SF Symbol on a 14% tint of its own colour (36 pt, 52 pt when `large`).
struct IconBadge: View {
    let systemName: String
    let tint: Color
    var large = false
    init(_ systemName: String, tint: Color, large: Bool = false) {
        self.systemName = systemName
        self.tint = tint
        self.large = large
    }

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: large ? 24 : 18, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: large ? 52 : 36, height: large ? 52 : 36)
            .background(tint.opacity(0.14), in: Circle())
            .accessibilityHidden(true)
    }
}

/// Title (serif heading) and one line of explanation inside a hero.
struct HeroText: View {
    let title: String
    let text: String
    let bodyColor: Color
    init(_ title: String, body: String, bodyColor: Color) {
        self.title = title
        self.text = body
        self.bodyColor = bodyColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(Theme.serif(.largeTitle))
                .accessibilityAddTraits(.isHeader)
            Text(text).font(.body).foregroundStyle(bodyColor)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Pill used by every button below: min 48 pt, optional SF Symbol, dims when disabled or pressed.
private struct PillStyle: ButtonStyle {
    var fill: Color?
    var foreground: Color
    var border: Color?
    var fullWidth = false

    func makeBody(configuration: Configuration) -> some View {
        Pill(configuration: configuration, style: self)
    }

    private struct Pill: View {
        let configuration: Configuration
        let style: PillStyle
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            // Disabled: neutral fill and soft ink, legible in both schemes
            // (a faded green fill hid its dark label in dark mode).
            configuration.label
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(isEnabled ? style.foreground : Theme.inkSoft)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .frame(maxWidth: style.fullWidth ? .infinity : nil, minHeight: 48)
                .background(style.fill.map { isEnabled ? $0 : Theme.hairline } ?? .clear, in: Capsule())
                .overlay {
                    if let border = style.border {
                        Capsule().strokeBorder(isEnabled ? border : Theme.rule, lineWidth: 1)
                    }
                }
                .contentShape(Capsule())
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}

private func pillLabel(_ text: String, _ icon: String?) -> some View {
    HStack(spacing: 8) {
        if let icon { Image(systemName: icon).accessibilityHidden(true) }
        Text(text)
    }
}

/// The filled button on a hero: the hero's content colour as its ground (`container`), `content` for the text.
struct HeroButton: View {
    let text: String
    var icon: String?
    let container: Color
    let content: Color
    let action: () -> Void
    init(_ text: String, icon: String? = nil, container: Color, content: Color, action: @escaping () -> Void) {
        self.text = text
        self.icon = icon
        self.container = container
        self.content = content
        self.action = action
    }

    var body: some View {
        Button(action: action) { pillLabel(text, icon) }
            .buttonStyle(PillStyle(fill: container, foreground: content, border: nil))
    }
}

/// The quiet second button on a hero: outlined in its content colour at 50%.
struct HeroOutlinedButton: View {
    let text: String
    var icon: String?
    let content: Color
    let action: () -> Void
    init(_ text: String, icon: String? = nil, content: Color, action: @escaping () -> Void) {
        self.text = text
        self.icon = icon
        self.content = content
        self.action = action
    }

    var body: some View {
        Button(action: action) { pillLabel(text, icon) }
            .buttonStyle(PillStyle(fill: nil, foreground: content, border: content.opacity(0.5)))
    }
}

/// The main action of a screen or card: full width, filled green. Disable with `.disabled(_:)`.
struct PrimaryButton: View {
    let text: String
    let action: () -> Void
    init(_ text: String, action: @escaping () -> Void) {
        self.text = text
        self.action = action
    }

    var body: some View {
        Button(text, action: action)
            .buttonStyle(PillStyle(fill: Theme.green, foreground: Theme.paper, border: nil, fullWidth: true))
    }
}

/// A secondary action at full width, outlined; `role: .destructive` makes it red. Disable with `.disabled(_:)`.
struct SecondaryButton: View {
    let text: String
    var role: ButtonRole?
    let action: () -> Void
    init(_ text: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.text = text
        self.role = role
        self.action = action
    }

    var body: some View {
        let color = role == .destructive ? Theme.alert : Theme.green
        Button(text, role: role, action: action)
            .buttonStyle(PillStyle(fill: nil, foreground: color, border: color, fullWidth: true))
    }
}

/// A tappable card that leads somewhere: badge, title, subtitle, chevron; `warning` turns the accent and edge red. Either pushes `destination` or runs `action`.
struct NavCard<Destination: View>: View {
    let icon: String
    let title: String
    let subtitle: String
    var warning = false
    private var action: (() -> Void)?
    private var destination: Destination?

    init(icon: String, title: String, subtitle: String, warning: Bool = false, @ViewBuilder destination: () -> Destination) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.warning = warning
        self.destination = destination()
    }

    var body: some View {
        Group {
            if let destination {
                NavigationLink { destination } label: { row }
            } else {
                Button { action?() } label: { row }
            }
        }
        .buttonStyle(.plain)
    }

    private var row: some View {
        let accent = warning ? Theme.alert : Theme.green
        return HStack(spacing: 12) {
            IconBadge(icon, tint: accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                Text(subtitle).font(.footnote).foregroundStyle(warning ? Theme.alert : Theme.inkSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.inkSoft)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 60)
        .background(Theme.card, in: cardShape)
        .overlay(cardShape.strokeBorder(warning ? accent.opacity(0.45) : Theme.hairline, lineWidth: 1))
        .contentShape(cardShape)
    }
}

extension NavCard where Destination == EmptyView {
    init(icon: String, title: String, subtitle: String, warning: Bool = false, action: @escaping () -> Void) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
        self.warning = warning
        self.action = action
        self.destination = nil
    }
}

/// The header card of a section that opens and closes: badge, title, one-line summary, turning chevron. `warning` turns the summary and edge red so a closed section never hides a fault.
struct SectionToggle: View {
    let icon: String
    let title: String
    let summary: String
    @Binding var isExpanded: Bool
    var warning = false

    var body: some View {
        let accent = warning ? Theme.alert : Theme.green
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
        } label: {
            HStack(spacing: 12) {
                IconBadge(icon, tint: accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.callout.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(summary).font(.footnote).foregroundStyle(warning ? accent : Theme.inkSoft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.inkSoft)
                    .rotationEffect(.degrees(isExpanded ? -90 : 90))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 64)
            .background(Theme.card, in: cardShape)
            .overlay(cardShape.strokeBorder(warning ? accent.opacity(0.45) : Theme.hairline, lineWidth: 1))
            .contentShape(cardShape)
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        .accessibilityHint(isExpanded ? "Collapses the section" : "Expands the section")
        .accessibilityAddTraits(.isHeader)
    }
}

/// A row inside a card that opens something: green text and a trailing icon, min 48 pt. Opens a `url`, pushes a `destination`, or runs an `action`.
struct LinkRow<Destination: View>: View {
    let text: String
    let systemImage: String
    private var url: URL?
    private var action: (() -> Void)?
    private var destination: Destination?

    init(_ text: String, systemImage: String = "chevron.right", @ViewBuilder destination: () -> Destination) {
        self.text = text
        self.systemImage = systemImage
        self.destination = destination()
    }

    var body: some View {
        Group {
            if let url {
                Link(destination: url) { row }
            } else if let destination {
                NavigationLink { destination } label: { row }
            } else {
                Button { action?() } label: { row }
            }
        }
        .buttonStyle(.plain)
    }

    private var row: some View {
        HStack(spacing: 12) {
            Text(text).font(.body.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: systemImage).font(.footnote.weight(.semibold)).accessibilityHidden(true)
        }
        .foregroundStyle(Theme.green)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

extension LinkRow where Destination == EmptyView {
    init(_ text: String, systemImage: String = "arrow.up.right", url: URL) {
        self.text = text
        self.systemImage = systemImage
        self.url = url
    }

    init(_ text: String, systemImage: String = "chevron.right", action: @escaping () -> Void) {
        self.text = text
        self.systemImage = systemImage
        self.action = action
    }
}
