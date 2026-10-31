import SwiftUI

enum MediaDetailTab: String, CaseIterable, Identifiable {
    case overview = "Overview", episodes = "Episodes", characters = "Characters", related = "Related", artwork = "Artwork", reviews = "Reviews"
    var id: String { rawValue }
    var icon: String {
        switch self { case .overview: "text.alignleft"; case .episodes: "play.rectangle"; case .characters: "person.2"; case .related: "rectangle.stack"; case .artwork: "photo.on.rectangle"; case .reviews: "text.bubble" }
    }
}
private enum EpisodePresentation: String, CaseIterable, Identifiable {
    case grid = "Grid", numbers = "Number list", details = "Detailed list"
    var id: String { rawValue }
}
struct MediaExtrasView: View {
    let media: Media
    let section: MediaDetailTab
    @Environment(\.accountTheme) private var theme
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var episodes: [MediaEpisode] = []
    @State private var episodePages: [Int: Int] = [:]
    @State private var voting: Set<Int> = []
    @State private var voteErrors: [Int: String] = [:]
    @State private var availableWidth: CGFloat = 300
    @FocusState private var episodeSearchFocused: Bool
    @State private var characters: [AsunaCharacter] = []
    @State private var pictures: [MediaPicture] = []
    @State private var relations: [MediaRelation] = []
    @State private var reviews: [MediaReview] = []
    @State private var loading = true
    @State private var error: String?
    @State private var page = 0
    @State private var more = false
    @State private var generation = UUID()
    @State private var fetching: UUID?
    @State private var selectedPicture: MediaPicture?
    @State private var selectedEpisode: MediaEpisode?
    @State private var showReviewComposer = false
    @State private var episodeQuery = ""
    @AppStorage("episodePresentation") private var episodePresentation = EpisodePresentation.grid.rawValue
    @State private var progressError: String?
    @State private var progressBlocked = false
    private var listEntry: ListEntry? { store.entry(for: media) }
    private var filteredEpisodes: [MediaEpisode] {
        episodes.filter { episode in
            episodeQuery.isEmpty || "\(episode.number) \(episode.title ?? "")".localizedCaseInsensitiveContains(episodeQuery)
        }
    }
    private func isWatched(_ episode: MediaEpisode) -> Bool {
        if episode.watchedAt != nil { return true }
        guard let number = episode.episodeNumber, number > 0, let entry = listEntry else { return false }
        return number <= Double(max(0, entry.progress ?? 0))
    }
    private func isNext(_ episode: MediaEpisode) -> Bool {
        guard let entry = listEntry, entry.canAdvance else { return false }
        return episode.episodeNumber == Double(max(0, entry.progress ?? 0) + 1)
    }
    private var base: String { "public/api/\(media.mediaType)/\(media.id)" }
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(section.rawValue).font(.title2.bold())
                Spacer()
                if section == .reviews && store.user != nil { Button("Write a review", systemImage: "square.and.pencil") { showReviewComposer = true }.buttonStyle(.glass) }
            }
            if loading && page == 0 { AsunaLoadingView(title: "Loading \(section.rawValue.lowercased())…", accent: theme.accent).frame(maxWidth: .infinity, minHeight: 260) }
            if let error { FailureView(message: error) { Task { await load(reset: page == 0) } } }
            switch section {
            case .episodes:
                episodeControls
                if episodePresentation == EpisodePresentation.grid.rawValue {
                    LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible(), alignment: .top)] : [GridItem(.adaptive(minimum: 158, maximum: 280), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                        ForEach(filteredEpisodes) { episode in episodeGridCard(episode) }
                    }
                } else if episodePresentation == EpisodePresentation.numbers.rawValue {
                    Text("Tap a number for episode details and votes.").font(.caption).foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 76 : 50, maximum: 90), spacing: 8)], alignment: .leading, spacing: 8) {
                        ForEach(filteredEpisodes) { episode in numberedEpisodeTile(episode) }
                    }
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredEpisodes) { episode in episodeRow(episode) }
                    }
                }
                if !episodes.isEmpty && filteredEpisodes.isEmpty {
                    Text("No episodes match your search.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if more && error == nil {
                    AsunaLoadingView(title: "Loading more episodes…", accent: theme.accent).frame(maxWidth: .infinity)
                        .onAppear { Task { await load(reset: false) } }
                }
            case .characters: CharacterGrid(items: characters)
            case .artwork:
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 230), spacing: 16)], spacing: 16) {
                    ForEach(pictures) { picture in
                        Button { selectedPicture = picture } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                AsunaArtwork(path: picture.thumbnailUrl ?? picture.imageUrl, accent: theme.accent).frame(height: 200).clipShape(.rect(cornerRadius: 14))
                                Text((picture.pictureType ?? "Artwork").capitalized).font(.caption.bold()).foregroundStyle(.primary)
                            }
                        }.buttonStyle(.plain).appCardInteraction().accessibilityLabel("Open \(picture.pictureType ?? "artwork")")
                    }
                }
            case .related:
                ForEach(Array(relations.enumerated()), id: \.offset) { _, relation in
                    Text(relation.relation).font(.headline).foregroundStyle(theme.accent)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145, maximum: 220), spacing: 16)], spacing: 16) {
                        ForEach(relation.entries, id: \.identity) { title in relatedCard(title) }
                    }
                }
            case .reviews:
                ForEach(reviews) { review in reviewCard(review) }
            case .overview: EmptyView()
            }
            if !loading && error == nil && empty {
                ContentUnavailableView(section == .reviews ? "No reviews yet" : "Nothing added yet", systemImage: section.icon,
                    description: Text(section == .reviews ? "Share what you thought of this story." : "AsunaTracks does not have \(section.rawValue.lowercased()) for this title yet."))
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
        .task(id: "\(media.identity):\(section.rawValue):\(store.user?.id ?? -1)") { generation = UUID(); page = 0; more = false; episodes = []; episodePages = [:]; voting = []; voteErrors = [:]; episodeQuery = ""; selectedEpisode = nil; progressBlocked = false; progressError = nil; await load(reset: true) }
        .sheet(item: $selectedEpisode) { episode in
            NavigationStack {
                ScrollView { episodeRow(episodes.first { $0.id == episode.id } ?? episode).padding(20) }
                    .asunaSurface().navigationTitle("Episode \(episode.number)")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { selectedEpisode = nil } } }
            }.frame(minWidth: 300, minHeight: 330)
        }
        .sheet(item: $selectedPicture) { picture in
            ArtworkViewer(path: picture.imageUrl ?? picture.thumbnailUrl, title: (picture.pictureType ?? "Artwork").capitalized, fallbackPaths: [picture.thumbnailUrl].compactMap { $0 })
        }
        .sheet(isPresented: $showReviewComposer, onDismiss: { Task { if section == .reviews { await load(reset: true) } } }) {
            NavigationStack { MediaReviewComposer(media: media) }.environment(store).frame(minWidth: 300, minHeight: 400)
        }
    }
    private var empty: Bool {
        switch section { case .episodes: episodes.isEmpty; case .characters: characters.isEmpty; case .artwork: pictures.isEmpty; case .related: relations.isEmpty; case .reviews: reviews.isEmpty; case .overview: false }
    }
    private var episodeControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let entry = listEntry {
                HStack {
                    Label("\(max(0, entry.progress ?? 0))\(media.total > 0 ? " / \(media.total)" : "") watched", systemImage: "checkmark.circle.fill")
                        .font(.subheadline.bold()).foregroundStyle(theme.accent)
                    Spacer()
                    Text("\(episodes.count) loaded").font(.caption).foregroundStyle(.secondary)
                }
                if media.total > 0 { ProgressView(value: min(1, max(0, Double(entry.progress ?? 0) / Double(media.total)))).tint(theme.accent) }
            }
            if availableWidth < 500 || typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 10) { episodeSearch; episodePresentationPicker }
            } else {
                HStack(spacing: 12) { episodeSearch; episodePresentationPicker }
            }
            if let progressError {
                Text(progressError).font(.caption).foregroundStyle(.secondary)
                Button("Refresh progress") {
                    Task {
                        do { try await store.refreshList(); self.progressError = nil; progressBlocked = false }
                        catch { self.progressError = error.localizedDescription }
                    }
                }.buttonStyle(.glass).disabled(store.loadingList)
            }
        }
    }
    private var episodeSearch: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Find episode or title", text: $episodeQuery).textFieldStyle(.plain)
                .focused($episodeSearchFocused).submitLabel(.search).onSubmit { episodeSearchFocused = false }
                .accessibilityLabel("Search episodes by number or title")
            if !episodeQuery.isEmpty {
                Button { episodeQuery = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Clear episode search")
            }
        }.padding(12).background(theme.accent.opacity(0.06), in: .rect(cornerRadius: 12))
    }
    @ViewBuilder private var episodePresentationPicker: some View {
        if typeSize.isAccessibilitySize || availableWidth < 500 {
            Picker("Episode layout", selection: $episodePresentation) {
                ForEach(EpisodePresentation.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }.pickerStyle(.menu)
        } else {
            Picker("Episode layout", selection: $episodePresentation) {
                ForEach(EpisodePresentation.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }.pickerStyle(.segmented).labelsHidden().frame(width: 310)
        }
    }
    private func numberedEpisodeTile(_ episode: MediaEpisode) -> some View {
        let watched = isWatched(episode), next = isNext(episode)
        let tint = watched ? StatusStyle.color("completed") : theme.accent
        return Button { selectedEpisode = episode } label: {
            HStack(spacing: 3) {
                Text(episode.number).font(.headline).monospacedDigit()
                if watched { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
            }.frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(watched || next ? tint : .primary)
                .background(tint.opacity(watched ? 0.17 : next ? 0.13 : 0.04), in: .rect(cornerRadius: 12))
                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(tint.opacity(next ? 0.7 : watched ? 0.3 : 0.12), lineWidth: next ? 2 : 1) }
        }.buttonStyle(.plain)
            .accessibilityLabel("Episode \(episode.number), \(episode.title ?? ""), \(watched ? "watched" : next ? "up next" : "not logged")")
            .accessibilityHint("Opens episode details and voting")
            .help(episode.title ?? "Episode \(episode.number)")
    }
    private func episodeArtwork(_ episode: MediaEpisode) -> some View {
        Group {
            if let image = episode.imageUrl ?? episode.coverImageUrl, !image.isEmpty {
                AsunaArtwork(path: image, accent: theme.accent)
            } else {
                ZStack {
                    theme.accent.opacity(0.10)
                    Text(episode.number).font(.title2.bold()).monospacedDigit().foregroundStyle(theme.accent)
                }.accessibilityHidden(true)
            }
        }
    }
    private func episodeGridCard(_ episode: MediaEpisode) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            episodeArtwork(episode).aspectRatio(16.0 / 9, contentMode: .fit).clipped()
                .clipShape(.rect(cornerRadius: 10))
                .enlargeArtwork(path: episode.imageUrl ?? episode.coverImageUrl, title: "\(media.displayTitle) · Episode \(episode.number)", fallbackPaths: [episode.coverImageUrl].compactMap { $0 })
            HStack {
                Text("Episode \(episode.number)").font(.caption.bold()).foregroundStyle(theme.accent)
                Spacer(minLength: 0)
                if isWatched(episode) { Image(systemName: "checkmark.circle.fill").foregroundStyle(StatusStyle.color("completed")).accessibilityLabel("Watched") }
            }
            Text(episode.title ?? "Episode \(episode.number)").font(.subheadline.weight(.semibold))
                .lineLimit(2, reservesSpace: true).frame(maxWidth: .infinity, alignment: .topLeading)
            if isNext(episode) { Text("Up next").font(.caption.bold()).foregroundStyle(theme.accent) }
            if episode.filler == true || episode.recap == true { Text(episode.filler == true ? "Filler" : "Recap").font(.caption2).foregroundStyle(.secondary) }
            episodeVoteControls(episode, compact: true)
            episodeProgressAction(episode)
        }.padding(10).frame(maxWidth: .infinity, alignment: .topLeading)
            .background(theme.accent.opacity(isNext(episode) ? 0.09 : 0.04), in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(theme.accent.opacity(isNext(episode) ? 0.4 : 0.10)) }
    }
    private func episodeRow(_ episode: MediaEpisode) -> some View {
        let watched = isWatched(episode)
        let next = isNext(episode)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                episodeArtwork(episode)
                    .frame(width: typeSize.isAccessibilitySize ? 64 : 120, height: typeSize.isAccessibilitySize ? 48 : 80)
                    .clipShape(.rect(cornerRadius: 10))
                    .enlargeArtwork(path: episode.imageUrl ?? episode.coverImageUrl, title: "\(media.displayTitle) · Episode \(episode.number)", fallbackPaths: [episode.coverImageUrl].compactMap { $0 })
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("Episode \(episode.number)").foregroundStyle(theme.accent)
                        if next { Text("Up next").foregroundStyle(theme.accent) }
                        Spacer(minLength: 0)
                        if watched { Image(systemName: "checkmark.circle.fill").foregroundStyle(StatusStyle.color("completed")).accessibilityLabel("Watched") }
                    }.font(.caption.bold())
                    if let title = episode.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(title).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? nil : 3).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 8) {
                        if let aired = episode.aired { Text(aired.prefix(10)) }
                        if episode.filler == true { Text("Filler").foregroundStyle(.orange) }
                        if episode.recap == true { Text("Recap").foregroundStyle(.secondary) }
                    }.font(.caption2).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            episodeVoteControls(episode)
            episodeProgressAction(episode)
        }.padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.accent.opacity(next ? 0.09 : 0.04), in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(theme.accent.opacity(next ? 0.4 : 0.10)) }
    }
    @ViewBuilder private func episodeProgressAction(_ episode: MediaEpisode) -> some View {
        if isNext(episode), let entry = listEntry {
                Button { Task { await logNextEpisode(entry) } } label: {
                    Group {
                        if store.busyIDs.contains(entry.id) { AsunaLoadingView(title: "Saving…", accent: theme.accent, compact: true) }
                        else { Label("Mark episode \(episode.number) watched", systemImage: "checkmark") }
                    }.font(.caption.bold()).frame(maxWidth: .infinity, minHeight: 30)
                }.buttonStyle(.glass).disabled(store.busyIDs.contains(entry.id) || progressBlocked)
            }
    }
    private func episodeVoteControls(_ episode: MediaEpisode, compact: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                voteButton(episode, direction: -1)
                VStack(spacing: 1) {
                    Text("\(episode.votes?.score ?? 0)").font(.caption.bold())
                    if !compact { Text("−\(episode.votes?.down ?? 0) / +\(episode.votes?.up ?? 0)").font(.caption2).foregroundStyle(.secondary) }
                }.monospacedDigit().frame(minWidth: compact ? 24 : 54)
                voteButton(episode, direction: 1)
                Spacer(minLength: 0)
                if store.user == nil && !compact { Text("Sign in to vote").font(.caption2).foregroundStyle(.secondary) }
            }
            if let message = voteErrors[episode.id] {
                Text(message).font(.caption).foregroundStyle(.secondary)
                Button("Refresh votes") { Task { await changeVote(episode, direction: nil) } }
                    .font(.caption).disabled(voting.contains(episode.id))
            }
        }
    }
    private func voteButton(_ episode: MediaEpisode, direction: Int) -> some View {
        let selected = episode.votes?.userVote == direction
        let label = direction == 1 ? "Upvote" : "Downvote"
        return Button { Task { await changeVote(episode, direction: direction) } } label: {
            Image(systemName: direction == 1 ? "hand.thumbsup" + (selected ? ".fill" : "") : "hand.thumbsdown" + (selected ? ".fill" : ""))
                .foregroundStyle(selected ? theme.accent : .secondary)
                .frame(minWidth: 44, minHeight: 44)
                .background(selected ? theme.accent.opacity(0.14) : .clear, in: .capsule)
        }.buttonStyle(.plain)
            .disabled(store.user == nil || voting.contains(episode.id) || voteErrors[episode.id] != nil)
            .accessibilityLabel("\(selected ? "Clear" : label) vote for episode \(episode.number)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            .help(selected ? "Clear your vote" : label)
    }
    private func changeVote(_ episode: MediaEpisode, direction: Int?) async {
        guard let account = store.user?.id, let number = episode.episodeNumber,
              let episodePage = episodePages[episode.id], !voting.contains(episode.id) else { return }
        let token = generation
        voting.insert(episode.id)
        defer { if generation == token { voting.remove(episode.id) } }
        do {
            if let direction {
                try await APIClient.shared.voteEpisode(mediaID: media.id, episode: number,
                    vote: episode.votes?.toggling(direction) ?? direction)
            }
            guard generation == token, store.user?.id == account else { return }
            let refreshed = try await APIClient.shared.episodePage(mediaID: media.id, page: episodePage)
            guard generation == token, store.user?.id == account else { return }
            for item in refreshed.items {
                if let index = episodes.firstIndex(where: { $0.id == item.id }) { episodes[index].votes = item.votes }
            }
            voteErrors[episode.id] = nil
        } catch {
            guard generation == token, store.user?.id == account else { return }
            voteErrors[episode.id] = error.localizedDescription
        }
    }
    private func logNextEpisode(_ entry: ListEntry) async {
        guard let accountID = store.user?.id, !store.busyIDs.contains(entry.id), !progressBlocked else { return }
        store.busyIDs.insert(entry.id)
        defer { store.busyIDs.remove(entry.id) }
        do {
            let result = try await ContinueProgressClient().advance(entry, accountID: accountID, accountStillCurrent: { store.user?.id == accountID })
            guard store.user?.id == accountID else { return }
            await store.applyList(result.list, accountID: accountID)
            progressError = nil
        } catch {
            guard store.user?.id == accountID else { return }
            progressError = error.localizedDescription; progressBlocked = true
        }
    }
    @ViewBuilder private func relatedCard(_ title: RelatedTitle) -> some View {
        if let opened = localRoute(title) {
            NavigationLink { OpenedMediaView(route: opened) } label: { relatedLabel(title) }.buttonStyle(.plain)
        } else if let raw = title.url, let url = ProfileBio.safeURL(raw) {
            Link(destination: url) { relatedLabel(title) }.buttonStyle(.plain)
        } else { relatedLabel(title) }
    }
    private func localRoute(_ title: RelatedTitle) -> OpenedMedia? {
        guard let route = title.route, let url = URL(string: route, relativeTo: APIClient.origin), url.host == APIClient.origin.host else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 3, parts[0] == "media", ["anime", "manga"].contains(parts[1]), let id = Int(parts[2]), id > 0,
              let deepLink = URL(string: "asunatracks://media/\(parts[1])/\(id)") else { return nil }
        return OpenedMedia(url: deepLink)
    }
    private func relatedLabel(_ title: RelatedTitle) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            AsunaArtwork(path: title.imageUrl, accent: theme.accent).frame(height: 190).clipShape(.rect(cornerRadius: 14))
            Text(title.displayTitle).font(.subheadline.bold()).lineLimit(2).frame(minHeight: 36, alignment: .topLeading).foregroundStyle(.primary)
            Text((title.mediaType ?? title.type ?? "Related").capitalized).font(.caption).foregroundStyle(.secondary)
        }.padding(12).background(theme.accent.opacity(0.05), in: .rect(cornerRadius: 18)).appCardInteraction()
    }
    private func reviewCard(_ review: MediaReview) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let user = review.user {
                NavigationLink { UserProfileView(username: user.username) } label: {
                    HStack { ProfileAvatar(user: user, size: 36); Text(user.displayName ?? user.username).font(.headline); Spacer(); Text(review.createdAt.map { String($0.prefix(10)) } ?? "").font(.caption).foregroundStyle(.secondary) }
                }.buttonStyle(.plain)
            }
            if let body = review.body { RichProfileBio(text: body) }
            if let votes = review.votes { Label("\(votes.score ?? 0) community votes", systemImage: "hand.thumbsup").font(.caption).foregroundStyle(.secondary) }
        }.padding(18).background(theme.accent.opacity(0.06), in: .rect(cornerRadius: 18))
    }
    private func load(reset: Bool) async {
        let token = generation; let selected = section
        guard fetching != token else { return }
        fetching = token; loading = true; error = nil
        defer { if fetching == token { fetching = nil }; if generation == token { loading = false } }
        do {
            let next = reset ? 1 : page + 1
            switch selected {
            case .episodes:
                let response = try await APIClient.shared.episodePage(mediaID: media.id, page: next)
                try Task.checkCancellation(); guard generation == token else { return }
                if reset { episodes = [] }
                episodes += response.items.filter { item in !episodes.contains { $0.id == item.id } }
                for item in response.items { episodePages[item.id] = next }
                more = response.hasMore
            case .characters:
                let response: CharacterPage = try await APIClient.shared.request(base + "/characters")
                try Task.checkCancellation(); guard generation == token else { return }; characters = response.items
            case .artwork:
                let response: PicturePage = try await APIClient.shared.request(base + "/pictures")
                try Task.checkCancellation(); guard generation == token else { return }; pictures = response.items
            case .related:
                let response: RelationPage = try await APIClient.shared.request(base + "/relations")
                try Task.checkCancellation(); guard generation == token else { return }; relations = response.items
            case .reviews:
                let response: ReviewPage = try await APIClient.shared.request(base + "/reviews", query: ["limit": "50"])
                try Task.checkCancellation(); guard generation == token else { return }; reviews = response.items
            case .overview: break
            }
            page = next
        } catch is CancellationError {} catch { if generation == token { self.error = error.localizedDescription } }
    }
}

private struct MediaReviewComposer: View {
    let media: Media
    @State private var bodyText = ""
    @State private var saving = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            Section(media.displayTitle) { TextEditor(text: $bodyText).frame(minHeight: 180).accessibilityLabel("Your review"); Text("\(bodyText.count) / 4000").font(.caption).foregroundStyle(.secondary) }
            if let error { Section { Text(error).foregroundStyle(.red) } }
        }.asunaSurface().navigationTitle("Write a review")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(saving) }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await publish() } } label: {
                        if saving { AsunaLoadingView(title: "Publishing review…", compact: true) } else { Text("Publish") }
                    }.disabled(saving || bodyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || bodyText.count > 4000)
                }
            }.interactiveDismissDisabled(saving)
    }
    private func publish() async {
        saving = true; error = nil; defer { saving = false }
        do {
            let _: MutationAcknowledgement = try await APIClient.shared.request("api/media/\(media.mediaType)/\(media.id)/reviews", method: "POST", body: JSONSerialization.data(withJSONObject: ["body": bodyText]))
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
