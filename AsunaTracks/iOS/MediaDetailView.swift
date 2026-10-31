import SwiftUI
import WebKit

struct MediaDetailView: View {
    let initial: Media
    @Environment(\.accountTheme) private var theme
    @Environment(AppStore.self) private var store
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var detail: Media?
    @State private var error: String?
    @State private var editor: Media?
    @State private var loading = true
    @State private var tab: MediaDetailTab = .overview
    @State private var expandedStory = false
    @State private var favoriteBusy = false
    private var media: Media { detail ?? initial }
    private var tabs: [MediaDetailTab] { MediaDetailTab.allCases.filter { media.mediaType == "anime" || $0 != .episodes } }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 22) {
                HeroView(media: media)
                NextEpisodeText(media: media).frame(maxWidth: .infinity, alignment: .leading)
                scores
                if loading { AsunaLoadingView(title: "Loading title details…", accent: theme.accent).frame(maxWidth: .infinity) }
                if let error { FailureView(message: error) { Task { await loadDetail() } } }
                if let entry = store.entry(for: media) { progress(entry) }
                ScrollView(.horizontal) {
                    GlassEffectContainer(spacing: 8) {
                        HStack(spacing: 8) {
                            ForEach(tabs) { item in
                                Button { tab = item } label: { Label(item.rawValue, systemImage: item.icon).font(.subheadline.bold()).padding(.vertical, 5) }
                                    .buttonStyle(.glass).tint(tab == item ? theme.accent : .secondary)
                                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                            }
                        }.padding(.vertical, 4)
                    }
                }.appRailScrollIndicators()
                if tab == .overview { overview }
                else { MediaExtrasView(media: media, section: tab).id(media.identity) }
            }.padding(20).frame(maxWidth: 1150).frame(maxWidth: .infinity)
        }.asunaSurface().navigationTitle(media.displayTitle).navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) { trackingDock }
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if store.user != nil {
                        Button { Task { await toggleFavorite() } } label: {
                            if favoriteBusy { AsunaLoadingView(title: "Saving favorite…", accent: theme.accent, compact: true) }
                            else { Image(systemName: store.entry(for: media)?.favorite == true ? "heart.fill" : "heart") }
                        }.disabled(favoriteBusy).tint(.pink)
                            .accessibilityLabel(store.entry(for: media)?.favorite == true ? "Remove from favorites" : "Add to favorites")
                    }
                    ShareLink(item: URL(string: "https://asunatracks.space/media/\(media.mediaType)/\(media.id)")!)
                }
            }
            .task(id: initial.identity) { await loadDetail() }
            .sheet(item: $editor) { media in NavigationStack { TrackingEditor(media: media) }.presentationDetents([.large]).presentationBackground(AsunaStyle.navy) }
    }
    private var scores: some View {
        LazyVGrid(columns: typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            scoreCard("AsunaTracks", media.asunatracksScore?.displayRating, caption: "\(media.asunatracksScore?.count ?? 0) community ratings", icon: "star.fill", tint: theme.accent)
            scoreCard("MyAnimeList", media.score, caption: "MAL reference score", icon: "star", tint: .secondary)
        }
    }
    private func scoreCard(_ title: String, _ score: Double?, caption: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon).font(.caption.bold()).foregroundStyle(tint)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(score.map { String(format: "%.1f", $0) } ?? "—").font(.title.bold())
                if score != nil { Text("/ 10").font(.caption).foregroundStyle(.secondary) }
            }
            Text(score == nil ? "Not rated yet" : caption).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(tint.opacity(0.07), in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(tint.opacity(0.16)))
    }
    private func progress(_ entry: ListEntry) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Your progress", systemImage: "books.vertical").font(.headline)
                Spacer()
                StatusBadge(status: entry.status)
            }
            HStack(alignment: .firstTextBaseline) {
                Text("\(entry.progress ?? 0)").font(.title.bold()).monospacedDigit()
                Text("/ \(media.total > 0 ? String(media.total) : "?") \(media.unit)").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                if let rating = entry.rating { Label(String(format: "%.1f", rating), systemImage: "star.fill").font(.subheadline.bold()).foregroundStyle(theme.accent) }
            }
            if media.total > 0 { StatusProgress(value: Double(entry.progress ?? 0), total: Double(media.total), status: entry.status) }
        }.padding(18).background(StatusStyle.color(entry.status).opacity(0.06), in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(StatusStyle.color(entry.status).opacity(0.24)))
    }
    private var overview: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let genres = media.genres, !genres.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(genres) { genre in Text(genre.name).font(.caption.weight(.semibold)).foregroundStyle(theme.accent).padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity).background(theme.accent.opacity(0.08), in: Capsule()) }
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                Text("The story").font(.title2.bold())
                if let synopsis = media.synopsis, !synopsis.isEmpty {
                    Text(synopsis).lineSpacing(5).foregroundStyle(.secondary).lineLimit(expandedStory ? nil : 8).textSelection(.enabled)
                    if synopsis.count > 500 { Button(expandedStory ? "Show less" : "Read more") { expandedStory.toggle() }.font(.subheadline.bold()).tint(theme.accent) }
                } else { Text("No synopsis has been added yet.").foregroundStyle(.secondary) }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading).background(theme.accent.opacity(0.04), in: .rect(cornerRadius: 20))
            if let trailer = media.trailerVideo { MediaTrailerSection(trailer: trailer).id(trailer.videoID) }
            Text("Title information").font(.title2.bold())
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 12)], alignment: .leading, spacing: 12) {
                info("Format", media.type ?? media.mediaType.capitalized)
                info("Status", media.status ?? "Unknown")
                info(media.unit.capitalized, media.total > 0 ? String(media.total) : "To be announced")
                if let volumes = media.volumes, volumes > 0 { info("Volumes", String(volumes)) }
                if let year = media.year { info("Year", String(year)) }
                if let season = media.season, !season.isEmpty { info("Season", season.capitalized) }
                if let date = media.startDate { info("Released", String(date.prefix(10))) }
                if let date = media.endDate { info("Finished", String(date.prefix(10))) }
                if let rating = media.ageRating { info("Age rating", rating) }
            }
            if let cast = media.characters, !cast.isEmpty {
                HStack { Text("Characters").font(.title2.bold()); Spacer(); Button("See cast") { tab = .characters }.buttonStyle(.glass) }
                CharacterGrid(items: Array(cast.prefix(6)))
            }
            if store.user != nil { NavigationLink { NativeCatalogSuggestionView(target: .media(media)) } label: { Label("Suggest a correction", systemImage: "pencil") }.buttonStyle(.glass) }
            NavigationLink { CollectionsView() } label: { Label("Explore community collections", systemImage: "rectangle.stack") }.buttonStyle(.glass)
        }
    }
    private func info(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 7) { Text(title).font(.caption).foregroundStyle(.secondary); Text(value).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true) }
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading).padding(14)
            .background(theme.accent.opacity(0.04), in: .rect(cornerRadius: 16))
    }
    private var trackingDock: some View {
        GlassEffectContainer(spacing: 12) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                if let entry = store.entry(for: media) {
                    Button { editor = media } label: { Label("Edit progress", systemImage: "slider.horizontal.3").font(.subheadline.bold()).padding(.vertical, 6) }.buttonStyle(.glass)
                    if entry.canAdvance {
                        Button { Task { do { try await store.advance(entry) } catch { self.error = error.localizedDescription } } } label: {
                            Group {
                                if store.busyIDs.contains(entry.id) { AsunaLoadingView(title: "Updating…", accent: theme.accent, compact: true) }
                                else { Label("Log \(media.mediaType == "manga" ? "chapter" : "episode") \((entry.progress ?? 0) + 1)", systemImage: "plus").font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75) }
                            }.padding(.vertical, 6)
                        }.buttonStyle(.glassProminent).disabled(store.busyIDs.contains(entry.id))
                    }
                } else if store.user != nil {
                    Button { editor = media } label: { Label("Add to my list", systemImage: "plus").font(.headline).padding(.vertical, 6) }.buttonStyle(.glassProminent)
                } else {
                    NavigationLink { AccountView() } label: { Label("Sign in to track", systemImage: "person.crop.circle").font(.headline).padding(.vertical, 6) }.buttonStyle(.glassProminent)
                }
            }.frame(maxWidth: 1100).frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.vertical, 12)
        }
    }
    private func loadDetail() async {
        loading = true; error = nil
        defer { loading = false }
        do {
            let response: DetailResponse = try await APIClient.shared.request("public/api/\(initial.mediaType)/\(initial.id)")
            try Task.checkCancellation(); detail = response.media
        } catch is CancellationError {} catch { self.error = error.localizedDescription }
    }
    private func toggleFavorite() async {
        guard !favoriteBusy else { return }
        favoriteBusy = true; defer { favoriteBusy = false }
        do {
            let _: MutationAcknowledgement = try await APIClient.shared.request("api/media/\(media.mediaType)/\(media.id)/favorite", method: "POST", body: JSONSerialization.data(withJSONObject: ["favorite": !(store.entry(for: media)?.favorite ?? false)]))
            try await store.refreshList()
        } catch { self.error = error.localizedDescription }
    }
}

