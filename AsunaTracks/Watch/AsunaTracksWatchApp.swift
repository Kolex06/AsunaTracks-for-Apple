import SwiftUI

private let watchNavy = Color(red: 0.02, green: 0.035, blue: 0.086)

extension WatchStore {
    var accent: Color { let c = theme.accentRGB; return Color(red: c[0], green: c[1], blue: c[2]) }
}

@main struct AsunaTracksWatchApp: App {
    @State private var store = WatchStore()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup { root.environment(store).tint(store.accent)
            .task { await store.refresh() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active && store.accountLoaded { Task { await store.refresh() } }
            } }
    }
    @ViewBuilder private var root: some View {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--preview-episodes") { WatchEpisodePreview() }
        else { WatchLibraryView() }
        #else
        WatchLibraryView()
        #endif
    }
}

#if DEBUG
/// Read-only catalog preview for simulator layout checks. Never supplies a test account.
private struct WatchEpisodePreview: View {
    @State private var media: Media?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            if let media { WatchEpisodesView(media: media) }
            else if let error { Text(error) }
            else { AsunaLoadingView(title: "Loading episodes…", compact: true) }
        }.task {
            do {
                let response: DetailResponse = try await APIClient.shared.request("public/api/anime/1")
                media = response.media
            } catch { self.error = error.localizedDescription }
        }
    }
}
#endif

struct WatchLibraryView: View {
    @Environment(WatchStore.self) private var store
    @State private var showSignIn = false
    @State private var openedID: String?
    var body: some View {
        NavigationStack {
            List {
                if let user = store.user {
                    Section {
                        HStack(spacing: 10) {
                            if let avatar = user.avatarUrl, !avatar.isEmpty {
                                AsunaArtwork(path: avatar, accent: store.accent).frame(width: 36, height: 36).clipShape(Circle())
                            } else { Image(systemName: "person.crop.circle.fill").font(.title).foregroundStyle(store.accent) }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(user.displayName ?? user.username).font(.headline).lineLimit(1)
                                Text("@\(user.username)").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
                if store.user == nil && store.accountLoaded {
                    Section {
                        Button("Sign in", systemImage: "person.crop.circle") { showSignIn = true }
                        Text("Sign in once on your Watch. Then update your list directly from AsunaTracks.").font(.footnote).foregroundStyle(.secondary)
                    }
                }

                if store.entries.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "sparkles").font(.title).foregroundStyle(store.accent)
                        Text("Every story, one place.").font(.headline)
                        Text(store.user == nil ? "Your anime and manga, on your wrist." : "Add a title to your in-progress list on AsunaTracks.").font(.footnote).foregroundStyle(.secondary)
                    }.padding(.vertical)
                }
                ForEach(["anime", "manga"], id: \.self) { kind in
                    let entries = store.entries.filter { $0.media.mediaType == kind }
                    if !entries.isEmpty {
                        Section(kind == "anime" ? "Continue watching" : "Continue reading") {
                            ForEach(entries) { entry in
                                VStack(alignment: .leading, spacing: 10) {
                                    NavigationLink { WatchProgressView(id: entry.id) } label: {
                                        HStack(alignment: .top, spacing: 10) {
                                            WatchCover(media: entry.media).frame(width: 48, height: 70).clipShape(.rect(cornerRadius: 9))
                                            VStack(alignment: .leading, spacing: 6) {
                                                Text(entry.media.displayTitle).font(.headline).lineLimit(3)
                                                Text("\(max(0, entry.progress ?? 0)) / \(entry.media.total > 0 ? String(entry.media.total) : "?") \(entry.media.unit)")
                                                    .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                            }
                                        }
                                    }
                                    if entry.media.total > 0 {
                                        ProgressView(value: Double(max(0, min(entry.progress ?? 0, entry.media.total))), total: Double(entry.media.total)).tint(store.accent)
                                    }
                                    if entry.canAdvance {
                                        Button {
                                            Task { await store.advance(id: entry.id) }
                                        } label: {
                                            Label("+1 · \(kind == "anime" ? "Episode" : "Chapter") \((entry.progress ?? 0) + 1)", systemImage: "checkmark")
                                                .font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 28)
                                        }.buttonStyle(.glass)
                                            .disabled(store.loading || store.needsRefresh || store.user == nil)
                                            .accessibilityLabel("Mark \(kind == "anime" ? "episode" : "chapter") \((entry.progress ?? 0) + 1) for \(entry.media.displayTitle)")
                                    }
                                }.padding(.vertical, 4)
                            }
                        }
                    }
                }
                if let user = store.user {
                    Section {
                        Text("@\(user.username)").font(.caption)
                        Button("Sign out", role: .destructive) { Task { await store.signOut() } }.disabled(store.loading)
                    }
                }
                if let date = store.lastUpdated { Text("Synced \(date.formatted(date: .omitted, time: .shortened))").font(.caption2).foregroundStyle(.secondary) }
            }.scrollContentBackground(.hidden)
                .background(LinearGradient(colors: [store.accent.opacity(0.12), watchNavy], startPoint: .topLeading, endPoint: .bottomTrailing))
                .navigationTitle("AsunaTracks")
                .navigationDestination(item: $openedID) { id in WatchProgressView(id: id) }
                .onOpenURL { url in
                    let parts = url.pathComponents.filter { $0 != "/" }
                    if url.scheme == "asunatracks", url.host == "media", parts.count == 2, Int(parts[1]) != nil {
                        Task { await store.refresh(); openedID = "\(parts[0]):\(parts[1])" }
                    }
                }
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Refresh", systemImage: "arrow.clockwise") { Task { await store.refresh() } }.disabled(store.loading) } }
                .sheet(isPresented: $showSignIn) { WatchSignInView() }
                .overlay { if store.loading { AsunaLoadingView(title: "Syncing your list…", accent: store.accent).padding().background(.regularMaterial, in: .rect(cornerRadius: 22)) } }
                .alert("AsunaTracks", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
                    Button("OK") { store.message = nil }
                } message: { Text(store.message ?? "") }
        }
    }
}

