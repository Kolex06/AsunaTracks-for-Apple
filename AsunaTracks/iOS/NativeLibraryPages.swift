import SwiftUI
import Charts

struct NativePlaybackProgressView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accountTheme) private var theme
    @Environment(\.scenePhase) private var phase
    @State private var query = ""
    @State private var state = "all"
    @State private var revision = 0
    @State private var editor: SavedPlayback?
    @State private var adding = false
    @State private var busy = false
    @State private var error: String?
    @State private var removing: SavedPlayback?
    var body: some View {
        SignedInPage {
            NativeAPIContent(path: "api/playback-progress", revision: revision) { (page: SavedPlaybackPage) in
                Text("Pick up where you left off").font(.largeTitle.bold())
                Text("Saved episode and movie positions from your connected apps.").foregroundStyle(.secondary)
                Picker("Playback state", selection: $state) { Text("All").tag("all"); Text("Playing").tag("playing"); Text("Paused").tag("paused"); Text("Stopped").tag("stopped") }.pickerStyle(.segmented)
                if let error { Text(error).foregroundStyle(.red) }
                let items = page.items.filter { (state == "all" || $0.state == state) && (query.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(query) || ($0.source ?? "").localizedCaseInsensitiveContains(query)) }
                if items.isEmpty { ContentUnavailableView("No unfinished watches here", systemImage: "play.rectangle", description: Text("Saved positions appear here when a connected player reports them.")) }
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 14) {
                            AsunaArtwork(path: item.imageUrl, accent: theme.accent).frame(width: 68, height: 98).clipShape(.rect(cornerRadius: 10)).enlargeArtwork(path: item.imageUrl, title: item.displayTitle)
                            VStack(alignment: .leading, spacing: 7) {
                                NativeMediaLink(id: item.mediaId, type: item.mediaType ?? "anime", title: item.displayTitle)
                                Text("Episode \(item.episode.formatted())\(item.episodeTitle.map { " · \($0)" } ?? "")").font(.subheadline)
                                Label((item.state ?? "paused").capitalized, systemImage: item.state == "playing" ? "play.fill" : "pause.fill").font(.caption).foregroundStyle(theme.accent)
                                if let source = item.source { Text(source).font(.caption).foregroundStyle(.secondary) }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ProgressView(value: item.fraction).tint(theme.accent)
                        Text("\(SavedPlayback.clock(item.positionSeconds)) / \(SavedPlayback.clock(item.durationSeconds))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        ViewThatFits(in: .horizontal) {
                            HStack { actions(item) }
                            VStack(alignment: .leading, spacing: 10) { actions(item) }
                        }.buttonStyle(.glass).disabled(busy)
                    }.padding(18).background(theme.accent.opacity(0.05), in: .rect(cornerRadius: 20))
                }
            }
        }.navigationTitle("Playback Progress").searchable(text: $query, prompt: "Titles or connected apps")
            .toolbar { if store.user != nil { Button("Add position", systemImage: "plus") { adding = true } } }
            .sheet(isPresented: $adding) { ManualPlaybackEditor { revision += 1 } }
            .sheet(item: $editor) { item in PlaybackPositionEditor(item: item) { revision += 1 } }
            .confirmationDialog("Remove this saved position?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
                if let item = removing { Button("Remove position", role: .destructive) { removing = nil; Task { await perform("remove", item) } } }
            }
            .task(id: phase) {
                guard phase == .active else { return }
                while !Task.isCancelled { do { try await Task.sleep(for: .seconds(15)); try Task.checkCancellation(); if editor == nil && !busy { revision += 1 } } catch { return } }
            }
    }
    @ViewBuilder private func actions(_ item: SavedPlayback) -> some View {
        Button("Mark watched", systemImage: "checkmark") { Task { await perform("watched", item) } }
        Button("Edit position", systemImage: "slider.horizontal.3") { editor = item }
        Button("Remove", systemImage: "trash", role: .destructive) { removing = item }
    }
    private func perform(_ action: String, _ item: SavedPlayback) async {
        guard !busy, let ownerID = store.user?.id else { return }; busy = true; error = nil; defer { busy = false }
        do { try await APIClient.shared.playbackAction(action, items: [item]); guard ownerID == store.user?.id else { return }; revision += 1; if action == "watched" { try await store.refreshList() } }
        catch { if ownerID == store.user?.id { self.error = "Could not confirm this change. Refresh before retrying. \(error.localizedDescription)" } }
    }
}

