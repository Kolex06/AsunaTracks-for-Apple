import SwiftUI
import MapKit
import AVKit

struct NativeUserMapView: View {
    @State private var search = ""
    var body: some View {
        NativeAPIContent(path: "api/users/map") { (page: NativeMapPage) in
            Text("The AsunaTracks community").font(.largeTitle.bold())
            Text("Approximate locations shared by members. Private profiles stay anonymous.").foregroundStyle(.secondary)
            if page.viewerCanIdentify != true { Text("Public profiles unlock after your account is at least \(page.minimumAccountAgeDays ?? 7) days old.").font(.caption).foregroundStyle(.secondary) }
            let people = page.items.filter { person in
                let location = person.mapLocation
                return location?.lat != nil && location?.lng != nil && (search.isEmpty || (location?.label ?? "").localizedCaseInsensitiveContains(search) || (location?.country ?? "").localizedCaseInsensitiveContains(search) || person.canViewProfile == true && (person.username ?? "").localizedCaseInsensitiveContains(search))
            }
            Map {
                ForEach(people) { person in
                    if let location = person.mapLocation, let lat = location.lat, let lng = location.lng, lat.isFinite, lng.isFinite, abs(lat) <= 90, abs(lng) <= 180 {
                        Annotation(person.markerLabel ?? location.label ?? "AsunaTracks member", coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng)) {
                            if person.canViewProfile == true, person.mapAnonymous != true, let username = person.username {
                                NavigationLink { UserProfileView(username: username) } label: { Image(systemName: "person.crop.circle.fill").font(.title).foregroundStyle(.tint).padding(5).background(.regularMaterial, in: Circle()) }
                            } else { Image(systemName: "person.crop.circle.fill").font(.title2).foregroundStyle(.secondary).padding(5).background(.regularMaterial, in: Circle()) }
                        }
                    }
                }
            }.mapControls { MapCompass(); MapScaleView(); MapPitchToggle() }.frame(height: 420).clipShape(.rect(cornerRadius: 22))
            ForEach(people) { person in
                HStack {
                    if person.canViewProfile == true, person.mapAnonymous != true, let username = person.username { NavigationLink(person.displayName ?? username) { UserProfileView(username: username) } }
                    else { Text("AsunaTracks member") }
                    Spacer(); Text(person.mapLocation?.label ?? person.mapLocation?.country ?? "Shared location").font(.caption).foregroundStyle(.secondary)
                }.padding(.vertical, 6)
            }
        }.navigationTitle("Community map").searchable(text: $search, prompt: "Countries or public profiles")
    }
}

struct NativeAMVsView: View {
    @State private var search = ""
    @State private var filter = "all"
    @State private var revision = 0
    var body: some View {
        NativeAPIContent(path: "api/amvs/media", revision: revision) { (page: NativeAMVPage) in
            Text("AMVs & edits").font(.largeTitle.bold())
            Picker("Show", selection: $filter) { Text("All").tag("all"); Text("Liked").tag("liked"); Text("Saved").tag("saved") }.pickerStyle(.segmented)
            let items = page.items.filter { item in (filter == "all" || filter == "liked" && item.liked == true || filter == "saved" && item.saved == true) && (search.isEmpty || item.displayTitle.localizedCaseInsensitiveContains(search) || (item.tags ?? []).joined(separator: " ").localizedCaseInsensitiveContains(search)) }
            if items.isEmpty { ContentUnavailableView("No AMVs match", systemImage: "film") }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), alignment: .top)], spacing: 18) {
                ForEach(items, id: \.url) { item in
                    NavigationLink { NativeAMVDetailView(initial: item) { revision += 1 } } label: {
                        VStack(alignment: .leading, spacing: 14) {
                            ZStack { LinearGradient(colors: [.cyan.opacity(0.25), .purple.opacity(0.25)], startPoint: .topLeading, endPoint: .bottomTrailing); Image(systemName: "play.circle.fill").font(.system(size: 44)).foregroundStyle(.white) }.frame(height: 130).clipShape(.rect(cornerRadius: 16))
                            Text(item.displayTitle).font(.headline).foregroundStyle(.primary).lineLimit(2)
                            Text(item.folder ?? "Community video").font(.caption).foregroundStyle(.secondary)
                            HStack { Label("\(item.likeCount ?? 0)", systemImage: "heart"); Label("\(item.commentCount ?? 0)", systemImage: "bubble.right") }.font(.caption).foregroundStyle(.secondary)
                        }.padding(16).background(.tint.opacity(0.05), in: .rect(cornerRadius: 20))
                    }.buttonStyle(.plain)
                }
            }
        }.navigationTitle("AMVs").searchable(text: $search, prompt: "Find an AMV or tag")
    }
}

