import SwiftUI

struct CollectionToolsView: View {
    let initial: TrackCollection
    var onChange: () -> Void = {}
    @Environment(AppStore.self) private var store
    @Environment(\.accountTheme) private var theme
    @State private var collection: TrackCollection?
    @State private var suggestions: [CollectionSuggestion] = []
    @State private var loading = true
    @State private var busy = false
    @State private var error: String?
    @State private var scope: String?
    @State private var revision = UUID()
    @State private var collaborator = ""
    @State private var filter = "all"
    @State private var suggest = false
    @State private var confirmation: CollectionOperation?
    private var key: String { "\(initial.id):\(store.user?.id ?? -1)" }
    private var current: TrackCollection? { scope == key ? collection : nil }
    private var canEdit: Bool { current?.permissions?.canEdit == true }
    private var canManage: Bool { current?.permissions?.canManage == true }
    var body: some View {
        List {
            if loading { AsunaLoadingView(title: "Loading collection tools…", accent: theme.accent, compact: true) }
            if let error {
                Section { Text(error).foregroundStyle(.red); Button("Refresh collection") { Task { await load() } } }
            }
            if let current {
                Section { Text(current.title).font(.title2.bold()); Text("Suggestions stay separate until an editor approves them.").foregroundStyle(.secondary) }
                suggestionSection(current)
                collaboratorSection(current)
                if canEdit { titleSection(current) }
                commentSection(current)
            }
        }.asunaSurface().navigationTitle("Collection tools")
            .disabled(busy)
            .task(id: key) { collection = nil; suggestions = []; scope = nil; await load() }
            .refreshable { await load() }
            .sheet(isPresented: $suggest) {
                CollectionTitlePicker(collection: current ?? initial, onAdd: { Task { await load(); onChange() } }, suggesting: true)
            }
            .confirmationDialog("Remove this item?", isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }), titleVisibility: .visible) {
                if let operation = confirmation { Button("Remove", role: .destructive) { confirmation = nil; Task { await apply(operation) } } }
                Button("Cancel", role: .cancel) { confirmation = nil }
            } message: { Text("This changes the collection on AsunaTracks.") }
    }
    @ViewBuilder private func suggestionSection(_ current: TrackCollection) -> some View {
        Section("Title suggestions") {
            if store.user != nil { Button("Suggest a title", systemImage: "plus") { suggest = true } }
            Picker("Status", selection: $filter) { Text("All").tag("all"); Text("Pending").tag("pending"); Text("Approved").tag("approved"); Text("Rejected").tag("rejected") }
            let visible = suggestions.filter { filter == "all" || $0.status == filter }
            if visible.isEmpty { Text("No suggestions here yet.").foregroundStyle(.secondary) }
            ForEach(visible) { item in
                VStack(alignment: .leading, spacing: 10) {
                    if let media = item.media {
                        NavigationLink { MediaDetailView(initial: media) } label: {
                            HStack(spacing: 12) { Poster(media: media).frame(width: 42, height: 62).clipShape(.rect(cornerRadius: 8)); Text(media.displayTitle).font(.headline) }
                        }
                    }
                    Text((item.status ?? "pending").capitalized).font(.caption.bold()).foregroundStyle(theme.accent)
                    if let user = item.suggestedBy { Text("Suggested by @\(user.username)").font(.caption).foregroundStyle(.secondary) }
                    if let note = item.note, !note.isEmpty { Text(note).textSelection(.enabled) }
                    if let note = item.reviewNote, !note.isEmpty { Text("Review: \(note)").font(.subheadline).foregroundStyle(.secondary) }
                    if canEdit {
                        HStack {
                            if item.status != "approved" { Button("Approve & add") { Task { await apply(.review(id: item.id, status: "approved", note: "")) } } }
                            NavigationLink("Review") { CollectionTextEditor(title: "Review suggestion", fields: [.init(title: "Review note", value: item.reviewNote ?? "")], statuses: ["pending", "approved", "rejected"], status: item.status ?? "pending") { values, status in
                                try await APIClient.shared.updateCollection(id: initial.id, operation: .review(id: item.id, status: status, note: values[0]))
                            } onSaved: { Task { await load(); onChange() } } }
                        }.buttonStyle(.borderless)
                    }
                    if canEdit || (store.user != nil && store.user?.id == item.suggestedBy?.id) {
                        Button("Remove suggestion", role: .destructive) { confirmation = .removeSuggestion(item.id) }.buttonStyle(.borderless)
                    }
                }.padding(.vertical, 8)
            }
        }
    }
    @ViewBuilder private func collaboratorSection(_ current: TrackCollection) -> some View {
        if canManage || current.collaborators?.isEmpty == false {
            Section("Collaborators") {
                ForEach(current.collaborators ?? []) { user in
                    HStack {
                        NavigationLink { UserProfileView(username: user.username) } label: {
                            HStack { ProfileAvatar(user: user, size: 30); Text(user.displayName ?? user.username) }
                        }
                        if canManage { Button("Remove", role: .destructive) { confirmation = .collaborator(username: user.username, enabled: false) }.buttonStyle(.borderless) }
                    }
                }
                if canManage {
                    TextField("Username", text: $collaborator).autocorrectionDisabled()
                    Button("Add collaborator") { let username = collaborator.trimmingCharacters(in: .whitespacesAndNewlines); Task { await apply(.collaborator(username: username, enabled: true)); collaborator = "" } }.disabled(collaborator.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
    }
    private func titleSection(_ current: TrackCollection) -> some View {
        Section("Titles & guide notes") {
            Text("Use the arrows to change list order. Public notes appear in Guide view; editor notes stay private.").font(.caption).foregroundStyle(.secondary)
            ForEach(Array((current.items ?? []).enumerated()), id: \.element.id) { index, item in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("\(index + 1)").monospacedDigit().foregroundStyle(theme.accent)
                        Text(item.media.displayTitle).font(.headline)
                        Spacer(minLength: 8)
                        Button("Move up", systemImage: "arrow.up") { Task { await move(item.id, by: -1) } }.disabled(index == 0).labelStyle(.iconOnly)
                        Button("Move down", systemImage: "arrow.down") { Task { await move(item.id, by: 1) } }.disabled(index + 1 == current.items?.count).labelStyle(.iconOnly)
                    }.buttonStyle(.borderless)
                    NavigationLink("Edit notes") { CollectionTextEditor(title: item.media.displayTitle, fields: [.init(title: "Note heading", value: item.noteTitle ?? ""), .init(title: "Public guide note", value: item.note ?? ""), .init(title: "Private editor note", value: item.privateNote ?? "")]) { values, _ in
                        try await APIClient.shared.updateCollection(id: initial.id, operation: .note(id: item.id, title: values[0], body: values[1], privateNote: values[2]))
                    } onSaved: { Task { await load(); onChange() } } }
                    Button("Remove title", role: .destructive) { confirmation = .removeTitle(item.id) }.buttonStyle(.borderless)
                }.padding(.vertical, 8)
            }
        }
    }
    private func commentSection(_ current: TrackCollection) -> some View {
        Section("Comments") {
            ForEach(current.comments ?? []) { comment in
                VStack(alignment: .leading, spacing: 10) {
                    Text(comment.user?.displayName ?? comment.user?.username ?? "AsunaTracks user").font(.headline)
                    Text(comment.body).textSelection(.enabled)
                    if let user = store.user, user.id == comment.user?.id || ["admin", "mod"].contains(user.role ?? "") {
                        NavigationLink("Edit comment") { CollectionTextEditor(title: "Edit comment", fields: [.init(title: "Comment", value: comment.body)]) { values, _ in
                            try await APIClient.shared.updateCollection(id: initial.id, operation: .editComment(id: comment.id, body: values[0]))
                        } onSaved: { Task { await load(); onChange() } } }
                        Button("Delete comment", role: .destructive) { confirmation = .deleteComment(comment.id) }.buttonStyle(.borderless)
                    }
                }.padding(.vertical, 8)
            }
        }
    }
    private func move(_ id: Int, by offset: Int) async {
        guard var ids = current?.items?.map(\.id), let index = ids.firstIndex(of: id), ids.indices.contains(index + offset) else { return }
        ids.swapAt(index, index + offset); await apply(.reorder(ids))
    }
    private func apply(_ operation: CollectionOperation) async {
        guard !busy, store.user != nil else { return }
        let requestKey = key
        busy = true; error = nil
        defer { busy = false }
        do {
            try await APIClient.shared.updateCollection(id: initial.id, operation: operation)
            guard requestKey == key else { return }; await load(); onChange()
        } catch { if requestKey == key { self.error = "Could not confirm this change. Refresh before retrying. \(error.localizedDescription)" } }
    }
    private func load() async {
        let requestKey = key, token = UUID(); revision = token
        loading = true; error = nil
        defer { if revision == token && key == requestKey { loading = false } }
        do {
            async let detail: CollectionResponse = APIClient.shared.request("api/collections/\(initial.id)")
            async let page: CollectionSuggestionsPage = APIClient.shared.request("api/collections/\(initial.id)/suggestions")
            let (fresh, results) = try await (detail, page)
            try Task.checkCancellation(); guard revision == token, key == requestKey else { return }
            collection = fresh.collection; suggestions = results.items; scope = requestKey
        } catch is CancellationError {} catch { if revision == token && key == requestKey { self.error = error.localizedDescription } }
    }
}

private struct CollectionTextEditor: View {
    struct Field { let title: String; var value: String }
    let title: String
    @State var fields: [Field]
    var statuses: [String] = []
    @State var status = "pending"
    let save: ([String], String) async throws -> Void
    let onSaved: () -> Void
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        Form {
            if !statuses.isEmpty { Picker("Decision", selection: $status) { ForEach(statuses, id: \.self) { Text($0.capitalized).tag($0) } } }
            ForEach(fields.indices, id: \.self) { index in
                Section(fields[index].title) { TextField(fields[index].title, text: $fields[index].value, axis: .vertical).lineLimit(3...12) }
            }
            if let error { Text(error).foregroundStyle(.red) }
            Button(busy ? "Saving…" : "Save") { Task {
                guard let ownerID = store.user?.id else { return }
                busy = true; error = nil
                defer { busy = false }
                do { try await save(fields.map(\.value), status); guard store.user?.id == ownerID else { return }; onSaved(); dismiss() }
                catch { self.error = "Could not confirm the save. Refresh before retrying. \(error.localizedDescription)" }
            } }.disabled(busy || store.user == nil)
        }.navigationTitle(title).onChange(of: store.user?.id) { _, _ in dismiss() }
    }
}
