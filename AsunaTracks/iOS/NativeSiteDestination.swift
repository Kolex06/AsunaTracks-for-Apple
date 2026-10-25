import SwiftUI

/// Route links from notifications and API content back into native destinations.
struct NativeSiteDestination: View {
    let path: String
    private var components: [String] { URL(string: path, relativeTo: APIClient.origin)?.pathComponents.filter { $0 != "/" } ?? [] }
    @ViewBuilder var body: some View {
        let parts = components
        if parts.first == "media", parts.count >= 3, let url = URL(string: "asunatracks://media/\(parts[1])/\(parts[2])"), let media = OpenedMedia(url: url) { OpenedMediaView(route: media) }
        else if parts.first == "collections", parts.count >= 2, let id = Int(parts[1]) { NativeCollectionDestination(id: id) }
        else if parts.first == "u", parts.count >= 4, parts[2] == "collections", let id = Int(parts[3]) { NativeCollectionDestination(id: id) }
        else if parts.first == "u", parts.count >= 2 { UserProfileView(username: parts[1]) }
        else if parts.first == "messages", let username = URLComponents(string: path)?.queryItems?.first(where: { $0.name == "user" })?.value { NativeMessageThreadView(username: username) }
        else { SiteFeatureView(title: title, path: "/" + parts.joined(separator: "/")) }
    }
    private var title: String { components.first?.replacingOccurrences(of: "-", with: " ").capitalized ?? "AsunaTracks" }
}
private struct NativeCollectionDestination: View {
    let id: Int
    @Environment(AppStore.self) private var store
    @State private var collection: TrackCollection?
    @State private var error: String?
    @State private var revision = 0
    var body: some View {
        Group {
            if let collection { CollectionDetailView(initial: collection) }
            else if let error { FailureView(message: error) { revision += 1 } }
            else { AsunaLoadingPage(title: "Opening collection…") }
        }.task(id: "\(id):\(store.user?.id ?? -1):\(revision)") {
            let account = store.user?.id
            collection = nil; error = nil
            do { let response: CollectionResponse = try await APIClient.shared.request("api/collections/\(id)"); try Task.checkCancellation(); guard store.user?.id == account else { return }; collection = response.collection }
            catch { if !Task.isCancelled && store.user?.id == account { self.error = error.localizedDescription } }
        }
    }
}

struct NativeCatalogEditsView: View {
    @State private var search = ""
    var body: some View {
        SignedInPage {
            NativeAPIContent(path: "api/suggestions") { (page: CatalogEditsPage) in
                Text("Your catalog edits").font(.largeTitle.bold())
                let items = page.suggestions.filter { search.isEmpty || ($0.target?.label ?? "").localizedCaseInsensitiveContains(search) || ($0.status ?? "").localizedCaseInsensitiveContains(search) || ($0.note ?? "").localizedCaseInsensitiveContains(search) }
                if items.isEmpty { ContentUnavailableView("No matching edits", systemImage: "pencil") }
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 14) {
                        HStack { Text(item.target?.label ?? "Catalog edit").font(.title3.bold()); Spacer(); Text((item.status ?? "pending").capitalized).font(.caption.bold()) }
                        if let note = item.note { Text(note).foregroundStyle(.secondary) }
                        ForEach((item.fields ?? [:]).keys.sorted(), id: \.self) { field in
                            DisclosureGroup(field.replacingOccurrences(of: "_", with: " ").capitalized) {
                                diff("Original", item.target?.original?[field]?.display ?? "Not recorded")
                                diff("Current", item.target?.current?[field]?.display ?? "Not set")
                                diff("Proposed", item.fields?[field]?.display ?? "Not set")
                            }
                        }
                        if let reason = item.rejectionReason, !reason.isEmpty { Text(reason).foregroundStyle(.red) }
                    }.padding(18).background(.tint.opacity(0.05), in: .rect(cornerRadius: 18))
                }
            }
        }.navigationTitle("My Edits").searchable(text: $search, prompt: "Titles, status, or notes")
    }
    private func diff(_ title: String, _ value: String) -> some View { VStack(alignment: .leading, spacing: 8) { Text(title).font(.caption.bold()).foregroundStyle(.secondary); Text(value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }.padding(.vertical, 8) }
}

struct NativeCatalogSuggestionView: View {
    let target: CatalogSuggestionTarget
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var fields: [String: String] = [:]
    @State private var note = ""
    @State private var busy = false
    @State private var status: String?
    @State private var error: String?
    var body: some View {
        SignedInPage {
            Form {
                Section { Text(target.title).font(.headline); Text("Only changed fields are submitted for review.").font(.caption).foregroundStyle(.secondary) }
                ForEach(target.fields.keys.sorted(), id: \.self) { field in
                    Section(field.replacingOccurrences(of: "_", with: " ").capitalized) {
                        TextField(field, text: Binding(get: { fields[field] ?? "" }, set: { fields[field] = $0 }), axis: .vertical).lineLimit(field == "synopsis" || field == "about" ? 6...16 : 1...4)
                    }
                }
                Section("Note for reviewers") { TextField("Explain the correction or include a source", text: $note, axis: .vertical).lineLimit(2...6) }
                if let status { Text(status == "approved" ? "Your correction was applied." : "Your correction was submitted for review.").foregroundStyle(.green) }
                if let error { Text(error).foregroundStyle(.red) }
                Button(busy ? "Submitting…" : "Submit correction") { Task { await submit() } }.disabled(busy || status != nil || changes.isEmpty)
                NavigationLink("View my edits") { NativeCatalogEditsView() }
            }
        }.navigationTitle("Suggest a correction").onAppear { fields = target.fields }.onChange(of: store.user?.id) { _, _ in dismiss() }
    }
    private var changes: [String: String] { fields.filter { $0.value.trimmingCharacters(in: .whitespacesAndNewlines) != (target.fields[$0.key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) } }
    private func submit() async {
        guard !busy, let account = store.user?.id else { return }; busy = true; error = nil; defer { busy = false }
        do { let result = try await APIClient.shared.suggestCatalogEdit(target: target, fields: changes, note: note); guard account == store.user?.id else { return }; status = result.suggestion?.status ?? "pending" }
        catch { if account == store.user?.id { self.error = "Could not confirm submission. Check My Edits before submitting again. \(error.localizedDescription)" } }
    }
}
