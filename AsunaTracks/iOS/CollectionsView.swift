import SwiftUI

struct CollectionsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accountTheme) private var theme
    @State private var showCreate = false
    @State private var created: TrackCollection?
    @State private var showCreated = false
    @State private var scope = "featured"
    @State private var query = ""
    @State private var items: [TrackCollection] = []
    @State private var loadedScope: String?
    @State private var loadGeneration = UUID()
    @State private var loading = true
    @State private var error: String?
    private var key: String { "\(scope):\(query):\(store.user?.id ?? 0)" }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                Text("Collections").font(.largeTitle.bold())
                Text("Watch orders, shared favorites, and stories worth collecting.").foregroundStyle(.secondary)
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        scopeButton("Featured", "featured"); scopeButton("Newest", "recent")
                        if store.user != nil { scopeButton("Following", "following"); scopeButton("My Collections", "mine") }
                    }.padding(.vertical, 4)
                }.appRailScrollIndicators()
                if loading && (loadedScope != key || items.isEmpty) { AsunaLoadingView(title: "Finding collections…", accent: theme.accent).frame(maxWidth: .infinity, minHeight: 320) }
                if let error { FailureView(message: error) { Task { await load() } } }
                if !loading && items.isEmpty && error == nil {
                    ContentUnavailableView("No collections found", systemImage: "rectangle.stack", description: Text(query.isEmpty ? "Try another collection filter." : "Try another title or creator."))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 20, alignment: .top)], alignment: .leading, spacing: 20) {
                    ForEach(loadedScope == key ? items : []) { collection in
                        CollectionCard(collection: collection)
                    }
                }
            }.padding(24).frame(maxWidth: 1100).frame(maxWidth: .infinity)
        }.asunaSurface().navigationTitle("Collections")
            .toolbar {
                if store.user != nil { Button("New collection", systemImage: "plus") { showCreate = true } }
            }
            .sheet(isPresented: $showCreate) {
                CollectionEditor(collection: nil) { value in created = value; showCreated = true; Task { await load() } }
            }
            .navigationDestination(isPresented: $showCreated) { if let created { CollectionDetailView(initial: created) } }
            .searchable(text: $query, prompt: "Collections or creators")
            .refreshable { await load() }
            .task(id: key) {
                items = []; loading = true; error = nil
                if store.user == nil && ["mine", "following"].contains(scope) { scope = "featured"; return }
                do { if !query.isEmpty { try await Task.sleep(for: .milliseconds(300)) }; try Task.checkCancellation(); await load() } catch {}
            }
    }
    private func scopeButton(_ title: String, _ value: String) -> some View {
        Button(title) { scope = value }.buttonStyle(.glass).tint(scope == value ? theme.accent : .secondary)
            .accessibilityAddTraits(scope == value ? .isSelected : [])
    }
    private func load() async {
        let requestKey = key, token = UUID(); loadGeneration = token
        loading = true; error = nil
        if loadedScope != requestKey { items = [] }
        defer { if requestKey == key && loadGeneration == token && !Task.isCancelled { loading = false } }
        do {
            let response: CollectionPage = try await APIClient.shared.request("api/collections", query: ["scope": scope, "q": query, "limit": "60"])
            try Task.checkCancellation(); guard requestKey == key, loadGeneration == token else { return }
            items = response.items; loadedScope = requestKey
        } catch is CancellationError {} catch { if requestKey == key && loadGeneration == token && !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

/// Shared by the catalog and profiles so collection artwork and metadata stay consistent.
struct CollectionCard: View {
    let initial: TrackCollection
    init(collection: TrackCollection) { initial = collection }
    @Environment(AppStore.self) private var store
    @Environment(\.accountTheme) private var theme
    @State private var updated: TrackCollection?
    @State private var busy = false
    @State private var actionError: String?
    private var collection: TrackCollection { updated ?? initial }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            NavigationLink { CollectionDetailView(initial: collection, onUpdate: { updated = $0 }) } label: {
            VStack(alignment: .leading, spacing: 0) {
            CollectionArtwork(collection: collection).frame(height: 180).clipped()
            VStack(alignment: .leading, spacing: 12) {
                CollectionBadges(collection: collection)
                Text(collection.title).font(.title3.bold()).foregroundStyle(.primary)
                    .lineLimit(2, reservesSpace: true).frame(maxWidth: .infinity, alignment: .leading)
                Text(collection.shortDescription ?? collection.description ?? "Explore this collection.")
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                if let tags = collection.tags, !tags.isEmpty {
                    Text(tags.prefix(4).map { "#\($0)" }.joined(separator: "  "))
                        .font(.caption).foregroundStyle(theme.accent).lineLimit(1)
                }
                if let owner = collection.owner {
                    HStack(spacing: 8) {
                        ProfileAvatar(user: owner, size: 24)
                        Text("by \(owner.displayName ?? owner.username)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }.padding(18)
            }
            }.buttonStyle(.plain)
            Divider().padding(.horizontal, 18)
            HStack(spacing: 14) {
                Label("\(collection.titleCount)", systemImage: "books.vertical").accessibilityLabel("\(collection.titleCount) titles")
                if store.user != nil {
                    Button { Task { await react("like", !(collection.viewerLiked ?? false)) } } label: {
                        Label("\(collection.stats?.likeCount ?? 0)", systemImage: collection.viewerLiked == true ? "heart.fill" : "heart")
                    }.accessibilityLabel(collection.viewerLiked == true ? "Unlike collection" : "Like collection")
                        .foregroundStyle(collection.viewerLiked == true ? theme.accent : .secondary)
                    Button { Task { await react("follow", !(collection.viewerFollowing ?? false)) } } label: {
                        Label("\(collection.stats?.followerCount ?? 0)", systemImage: collection.viewerFollowing == true ? "person.2.fill" : "person.2")
                    }.accessibilityLabel(collection.viewerFollowing == true ? "Unfollow collection" : "Follow collection")
                        .foregroundStyle(collection.viewerFollowing == true ? theme.accent : .secondary)
                } else {
                    Label("\(collection.stats?.likeCount ?? 0)", systemImage: "heart")
                    Label("\(collection.stats?.followerCount ?? 0)", systemImage: "person.2")
                }
                Spacer(minLength: 0)
                if busy { AsunaLoadingView(title: "Saving…", accent: theme.accent, compact: true).frame(width: 22, height: 22).clipped().accessibilityLabel("Saving collection action") }
                else { Label("\(collection.stats?.commentCount ?? 0)", systemImage: "bubble.right") }
            }.font(.caption).buttonStyle(.plain).disabled(busy).foregroundStyle(.secondary).padding(18)
            if let actionError { Text(actionError).font(.caption).foregroundStyle(.red).padding([.horizontal, .bottom], 18) }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.accent.opacity(0.045), in: .rect(cornerRadius: 22))
            .clipShape(.rect(cornerRadius: 22))
            .overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(theme.accent.opacity(0.2)) }
            .contentShape(.rect(cornerRadius: 22)).appCardInteraction()
            .task(id: "\(initial.id):\(store.user?.id ?? -1)") { updated = nil; actionError = nil }
    }
    private func react(_ kind: String, _ enabled: Bool) async {
        guard !busy, let ownerID = store.user?.id else { return }
        busy = true; actionError = nil
        defer { busy = false }
        do {
            try await APIClient.shared.setCollectionReaction(id: initial.id, kind: kind, enabled: enabled)
            let response: CollectionResponse = try await APIClient.shared.request("api/collections/\(initial.id)")
            guard ownerID == store.user?.id else { return }
            updated = response.collection
        } catch {
            guard ownerID == store.user?.id else { return }
            actionError = "Could not confirm the saved state. Open the collection and refresh before trying again."
        }
    }
}

private struct CollectionArtwork: View {
    let collection: TrackCollection
    @Environment(\.accountTheme) private var theme
    var body: some View {
        GeometryReader { geometry in
            if let artwork = collection.artwork {
                AsunaArtwork(path: artwork, accent: theme.accent, focusOnFaces: true)
            } else {
                let posters = Array((collection.previewItems ?? collection.items?.map(\.media) ?? []).prefix(4))
                HStack(spacing: 3) {
                    ForEach(0..<4) { index in
                        Group {
                            if posters.indices.contains(index) { Poster(media: posters[index]) }
                            else { Image(systemName: "rectangle.stack").font(.title2).foregroundStyle(theme.accent.opacity(0.4)).frame(maxWidth: .infinity, maxHeight: .infinity).background(theme.accent.opacity(0.06)) }
                        }.frame(width: max(0, (geometry.size.width - 9) / 4)).clipped()
                    }
                }
            }
        }.accessibilityHidden(true)
    }
}

private struct CollectionBadges: View {
    let collection: TrackCollection
    @Environment(\.accountTheme) private var theme
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { badges }
            VStack(alignment: .leading, spacing: 6) { badges }
        }.font(.caption2.weight(.semibold)).foregroundStyle(theme.accent)
    }
    @ViewBuilder private var badges: some View {
        Text(collection.typeLabel).padding(.horizontal, 9).padding(.vertical, 5).background(theme.accent.opacity(0.1), in: Capsule())
        if collection.visibility == "private" { Label("Private", systemImage: "lock.fill") }
        if collection.collaborative == true { Label("Collaborative", systemImage: "person.2") }
        if collection.ranked == true && collection.collectionType != "ranking" && collection.collectionType != "watch_order" { Text("Ranked") }
    }
}

private struct CollectionActivity: View {
    let collection: TrackCollection
    var body: some View {
        HStack(spacing: 14) {
            Label("\(collection.titleCount) titles", systemImage: "books.vertical")
            Label("\(collection.stats?.likeCount ?? 0)", systemImage: "heart")
                .accessibilityLabel("\(collection.stats?.likeCount ?? 0) likes")
            Label("\(collection.stats?.followerCount ?? 0)", systemImage: "person.2")
                .accessibilityLabel("\(collection.stats?.followerCount ?? 0) followers")
            Label("\(collection.stats?.commentCount ?? 0)", systemImage: "bubble.right")
                .accessibilityLabel("\(collection.stats?.commentCount ?? 0) comments")
        }.font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

struct CollectionDetailView: View {
    let initial: TrackCollection
    var onUpdate: ((TrackCollection) -> Void)? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.accountTheme) private var theme
    @State private var detail: TrackCollection?
    @State private var displayScope: String?
    @State private var generation = UUID()
    private var requestKey: String { "\(initial.id):\(store.user?.id ?? -1)" }
    private var canDisplay: Bool { displayScope == nil || displayScope == requestKey }
    @State private var loading = true
    @State private var busy = false
    @State private var commentDraft = ""
    @State private var titleQuery = ""
    @State private var compact = false
    @State private var sort = "position"
    @State private var showEditor = false
    @State private var showTitlePicker = false
    @State private var cloned: TrackCollection?
    @State private var showCloned = false
    @State private var actionError: String?
    @State private var error: String?
    private var collection: TrackCollection { detail ?? initial }
    private var visibleEntries: [(offset: Int, element: CollectionEntry)] {
        let text = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let entries = Array((collection.items ?? []).enumerated()).filter { text.isEmpty || $0.element.media.displayTitle.localizedCaseInsensitiveContains(text) || $0.element.media.title.localizedCaseInsensitiveContains(text) }
        return entries.sorted { a, b in
            switch sort {
            case "title": return a.element.media.displayTitle.localizedStandardCompare(b.element.media.displayTitle) == .orderedAscending
            case "year": return (a.element.media.year ?? 0) == (b.element.media.year ?? 0) ? a.offset < b.offset : (a.element.media.year ?? 0) < (b.element.media.year ?? 0)
            case "score": return (a.element.media.asunatracksScore?.displayRating ?? -1) == (b.element.media.asunatracksScore?.displayRating ?? -1) ? a.offset < b.offset : (a.element.media.asunatracksScore?.displayRating ?? -1) > (b.element.media.asunatracksScore?.displayRating ?? -1)
            default: return a.offset < b.offset
            }
        }
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                if canDisplay {
                CollectionArtwork(collection: collection).frame(height: 240).clipShape(.rect(cornerRadius: 22))
                    .enlargeArtwork(path: collection.artwork, title: collection.title)
                CollectionBadges(collection: collection)
                Text(collection.title).font(.largeTitle.bold()).fixedSize(horizontal: false, vertical: true)
                if let owner = collection.owner {
                    NavigationLink { UserProfileView(username: owner.username) } label: {
                        HStack { ProfileAvatar(user: owner, size: 32); Text("By \(owner.displayName ?? owner.username)") }
                    }.buttonStyle(.plain).foregroundStyle(theme.accent)
                }
                CollectionActivity(collection: collection)
                if let description = collection.description { Text(.init(description)).textSelection(.enabled).lineSpacing(4) }
                if let tags = collection.tags, !tags.isEmpty { Text(tags.map { "#\($0)" }.joined(separator: "  ")).font(.caption).foregroundStyle(theme.accent) }
                if loading && detail == nil { AsunaLoadingView(title: "Loading collection…", accent: theme.accent).frame(maxWidth: .infinity, minHeight: 140) }
                if let error { FailureView(message: error) { Task { await load() } } }
                if store.user != nil && detail != nil {
                    HStack {
                        Button { Task { await react("like", enabled: !(collection.viewerLiked ?? false)) } } label: { Label("\(collection.viewerLiked == true ? "Liked" : "Like") · \(collection.stats?.likeCount ?? 0)", systemImage: collection.viewerLiked == true ? "heart.fill" : "heart") }.tint(collection.viewerLiked == true ? theme.accent : .secondary)
                        Button { Task { await react("follow", enabled: !(collection.viewerFollowing ?? false)) } } label: { Label("\(collection.viewerFollowing == true ? "Following" : "Follow") · \(collection.stats?.followerCount ?? 0)", systemImage: collection.viewerFollowing == true ? "checkmark.circle.fill" : "plus.circle") }
                        if busy { AsunaLoadingView(title: "Updating collection…", accent: theme.accent, compact: true) }
                    }.buttonStyle(.glass).disabled(busy || loading)
                }
                if store.user == nil {
                    NavigationLink { AccountView() } label: { Label("Sign in to like or follow", systemImage: "person.crop.circle") }.buttonStyle(.glass)
                }
                if let source = collection.sourceUrl, let url = ProfileBio.safeURL(source) { Link("Collection source", destination: url).font(.subheadline) }
                if let actionError {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(actionError).font(.subheadline).foregroundStyle(.red).textSelection(.enabled)
                        Button("Refresh collection") { Task { await load(); self.actionError = nil } }.buttonStyle(.glass)
                    }
                }
                if detail != nil {
                HStack {
                    Text(collection.collectionType == "watch_order" ? "Watch order" : collection.ranked == true ? "Ranking" : "Titles").font(.title2.bold())
                    Spacer()
                    Text("\(collection.titleCount) titles").font(.subheadline).foregroundStyle(.secondary)
                }
                if collection.items?.isEmpty != false { ContentUnavailableView("No titles yet", systemImage: "books.vertical") }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { titleSearch; layoutPicker.frame(width: 200) }
                    VStack(spacing: 12) { titleSearch; layoutPicker }
                }
                Picker("Sort titles", selection: $sort) {
                    Text("List order").tag("position"); Text("Title").tag("title"); Text("Release year").tag("year"); Text("AsunaTracks score").tag("score")
                }.pickerStyle(.menu).fixedSize()
                if !titleQuery.isEmpty && visibleEntries.isEmpty { ContentUnavailableView.search(text: titleQuery) }
                ForEach(visibleEntries, id: \.element.id) { index, item in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top, spacing: 14) {
                            if collection.ranked == true || collection.collectionType == "watch_order" {
                                Text("\(item.position ?? index + 1)").font(.headline.monospacedDigit()).foregroundStyle(theme.accent).frame(minWidth: 24)
                            }
                            Poster(media: item.media).frame(width: 70, height: 102).clipShape(.rect(cornerRadius: 10))
                                .enlargeArtwork(path: item.media.imageUrl, title: item.media.displayTitle)
                            NavigationLink { MediaDetailView(initial: item.media) } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Text(item.media.displayTitle).font(.headline).foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                                        Text(item.media.type ?? item.media.mediaType.capitalized).font(.caption).foregroundStyle(.secondary)
                                        if let score = item.media.asunatracksScore?.displayRating { Text(String(format: "AsunaTracks %.1f / 10", score)).font(.caption.bold()).foregroundStyle(theme.accent) }
                                        if let entry = store.entry(for: item.media) {
                                            StatusBadge(status: entry.status)
                                            Text("\(entry.progress ?? 0) / \(item.media.total > 0 ? String(item.media.total) : "?") \(item.media.unit)").font(.caption).foregroundStyle(.secondary)
                                        }
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                }.frame(minHeight: 102, alignment: .top).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                        if !compact {
                            if let title = item.noteTitle, !title.isEmpty { Text(title).font(.headline) }
                            if let note = item.note, !note.isEmpty { Text(.init(note)).font(.subheadline).foregroundStyle(.secondary).textSelection(.enabled) }
                        }
                    }.padding(16).background(theme.accent.opacity(0.05), in: .rect(cornerRadius: 18))
                }
                Divider()
                Text("Discussion").font(.title2.bold())
                if store.user != nil {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField("Share your thoughts on this collection…", text: $commentDraft, axis: .vertical)
                            .lineLimit(3...8).textFieldStyle(.plain).padding(14)
                            .background(theme.accent.opacity(0.05), in: .rect(cornerRadius: 14))
                        HStack {
                            Text("\(collection.stats?.commentCount ?? collection.comments?.count ?? 0) comments").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button { Task { await postComment() } } label: { Label("Post comment", systemImage: "paperplane.fill") }
                                .buttonStyle(.glass).tint(theme.accent).disabled(busy || commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                } else { Text("Sign in to join the discussion.").foregroundStyle(.secondary) }
                if let comments = collection.comments, !comments.isEmpty {
                    ForEach(comments) { comment in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack { ProfileAvatar(user: comment.user, size: 26); Text(comment.user?.displayName ?? comment.user?.username ?? "AsunaTracks user").font(.subheadline.bold()) }
                            Text(.init(comment.body)).font(.subheadline).textSelection(.enabled)
                        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(theme.accent.opacity(0.05), in: .rect(cornerRadius: 16))
                    }
                }
                }
                NavigationLink { CollectionToolsView(initial: collection) { Task { await load() } } } label: { Label("Suggestions & collection tools", systemImage: "person.2.badge.gearshape") }.buttonStyle(.glass)
                } else {
                    if loading { AsunaLoadingView(title: "Loading collection…", accent: theme.accent).frame(maxWidth: .infinity, minHeight: 240) }
                    if let error { FailureView(message: error) { Task { await load() } } }
                }
            }.padding(24).frame(maxWidth: 1000).frame(maxWidth: .infinity)
        }.asunaSurface().navigationTitle("Collection").refreshable { await load() }.task(id: requestKey) {
            commentDraft = ""; titleQuery = ""; actionError = nil
            if displayScope == nil { displayScope = requestKey }
            detail = nil; await load()
        }
            .toolbar {
                ShareLink(item: APIClient.origin.appendingPathComponent("collections/\(initial.id)"))
                if canDisplay, detail != nil, store.user != nil {
                    Menu("Collection actions", systemImage: "ellipsis") {
                        Button("Make a copy", systemImage: "doc.on.doc") { Task { await clone() } }.disabled(busy)
                        if collection.permissions?.canEdit == true {
                            Button("Add titles", systemImage: "plus") { showTitlePicker = true }
                        }
                        if collection.permissions?.canManage == true { Button("Edit collection", systemImage: "square.and.pencil") { showEditor = true } }
                    }
                }
            }
            .sheet(isPresented: $showTitlePicker) { CollectionTitlePicker(collection: collection) { Task { await load() } } }
            .sheet(isPresented: $showEditor) { CollectionEditor(collection: collection) { value in detail = value; onUpdate?(value) } }
            .navigationDestination(isPresented: $showCloned) { if let cloned { CollectionDetailView(initial: cloned) } }
    }
    private var titleSearch: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find a title in this collection", text: $titleQuery).textFieldStyle(.plain)
            if !titleQuery.isEmpty { Button("Clear search", systemImage: "xmark.circle.fill") { titleQuery = "" }.labelStyle(.iconOnly).buttonStyle(.plain) }
        }.padding(12).background(theme.accent.opacity(0.06), in: .rect(cornerRadius: 12))
    }
    private var layoutPicker: some View {
        Picker("Collection layout", selection: $compact) { Text("Guide").tag(false); Text("Compact").tag(true) }.pickerStyle(.segmented)
    }
    private func load() async {
        let key = requestKey, token = UUID(); generation = token
        loading = true; error = nil
        defer { if generation == token && key == requestKey { loading = false } }
        do {
            let response: CollectionResponse = try await APIClient.shared.request("api/collections/\(initial.id)")
            try Task.checkCancellation(); guard generation == token, key == requestKey else { return }
            detail = response.collection; displayScope = key; onUpdate?(response.collection)
        } catch is CancellationError {} catch { if generation == token && key == requestKey { self.error = error.localizedDescription } }
    }
    private func postComment() async {
        let text = commentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !text.isEmpty, store.user != nil else { return }
        await mutate(path: "comments", body: ["body": text], clearDraft: true)
    }
    private func react(_ kind: String, enabled: Bool) async {
        await mutate(path: kind, body: ["enabled": enabled])
    }
    private func clone() async {
        guard !busy, store.user != nil else { return }
        let key = requestKey
        busy = true; actionError = nil
        defer { busy = false }
        do {
            let value = try await APIClient.shared.cloneCollection(id: initial.id)
            guard key == requestKey else { return }
            cloned = value; showCloned = true
        } catch { if key == requestKey { actionError = error.localizedDescription } }
    }
    private func mutate(path: String, body: [String: Any], clearDraft: Bool = false) async {
        guard !busy, store.user != nil else { return }
        let key = requestKey
        busy = true; actionError = nil
        defer { busy = false }
        do {
            let data = try JSONSerialization.data(withJSONObject: body)
            let _: MutationAcknowledgement = try await APIClient.shared.request("api/collections/\(initial.id)/\(path)", method: "POST", body: data)
            guard key == requestKey else { return }
            if clearDraft { commentDraft = "" }
            await load()
        } catch {
            guard key == requestKey else { return }
            actionError = "The update could not be confirmed. Refresh the collection before trying again. \(error.localizedDescription)"
        }
    }
}

