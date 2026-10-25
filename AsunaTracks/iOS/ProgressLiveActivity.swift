#if os(iOS)
import ActivityKit
import SwiftUI
import UIKit
import Observation

@MainActor enum ProgressLiveActivity {
    private static var revision = UUID()
    private static var startedIdentity: String?
    static func reconcileAccount(_ accountID: Int) async {
        revision = UUID()
        for activity in Activity<ProgressActivityAttributes>.activities where !activity.attributes.item.id.hasPrefix("watching:\(accountID):") {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
    static func synchronize(_ playback: WatchingNowItem?, user: User, isCurrent: @MainActor () -> Bool) async {
        if LiveActivityPushCoordinator.shared.serverAuthority(accountID: user.id) { return }
        let ticket = UUID(); revision = ticket
        func valid() -> Bool { revision == ticket && isCurrent() && !Task.isCancelled }
        guard valid() else { return }
        guard let playback, playback.isPlaying() else {
            startedIdentity = nil
            for activity in Activity<ProgressActivityAttributes>.activities {
                guard valid() else { return }
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            return
        }
        let identity = "watching:\(user.id):\(playback.identity)"
        let existing = Activity<ProgressActivityAttributes>.activities.first { $0.attributes.item.id == identity }
        for activity in Activity<ProgressActivityAttributes>.activities where activity.id != existing?.id {
            guard valid() else { return }
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard valid() else { return }
        let state = ProgressActivityAttributes.ContentState(progress: Int(playback.positionSeconds), total: Int(playback.durationSeconds), status: "playing", episode: playback.episode, episodeTitle: playback.episodeTitle, source: playback.source, updatedAt: .now)
        let content = ActivityContent(state: state, staleDate: .now.addingTimeInterval(30))
        if let existing {
            startedIdentity = identity
            await existing.update(content)
        } else if startedIdentity != identity, ActivityAuthorizationInfo().areActivitiesEnabled {
            let item = ProgressItem(id: identity, mediaID: playback.mediaId, mediaType: playback.mediaType ?? "anime", title: playback.displayTitle, imageURL: playback.imageUrl, progress: state.progress, total: state.total, unit: "seconds", status: "playing", accentRGB: user.accountTheme.accentRGB)
            _ = await ProgressCache.cacheCover(item)
            guard valid(), UIApplication.shared.applicationState == .active else { return }
            do {
                _ = try Activity.request(attributes: ProgressActivityAttributes(item: item), content: content, pushType: nil)
                startedIdentity = identity
            } catch { /* Retain playback; authorization and system limits can prevent Live Activities. */ }
        }
    }
    #if DEBUG
    static func pin(_ entry: ListEntry, accentRGB: [Double]? = nil) async throws {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { throw ServiceError.message("Enable Live Activities for AsunaTracks in Settings to preview playback.") }
        await endAll()
        let item = ProgressItem(id: entry.id, mediaID: entry.media.id, mediaType: entry.media.mediaType, title: entry.media.displayTitle, imageURL: entry.media.imageUrl, progress: entry.progress ?? 0, total: entry.media.total, unit: entry.media.unit, status: entry.status, accentRGB: accentRGB)
        _ = await ProgressCache.cacheCover(item)
        let state = ProgressActivityAttributes.ContentState(progress: entry.progress ?? 0, total: entry.media.total, status: entry.status, updatedAt: .now)
        _ = try Activity.request(attributes: ProgressActivityAttributes(item: item), content: ActivityContent(state: state, staleDate: .now.addingTimeInterval(3600)), pushType: nil)
    }
    static func update(entries: [ListEntry]) async {
        for activity in Activity<ProgressActivityAttributes>.activities {
            guard let entry = entries.first(where: { $0.id == activity.attributes.item.id }), entry.active else {
                await activity.end(nil, dismissalPolicy: .immediate); continue
            }
            let state = ProgressActivityAttributes.ContentState(progress: entry.progress ?? 0, total: entry.media.total, status: entry.status, updatedAt: .now)
            await activity.update(ActivityContent(state: state, staleDate: .now.addingTimeInterval(3600)))
        }
    }
    #endif
    static func endAll() async {
        revision = UUID(); startedIdentity = nil
        for activity in Activity<ProgressActivityAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
    }
}

/// Opt-in push mode is dormant until provisioning and the server are configured.
@MainActor @Observable final class LiveActivityPushCoordinator {
    static let shared = LiveActivityPushCoordinator()
    private let service = LiveActivityService()
    private(set) var modeRevision = UUID()
    @ObservationIgnored private var startTask: Task<Void, Never>?
    @ObservationIgnored private var activityTask: Task<Void, Never>?
    @ObservationIgnored private var observers: [String: [Task<Void, Never>]] = [:]
    @ObservationIgnored private var registeredStart: Data?
    @ObservationIgnored private var registeredUpdates: [String: Data] = [:]
    @ObservationIgnored private var revision = UUID()
    static var environment: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "AsunaLiveActivityPushEnvironment") as? String,
              ["sandbox", "production"].contains(value) else { return nil }
        return value
    }
    private var credential: LiveActivityCredential? {
        guard Self.environment != nil, let value = LiveActivityCredentialVault.read(), value.valid,
              LiveActivityPreferences.enabled(value.accountID) else { return nil }
        return value
    }
    func serverAuthority(accountID: Int) -> Bool {
        Self.environment != nil && LiveActivityPreferences.enabled(accountID)
    }
    func start() {
        guard Self.environment != nil else { return }
        if activityTask == nil {
            activityTask = Task { [weak self] in
                for await activity in Activity<ProgressActivityAttributes>.activityUpdates {
                    guard !Task.isCancelled else { return }
                    self?.observe(activity)
                }
            }
        }
        for activity in Activity<ProgressActivityAttributes>.activities { observe(activity) }
        guard credential != nil else { return }
        if startTask == nil {
            startTask = Task { [weak self] in
                if let token = Activity<ProgressActivityAttributes>.pushToStartToken { await self?.registerStart(token) }
                for await token in Activity<ProgressActivityAttributes>.pushToStartTokenUpdates {
                    guard !Task.isCancelled else { return }
                    await self?.registerStart(token)
                }
            }
        } else if let token = Activity<ProgressActivityAttributes>.pushToStartToken {
            Task { await registerStart(token) }
        }
    }
    func enable(user: User, isCurrent: @MainActor () -> Bool) async throws {
        guard Self.environment != nil, ActivityAuthorizationInfo().areActivitiesEnabled else {
            throw ServiceError.message("Live Activities are not available. Check AsunaTracks in Settings.")
        }
        if let saved = LiveActivityCredentialVault.read(), saved.accountID != user.id { await disable() }
        let ticket = revision
        guard isCurrent() else { throw ServiceError.authenticationRequired }
        let candidate = try cookieCredential(user: user)
        _ = try await service.user(credential: candidate)
        let environment = Self.environment!
        let installation = LiveActivityPreferences.installation(accountID: user.id, environment: environment)
        // A server GET distinguishes an undeployed/unconfigured feature before storing consent.
        let status = try await service.registration(installation: installation, credential: candidate)
        guard status.available else { throw ServiceError.message("Background Watching Now is not available on the server yet.") }
        guard ticket == revision, isCurrent() else { throw ServiceError.authenticationRequired }
        try LiveActivityCredentialVault.save(candidate)
        revision = UUID()
        LiveActivityPreferences.setEnabled(true, accountID: user.id)
        modeRevision = UUID()
        registeredStart = nil; registeredUpdates = [:]
        for activity in Activity<ProgressActivityAttributes>.activities where activity.attributes.deliveryID == nil && activity.attributes.item.id.hasPrefix("watching:") {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        start()
    }
    func reconcile(user: User) async {
        guard Self.environment != nil else { return }
        if let stored = LiveActivityCredentialVault.read(), stored.accountID != user.id { await disable() }
        guard LiveActivityPreferences.enabled(user.id) else { start(); return }
        let ticket = revision
        if let candidate = try? cookieCredential(user: user), candidate.token != LiveActivityCredentialVault.read()?.token {
            do {
                _ = try await service.user(credential: candidate)
                guard ticket == revision, LiveActivityPreferences.enabled(user.id) else { return }
                try LiveActivityCredentialVault.save(candidate)
                revision = UUID()
                registeredStart = nil; registeredUpdates = [:]
            } catch { return }
        }
        start()
    }
    func disable(accountID: Int? = nil) async {
        let saved = LiveActivityCredentialVault.read()
        revision = UUID()
        startTask?.cancel(); startTask = nil
        for tasks in observers.values { tasks.forEach { $0.cancel() } }
        observers = [:]; registeredStart = nil; registeredUpdates = [:]
        if let id = saved?.accountID ?? accountID { LiveActivityPreferences.setEnabled(false, accountID: id) }
        modeRevision = UUID()
        if let saved, let environment = Self.environment {
            let id = LiveActivityPreferences.installation(accountID: saved.accountID, environment: environment)
            try? await service.disable(installation: id, credential: saved)
        }
        for activity in Activity<ProgressActivityAttributes>.activities where activity.attributes.deliveryID != nil {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        LiveActivityCredentialVault.clear()
    }
    private func cookieCredential(user: User) throws -> LiveActivityCredential {
        guard let cookie = HTTPCookieStorage.shared.cookies(for: APIClient.origin)?.first(where: { $0.name == "asunatracks_session" }),
              let expires = cookie.expiresDate, expires > .now else { throw ServiceError.authenticationRequired }
        return LiveActivityCredential(accountID: user.id, username: user.username, token: cookie.value, expiresAt: expires)
    }
    private func registerStart(_ token: Data) async {
        guard !Task.isCancelled, registeredStart != token, let credential, let environment = Self.environment else { return }
        let ticket = revision
        let id = LiveActivityPreferences.installation(accountID: credential.accountID, environment: environment)
        do {
            try await service.register(installation: id, environment: environment, token: token, credential: credential)
            if ticket == revision { registeredStart = token }
        } catch { /* Retried on the next token event or foreground reconciliation; never log tokens. */ }
    }
    private func observe(_ activity: Activity<ProgressActivityAttributes>) {
        guard let delivery = activity.attributes.deliveryID else { return }
        guard let credential, activity.attributes.item.id.hasPrefix("watching:\(credential.accountID):") else {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }; return
        }
        guard observers[activity.id] == nil else {
            if let token = activity.pushToken, registeredUpdates[activity.id] != token {
                Task { await registerUpdate(token, activity: activity) }
            }
            return
        }
        let tokenTask = Task { [weak self] in
            if let token = activity.pushToken { await self?.registerUpdate(token, activity: activity) }
            for await token in activity.pushTokenUpdates {
                guard !Task.isCancelled else { return }
                await self?.registerUpdate(token, activity: activity)
            }
        }
        let stateTask = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled else { return }
                if state == .ended || state == .dismissed {
                    await self?.reportDismissed(delivery, activityID: activity.id, accountID: credential.accountID)
                    tokenTask.cancel(); self?.observers[activity.id] = nil
                    return
                }
            }
        }
        observers[activity.id] = [tokenTask, stateTask]
    }
    private func registerUpdate(_ token: Data, activity: Activity<ProgressActivityAttributes>) async {
        guard !Task.isCancelled, registeredUpdates[activity.id] != token,
              let credential, let environment = Self.environment, let delivery = activity.attributes.deliveryID,
              activity.attributes.item.id.hasPrefix("watching:\(credential.accountID):") else { return }
        let ticket = revision
        if let start = Activity<ProgressActivityAttributes>.pushToStartToken { await registerStart(start) }
        guard ticket == revision, !Task.isCancelled else { return }
        let id = LiveActivityPreferences.installation(accountID: credential.accountID, environment: environment)
        do {
            try await service.registerActivity(installation: id, delivery: delivery, activityID: activity.id, token: token, credential: credential)
            if ticket == revision { registeredUpdates[activity.id] = token }
            if await ProgressCache.cacheCover(activity.attributes.item) != nil,
               ticket == revision, activity.activityState == .active || activity.activityState == .stale {
                // Downloaded artwork needs a render update; do not wait for the next server playback tick.
                await activity.update(activity.content)
            }
        } catch { /* Current tokens are retried on the next foreground reconciliation. */ }
    }
    private func reportDismissed(_ delivery: String, activityID: String, accountID: Int) async {
        guard let credential, credential.accountID == accountID, let environment = Self.environment else { return }
        let id = LiveActivityPreferences.installation(accountID: credential.accountID, environment: environment)
        try? await service.dismissed(installation: id, delivery: delivery, credential: credential)
        registeredUpdates[activityID] = nil
    }
}

@MainActor final class LiveActivityAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        LiveActivityPushCoordinator.shared.start()
        return true
    }
}