private struct PlaybackPositionEditor: View {
    let item: SavedPlayback
    let onSave: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var position = ""
    @State private var duration = ""
    @State private var state = "paused"
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section(item.displayTitle) {
                    TextField("Position (minutes:seconds)", text: $position)
                    TextField("Duration (minutes:seconds)", text: $duration)
                    Picker("State", selection: $state) { Text("Paused").tag("paused"); Text("Stopped").tag("stopped") }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Saved position").toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(busy) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 320)
        #endif
        .onAppear { position = SavedPlayback.clock(item.positionSeconds); duration = SavedPlayback.clock(item.durationSeconds); state = item.state == "stopped" ? "stopped" : "paused" }
        .onChange(of: store.user?.id) { _, _ in dismiss() }
    }
    private func save() async {
        guard !busy, let account = store.user?.id else { return }; busy = true; error = nil; defer { busy = false }
        do {
            try await APIClient.shared.savePlayback(mediaID: item.mediaId, episode: item.episode, position: SavedPlayback.seconds(position), duration: SavedPlayback.seconds(duration), state: state)
            guard account == store.user?.id else { return }; onSave(); dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct NativeMediaLink: View {
    let id: Int
    var type = "anime"
    let title: String
    var body: some View {
        if let url = URL(string: "asunatracks://media/\(type)/\(id)"), let route = OpenedMedia(url: url) {
            NavigationLink { OpenedMediaView(route: route) } label: { Text(title).font(.headline).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true) }.buttonStyle(.plain)
        } else { Text(title).font(.headline) }
    }
}

struct NativeWrappedView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accountTheme) private var theme
    @State private var year = Calendar.current.component(.year, from: Date())
    var body: some View {
        SignedInPage {
            NativeAPIContent(path: "api/wrapped", query: ["username": store.user?.username ?? "", "year": String(year)]) { (page: WrappedPage) in
                HStack(spacing: 16) { ProfileAvatar(user: page.user, size: 64); VStack(alignment: .leading) { Text("Your \(page.year.formatted(.number.grouping(.never))) in stories").font(.largeTitle.bold()); Text(page.user?.displayName ?? page.user?.username ?? "AsunaTracks Wrapped").foregroundStyle(theme.accent) } }
                Picker("Year", selection: $year) { ForEach(page.availableYears ?? [year], id: \.self) { value in Text(String(value)).tag(value) } }.pickerStyle(.menu)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 12)], spacing: 12) {
                    stat("Episodes watched", page.summary?.episodesWatched); stat("Chapters read", page.summary?.chaptersRead)
                    stat("Anime completed", page.summary?.animeCompleted); stat("Manga completed", page.summary?.mangaCompleted)
                    stat("Days active", page.summary?.daysActive); stat("List activity", page.summary?.listActivity)
                }
                if let score = page.summary?.meanScore { Text("Average score: \(score, specifier: "%.2f") / 10").font(.headline) }
                if let titles = page.topAnime, !titles.isEmpty { MediaRail(title: "Your top anime", subtitle: "Your year’s favorites", items: titles) }
                if let titles = page.topManga, !titles.isEmpty { MediaRail(title: "Your top manga", subtitle: "The stories you read", items: titles) }
                if let months = page.monthlyActivity {
                    Text("Your year in activity").font(.title2.bold())
                    Chart(Array(months.prefix(12).enumerated()), id: \.offset) { month in BarMark(x: .value("Month", month.offset + 1), y: .value("Updates", month.element)).foregroundStyle(theme.accent) }.frame(height: 200)
                }
                if let genres = page.topGenres {
                    Text("Your favorite genres & themes").font(.title2.bold())
                    ForEach(genres.prefix(12)) { genre in HStack { Text(genre.name); Spacer(); Text("\(genre.count)").foregroundStyle(theme.accent).monospacedDigit() } }
                }
                ShareLink(item: APIClient.origin.appendingPathComponent("u/\(store.user?.username ?? "")/wrapped/\(year)")) { Label("Share Wrapped", systemImage: "square.and.arrow.up") }.buttonStyle(.glass)
            }
        }.navigationTitle("Wrapped")
    }
    private func stat(_ label: String, _ value: Int?) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(value?.formatted() ?? "0").font(.title.bold()).foregroundStyle(theme.accent); Text(label).font(.caption).foregroundStyle(.secondary) }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(theme.accent.opacity(0.07), in: .rect(cornerRadius: 18))
    }
}