private struct CollectionEditor: View {
    let collection: TrackCollection?
    let onSave: (TrackCollection) -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var draft = CollectionDraft()
    @State private var tags = ""
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section("Collection") {
                    TextField("Title", text: $draft.title)
                    TextField("Short description", text: $draft.shortDescription, axis: .vertical).lineLimit(2...4)
                    TextField("Description", text: $draft.description, axis: .vertical).lineLimit(5...12)
                    Picker("Type", selection: $draft.collectionType) {
                        Text("Collection").tag("regular"); Text("Watch order").tag("watch_order")
                        Text("Recommendations").tag("recommendations"); Text("Ranking").tag("ranking")
                    }
                    TextField("Tags, separated by commas", text: $tags)
                }
                Section("Sharing") {
                    Picker("Visibility", selection: $draft.visibility) { Text("Public").tag("public"); Text("Private").tag("private") }
                    Toggle("Ranked titles", isOn: $draft.ranked)
                    Toggle("Collaborative collection", isOn: $draft.collaborative)
                }
                Section("Artwork & source") {
                    TextField("Banner URL (optional)", text: $draft.bannerUrl)
                    TextField("Source URL (optional)", text: $draft.sourceUrl)
                }
                if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
                if busy { AsunaLoadingView(title: "Saving collection…", compact: true) }
            }.formStyle(.grouped).navigationTitle(collection == nil ? "New collection" : "Edit collection")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
                    ToolbarItem(placement: .confirmationAction) { Button("Save") { Task { await save() } }.disabled(busy || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.title.count > 100 || draft.shortDescription.count > 240) }
                }
        }.interactiveDismissDisabled(busy).onChange(of: store.user?.id) { _, _ in dismiss() }
            #if os(macOS)
            .frame(minWidth: 500, idealWidth: 600, minHeight: 600)
            #endif
            .onAppear {
                if let collection {
                    draft.title = collection.title; draft.shortDescription = collection.shortDescription ?? ""
                    draft.description = collection.description ?? ""; draft.collectionType = collection.collectionType ?? "regular"
                    draft.visibility = collection.visibility ?? "public"; draft.ranked = collection.ranked ?? false
                    draft.collaborative = collection.collaborative ?? false; draft.bannerUrl = collection.bannerUrl ?? ""
                    draft.sourceUrl = collection.sourceUrl ?? ""; tags = (collection.tags ?? []).joined(separator: ", ")
                }
            }
    }
    private func save() async {
        guard !busy, let userID = store.user?.id else { return }
        busy = true; error = nil
        defer { busy = false }
        draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.tags = tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        do {
            let value = try await APIClient.shared.saveCollection(id: collection?.id, draft: draft)
            guard userID == store.user?.id else { dismiss(); return }
            onSave(value); dismiss()
        } catch { self.error = "Could not confirm the save. Your draft is kept here; check your collections before submitting again. \(error.localizedDescription)" }
    }
}