struct LiveActivityAccountSettings: View {
    let user: User
    @Environment(AppStore.self) private var store
    @State private var enabled: Bool
    @State private var busy = false
    @State private var error: String?
    init(user: User) {
        self.user = user
        _enabled = State(initialValue: LiveActivityPreferences.enabled(user.id))
    }
    var body: some View {
        if LiveActivityPushCoordinator.environment != nil {
            Section("Watching Now") {
                Toggle("Automatic Lock Screen updates", isOn: Binding(get: { enabled }, set: { requested in
                    guard !busy else { return }
                    busy = true; error = nil
                    Task {
                        defer { busy = false }
                        do {
                            if requested { try await LiveActivityPushCoordinator.shared.enable(user: user, isCurrent: { store.user?.id == user.id }) }
                            else { await LiveActivityPushCoordinator.shared.disable(accountID: user.id) }
                            enabled = requested
                        } catch { self.error = error.localizedDescription }
                    }
                })).disabled(busy)
                Text("Show your current playback automatically, including when AsunaTracks is closed.").font(.footnote).foregroundStyle(.secondary)
                if let error { Text(error).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

#if DEBUG
/// Explicit simulator preview path. Uses public artwork and never calls list mutation APIs.
struct ProgressPreviewView: View {
    @State private var entry: ListEntry?
    @State private var error: String?
    @State private var started = false
    var body: some View {
        NavigationStack {
            VStack(spacing: 22) {
                Text("Progress preview").font(.largeTitle.bold())
                Text("Preview data only. Your AsunaTracks list is unchanged.").font(.caption).foregroundStyle(.secondary)
                if let entry {
                    Poster(media: entry.media).frame(width: 100, height: 145).clipShape(.rect(cornerRadius: 14))
                    Text(entry.media.displayTitle).font(.headline)
                    Text("\(entry.progress ?? 0) / \(entry.media.total)")
                    Button("Start preview Live Activity") {
                        Task { do { try await ProgressLiveActivity.pin(entry, accentRGB: [0.22, 0.74, 0.97]); started = true } catch { self.error = error.localizedDescription } }
                    }.buttonStyle(.glassProminent)
                    if started {
                        Button("Advance preview progress") {
                            Task {
                                var next = entry; next.progress = (next.progress ?? 0) + 1; self.entry = next
                                ProgressPublisher.publish(entries: [next], user: User(id: 0, username: "Preview", displayName: "Widget preview"))
                                await ProgressLiveActivity.update(entries: [next])
                            }
                        }.buttonStyle(.glass)
                        Button("End preview") { Task { await ProgressLiveActivity.endAll(); ProgressPublisher.clear(); started = false } }.buttonStyle(.glass)
                    }
                } else { AsunaLoadingView(title: "Loading preview…") }
                if let error { Text(error).foregroundStyle(.red) }
            }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).asunaSurface()
        }.task {
            do {
                let response: DetailResponse = try await APIClient.shared.request("public/api/anime/32")
                let entry = ListEntry(media: response.media, status: "watching", progress: 3)
                self.entry = entry
                ProgressPublisher.publish(entries: [entry], user: User(id: 0, username: "Preview", displayName: "Widget preview"))
            } catch { self.error = error.localizedDescription }
        }
    }
}
#endif
#endif