private struct MediaTrailerSection: View {
    let trailer: MediaTrailer
    @State private var playing = false
    @Environment(\.accountTheme) private var theme
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Trailer", systemImage: "play.rectangle").font(.title2.bold())
                Spacer()
                if let url = trailer.watchURL { Link("YouTube", destination: url).font(.caption.bold()) }
            }
            if let id = trailer.videoID {
                Group {
                    if playing && trailer.embeddable != false {
                        MediaTrailerPlayer(videoID: id, active: phase == .active, openExternal: { openURL($0) })
                    } else {
                        Button {
                            if trailer.embeddable == false, let url = trailer.watchURL { openURL(url) }
                            else { playing = true }
                        } label: {
                            ZStack {
                                AsunaArtwork(path: trailer.thumbnailURL, accent: theme.accent)
                                Color.black.opacity(0.2)
                                Image(systemName: "play.circle.fill").font(.system(size: 62)).foregroundStyle(.white).shadow(radius: 8)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Play trailer")
                    }
                }.aspectRatio(16.0 / 9, contentMode: .fit).frame(minHeight: 200, maxHeight: 480)
                    .clipShape(.rect(cornerRadius: 18))
            }
            if let title = trailer.title { Text(title).font(.subheadline).foregroundStyle(.secondary) }
        }.onDisappear { playing = false }
    }
}