private struct WatchCover: View {
    let media: Media
    @Environment(WatchStore.self) private var store
    var body: some View { AsunaArtwork(path: media.imageUrl, accent: store.accent) }
}

struct WatchProgressView: View {
    let id: String
    @Environment(WatchStore.self) private var store
    @State private var successfulUpdates = 0
    var entry: ListEntry? { store.entries.first { $0.id == id } }
    var body: some View {
        ScrollView {
            if let entry {
                VStack(spacing: 14) {
                    WatchCover(media: entry.media)
                        .frame(width: 104, height: 148)
                        .clipShape(.rect(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.white.opacity(0.16)) }
                        .shadow(color: store.accent.opacity(0.25), radius: 12, y: 4)
                    Text(entry.media.displayTitle).font(.headline).multilineTextAlignment(.center)
                    if entry.media.total > 0 {
                        Gauge(value: Double(max(0, min(entry.progress ?? 0, entry.media.total))), in: 0...Double(entry.media.total)) {
                            Text(entry.media.unit.capitalized)
                        } currentValueLabel: { Text("\(entry.progress ?? 0)") }
                            .gaugeStyle(.accessoryCircular).tint(store.accent).scaleEffect(1.25).padding(12)
                    } else { Text("\(entry.progress ?? 0) \(entry.media.unit)").font(.title2.bold()) }
                    if entry.canAdvance {
                        Text("Up next · \(entry.media.mediaType == "anime" ? "Episode" : "Chapter") \((entry.progress ?? 0) + 1)")
                            .font(.subheadline.bold()).foregroundStyle(store.accent)
                    }
                    if entry.media.mediaType == "anime" {
                        NavigationLink { WatchEpisodesView(media: entry.media) } label: {
                            Label("Episodes & votes", systemImage: "list.number")
                        }.buttonStyle(.glass)
                    }
                    Text(store.needsRefresh ? "Refresh your list before logging again." : "Updates AsunaTracks directly. An internet connection is required.").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.padding(.horizontal, 8)
            } else { Text("All caught up! Refresh to see your current titles.").padding() }
        }
        .background(LinearGradient(colors: [store.accent.opacity(0.18), watchNavy, .black], startPoint: .topLeading, endPoint: .bottomTrailing))
        .navigationTitle("Progress")
        .safeAreaInset(edge: .bottom, spacing: 4) {
            if let entry {
                Button {
                    Task {
                        let previous = entry.progress ?? 0
                        await store.advance(id: id)
                        if let updated = self.entry, (updated.progress ?? 0) > previous, !store.needsRefresh {
                            successfulUpdates += 1
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        if store.loading { AsunaLoadingView(title: "Updating progress…", accent: store.accent, compact: true) }
                        else { Image(systemName: "plus") }
                        Text(store.needsRefresh ? "Refresh needed" : "Log \(entry.media.mediaType == "manga" ? "chapter" : "episode") \((entry.progress ?? 0) + 1)")
                            .font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                    }.frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.glassProminent)
                .disabled(store.loading || store.needsRefresh || store.user == nil || !entry.canAdvance)
                .padding(.horizontal, 8).padding(.bottom, 2)
                .sensoryFeedback(.success, trigger: successfulUpdates)
            }
        }
    }
}

/// Reads and votes using the Watch's own HTTPS session; the iPhone need not be open.
private struct WatchEpisodesView: View {
    let media: Media
    @Environment(WatchStore.self) private var store
    @State private var items: [MediaEpisode] = []
    @State private var pages: [Int: Int] = [:]
    @State private var page = 0
    @State private var hasMore = false
    @State private var loading = false
    @State private var error: String?
    @State private var busy: Set<Int> = []
    @State private var voteErrors: [Int: String] = [:]
    @State private var generation = UUID()

    var body: some View {
        List {
            Text(media.displayTitle).font(.headline)
            if store.user == nil { Text("Sign in on your Watch to vote.").font(.footnote) }
            ForEach(items) { episode in
                VStack(alignment: .leading, spacing: 8) {
                    if let image = episode.imageUrl ?? episode.coverImageUrl, !image.isEmpty {
                        AsunaArtwork(path: image, accent: store.accent, focusOnFaces: true, faceFallbackY: 0.5).frame(height: 70).clipShape(.rect(cornerRadius: 10))
                    }
                    Text("Episode \(episode.number)").font(.caption.bold()).foregroundStyle(store.accent)
                    if let title = episode.title { Text(title).font(.footnote).fixedSize(horizontal: false, vertical: true) }
                    HStack(spacing: 4) {
                        voteButton(episode, direction: -1)
                        VStack(spacing: 2) {
                            Text("\(episode.votes?.score ?? 0)").font(.caption.bold())
                            Text("−\(episode.votes?.down ?? 0) / +\(episode.votes?.up ?? 0)").font(.caption2).foregroundStyle(.secondary)
                        }.monospacedDigit().frame(maxWidth: .infinity)
                        voteButton(episode, direction: 1)
                    }
                    if let message = voteErrors[episode.id] {
                        Text(message).font(.caption2).foregroundStyle(.secondary)
                        Button("Refresh votes") { Task { await changeVote(episode, direction: nil) } }
                            .font(.caption).disabled(busy.contains(episode.id))
                    }
                }.padding(.vertical, 4)
            }
            if loading { AsunaLoadingView(title: "Loading episodes…", accent: store.accent, compact: true) }
            if let error {
                Text(error).font(.footnote)
                Button("Try again") { Task { await loadMore() } }
            } else if hasMore && !loading {
                Button("More episodes") { Task { await loadMore() } }
            } else if !loading && items.isEmpty { Text("No episodes available yet.").font(.footnote) }
        }
        .navigationTitle("Episodes")
        .task(id: "\(media.id):\(store.user?.id ?? -1)") {
            generation = UUID(); items = []; pages = [:]; page = 0; hasMore = false
            busy = []; voteErrors = [:]; loading = false; error = nil
            await loadMore()
        }
    }
    private func voteButton(_ episode: MediaEpisode, direction: Int) -> some View {
        let selected = episode.votes?.userVote == direction
        let symbol = direction == 1 ? "hand.thumbsup" : "hand.thumbsdown"
        return Button { Task { await changeVote(episode, direction: direction) } } label: {
            Image(systemName: symbol + (selected ? ".fill" : ""))
                .foregroundStyle(selected ? store.accent : .secondary)
                .frame(minWidth: 44, minHeight: 44)
        }.buttonStyle(.borderless)
            .disabled(store.user == nil || busy.contains(episode.id) || voteErrors[episode.id] != nil)
            .accessibilityLabel("\(selected ? "Clear vote" : direction == 1 ? "Upvote" : "Downvote") for episode \(episode.number)")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func loadMore() async {
        guard !loading else { return }
        let token = generation, account = store.user?.id
        loading = true; error = nil
        defer { if generation == token { loading = false } }
        do {
            let next = page + 1
            let response = try await APIClient.shared.episodePage(mediaID: media.id, page: next)
            try Task.checkCancellation()
            guard generation == token, store.user?.id == account else { return }
            for item in response.items {
                if !items.contains(where: { $0.id == item.id }) { items.append(item) }
                pages[item.id] = next
            }
            page = next; hasMore = response.hasMore
        } catch is CancellationError {} catch {
            if generation == token, store.user?.id == account { self.error = error.localizedDescription }
        }
    }
    private func changeVote(_ episode: MediaEpisode, direction: Int?) async {
        guard let account = store.user?.id, let number = episode.episodeNumber,
              let page = pages[episode.id], !busy.contains(episode.id) else { return }
        let token = generation
        busy.insert(episode.id)
        defer { if generation == token { busy.remove(episode.id) } }
        do {
            if let direction {
                try await APIClient.shared.voteEpisode(mediaID: media.id, episode: number,
                    vote: episode.votes?.toggling(direction) ?? direction)
            }
            guard generation == token, store.user?.id == account else { return }
            let response = try await APIClient.shared.episodePage(mediaID: media.id, page: page)
            guard generation == token, store.user?.id == account else { return }
            for item in response.items {
                if let index = items.firstIndex(where: { $0.id == item.id }) { items[index].votes = item.votes }
            }
            voteErrors[episode.id] = nil
        } catch {
            if generation == token, store.user?.id == account { voteErrors[episode.id] = error.localizedDescription }
        }
    }
}

struct WatchSignInView: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var username = ""
    @State private var password = ""
    var body: some View {
        NavigationStack {
            Form {
                TextField("Username", text: $username)
                    .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("Password", text: $password).textContentType(.password)
                Button {
                    Task {
                        await store.login(username: username, password: password)
                        password = ""
                        if store.user != nil { dismiss() }
                    }
                } label: {
                    if store.loading { AsunaLoadingView(title: "Signing in…", accent: store.accent, compact: true) }
                    else { Text("Sign in") }
                }.disabled(store.loading || username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                Text("Use your AsunaTracks username and password. Your Watch stores a secure session, never your password.").font(.footnote).foregroundStyle(.secondary)
                if let message = store.message { Text(message).font(.footnote).foregroundStyle(.secondary) }
            }.navigationTitle("Sign in")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { password = ""; dismiss() } } }
                .onDisappear { password = "" }
        }
    }
}
