import NeoGymKit
import SwiftUI

@main
struct NeoGymWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchEnergyBackgroundDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup { WatchHomeView(runtime: delegate.runtime) }
    }
}

/// Signed in: vertical pages Today, Nutrition, End of day and Account, with an
/// Allow Health access page first until the watch has asked for read access. Other
/// account states use the message layout (icon, title, one line, a button).
private struct WatchHomeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var runtime: WatchEnergyRuntime
    @ObservedObject private var account: WatchAccountModel
    @State private var activity = WatchActivity()
    @StateObject private var assisted: WatchAssistedSignInModel

    init(runtime: WatchEnergyRuntime) {
        self.runtime = runtime
        _account = ObservedObject(wrappedValue: runtime.account)
        _assisted = StateObject(wrappedValue: WatchAssistedSignInModel(account: runtime.account) { message, onFailure in
            runtime.connectivity.send(message, onFailure: onFailure)
        })
    }

    var body: some View {
        Group {
            if case .name = account.state, let ownerID = account.currentUser?.id {
                WatchSignedInPages(runtime: runtime, account: account, ownerID: ownerID, actions: actions)
                    .id(ownerID)
            } else {
                WatchConnectionView(runtime: runtime, account: account, assisted: assisted, actions: actions)
            }
        }
        .tint(WatchPalette.accentText)
        .task {
            runtime.connectivity.onAssistedMessage = { message in
                if assisted.receive(message) {
                    activity.perform("auth") { _ = await assisted.connect() }
                }
            }
            await runtime.bootstrap()
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if runtime.scenePhaseChanged(phase) {
                if let context = runtime.connectivity.currentContext() { account.receiveContext(context) }
                Task { await runtime.foregroundRefresh() }
            }
        }
        .onChange(of: account.isReadingProfile, initial: true) { _, reading in
            if reading { activity.begin("read", onExpire: { account.cancelPendingRead() }) }
            else { activity.end("read") }
        }
        .onChange(of: account.state) { _, state in
            if state == .clearing { activity.begin("clear") }
            else { activity.end("clear") }
        }
    }

    private var actions: WatchAccountActions {
        WatchAccountActions(
            restoreSavedSignIn: {
                activity.perform("auth") { _ = await account.recoverUsingPAT() }
            },
            signOut: {
                assisted.cancel()
                activity.perform("signOut", cancelOnExpire: false) {
                    await runtime.signOut()
                }
            }
        )
    }
}

private struct WatchSignedInPages: View {
    private enum Page { case health, today, nutrition, estimate, account }
    @Environment(\.scenePhase) private var phase
    @ObservedObject var runtime: WatchEnergyRuntime
    @ObservedObject var account: WatchAccountModel
    let actions: WatchAccountActions
    @State private var page: Page
    @StateObject private var nutrition: WatchNutritionModel

    init(runtime: WatchEnergyRuntime, account: WatchAccountModel, ownerID: String, actions: WatchAccountActions) {
        self.runtime = runtime
        self.account = account
        self.actions = actions
        _page = State(initialValue: runtime.healthEnabled ? .today : .health)
        _nutrition = StateObject(wrappedValue: runtime.makeNutritionModel(ownerID: ownerID))
    }

    var body: some View {
        NavigationStack {
            TabView(selection: $page) {
                if !runtime.healthEnabled {
                    WatchHealthAccessPage(runtime: runtime, account: account).tag(Page.health)
                }
                WatchTodayPage(runtime: runtime)
                    .navigationTitle("Today")
                    .tag(Page.today)
                WatchNutritionPage(model: nutrition, account: account)
                    .navigationTitle("Nutrition")
                    .tag(Page.nutrition)
                WatchEndOfDayPage(runtime: runtime, account: account)
                    .navigationTitle("End of day")
                    .tag(Page.estimate)
                WatchAccountPage(runtime: runtime, account: account, actions: actions)
                    .navigationTitle("Account")
                    .tag(Page.account)
            }
            .tabViewStyle(.verticalPage)
        }
        .onChange(of: runtime.healthEnabled) { _, enabled in
            if enabled, page == .health { page = .today }
        }
        // Adjacent vertical pages can be mounted before the user visits them.
        // Never start nutrition traffic just because Today appeared.
        .onChange(of: shouldReadNutrition, initial: true) { _, ready in
            if ready { Task { await nutrition.load() } }
            else { nutrition.cancelDayRead() }
        }
    }

    private var shouldReadNutrition: Bool {
        page == .nutrition && phase != .background && runtime.contextReady
            && !account.isReadingProfile && account.profileError == nil
    }
}
