import SwiftUI

struct SignedInPage<Content: View>: View {
    @Environment(AppStore.self) private var store
    @ViewBuilder let content: () -> Content
    var body: some View {
        if let user = store.user { content().id(user.id) }
        else { ContentUnavailableView { Label("Sign in to continue", systemImage: "person.crop.circle") } description: { Text("Use your AsunaTracks account to access this section.") } actions: { NavigationLink("Sign in") { AccountView() }.buttonStyle(.glassProminent) }.asunaSurface() }
    }
}

struct NativeMessagesView: View {
    @State private var query = ""
    var body: some View {
        SignedInPage {
            Group {
                if query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 {
                    NativeAPIContent(path: "api/messages/users", query: ["q": query]) { (page: PublicUserPage) in
                        ForEach(page.items) { user in
                            NavigationLink { NativeMessageThreadView(username: user.username) } label: { person(user) }.buttonStyle(.plain)
                        }
                        if page.items.isEmpty { ContentUnavailableView.search(text: query) }
                    }.id(query)
                } else {
                    NativeAPIContent(path: "api/messages", query: ["limit": "100"]) { (page: MessageThreadsPage) in
                        Text("Your conversations").font(.title.bold())
                        if page.items.isEmpty { ContentUnavailableView("No conversations yet", systemImage: "bubble.left.and.bubble.right", description: Text("Search for a username to start a conversation.")) }
                        ForEach(page.items, id: \.identity) { thread in
                            NavigationLink { NativeMessageThreadView(username: thread.otherUser.username) } label: {
                                HStack(spacing: 12) {
                                    ProfileAvatar(user: thread.otherUser, size: 44)
                                    VStack(alignment: .leading, spacing: 6) {
                                        Text(thread.otherUser.displayName ?? thread.otherUser.username).font(.headline).foregroundStyle(.primary)
                                        Text(thread.deletedAt != nil ? "Message deleted" : thread.body ?? "Open conversation").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                    Spacer()
                                    if let unread = thread.unreadCount, unread > 0 { Text("\(unread)").font(.caption.bold()).padding(8).background(.tint, in: Circle()).foregroundStyle(.white) }
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                }.padding(16).background(.tint.opacity(0.05), in: .rect(cornerRadius: 18))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }.navigationTitle("Messages").searchable(text: $query, prompt: "Find a user to message")
    }
    private func person(_ user: User) -> some View {
        HStack { ProfileAvatar(user: user, size: 38); VStack(alignment: .leading) { Text(user.displayName ?? user.username).font(.headline); Text("@\(user.username)").font(.caption).foregroundStyle(.secondary) }; Spacer(); Image(systemName: "bubble.left") }.padding(14)
    }
}

struct NativeMessageThreadView: View {
    let username: String
    @Environment(AppStore.self) private var store
    @Environment(\.accountTheme) private var theme
    @Environment(\.scenePhase) private var scenePhase
    @State private var revision = 0
    @State private var draft = ""
    @State private var editing: DirectMessage?
    @State private var deleting: DirectMessage?
    @State private var sending = false
    @State private var error: String?
    var body: some View {
        SignedInPage {
            NativeAPIContent(path: "api/messages/\(username)", query: ["limit": "80"], revision: revision) { (page: DirectMessagePage) in
                if let user = page.user { NavigationLink { UserProfileView(username: user.username) } label: { HStack { ProfileAvatar(user: user, size: 36); Text(user.displayName ?? user.username).font(.headline) } }.buttonStyle(.plain) }
                if page.items.isEmpty { Text("Start your conversation with @\(username).").foregroundStyle(.secondary) }
                ForEach(page.items) { message in
                    HStack {
                        if message.isMine == true { Spacer(minLength: 32) }
                        VStack(alignment: .leading, spacing: 8) {
                            if message.deletedAt != nil { Text("Message deleted").italic().foregroundStyle(.secondary) }
                            else { RichProfileBio(text: message.body ?? "") }
                            HStack {
                                Text(message.createdAt.map { String($0.prefix(16)).replacingOccurrences(of: "T", with: " ") } ?? "").font(.caption2).foregroundStyle(.secondary)
                                if message.editedAt != nil { Text("Edited").font(.caption2).foregroundStyle(.secondary) }
                                if message.isMine == true && message.deletedAt == nil {
                                    Menu("Message actions", systemImage: "ellipsis") {
                                        Button("Edit") { editing = message; draft = message.body ?? "" }
                                        Button("Delete", role: .destructive) { deleting = message }
                                    }.menuStyle(.borderlessButton)
                                }
                            }
                        }.padding(14).background(theme.accent.opacity(message.isMine == true ? 0.13 : 0.05), in: .rect(cornerRadius: 18))
                        if message.isMine != true { Spacer(minLength: 32) }
                    }
                }
            }
        }.navigationTitle("@\(username)")
            .safeAreaInset(edge: .bottom) { if store.user != nil { composer } }
            .task(id: scenePhase) {
                guard scenePhase == .active else { return }
                while !Task.isCancelled { do { try await Task.sleep(for: .seconds(15)); try Task.checkCancellation(); revision += 1 } catch { return } }
            }
            .confirmationDialog("Delete this message?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
                if let message = deleting { Button("Delete message", role: .destructive) { deleting = nil; Task { await remove(message) } } }
            }
            .onChange(of: store.user?.id) { _, _ in draft = ""; editing = nil; error = nil; deleting = nil }
    }
    private var composer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if editing != nil { HStack { Text("Editing message").font(.caption); Spacer(); Button("Cancel edit") { editing = nil; draft = "" } } }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack(alignment: .bottom, spacing: 12) {
                TextField("Message @\(username)", text: $draft, axis: .vertical).lineLimit(1...6).padding(12).background(theme.accent.opacity(0.08), in: .rect(cornerRadius: 14))
                Button { Task { await send() } } label: { Label(sending ? "Sending…" : editing == nil ? "Send" : "Save", systemImage: "paperplane.fill") }.buttonStyle(.glassProminent).disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.count > 600)
            }
            Text("\(draft.count) / 600").font(.caption2).foregroundStyle(draft.count > 600 ? .red : .secondary)
        }.padding(16).background(.regularMaterial)
    }
    private func send() async {
        guard !sending, let account = store.user?.id else { return }
        sending = true; error = nil
        defer { sending = false }
        do {
            try await APIClient.shared.sendDirectMessage(recipient: username, body: draft, editing: editing?.id)
            guard account == store.user?.id else { return }; draft = ""; editing = nil; revision += 1
        } catch { if account == store.user?.id { self.error = "Could not confirm delivery. Refresh the conversation before sending again. \(error.localizedDescription)" } }
    }
    private func remove(_ message: DirectMessage) async {
        guard !sending, let account = store.user?.id else { return }
        sending = true; defer { sending = false }
        do { try await APIClient.shared.deleteDirectMessage(id: message.id); guard account == store.user?.id else { return }; revision += 1 }
        catch { if account == store.user?.id { self.error = error.localizedDescription } }
    }
}

struct NativeNotificationsView: View {
    @Environment(AppStore.self) private var store
    @State private var revision = 0
    @State private var busy = false
    @State private var error: String?
    var body: some View {
        SignedInPage {
            NativeAPIContent(path: "api/notifications", query: ["limit": "100"], revision: revision) { (page: NotificationsPage) in
                Text("Notifications").font(.largeTitle.bold())
                HStack { Text("\(page.unreadCount ?? 0) unread").foregroundStyle(.secondary); Spacer(); Button("Mark all read") { Task { await read(nil) } }.disabled(busy || (page.unreadCount ?? 0) == 0) }
                if let error { Text(error).foregroundStyle(.red) }
                if page.items.isEmpty { ContentUnavailableView("You’re all caught up", systemImage: "bell") }
                ForEach(page.items) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack { if let actor = item.actor { ProfileAvatar(user: actor, size: 32) }; Text(item.title ?? "Notification").font(.headline); Spacer(); if item.readAt == nil { Circle().fill(.tint).frame(width: 8, height: 8) } }
                        if let body = item.body { Text(body).foregroundStyle(.secondary) }
                        if let date = item.createdAt { Text(date.prefix(16)).font(.caption).foregroundStyle(.secondary) }
                        HStack {
                            if let path = item.url, path.hasPrefix("/") { NavigationLink("Open") { NativeSiteDestination(path: path) } }
                            if item.readAt == nil { Button("Mark read") { Task { await read(item.id) } }.disabled(busy) }
                        }.buttonStyle(.glass)
                    }.padding(18).background(.tint.opacity(0.05), in: .rect(cornerRadius: 18))
                }
            }
        }.navigationTitle("Notifications")
    }
    private func read(_ id: Int?) async {
        guard !busy, let account = store.user?.id else { return }; busy = true; defer { busy = false }
        do { try await APIClient.shared.markNotificationsRead(id: id); guard account == store.user?.id else { return }; revision += 1 }
        catch { if account == store.user?.id { self.error = error.localizedDescription } }
    }
}