private struct NativeAMVDetailView: View {
    let initial: NativeAMV
    var onChange: () -> Void = {}
    @Environment(AppStore.self) private var store
    @Environment(\.accountTheme) private var theme
    @State private var player: AVPlayer?
    @State private var revision = 0
    @State private var busy = false
    @State private var draft = ""
    @State private var replying: CommunityComment?
    @State private var error: String?
    @State private var liked: Bool?
    @State private var saved: Bool?
    @State private var likes: Int?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let url = initial.safeURL {
                    if url.pathExtension.lowercased() == "webm" { RichProfileBio(text: "webm(\(url.absoluteString))") }
                    else { NativeAMVPlayer(player: player).frame(height: 280).clipShape(.rect(cornerRadius: 18)).onAppear { if player == nil { player = AVPlayer(url: url) } } }
                }
                Text(initial.displayTitle).font(.title.bold())
                if let owner = initial.owner { NavigationLink { UserProfileView(username: owner.username) } label: { HStack { ProfileAvatar(user: owner, size: 32); Text(owner.displayName ?? owner.username) } }.buttonStyle(.plain) }
                HStack {
                    if let id = initial.id, store.user != nil {
                        Button { Task { await react(id, like: true) } } label: { Label("\(likes ?? initial.likeCount ?? 0)", systemImage: (liked ?? initial.liked ?? false) ? "heart.fill" : "heart") }
                        Button { Task { await react(id, like: false) } } label: { Label((saved ?? initial.saved ?? false) ? "Saved" : "Save", systemImage: (saved ?? initial.saved ?? false) ? "bookmark.fill" : "bookmark") }
                    }
                    if let url = initial.safeURL { ShareLink(item: url) }
                }.buttonStyle(.glass).disabled(busy)
                if let error { Text(error).foregroundStyle(.red) }
                if let id = initial.id { comments(id) }
            }.padding(20).frame(maxWidth: 1000).frame(maxWidth: .infinity)
        }.asunaSurface().navigationTitle("AMV")
            .onDisappear { player?.pause(); player = nil }
            .onChange(of: store.user?.id) { _, _ in player?.pause(); draft = ""; replying = nil; liked = nil; saved = nil; likes = nil; error = nil }
    }
    private func comments(_ id: Int) -> some View {
        NativeAPIContent(path: "api/amvs/\(id)/comments", revision: revision, embedded: true) { (page: NativeAMVComments) in
            Text("Discussion").font(.title2.bold())
            if store.user != nil {
                if let replying { HStack { Text("Replying to \(replying.user?.displayName ?? replying.user?.username ?? "comment")").font(.caption); Spacer(); Button("Cancel") { self.replying = nil } } }
                TextField("Write a comment…", text: $draft, axis: .vertical).lineLimit(2...6).padding(12).background(theme.accent.opacity(0.07), in: .rect(cornerRadius: 12))
                Button("Post comment", systemImage: "paperplane") { Task { await comment(id) } }.buttonStyle(.glass).disabled(busy || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            ForEach(page.comments) { comment in
                VStack(alignment: .leading, spacing: 10) {
                    HStack { ProfileAvatar(user: comment.user, size: 28); Text(comment.user?.displayName ?? comment.user?.username ?? "AsunaTracks member").font(.headline) }
                    if let parent = comment.replyTo { Text("Reply to \(parent.user?.displayName ?? parent.user?.username ?? "comment")").font(.caption).foregroundStyle(.secondary) }
                    RichProfileBio(text: comment.body ?? "")
                    if store.user != nil { Button("Reply") { replying = comment }.font(.caption).buttonStyle(.glass) }
                }.padding(14).background(theme.accent.opacity(0.04), in: .rect(cornerRadius: 14))
            }
        }
    }
    private func react(_ id: Int, like: Bool) async {
        guard !busy, let account = store.user?.id else { return }; busy = true; error = nil; defer { busy = false }
        do {
            let result = try await APIClient.shared.amvAction(id: id, liked: like ? !(liked ?? initial.liked ?? false) : nil, saved: like ? nil : !(saved ?? initial.saved ?? false))
            guard account == store.user?.id else { return }; if like { liked = result.liked ?? result.userLiked; likes = result.likeCount } else { saved = result.saved }; onChange()
        } catch { if account == store.user?.id { self.error = error.localizedDescription } }
    }
    private func comment(_ id: Int) async {
        guard !busy, let account = store.user?.id else { return }; busy = true; error = nil; defer { busy = false }
        do { try await APIClient.shared.commentOnAMV(id: id, body: draft, parentID: replying?.id); guard account == store.user?.id else { return }; draft = ""; replying = nil; revision += 1; onChange() }
        catch { if account == store.user?.id { self.error = "Could not confirm the comment. Refresh before posting again. \(error.localizedDescription)" } }
    }
}

// Keep macOS out of _AVKit_SwiftUI: its generic VideoPlayer metadata
// aborts on macOS 27.0.1. The page owns playback; this bridge owns only its view.
#if os(macOS)
private struct NativeAMVPlayer: NSViewRepresentable {
    let player: AVPlayer?
    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }
    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}
#else
private struct NativeAMVPlayer: View {
    let player: AVPlayer?
    var body: some View { VideoPlayer(player: player) }
}
#endif