struct CollectionTitlePicker: View {
    let collection: TrackCollection
    let onAdd: () -> Void
    var suggesting = false
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accountTheme) private var theme
    @State private var query = ""
    @State private var note = ""
    @State private var kind = "anime"
    @State private var results: [Media] = []
    @State private var added = Set<Int>()
    @State private var searching = false
    @State private var busyID: Int?
    @State private var error: String?
    private var key: String { "\(kind):\(query):\(store.user?.id ?? -1)" }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 16) {
                    Picker("Media type", selection: $kind) { Text("Anime").tag("anime"); Text("Manga & novels").tag("manga") }.pickerStyle(.segmented)
                    TextField(suggesting ? "Search titles to suggest" : "Search titles to add", text: $query).textFieldStyle(.roundedBorder)
                    if suggesting { TextField("Why does this title belong? (optional)", text: $note, axis: .vertical).lineLimit(2...5).textFieldStyle(.roundedBorder) }
                    if searching { AsunaLoadingView(title: "Searching titles…", accent: theme.accent, compact: true) }
                    if let error { Text(error).foregroundStyle(.red) }
                    ForEach(results) { media in
                        HStack(spacing: 12) {
                            Poster(media: media).frame(width: 46, height: 66).clipShape(.rect(cornerRadius: 8))
                            Text(media.displayTitle).font(.subheadline.bold()).frame(maxWidth: .infinity, alignment: .leading)
                            let exists = added.contains(media.id) || collection.items?.contains(where: { $0.media.id == media.id }) == true
                            Button(exists ? "Added" : busyID == media.id ? "Saving…" : suggesting ? "Suggest" : "Add") { Task { await add(media) } }
                                .buttonStyle(.glass).disabled(exists || busyID != nil || searching)
                        }
                    }
                    if !searching && results.isEmpty { ContentUnavailableView(query.isEmpty ? "Find titles for this collection" : "No matching titles", systemImage: "magnifyingglass") }
                }.padding(20)
            }.asunaSurface().navigationTitle(suggesting ? "Suggest a title" : "Add titles")
                .toolbar { Button("Done") { dismiss() }.disabled(busyID != nil) }
                .task(id: key) { await search() }
        }.onChange(of: store.user?.id) { _, _ in dismiss() }
        #if os(macOS)
        .frame(minWidth: 500, idealWidth: 620, minHeight: 500)
        #endif
    }
    private func search() async {
        let scope = key
        results = []; error = nil
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { searching = false; return }
        searching = true
        defer { if scope == key { searching = false } }
        do {
            try await Task.sleep(for: .milliseconds(300)); try Task.checkCancellation()
            let page: MediaPage = try await APIClient.shared.request("api/search", query: ["type": kind, "q": query, "limit": "18"])
            try Task.checkCancellation(); guard scope == key else { return }; results = page.items
        } catch is CancellationError {} catch { if scope == key && !Task.isCancelled { self.error = error.localizedDescription } }
    }
    private func add(_ media: Media) async {
        guard busyID == nil, let userID = store.user?.id else { return }
        busyID = media.id; error = nil
        defer { busyID = nil }
        do {
            if suggesting { try await APIClient.shared.updateCollection(id: collection.id, operation: .suggest(mediaID: media.id, note: note)) }
            else { try await APIClient.shared.addCollectionTitle(id: collection.id, mediaID: media.id) }
            guard userID == store.user?.id else { dismiss(); return }
            added.insert(media.id); onAdd()
        } catch { self.error = "Could not confirm this addition. Refresh the collection before retrying. \(error.localizedDescription)" }
    }
}
