import SitrCore
import SwiftUI

/// One allow or block list in its own card, as Android's DomainListEditor:
/// badge and title, the field with its Add button, the caller's error, then
/// one row per site with a remove button. Layout only: the caller owns the
/// typed text and the error, and does every check, refusal and gate in
/// `onAdd` / `onRemove`. Editing the text clears the error.
struct DomainListEditor: View {
    /// Allow is green with a tick, block red with a barred circle: told
    /// apart by the mark as well as the colour.
    enum Tone {
        case allow, block
        var color: Color { self == .allow ? Theme.green : Theme.alert }
        var mark: String { self == .allow ? "checkmark" : "nosign" }
    }

    let title: String
    let tone: Tone
    let domains: [String]
    @Binding var input: String
    @Binding var error: String?
    /// A line under the field, for the household allow list's explainer.
    var note: String?
    let onAdd: () -> Void
    let onRemove: (String) -> Void

    var body: some View {
        SitrCard(borderColor: tone.color.opacity(0.5)) {
            HStack(spacing: 10) {
                IconBadge(tone.mark, tint: tone.color)
                CardTitle(title)
            }
            HStack(spacing: 8) {
                TextField("example.com", text: $input)
                    .font(.body.monospaced())
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit(onAdd)
                    .onChange(of: input) { _ in error = nil }
                    .sitrField()
                Button(action: onAdd) {
                    Text("Add")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.paper)
                        .padding(.horizontal, 18)
                        .frame(minHeight: 56)
                        .background(tone.color, in: sitrFieldShape)
                        .contentShape(sitrFieldShape)
                }
                .buttonStyle(.plain)
            }
            if let error {
                Note(error, color: Theme.alert)
                if error == AdultList.refusal {
                    LinkRow("Report a wrongly blocked site", url: SupportLinks.unblockRequest)
                }
            }
            if let note { Note(note) }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(domains, id: \.self) { domain in
                    RowDivider()
                    HStack(spacing: 10) {
                        Image(systemName: tone.mark)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(tone.color)
                            .accessibilityHidden(true)
                        Text(domain)
                            .font(.subheadline.monospaced())
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button { onRemove(domain) } label: {
                            Image(systemName: "xmark")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.inkSoft)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(domain)")
                    }
                    .frame(minHeight: 48)
                }
                if domains.isEmpty { Note("None yet.") }
            }
        }
    }
}

/// The corner of a text field and of the button beside it (Android's FieldShape).
let sitrFieldShape = RoundedRectangle(cornerRadius: 14, style: .continuous)

extension View {
    /// The outlined field of the Lists and Family cards: 14 pt corner, at least 56 pt tall.
    func sitrField() -> some View { modifier(SitrField()) }
}

private struct SitrField: ViewModifier {
    @FocusState private var focused: Bool
    @Environment(\.sitrScrollTo) private var scrollTo
    @State private var scrollID = UUID()

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .overlay(sitrFieldShape.strokeBorder(Theme.rule, lineWidth: 1))
            // The whole outline focuses the field, not only its text line.
            .contentShape(sitrFieldShape)
            .onTapGesture { focused = true }
            // The scroll target reaches 16 pt below the field: a gap above the keyboard.
            .background(Color.clear.id(scrollID).padding(.bottom, -16))
            // Once the keyboard has risen (and shrunk the screen's safe
            // area), scroll the field, with the button beside it, above it.
            .onChange(of: focused) { isFocused in
                guard isFocused, let scrollTo else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { scrollTo(scrollID) }
            }
    }
}

/// "Updating Safari rules…" as a small capsule floating over the top of the
/// Lists and Filters screens (`.overlay(alignment: .top)`): taps pass
/// through and nothing below moves while Safari reloads.
struct SafariUpdatingCapsule: View {
    let dnsFilterOn: Bool

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Updating Safari rules…")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.card, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
        .padding(.top, 6)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Updating Safari rules… " + SafariUpdatingText.line(dnsFilterOn: dnsFilterOn))
    }
}
