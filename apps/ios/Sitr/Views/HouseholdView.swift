import CoreImage.CIFilterBuiltins
import SitrCore
import StoreKit
import SwiftUI
import UniformTypeIdentifiers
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
            roleMissingAt = nil
        }
        .onChange(of: scenePhase) { phase in
            if phase != .active { hidePairingCode() }
        }
        // Joined (the key is stored: the join took), created or left, also
        // from one household straight to another: the typed code, the role,
        // "PIN updated." and any pairing code shown belong to the household
        // before. (The model's newPairingCode is the model's: create sets it.)
        // A failed join changes nothing here, so a typo stays to be corrected.
        .onChange(of: model.householdIdentity) { _ in
            code = ""
            asChild = nil
            roleMissingAt = nil
            pinUpdated = false
            revealedCode = nil
        }
        .alert("Start the household on this device?", isPresented: $model.askReplace) {
            Button("Start here") {
                attempt(Gate.subscriptionGatedAs, "Start the household on this device") {
                    Task { await model.createHousehold(replace: true) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.startHereWarning)
        }
        .alert("Start a new household?", isPresented: $confirmStartNew) {
            // On the next run loop, after this alert: a rebind question raised
            // while it closes would be dropped (the note under Create stays).
            Button("Start") { DispatchQueue.main.async(execute: startNew) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.startNewWarning)
        }
        .alert("Give up the unfinished household?", isPresented: $confirmGiveUp) {
            Button("Join anyway") { giveUpJoin() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.giveUpWarning)
        }
        .alert("Remove the kept key?", isPresented: $confirmRemoveKept) {
            Button("Remove", role: .destructive) { removeKept() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.removeKeptWarning)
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
                model.keepsRejoinableCopy()
                    ? "This device forgets the household. Your Apple devices can rejoin it with the key kept in iCloud Keychain."
                    : "This device forgets the household. If no other device has the pairing code, the household can't be joined again."
            )
        }
        // Apple's own screen for changing or cancelling the subscription.
        .manageSubscriptionsSheet(isPresented: $manageSubscription)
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
    /// No role until one is picked (Android: a Join tapped without looking
    /// made a child's phone a guardian phone).
    @State private var asChild: Bool?
    /// The join button tapped with no role chosen: "join" or "icloud".
    @State private var roleMissingAt: String?
    @State private var showScanner = false
    @State private var manageSubscription = false
    @State private var confirmRenewHere = false
    /// Create or Subscribe, held for "Start a new household?" (a copy of
    /// another household's key is in iCloud Keychain).
    @State private var startNew: () -> Void = {}
    @State private var confirmStartNew = false
    /// A join held for "Give up the unfinished household?".
    @State private var giveUpJoin: () -> Void = {}
    @State private var confirmGiveUp = false
    /// "Remove from iCloud Keychain", or the switch turned off out of a
    /// household, held for "Remove the kept key?".
    @State private var removeKept: () -> Void = {}
    @State private var confirmRemoveKept = false

    static let replaceWarning =
        "Another device renews this subscription. Moving the renewal here can be done only once in 180 days."
    static let startHereWarning =
        "This subscription renews another household. Moving the renewal here can be done once in 180 days. "
        + "The other household keeps working until the end of its current period, then becomes read-only."
    static let startNewWarning =
        "Your other Apple devices will be offered the new household instead of the old one. "
        + "Devices already in the old household stay in it."
    static let giveUpWarning =
        "A household was being created on this device and did not finish. Joining another household gives it up. "
        + "If it was already created, it can no longer be reached from this device."
    static let removeKeptWarning = "Your Apple devices will need the pairing code to rejoin that household."
    static let startHereNote =
        "This subscription renews another household. To start the household on this device, tap Create household again."
    static let keyNotSaved = "Sitr could not save a key on this device. Restart the device and try again."
    static let chooseRole = "Choose Guardian or Child device first."
    static let creationRunning = "A household is being created on this device. Try again when it has finished."
    static let privacyURL = URL(string: "https://sitrshield.com/privacy")!
    /// Apple's standard licence agreement until Sitr publishes its own terms.
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    @ViewBuilder private var joinSections: some View {
        Text(
            """
            A household shares its allow/block lists, its guardian PIN and the \
            guardian's settings for child phones across every device, \
            end-to-end encrypted — the sync server cannot read them.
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
                roleChoice("Guardian", chosen: asChild == false) { choose(asChild: false) }
                roleChoice("Child device", chosen: asChild == true) { choose(asChild: true) }
            }
            PrimaryButton("Join") {
                guard let asChild else { return missingRole("join") }
                // Held by "wait before loosening": the household's settings
                // arrive by sync and may be looser than this device's.
                askingToGiveUp { givingUp in
                    attemptJoin {
                        Task { await model.joinHousehold(code: code, asChild: asChild, givingUpPending: givingUp) }
                    }
                }
            }
            .disabled(code.isEmpty)
            if roleMissingAt == "join" { Note(Self.chooseRole, color: Theme.alert) }
            if asChild == true {
                Note("Joining as a child device clears this device's own \"Always allow\" list.")
            }
            Note("To join, ask the household's guardian for its pairing code.")
        }
        if model.iCloudKeyFound {
            SitrCard {
                CardTitle("Household key in iCloud Keychain")
                para("A household's key is kept in iCloud Keychain. Your Apple devices can rejoin that household with it.")
                SecondaryButton("Join this household") {
                    guard let asChild else { return missingRole("icloud") }
                    askingToGiveUp { givingUp in
                        attemptJoin {
                            Task { await model.joinFromICloudKey(asChild: asChild, givingUpPending: givingUp) }
                        }
                    }
                }
                if roleMissingAt == "icloud" { Note(Self.chooseRole, color: Theme.alert) }
                SecondaryButton("Remove from iCloud Keychain") {
                    removeKept = { Task { await model.removeICloudKey() } }
                    confirmRemoveKept = true
                }
            }
        }
        subscribeSection
        iCloudSection
    }

    private func choose(asChild: Bool) {
        self.asChild = asChild
        roleMissingAt = nil
    }

    /// Said in place under the tapped button, and read out by VoiceOver.
    private func missingRole(_ at: String) {
        roleMissingAt = at
        UIAccessibility.post(notification: .announcement, argument: Self.chooseRole)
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

    /// Asked first when a copy of another household's key is in iCloud
    /// Keychain (before paying, for Subscribe).
    private func confirmingNewHousehold(_ action: @escaping () -> Void) {
        guard model.iCloudCopyExists() else { return action() }
        startNew = action
        confirmStartNew = true
    }

    /// A creation still pending on this device (its key kept for the retry):
    /// asked first, then gated (the gate's sheet or alert runs after this
    /// alert, as for Renew). `join` gets whether the user chose to give it up.
    private func askingToGiveUp(_ join: @escaping (Bool) -> Void) {
        guard Family.createPending else { return join(false) }
        giveUpJoin = { join(true) }
        confirmGiveUp = true
    }

    @ViewBuilder private var subscribeSection: some View {
        // App Review: title, length, price and both links stay clearly visible.
        SitrCard(spacing: 12) {
            CardTitle("Create a household")
            if model.subscribed {
                para("Your Sitr Family subscription is active.")
                manageSubscriptionButton
                PrimaryButton(model.familyBusy ? "Creating household…" : "Create household") {
                    confirmingNewHousehold { Task { await model.createHousehold() } }
                }
                .disabled(model.familyBusy)
            } else {
                para("Sitr Family: one household, its lists and settings on all its devices, end-to-end encrypted.")
                if model.products.isEmpty {
                    Note("Subscriptions are not available right now.")
                }
                ForEach(model.products, id: \.id) { product in
                    productRow(
                        price: product.displayPrice + Self.perPeriod(product), name: product.displayName,
                        length: Self.length(product), id: product.id
                    ) { confirmingNewHousehold { Task { await model.subscribe(product) } } }
                }
            }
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

    private var manageSubscriptionButton: some View {
        SecondaryButton("Manage subscription") { manageSubscription = true }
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
                .disabled(model.familyBusy)
                .accessibilityIdentifier("subscribe.\(id)")
                .padding(.top, 6)
        }
    }

    static let familyMessageID = "family.message"
    static let purchasesRestored = "Purchases restored. Your Sitr Family subscription is active."
    /// Create refused with replacement-used: the date from `retry_after`
    /// (the user's locale, date only).
    static func replacementUsedAtCreate(retryAfter: Double?) -> String {
        guard let retryAfter else {
            return "The renewal was moved recently. A new household can be started in up to 180 days."
        }
        let date = Date(timeIntervalSince1970: retryAfter / 1000).formatted(date: .long, time: .omitted)
        return "The renewal was moved recently. A new household can be started on \(date)."
    }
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
        if let message = model.familyMessage {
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
                    set: { on in
                        // Off with no household here deletes what may be the
                        // only key left of one: asked first; Cancel keeps it on.
                        if !on, model.settings.household == nil, model.keptKeyExists() {
                            model.objectWillChange.send()  // the switch snaps back until answered
                            removeKept = { Task { await model.setKeychainInICloud(false) } }
                            confirmRemoveKept = true
                        } else {
                            Task { await model.setKeychainInICloud(on) }
                        }
                    })
            )
            Note(
                !model.keychainInICloud
                    ? "The key stays on this device only. Turning this off removes the copy kept in iCloud Keychain; devices already in the household keep working."
                    : model.settings.household == nil
                        ? "Your other Apple devices can rejoin a household you create or join here, and renew it."
                        : model.settings.role == "child"
                            ? "On a child device the household key is not copied to iCloud Keychain."
                            : "Your other Apple devices can rejoin this household and renew it."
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
    @State private var codeCopied = false
    @State private var confirmLeave = false

    static let refreshCaption =
        "Use this when a device is gone (lost, sold, Sitr removed) but still takes a place. The list empties; every device still in the household adds itself back at its next sync: within about 30 minutes, or on an iPhone or iPad when Sitr is next opened. Nothing is removed from any device."

    static let waitingForFirstSync =
        "Waiting for the first sync with your household. Connect to the internet and tap "
        + "Sync now. The household's PIN and lists appear here after that."
    static let householdArrived = "The household has just arrived on this device. Leave again."
    static let alreadyInHousehold = "This device is already in a household. Leave it first."
    static let needsPinForLock = "Set a guardian PIN first: it is the only way to open the lock on a child's phone."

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
            || model.familyMessage != nil || model.subscribed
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
                if model.subscribed { manageSubscriptionButton }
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
                        Note(
                            "The other phone can also scan this QR code: with Sitr on an iPhone or iPad, or with its camera app (then copy the text)."
                        )
                        SecondaryButton("Copy code") { copyPairingCode(revealed) }
                        if codeCopied {
                            Note(Self.codeCopiedNote)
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

            let hasPin = household.pin != nil
            SitrCard {
                CardTitle(hasPin ? "Change the guardian PIN" : "Set a guardian PIN")
                para(
                    hasPin
                        ? "A PIN is set. It gates loosening actions on every household device."
                        : "No PIN set. A PIN adds friction against casual loosening — on its own it is not a security boundary."
                )
                // The order, spelled out: the PIN prompt asks for the OLD PIN.
                Note(
                    hasPin
                        ? "1. Type the new PIN (4–32 characters) below and tap Change PIN.\n2. Sitr asks for your current (old) PIN to confirm.\n3. The new PIN then works on every household device once they sync."
                        : "Type a PIN (4–32 characters) below and tap Set PIN. It then works on every household device once they sync."
                )
                HStack(spacing: 8) {
                    // Readable on purpose (Android: the same): there is no
                    // "repeat PIN" field, so a typo nobody saw would lock the
                    // guardian out. Autocorrection off keeps it out of the
                    // keyboard's suggestions.
                    TextField(hasPin ? "New PIN" : "PIN", text: $newPin)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .sitrField()
                    Button {
                        attempt(.changePin, PinSheet.changePinTitle) {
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
                        Text(savingPin ? "Saving…" : hasPin ? "Change PIN" : "Set PIN")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.paper)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 56)
                            .background(Theme.green, in: sitrFieldShape)
                            .contentShape(sitrFieldShape)
                    }
                    .buttonStyle(.plain)
                    .disabled(newPin.isEmpty)
                    .opacity(newPin.isEmpty ? 0.5 : 1)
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

            SectionLabel("Child phones")
            childPhones(household)

            SectionLabel("Devices")
            SitrCard {
                Note(Self.refreshCaption)
                SecondaryButton("Reset device list") {
                    attempt(Gate.refreshDeviceListGatedAs, "Reset the device list") {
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

    /// The guardian's settings for every child phone (`policy.child`,
    /// Android's ChildPhones). On, or a lock request, is gated as adding a
    /// household rule; off, or an unlock, as removing one.
    @ViewBuilder private func childPhones(_ household: HouseholdState) -> some View {
        let policy = household.child ?? model.settings.childPolicy ?? ChildPolicy()
        let set = { (on: Bool, offTitle: String, change: @escaping (inout ChildPolicy) -> Void) in
            attempt(on ? .addHouseholdRule : .removeHouseholdRule, on ? "" : offTitle) {
                Task { await model.setChildFilters(change) }
            }
        }
        let lists = CategoriesView.optionalLists.map { ($0.key, $0.label) } + [("doh", DnsFilterText.dohTitle)]
        SitrCard(spacing: 0) {
            Note(Self.childPhonesNote).padding(.bottom, 6)
            SwitchRow(
                "Strict Search",
                isOn: .init(
                    get: { policy.strictSearch },
                    set: { on in set(on, "Turn off Strict Search on child phones") { $0.strictSearch = on } }),
                strong: true)
            RowDivider()
            ForEach(CategoriesView.mediaSites, id: \.key) { site in
                SwitchRow(
                    "Images and video off on \(site.label)",
                    isOn: .init(
                        get: { policy.mediaOff.contains(site.key) },
                        set: { on in
                            set(on, "Turn on images and video on \(site.label) on child phones") {
                                $0.mediaOff = Self.with($0.mediaOff, site.key, on)
                            }
                        }))
            }
            RowDivider()
            SwitchRow(
                "Block Reels in the Facebook app",
                isOn: .init(
                    get: { policy.reelsOff },
                    set: { on in set(on, "Turn off Reels blocking on child phones") { $0.reelsOff = on } }))
            Note(
                "Reels blocking works on a child phone where Sitr guard (Child lock, step 2) is on. An iPhone or iPad has no Sitr guard, so it does nothing there."
            )
            .padding(.bottom, 6)
            ForEach(lists, id: \.0) { key, title in
                RowDivider()
                SwitchRow(
                    title,
                    isOn: .init(
                        get: { policy.optionalLists.contains(key) },
                        set: { on in
                            set(on, "Turn off \(title) on child phones") {
                                $0.optionalLists = Self.with($0.optionalLists, key, on)
                            }
                        }))
                if key == "doh" {
                    Note("On an iPhone or iPad it works only while the DNS filter is on.")
                }
            }
        }

        let hasPin = household.pin != nil
        SitrCard {
            CardTitle("Lock child phones")
            // Never "locked": this device knows only what was asked and who confirmed it.
            para(Self.lockStatus(policy))
            Note(Self.lockNote)
            if !hasPin { Note(Self.needsPinForLock, color: Theme.alert) }
            PrimaryButton("Lock child phones") {
                attempt(.addHouseholdRule, "") { Task { await model.requestChildLock(true) } }
            }
            .disabled(!hasPin)
            SecondaryButton("Unlock child phones") {
                attempt(.removeHouseholdRule, "Unlock child phones") { Task { await model.requestChildLock(false) } }
            }
            .disabled(!hasPin)
        }
    }

    static let childPhonesNote =
        "These settings replace the filter settings on every child phone in this household. Anything you leave off here is turned off on the child phones too, even if it was switched on there. A change reaches a child phone at its next sync: within about 30 minutes, on an iPhone or iPad when Sitr is next opened, or at once with \"Sync now\" on that phone."
    static let lockNote =
        "The lock works on child phones that have Sitr's Child lock. It needs steps 1 and 2 of Child lock (always-on VPN and Sitr guard) done once on the child's phone; until then that phone waits and then locks by itself. An iPhone or iPad cannot be locked by Sitr: use the Screen Time tab on it. This device sees only what was asked and how many phones confirmed it, not whether a phone is locked now."

    static func lockStatus(_ policy: ChildPolicy) -> String {
        guard let lock = policy.lock else { return "Not requested" }
        let n = ChildPolicy.confirmed(policy)
        let at = Date(timeIntervalSince1970: Double(lock.at) / 1000).formatted(date: .omitted, time: .shortened)
        return "\(lock.on ? "Lock" : "Unlock") requested at \(at), confirmed by \(n) \(n == 1 ? "phone" : "phones")"
    }

    private static func with(_ keys: [String], _ key: String, _ on: Bool) -> [String] {
        on ? keys + [key] : keys.filter { $0 != key }
    }

    private func hidePairingCode() {
        revealedCode = nil
        model.newPairingCode = nil
        codeCopied = false
    }

    static let codeCopiedNote =
        "Copied. Paste it on the other phone under Sitr Family → Join a household. The clipboard keeps the code for 10 minutes."

    /// This device only (no Universal Clipboard) and gone after 10 minutes:
    /// the code IS household membership.
    private func copyPairingCode(_ code: String) {
        UIPasteboard.general.setItems(
            [[UTType.utf8PlainText.identifier: code]],
            options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(10 * 60)])
        codeCopied = true
        UIAccessibility.post(notification: .announcement, argument: Self.codeCopiedNote)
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