/// YouTube keeps its own controls. An HTTPS base URL supplies the required
/// referrer, and playsinline prevents automatic fullscreen on iPhone.
@MainActor private struct MediaTrailerPlayer {
    let videoID: String
    let active: Bool
    let openExternal: (URL) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(openExternal: openExternal) }
    func makeView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.mediaTypesRequiringUserActionForPlayback = []
        #if !os(macOS)
        configuration.allowsInlineMediaPlayback = true
        #endif
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        #if !os(macOS)
        view.scrollView.isScrollEnabled = false
        #endif
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="referrer" content="strict-origin-when-cross-origin"><style>html,body{margin:0;height:100%;background:#000}iframe{width:100%;height:100%;border:0}</style></head><body><iframe src="https://www.youtube.com/embed/\(videoID)?playsinline=1&amp;autoplay=1&amp;rel=0&amp;origin=https%3A%2F%2Fasunatracks.space" title="Anime trailer" referrerpolicy="strict-origin-when-cross-origin" allow="autoplay; encrypted-media; picture-in-picture; fullscreen" allowfullscreen></iframe></body></html>
        """
        view.loadHTMLString(html, baseURL: APIClient.origin)
        return view
    }
    func update(_ view: WKWebView) { view.setAllMediaPlaybackSuspended(!active, completionHandler: nil) }
    final class Coordinator: NSObject, WKNavigationDelegate {
        let openExternal: (URL) -> Void
        init(openExternal: @escaping (URL) -> Void) { self.openExternal = openExternal }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url, ["https", "http"].contains(url.scheme ?? "") {
                openExternal(url); decisionHandler(.cancel)
            } else { decisionHandler(.allow) }
        }
    }
}
#if os(macOS)
extension MediaTrailerPlayer: NSViewRepresentable {
    func makeNSView(context: Context) -> WKWebView { makeView(context: context) }
    func updateNSView(_ view: WKWebView, context: Context) { update(view) }
    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) { view.setAllMediaPlaybackSuspended(true, completionHandler: nil); view.stopLoading() }
}
#else
extension MediaTrailerPlayer: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { makeView(context: context) }
    func updateUIView(_ view: WKWebView, context: Context) { update(view) }
    static func dismantleUIView(_ view: WKWebView, coordinator: Coordinator) { view.setAllMediaPlaybackSuspended(true, completionHandler: nil); view.stopLoading() }
}
#endif
