import SwiftUI

@main
struct SitrApp: App {
    @StateObject private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Before anything reads a household key (a background launch too).
        Storage.upgradeKeyLayout()
        // Background refresh: best-effort sync; state converges on app
        // open (honest copy lives in HouseholdView).
        SyncScheduler.register {
            await SyncScheduler.syncAndApply()
        }
        Theme.applyChrome()
        #if DEBUG && SITR_DNS_FILTER
        DnsFilterDebug.writeBaseline()  // DNS filter diagnostics, Debug builds only
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .tint(Theme.green)
                .sitrAppearance()
                .onChange(of: scenePhase) { phase in
                    guard phase == .active else { return }
                    Storage.upgradeKeyLayout()  // if the Keychain was locked at launch
                    DnsFilterController.resetStartingClock()
                    model.checkSafariRules()
                    Task {
                        await model.reloadFromStore()
                        await model.refreshStatus()
                        await model.runSync()
                        await model.refreshFamily()
                    }
                }
        }
    }
}