struct NativePointsStoreView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accountTheme) private var theme
    @State private var query = ""
    @State private var category = "all"
    @State private var revision = 0
    @State private var busy = false
    @State private var buying: PointsStoreItem?
    @State private var error: String?
    var body: some View {
        NativeAPIContent(path: "api/store", revision: revision) { (page: PointsStorePage) in
            HStack { Text("Make your profile yours").font(.largeTitle.bold()); Spacer(); Label("\(page.points ?? 0) points", systemImage: "sparkles").foregroundStyle(theme.accent) }
            Text("Profile cosmetics from the AsunaTracks points store.").foregroundStyle(.secondary)
            Picker("Category", selection: $category) { Text("All items").tag("all"); Text("Owned").tag("owned"); ForEach(Set(page.items.compactMap(\.type)).sorted(), id: \.self) { Text($0.replacingOccurrences(of: "_", with: " ").capitalized).tag($0) } }.pickerStyle(.menu)
            if let error { Text(error).foregroundStyle(.red) }
            let items = page.items.filter { (category == "all" || category == "owned" && $0.owned == true || $0.type == category) && (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)) }
            if items.isEmpty { ContentUnavailableView("No items match", systemImage: "bag") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), alignment: .top)], spacing: 16) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 12) {
                        if item.imageUrl != nil { AsunaArtwork(path: item.imageUrl, accent: theme.accent).frame(height: 110).clipShape(.rect(cornerRadius: 12)) }
                        Label(item.name, systemImage: item.equipped == true ? "checkmark.seal.fill" : "sparkles").font(.headline).foregroundStyle(theme.accent)
                        if let copy = item.description { Text(copy).font(.subheadline).foregroundStyle(.secondary).lineLimit(4) }
                        Text(item.owned == true ? item.equipped == true ? "Equipped" : "Owned" : "\(item.price ?? 0) points").font(.caption.bold())
                        if store.user != nil {
                            Button(item.owned == true ? item.equipped == true ? "Unequip" : "Equip" : "Buy with points") {
                                if item.owned != true { buying = item } else { Task { await perform(item.equipped == true ? "unequip" : "equip", item) } }
                            }.buttonStyle(.glass).disabled(busy || (item.available == false && item.owned != true) || item.owned != true && (page.points ?? 0) < (item.price ?? 0))
                        } else { NavigationLink("Sign in to use the store") { AccountView() }.buttonStyle(.glass) }
                    }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(theme.accent.opacity(0.05), in: .rect(cornerRadius: 20))
                }
            }
        }.navigationTitle("Store").searchable(text: $query, prompt: "Search cosmetics")
            .confirmationDialog("Spend AsunaTracks points?", isPresented: Binding(get: { buying != nil }, set: { if !$0 { buying = nil } }), titleVisibility: .visible) {
                if let item = buying { Button("Buy \(item.name) for \(item.price ?? 0) points") { buying = nil; Task { await perform("buy", item) } } }
            }.onChange(of: store.user?.id) { _, _ in buying = nil; error = nil }
    }
    private func perform(_ action: String, _ item: PointsStoreItem) async {
        guard !busy, let account = store.user?.id else { return }; busy = true; error = nil; defer { busy = false }
        do { try await APIClient.shared.storeAction(action, item: item); guard account == store.user?.id else { return }; await store.refreshAccountTheme(); revision += 1 }
        catch { if account == store.user?.id { self.error = "Could not confirm the store update. Refresh before retrying. \(error.localizedDescription)" } }
    }
}

struct ManualPlaybackEditor: View {
    let onSave: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [Media] = []
    @State private var selected: Media?
    @State private var episode = "1"
    @State private var position = "0:00"
    @State private var duration = "24:00"
    @State private var state = "paused"
    @State private var busy = false
    @State private var searching = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("Choose a title") {
                    TextField("Search anime or movies", text: $query)
                    if searching { AsunaLoadingView(title: "Searching…", compact: true) }
                    if let selected { Text(selected.displayTitle).font(.headline); Button("Choose another title") { self.selected = nil } }
                    else { ForEach(results) { media in Button(media.displayTitle) { selected = media; results = [] } } }
                }
                Section("Saved position") {
                    TextField("Episode number", text: $episode)
                    TextField("Position (minutes:seconds)", text: $position)
                    TextField("Duration (minutes:seconds)", text: $duration)
                    Picker("State", selection: $state) { Text("Paused").tag("paused"); Text("Stopped").tag("stopped") }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Add a saved position").toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(busy || selected == nil) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 480)
        #endif
        .onChange(of: store.user?.id) { _, _ in dismiss() }
        .task(id: query) {
            guard query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2, selected == nil else { results = []; searching = false; return }
            let scope = query; searching = true
            defer { if query == scope { searching = false } }
            do { try await Task.sleep(for: .milliseconds(300)); let page: MediaPage = try await APIClient.shared.request("api/search", query: ["type":"anime", "q":scope, "limit":"12"]); try Task.checkCancellation(); guard query == scope else { return }; results = page.items }
            catch { if query == scope && !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
    private func save() async {
        guard !busy, let media = selected, let account = store.user?.id else { return }
        busy = true; error = nil; defer { busy = false }
        do {
            guard let episode = Double(episode) else { throw ServiceError.message("Enter an episode number.") }
            try await APIClient.shared.savePlayback(mediaID: media.id, episode: episode, position: SavedPlayback.seconds(position), duration: SavedPlayback.seconds(duration), state: state)
            guard account == store.user?.id else { return }; onSave(); dismiss()
        } catch { self.error = "Could not confirm the position. Refresh your saved watches before retrying. \(error.localizedDescription)" }
    }
}
