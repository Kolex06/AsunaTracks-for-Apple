import SwiftUI
import Observation

@MainActor @Observable
final class AppStore {
    @ObservationIgnored private let api: APIClient
    init(api: APIClient = .shared) { self.api = api }
    var user: User?
    var entries: [ListEntry] = []
    var accountLoaded = false
    var loadingList = false
    var message: String?
    var busyIDs: Set<String> = []
    private var refreshingPreferences = false
    func bootstrap() async {
        do {
            let response: UserResponse = try await api.request("api/me")
            user = response.user
            accountLoaded = true
            if user != nil { await refreshAccountTheme(); try await refreshList() }
            else {
                ProgressPublisher.clear()
                #if os(iOS)
                await ProgressLiveActivity.endAll()
                #endif
            }
        } catch ServiceError.authenticationRequired {
            await resetLocalAccount(clearSession: true)
            message = ServiceError.authenticationRequired.localizedDescription
        } catch { message = error.localizedDescription }
        accountLoaded = true
    }
    func refreshAccountTheme() async {
        guard let accountID = user?.id, !refreshingPreferences else { return }
        refreshingPreferences = true
        defer { refreshingPreferences = false }
        do {
            let response: UserResponse = try await api.request("api/account/settings")
            guard user?.id == accountID, response.user?.id == accountID else { return }
            let widgetAppearanceChanged = user?.accountTheme != response.user?.accountTheme || user?.username != response.user?.username
            user = response.user
            if widgetAppearanceChanged { ProgressPublisher.publish(entries: entries, user: user) }
        } catch ServiceError.authenticationRequired {
            if user?.id == accountID { await resetLocalAccount(clearSession: true) }
        } catch { /* Keep the last valid account theme when offline. */ }
    }
    func refreshList() async throws {
        guard let accountID = user?.id else { entries = []; ProgressPublisher.clear(); return }
        loadingList = true
        defer { loadingList = false }
        do {
            let response: ListResponse = try await api.request("api/list")
            await applyList(response, accountID: accountID)
        } catch ServiceError.authenticationRequired {
            if user?.id == accountID { await resetLocalAccount(clearSession: true) }
            throw ServiceError.authenticationRequired
        }
    }
    func applyList(_ response: ListResponse, accountID: Int) async {
        guard user?.id == accountID else { return }
        entries = response.items
        ProgressPublisher.publish(entries: entries, user: user)
    }
    #if os(iOS)
    func observeWatchingNow() async {
        guard let account = user else { await ProgressLiveActivity.endAll(); return }
        await ProgressLiveActivity.reconcileAccount(account.id)
        while !Task.isCancelled, user?.id == account.id,
              !LiveActivityPushCoordinator.shared.serverAuthority(accountID: account.id) {
            do {
                let response: WatchingNowResponse = try await api.request("api/users/\(account.username)/watching-now")
                try Task.checkCancellation()
                guard let current = user, current.id == account.id else { return }
                await ProgressLiveActivity.synchronize(response.item, user: current, isCurrent: { self.user?.id == account.id })
            } catch is CancellationError { return }
            catch { /* A short outage leaves the existing activity stale instead of inventing playback. */ }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
        }
    }
    #endif
    func entry(for media: Media) -> ListEntry? { entries.first { $0.id == media.identity } }
    func advance(_ entry: ListEntry) async throws {
        guard !busyIDs.contains(entry.id) else { return }
        busyIDs.insert(entry.id)
        defer { busyIDs.remove(entry.id) }
        try await api.advance(entry)
        try await refreshList()
    }
    func signOut() async throws {
        await resetLocalAccount(clearSession: false)
        do { try await api.logout() }
        catch { throw ServiceError.message("Signed out on this device. AsunaTracks could not be reached to end the server session.") }
    }
    private func resetLocalAccount(clearSession: Bool) async {
        // Always remove this device's account data, even when the server is offline.
        #if os(iOS)
        let accountID = user?.id
        #endif
        user = nil; entries = []
        ProgressPublisher.clear()
        #if os(iOS)
        await LiveActivityPushCoordinator.shared.disable(accountID: accountID)
        await ProgressLiveActivity.endAll()
        #endif
        if clearSession { await api.clearLocalSession() }
    }
}

#if !os(macOS)
@main
struct AsunaTracksApp: App {
    @UIApplicationDelegateAdaptor(LiveActivityAppDelegate.self) private var liveActivityDelegate
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appearance") private var appearance = "dark"
    var body: some Scene {
        WindowGroup { Group {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("--preview-progress") { ProgressPreviewView() }
            else { RootView() }
            #else
            RootView()
            #endif
        }.environment(store).environment(\.accountTheme, store.user?.accountTheme ?? AccountTheme()).tint((store.user?.accountTheme ?? AccountTheme()).accent)
                .preferredColorScheme(appearance == "system" ? nil : appearance == "light" ? .light : .dark).task {
                    #if DEBUG
                    guard !ProcessInfo.processInfo.arguments.contains("--preview-progress") else { return }
                    #endif
                    await store.bootstrap()
                }
                .task(id: "\(scenePhase == .active):\(store.user?.id ?? -1):\(store.accountLoaded):\(LiveActivityPushCoordinator.shared.modeRevision)") {
                    #if DEBUG
                    guard !ProcessInfo.processInfo.arguments.contains("--preview-progress") else { return }
                    #endif
                    guard scenePhase == .active, store.accountLoaded else { return }
                    if let user = store.user { await LiveActivityPushCoordinator.shared.reconcile(user: user) }
                    await store.observeWatchingNow()
                }
                .onChange(of: scenePhase) { _, phase in if phase == .active && store.accountLoaded { Task { await store.refreshAccountTheme(); try? await store.refreshList() } } } }
    }
}

#endif
