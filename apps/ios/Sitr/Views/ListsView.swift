import SitrCore
import SwiftUI

/// Device allow/block lists — they never leave this device. Adding an
/// allow or removing a block is loosening (PIN-gated); the tightening
/// direction never is. Input runs through the shared normalizer.
struct ListsView: View {
    @EnvironmentObject var model: AppModel
    let attempt: (MutationKind, String, @escaping () -> Void) -> Void

    @State private var allowInput = ""
    @State private var blockInput = ""
    @State private var allowError: String?
    @State private var blockError: String?

    /// What an allow entry can and cannot open; also under the household allow list.
    static let allowExplainer =
        "An allowed site opens past Strict Search, a media switch or an optional list. It never opens a site on the adult, gambling or dating list."
    static let intro =
        "These lists apply on this device only and never leave it. If a site is in both lists, the allow entry wins. "
        + "Household lists are managed on the Family tab. " + allowExplainer

    /// An Add with nothing typed (Android's text).
    static let emptyEntry = "Type a domain, for example example.com"

    /// The Add button's check: the normalized domain, or the message to show.
    static func addCheck(_ input: String, in domains: [String]) -> Result<String, SitrError> {
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .failure(SitrError(emptyEntry)) }
        return DomainInput.normalize(input).flatMap {
            domains.contains($0) ? .failure(SitrError("Already in the list.")) : .success($0)
        }
    }

    var body: some View {
        SitrScreen(title: "Allow & block lists") {
            Text(Self.intro)
                .font(.subheadline)
                .foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 6)
            DomainListEditor(
                title: "Always allow these sites", tone: .allow,
                domains: model.settings.userAllow, input: $allowInput, error: $allowError,
                onAdd: {
                    guard let domain = check(allowInput, in: model.settings.userAllow, error: $allowError)
                    else { return }
                    if let refusal = model.allowRefusal(domain) {
                        allowError = refusal
                        return
                    }
                    attempt(.addDeviceAllowRule, "Allow \(domain)") {
                        Task { await model.addDeviceDomain(allow: true, domain: domain) }
                        allowInput = ""
                    }
                },
                onRemove: { domain in
                    attempt(.removeDeviceAllowRule, "") {
                        Task { await model.removeDeviceDomain(allow: true, domain: domain) }
                    }
                }
            )
            DomainListEditor(
                title: "Always block these sites", tone: .block,
                domains: model.settings.userBlock, input: $blockInput, error: $blockError,
                onAdd: {
                    guard let domain = check(blockInput, in: model.settings.userBlock, error: $blockError)
                    else { return }
                    attempt(.addDeviceBlockRule, "") {
                        Task { await model.addDeviceDomain(allow: false, domain: domain) }
                        blockInput = ""
                    }
                },
                onRemove: { domain in
                    attempt(.removeDeviceBlockRule, "Unblock \(domain)") {
                        Task { await model.removeDeviceDomain(allow: false, domain: domain) }
                    }
                }
            )
            // Support links only — they change nothing here, so no gate
            // or PIN, and they carry no domain or setting from the app.
            SitrCard(spacing: 6) {
                CardTitle("Report a site")
                Note(
                    "Something that should be blocked, or blocked by mistake? These open GitHub or your mail app. A GitHub report is public and needs a GitHub account. Sitr itself sends nothing."
                )
                .padding(.bottom, 4)
                RowDivider()
                LinkRow("Ask to block a site", url: SupportLinks.blockRequest)
                RowDivider()
                LinkRow("Report a wrongly blocked site", url: SupportLinks.unblockRequest)
                RowDivider()
                LinkRow("Email instead", systemImage: "envelope", url: SupportLinks.email)
            }
        }
        .overlay(alignment: .top) {
            if model.safariUpdating { SafariUpdatingCapsule(dnsFilterOn: model.dnsFilterStatus == .on) }
        }
    }

    /// Runs `addCheck`; on failure shows its message and returns nil.
    private func check(_ input: String, in domains: [String], error: Binding<String?>) -> String? {
        switch Self.addCheck(input, in: domains) {
        case .failure(let e):
            error.wrappedValue = e.message
            return nil
        case .success(let domain):
            error.wrappedValue = nil
            return domain
        }
    }
}

/// The public report targets — the same ones the Android app and the
/// browser extension use.
enum SupportLinks {
    static let blockRequest = URL(
        string: "https://github.com/terrancoder/sitr/issues/new?template=block-request.yml")!
    static let unblockRequest = URL(
        string: "https://github.com/terrancoder/sitr/issues/new?template=unblock-request.yml")!
    static let email = URL(string: "mailto:support@sitrshield.com?subject=Site%20report")!
    static let attribution = URL(
        string: "https://github.com/terrancoder/sitr/blob/main/blocklist/imports/ATTRIBUTION.md")!
}
