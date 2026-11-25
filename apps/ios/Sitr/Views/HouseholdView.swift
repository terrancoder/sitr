import CoreImage.CIFilterBuiltins
import SitrCore
import StoreKit
import SwiftUI
import VisionKit

/// Sitr Family: join a household by pairing code (or with the key found in
/// iCloud Keychain), or subscribe in the app and create one. Pairing code
/// entry is forgiving; scanning uses the system camera scanner. The
/// pairing code reveal is guardian-only and PIN-gated (except right after
/// this device created the household): possession IS membership.
struct HouseholdView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    let attempt: (MutationKind, String, @escaping () -> Void) -> Void
    let attemptAction: (DelayAction, String, @escaping () -> Void) -> Void
    let attemptJoin: (@escaping () -> Void) -> Void
    let requirePin: (String, @escaping () -> Void) -> Void

    var body: some View {
        SitrScreen(title: "Sitr Family") {
            ScrollViewReader { proxy in
                VStack(alignment: .leading, spacing: 12) {
                    if model.settings.household == nil || model.settings.role == nil {
                        joinSections
                    } else {
                        memberSections
                    }
                }
                .onChange(of: model.familyMessage) { message in
                    guard message != nil else { return }
                    withAnimation { proxy.scrollTo(Self.familyMessageID, anchor: .center) }
                }
            }
        }
        .task { await model.refreshFamily() }
        // A tab root keeps its state across tab switches: leaving the screen
        // or the app does what Hide does, so the code needs "Show pairing
        // code" (and its PIN, when one is set) again.
        .onDisappear {
            hidePairingCode()
            pinUpdated = false
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { hidePairingCode() }
        }
        // Joined (the key is stored: the join took) or left: the typed code,
        // the role and "PIN updated." belong to the screen before. A failed
        // join changes nothing here, so a typo stays to be corrected.
        .onChange(of: model.settings.household == nil) { _ in
            code = ""
            asChild = false
            pinUpdated = false
        }
        .alert("Renew on this device?", isPresented: $model.askReplace) {
            Button("Renew here") {
                attempt(Gate.subscriptionGatedAs, "Renew on this device") {
                    Task { await model.createHousehold(replace: true) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.replaceWarning)
        }
        .alert("Renew on this device?", isPresented: $confirmRenewHere) {
            // Gated after the question: an alert raised while the PIN sheet
            // closes would be dropped.
            Button("Renew here") {
                attempt(Gate.subscriptionGatedAs, "Renew on this device") {
                    Task { await model.renewOnThisDevice() }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.replaceWarning)
        }
        .alert("Leave this household?", isPresented: $confirmLeave) {
            // Asked first, gated after (as Renew above): the gate's PIN
            // sheet or wait then runs exactly as before.
            Button("Leave", role: .destructive) {
                Task {
                    // Decided from the stored state; checked again in the leave.
                    let asPlaceholder = await model.leaveIsJoinPlaceholder()
                    attemptAction(
                        asPlaceholder ? .leaveJoinPlaceholder : .kind(.leaveHousehold), "Leave the household"
                    ) {
                        Task { await model.leaveHousehold(asJoinPlaceholder: asPlaceholder) }
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "This device forgets the household. If no other device has the pairing code, the household can't be joined again."
            )
        }
        .sheet(isPresented: $showScanner) {
            QRScannerView(
                onScan: { scanned in
                    code = scanned
                    showScanner = false
                },
                onFailure: {
                    // A blank sheet with no explanation otherwise.
                    showScanner = false
                    model.lastError =
                        "The camera could not start. Allow camera access for Sitr in Settings, or type the code."
                }
            )
            .sitrAppearance()
        }
    }

    // MARK: - Not in a household

    @State private var code = ""
    @State private var asChild = false
    @State private var showScanner = false
    @State private var confirmRenewHere = false

    static let replaceWarning =
        "Another device renews this subscription. Moving the renewal here can be done only once in 180 days."
    static let privacyURL = URL(string: "https://sitrshield.com/privacy")!
    /// Apple's standard licence agreement until Sitr publishes its own terms.
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    @ViewBuilder private var joinSections: some View {
        Text(
            """
            A household shares its allow/block lists and category settings \
            across every device, end-to-end encrypted — the sync server \
            cannot read them.
            """
        )
        .font(.subheadline)
        .foregroundStyle(Theme.inkSoft)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.bottom, 6)
        SitrCard(spacing: 12) {
            CardTitle("Join a household")
            TextField("Pairing code (XXXX-XXXX-…)", text: $code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .sitrField()
            if DataScannerViewController.isSupported {
                LinkRow("Scan QR code", systemImage: "qrcode.viewfinder") { showScanner = true }
            }
            HStack(spacing: 8) {
                roleChoice("Guardian", chosen: !asChild) { asChild = false }
                roleChoice("Child device", chosen: asChild) { asChild = true }
            }
            PrimaryButton("Join") {
                // Held by "wait before loosening": the household's settings
                // arrive by sync and may be looser than this device's.
                attemptJoin {
                    Task { await model.joinHousehold(code: code, asChild: asChild) }
                }
            }
            .disabled(code.isEmpty)
            if asChild {
                Note("Joining as a child device clears this device's own \"Always allow\" list.")
            }
            Note("To join, ask the household's guardian for its pairing code.")
        }
        if model.iCloudKeyFound {
            SitrCard {
                CardTitle("Household key in iCloud Keychain")
                para("This device holds the key of a household, kept in iCloud Keychain.")
                SecondaryButton("Join this household") {
                    attemptJoin {
                        Task { await model.joinFromICloudKey(asChild: asChild) }
                    }
                }
            }
        }
        subscribeSection
        iCloudSection
    }

    /// One of the two roles to join as (Android's RoleChoice): the chosen one is tinted and ticked.
    private func roleChoice(_ label: String, chosen: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: 6) {
                if chosen {
                    Image(systemName: "checkmark").font(.footnote.weight(.semibold)).accessibilityHidden(true)
                }
                Text(label)
            }
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(chosen ? Theme.green : Theme.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(chosen ? Theme.green.opacity(0.1) : Theme.card, in: Capsule())
            .overlay(Capsule().strokeBorder(chosen ? Theme.green : Theme.rule, lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func para(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Subscribe (Sitr Family)

    /// The model refuses Subscribe and Create on this device (a kept household key).
    private var keptKey: Bool { model.keptKeyBlocksCreate }

    @ViewBuilder private var subscribeSection: some View {
        // App Review: title, length, price and both links stay clearly visible.
        SitrCard(spacing: 12) {
            CardTitle("Create a household")
            if model.subscribed {
                para("Your Sitr Family subscription is active.")
                PrimaryButton(model.familyBusy ? "Creating household…" : "Create household") {
                    Task { await model.createHousehold() }
                }
                .disabled(model.familyBusy || keptKey)
            } else {
                para("Sitr Family: one household, its lists and settings on all its devices, end-to-end encrypted.")
                if model.products.isEmpty {
                    Note("Subscriptions are not available right now.")
                }
                ForEach(model.products, id: \.id) { product in
                    productRow(
                        price: product.displayPrice + Self.perPeriod(product), name: product.displayName,
                        length: Self.length(product), id: product.id
                    ) { Task { await model.subscribe(product) } }
                }
            }
            // Said before the tap, not as an error after it (or after paying).
            if keptKey { Note(Self.keptKeyRefusal) }
            familyMessageSection
            RowDivider()
            SecondaryButton("Restore Purchases") { Task { await model.restorePurchases() } }
            Note(
                "Sitr keeps no account. Apple holds the purchase; this device keeps a random renewal key and "
                    + "the current monthly token, and the sync server never learns who paid."
            )
            VStack(spacing: 0) {
                LinkRow("Privacy policy", url: Self.privacyURL)
                RowDivider()
                LinkRow("Terms of use", url: Self.termsURL)
            }
        }
    }

    private func productRow(
        price: String, name: String, length: String, id: String, subscribe: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            RowDivider().padding(.bottom, 6)
            Text(price).font(.title3.bold()).foregroundStyle(Theme.ink)
            para(name)
            Note(length)
            PrimaryButton("Subscribe", action: subscribe)
                .disabled(model.familyBusy || keptKey)
                .accessibilityIdentifier("subscribe.\(id)")
                .padding(.top, 6)
        }
    }

    static let familyMessageID = "family.message"
    static let purchasesRestored = "Purchases restored. Your Sitr Family subscription is active."
    static let keptKeyRefusal =
        "This device still holds the key of an existing household, kept by iCloud Keychain, so a new household "
        + "can't be created here. Rejoin it with \"Join this household\" above. To start a new household "
        + "instead: join it, make sure \"Keep the household key in iCloud Keychain\" is off, then leave it. "
        + "Turning that switch off also removes the key from your other Apple devices."
    static let tokenUsedRefusal =
        "This subscription has already created a household this month, so it cannot create another one yet. "
        + "Rejoin that household with its pairing code, or create a new one next month."

    /// Create refused with token-used. The next token is issued for the month
    /// after the one the used token covers (docs/sync-protocol.md §The issue
    /// period); a token claimed in a month's last week covers the next month,
    /// so then "next month" would be a month too early: name the months.
    static func tokenUsedRefusal(tokenPer: Double, now: Double) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        utc.locale = Locale(identifier: "en_US_POSIX")  // the sentence is English
        func month(_ ms: Double) -> Int { utc.component(.month, from: Date(timeIntervalSince1970: ms / 1000)) }
        let covered = month(tokenPer)
        if covered == month(now) { return tokenUsedRefusal }
        let name = { (m: Int) in utc.standaloneMonthSymbols[m - 1] }
        return "This subscription has already created a household for \(name(covered)), so it cannot create "
            + "another one yet. Rejoin that household with its pairing code, or create a new one in "
            + "\(name(covered % 12 + 1))."
    }

    /// Under the button that caused it (Create / Subscribe / Restore, or the renewal card's).
    @ViewBuilder private var familyMessageSection: some View {
        if let message = model.familyMessage, !(keptKey && message == Self.keptKeyRefusal) {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(message == Self.purchasesRestored ? Theme.green : Theme.alert)
                .fixedSize(horizontal: false, vertical: true)
                .id(Self.familyMessageID)
        }
    }

    private var iCloudSection: some View {
        SitrCard {
            SwitchRow(
                "Keep the household key in iCloud Keychain",
                isOn: Binding(
                    get: { model.keychainInICloud },
                    set: { on in Task { await model.setKeychainInICloud(on) } })
            )
            Note(
                model.keychainInICloud
                    ? "Your other Apple devices get the household key and the renewal key, so they can rejoin and renew."
                    : "The keys stay on this device only. Turning this off removes the iCloud copies from your other devices too."
            )
        }
    }

    static func perPeriod(_ product: Product) -> String {
        switch product.subscription?.subscriptionPeriod.unit {
        case .month: return " / month"
        case .year: return " / year"
        default: return ""
        }
    }

    static func length(_ product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else { return "" }
        let unit: String
        switch period.unit {
        case .day: unit = period.value == 1 ? "day" : "days"
        case .week: unit = period.value == 1 ? "week" : "weeks"
        case .month: unit = period.value == 1 ? "month" : "months"
        case .year: unit = period.value == 1 ? "year" : "years"
        @unknown default: unit = ""
        }
        return "Renews automatically every \(period.value == 1 ? "" : "\(period.value) ")\(unit) until cancelled."
    }

    // MARK: - In a household

    @State private var revealedCode: String?
    @State private var refreshNote: String?
    @State private var newPin = ""
    @State private var savingPin = false
    @State private var pinUpdated = false
    @State private var confirmLeave = false

    static let refreshCaption =
        "Clears the household's device list. Each device that still uses this household adds itself again the next time it syncs: within about 30 minutes, or when Sitr is opened on it. Use it to free the places of devices that are gone."

    static let waitingForFirstSync =
        "Waiting for the first sync with your household. Connect to the internet and tap "
        + "Sync now. The household's PIN and lists appear here after that."
    static let householdArrived = "The household has just arrived on this device. Leave again."
    static let alreadyInHousehold = "This device is already in a household. Leave it first."

    @ViewBuilder private var memberSections: some View {
        let household = model.settings.household!
        let role = model.settings.role ?? ""
        let isGuardian = role == "guardian"
        let waiting = Household.isJoinPlaceholder(household)
        let enrolled = household.devices.count
        let places = Household.maxHouseholdDevices
        let notice = Family.text(model.familyNotice)

        SitrCard(spacing: 12) {
            HStack(spacing: 12) {
                IconBadge("person.2", tint: Theme.green)
                VStack(alignment: .leading, spacing: 2) {
                    CardTitle("\(role.prefix(1).uppercased() + role.dropFirst()) device")
                    Text("\(enrolled)/\(places) devices enrolled (fair use).")
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkSoft)
                }
            }
            // How many of the household's places are taken (the text says it).
            Capsule()
                .fill(Theme.hairline)
                .frame(height: 6)
                .overlay(alignment: .leading) {
                    GeometryReader { geo in
                        Capsule()
                            .fill(Theme.green)
                            .frame(width: geo.size.width * min(1, CGFloat(enrolled) / CGFloat(places)))
                    }
                }
                .accessibilityHidden(true)
            RowDivider()
            para(model.settings.syncStatus.describe)
            SecondaryButton("Sync now") {
                Task {
                    await model.runSync()
                    await model.refreshFamily()
                }
            }
        }
        if waiting && model.settings.syncStatus.state != .notFound {
            SitrCard { para(Self.waitingForFirstSync) }
        }
        if model.familyEnd != nil || notice != nil || model.offersReplace || model.familyStopped
            || model.familyMessage != nil
        {
            SitrCard {
                if let end = model.familyEnd {
                    para(
                        "Household runs until "
                            + Date(timeIntervalSince1970: end / 1000).formatted(date: .abbreviated, time: .shortened)
                    )
                }
                if let notice {
                    Text(notice)
                        .font(.subheadline)
                        .foregroundStyle(Theme.alert)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("family.notice")
                }
                if model.offersReplace {
                    SecondaryButton("Renew on this device") { confirmRenewHere = true }
                }
                if model.familyStopped {
                    SecondaryButton("Try the subscription again") { Task { await model.retryFamilyClaim() } }
                }
                familyMessageSection
            }
        }

        if isGuardian && !waiting {
            SitrCard {
                CardTitle("Pairing")
                if let revealed = revealedCode ?? model.newPairingCode {
                    // iOS cannot block screenshots; at least keep the code out
                    // of the app-switcher snapshot.
                    if scenePhase == .active {
                        Text(revealed)
                            .font(.system(.callout, design: .monospaced).weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("pairing.code")
                        if let image = qrImage(for: revealed) {
                            Image(uiImage: image)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(maxWidth: 220)
                                .accessibilityLabel("Pairing code as a QR code")
                        }
                    }
                    Note(
                        "Anyone with this code IS a member of your household — treat it like a house key.",
                        color: Theme.alert)
                    SecondaryButton("Hide", action: hidePairingCode)
                } else {
                    PrimaryButton("Show pairing code") {
                        requirePin("Show the pairing code") {
                            revealedCode = model.pairingCode()
                        }
                    }
                }
            }

            SitrCard {
                CardTitle("Guardian PIN")
                para(
                    household.pin != nil
                        ? "A PIN is set. It gates loosening actions on every household device."
                        : "No PIN set. A PIN adds friction against casual loosening — it is not a security boundary."
                )
                HStack(spacing: 8) {
                    SecureField("New PIN (4–32 chars)", text: $newPin)
                        .sitrField()
                    Button {
                        attempt(.changePin, "Change the guardian PIN") {
                            let before = model.settings.household?.pin
                            pinUpdated = false
                            savingPin = true
                            Task {
                                await model.setPin(newPin)
                                newPin = ""
                                savingPin = false
                                // setPin reports a failure through lastError;
                                // a new record (fresh salt) means it took.
                                pinUpdated = model.settings.household?.pin != before
                            }
                        }
                    } label: {
                        Text(savingPin ? "Saving…" : "Set")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.paper)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 56)
                            .background(Theme.green, in: sitrFieldShape)
                            .contentShape(sitrFieldShape)
                    }
                    .buttonStyle(.plain)
                }
                .disabled(savingPin)
                if pinUpdated { Note("PIN updated.") }
            }
            .onChange(of: newPin) { pin in
                if !pin.isEmpty { pinUpdated = false }
            }

            SectionLabel("Household lists")
            HouseholdListEditor(allow: true, domains: household.allowDomains, attempt: attempt)
            HouseholdListEditor(allow: false, domains: household.blockDomains, attempt: attempt)

            SectionLabel("Devices")
            SitrCard {
                Note(Self.refreshCaption)
                SecondaryButton("Refresh device list") {
                    attempt(Gate.refreshDeviceListGatedAs, "Refresh the device list") {
                        Task { refreshNote = await model.refreshDeviceList() }
                    }
                }
                if let refreshNote {
                    para(refreshNote)
                        .accessibilityIdentifier("family.refreshNote")
                }
            }
        }

        iCloudSection

        VStack(alignment: .leading, spacing: 10) {
            SecondaryButton("Leave household", role: .destructive) { confirmLeave = true }
            Note(
                "Leaving removes this device from the household's device list. "
                    + "If the sync server cannot be reached, the other devices will still list it.")
            if !isGuardian {
                Note("On a child device, leaving needs the guardian PIN.")
            }
        }
        .padding(.top, 6)
    }

    private func hidePairingCode() {
        revealedCode = nil
        model.newPairingCode = nil
    }

    private func qrImage(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard
            let cgImage = CIContext().createCGImage(scaled, from: scaled.extent)
        else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

/// A household list in its card. Input and error stay here; the checks,
/// refusal and gates are the ones the household list has always used.
struct HouseholdListEditor: View {
    @EnvironmentObject var model: AppModel
    let allow: Bool
    let domains: [String]
    let attempt: (MutationKind, String, @escaping () -> Void) -> Void

    @State private var input = ""
    @State private var error: String?

    var body: some View {
        DomainListEditor(
            title: allow ? "Household allow list" : "Household block list",
            tone: allow ? .allow : .block,
            domains: domains, input: $input, error: $error,
            note: allow ? ListsView.allowExplainer : nil,
            onAdd: add,
            onRemove: { domain in
                attempt(.removeHouseholdRule, "Remove \(domain)") {
                    Task { await model.removeHouseholdDomain(allow: allow, domain: domain) }
                }
            }
        )
    }

    private func add() {
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            error = ListsView.emptyEntry
            return
        }
        switch DomainInput.normalize(input) {
        case .failure(let e):
            error = e.message
        case .success(let domain):
            error = nil
            // An allow rule beats every category block except adult,
            // gambling and dating on every device, so adding one is
            // loosening: the kind the extension gates it with (PIN when
            // set). A name on those lists is refused before the gate.
            if allow, let refusal = model.allowRefusal(domain) {
                error = refusal
                return
            }
            attempt(
                allow ? .addDeviceAllowRule : .addHouseholdRule,
                allow ? "Allow \(domain) on every household device" : ""
            ) {
                Task { await model.addHouseholdDomain(allow: allow, domain: domain) }
                input = ""
            }
        }
    }
}

/// System camera scanner for pairing QR codes (iOS 16+, guarded by
/// isSupported at the call site). Camera use is on-tap only — the usage
/// string in App.xcconfig says exactly that.
struct QRScannerView: UIViewControllerRepresentable {
    let onScan: (String) -> Void
    let onFailure: () -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        do {
            try scanner.startScanning()
        } catch {
            // Camera denied or restricted. Report after this view update.
            DispatchQueue.main.async(execute: onFailure)
        }
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void

        init(onScan: @escaping (String) -> Void) {
            self.onScan = onScan
        }

        func dataScanner(
            _ dataScanner: DataScannerViewController,
            didAdd addedItems: [RecognizedItem],
            allItems: [RecognizedItem]
        ) {
            for item in addedItems {
                if case .barcode(let barcode) = item,
                    let value = barcode.payloadStringValue
                {
                    onScan(value)
                    return
                }
            }
        }
    }
}
