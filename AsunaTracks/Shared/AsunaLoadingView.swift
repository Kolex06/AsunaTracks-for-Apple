import SwiftUI
import ImageIO

/// Shared branded loading state. The logo is bundled so loading never depends on another request.
struct AsunaLoadingView: View {
    var title: String = "Loading…"
    var accent: Color = .pink
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced
    @State private var started = Date()
    private var diameter: CGFloat {
        #if os(watchOS)
        compact ? 20 : 48
        #else
        compact ? 24 : 76
        #endif
    }
    var body: some View {
        VStack(spacing: compact ? 0 : 14) {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || isLuminanceReduced)) { context in
                ZStack {
                    Circle().stroke(accent.opacity(0.16), lineWidth: compact ? 2 : 3)
                    Circle().trim(from: 0.05, to: 0.78)
                        .stroke(AngularGradient(colors: [accent.opacity(0.08), accent], center: .center), style: StrokeStyle(lineWidth: compact ? 2 : 3, lineCap: .round))
                        .rotationEffect(.degrees(reduceMotion || isLuminanceReduced ? -90 : context.date.timeIntervalSince(started).truncatingRemainder(dividingBy: 2) * 180))
                    Image.asunaLogo.resizable().scaledToFill()
                        .frame(width: diameter - 10, height: diameter - 10)
                        .clipShape(Circle())
                }.frame(width: diameter, height: diameter)
            }
            if !compact {
                Text(title).font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(.updatesFrequently)
    }
}

enum ArtworkSource {
    static func candidates(path: String?, fallbackPaths: [String] = []) -> [URL] {
        let paths = ([path].compactMap { $0 } + fallbackPaths).filter { !$0.isEmpty }
        var urls: [URL] = []
        for path in paths {
            guard let url = URL(string: path, relativeTo: URL(string: "https://asunatracks.space"))?.absoluteURL,
                  ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { continue }
            if !urls.contains(url) { urls.append(url) }
            if url.host == "cdn.myanimelist.net", url.pathExtension.lowercased() == "webp" {
                let jpg = url.deletingPathExtension().appendingPathExtension("jpg")
                if !urls.contains(jpg) { urls.append(jpg) }
            }
        }
        return urls
    }
}

/// Every remote artwork request has a branded loading state and an explicit retry state.
struct AsunaArtwork: View {
    let path: String?
    var accent: Color = .pink
    var fallbackPaths: [String] = []
    var animateLoading = true
    var contentMode: ContentMode = .fill
    var focusOnFaces = false
    var faceFallbackY = 0.28
    @State private var attempt = 0
    @State private var candidate = 0
    @State private var faces: [[Double]] = []
    private var candidates: [URL] { ArtworkSource.candidates(path: path, fallbackPaths: fallbackPaths) }
    private var url: URL? { candidates.indices.contains(candidate) ? candidates[candidate] : nil }
    var body: some View {
        GeometryReader { geometry in
            if let url, ["gif", "apng"].contains(url.pathExtension.lowercased()) {
                AnimatedArtwork(url: url, accent: accent, contentMode: contentMode, focusOnFaces: focusOnFaces, faces: faces, faceFallbackY: faceFallbackY)
            } else {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        if focusOnFaces && contentMode == .fill {
                            ArtworkImage(image: image, faces: faces, faceFallbackY: faceFallbackY)
                                .frame(width: geometry.size.width, height: geometry.size.height).accessibilityHidden(true)
                        } else {
                            image.resizable().aspectRatio(contentMode: contentMode)
                                .frame(width: geometry.size.width, height: geometry.size.height).clipped().accessibilityHidden(true)
                        }
                    }
                    else if phase.error != nil {
                        Button { candidate = 0; attempt += 1 } label: {
                            Image(systemName: "arrow.clockwise").foregroundStyle(accent)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }.buttonStyle(.plain).accessibilityLabel("Retry artwork")
                            .task {
                                if candidate + 1 < candidates.count { candidate += 1; attempt += 1 }
                            }
                    } else if url != nil {
                        if animateLoading {
                            AsunaLoadingView(title: "Loading artwork…", accent: accent, compact: true)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            Image.asunaLogo.resizable().scaledToFit().padding(4)
                                .opacity(0.35).accessibilityLabel("Loading profile picture")
                        }
                    } else {
                        Image.asunaLogo.resizable().scaledToFit().padding(12)
                            .opacity(0.35).accessibilityLabel("No artwork available")
                    }
                }.id(attempt).frame(width: geometry.size.width, height: geometry.size.height).clipped()
            }
        }.background(accent.opacity(0.06)).onChange(of: path) { _, _ in candidate = 0; attempt = 0; faces = [] }
            .task(id: focusOnFaces && contentMode == .fill ? url : nil) {
                faces = []
                guard focusOnFaces, contentMode == .fill, let url else { return }
                do {
                    let result = try await BannerFaceCache.shared.faces(for: url)
                    try Task.checkCancellation()
                    faces = result
                } catch { /* Keep the website's upper-biased fallback when detection is unavailable. */ }
            }
    }
}

private struct ArtworkImage: View {
    let image: Image
    var faces: [[Double]] = []
    var faceFallbackY = 0.28
    @State private var renderedSize = CGSize.zero
    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width, height = geometry.size.height
            let x = BannerFaceFocus.position(faces: faces, visible: Double(width / max(1, renderedSize.width)), axis: 0, fallback: 0.5)
            let y = BannerFaceFocus.position(faces: faces, visible: Double(height / max(1, renderedSize.height)), axis: 1, fallback: faceFallbackY)
            image.resizable().aspectRatio(contentMode: .fill)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { renderedSize = $0 }
                .frame(width: width, height: height)
                .offset(x: -max(0, renderedSize.width - width) * CGFloat(x - 0.5),
                        y: -max(0, renderedSize.height - height) * CGFloat(y - 0.5))
        }.clipped()
    }
}

private actor BannerFaceCache {
    static let shared = BannerFaceCache()
    private var cached: [URL: [[Double]]] = [:]
    private var order: [URL] = []
    private var pending: [URL: Task<[[Double]], Error>] = [:]
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 9
        return URLSession(configuration: configuration)
    }()
    func faces(for source: URL) async throws -> [[Double]] {
        if let result = cached[source] { return result }
        if let task = pending[source] { return try await task.value }
        let session = session
        let task = Task<[[Double]], Error> {
            var components = URLComponents(string: "https://asunatracks.space/api/artwork/banner-focus")!
            let image = source.host == "asunatracks.space" && source.path.hasPrefix("/static/") ? source.path : source.absoluteString
            components.queryItems = [URLQueryItem(name: "image", value: image)]
            let (data, response) = try await session.data(from: components.url!)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  !(http.value(forHTTPHeaderField: "Cache-Control") ?? "").lowercased().contains("no-store"),
                  data.count <= 64 * 1024 else { throw URLError(.badServerResponse) }
            struct Response: Decodable { let faces: [[Double]] }
            return try JSONDecoder().decode(Response.self, from: data).faces.filter { box in
                box.count == 4 && box.allSatisfy { $0.isFinite && (0...1).contains($0) } && box[0] < box[2] && box[1] < box[3]
            }
        }
        pending[source] = task
        defer { pending[source] = nil }
        let result = try await task.value
        if order.count >= 100 { cached.removeValue(forKey: order.removeFirst()) }
        cached[source] = result; order.append(source)
        return result
    }
}

#if !os(watchOS)
/// A loading screen always fills its destination, including Mac split-view details.
struct AsunaLoadingPage: View {
    var title: String = "Loading…"
    @Environment(\.accountTheme) private var theme
    var body: some View {
        AsunaLoadingView(title: title, accent: theme.accent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { AsunaBackdrop() }
    }
}

#endif

// SwiftPM packages keep resources in their module bundle on macOS.
extension Image {
    static var asunaLogo: Image {
        #if os(macOS)
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        if let url = Bundle.main.url(forResource: "AsunaTracksLogo", withExtension: "png") ?? bundle.url(forResource: "AsunaTracksLogo", withExtension: "png"), let image = NSImage(contentsOf: url) { return Image(nsImage: image) }
        return Image(systemName: "sparkles")
        #else
        return Image("AsunaTracksLogo")
        #endif
    }
}


/// ImageIO preserves GIF frame delays; decoding and bounded caching stay off the UI actor.
nonisolated private final class AnimatedArtworkFrames: @unchecked Sendable {
    let images: [CGImage]
    let frameEnds: [Double]
    let duration: Double
    let cost: Int
    init(images: [CGImage], frameEnds: [Double], cost: Int) {
        self.images = images; self.frameEnds = frameEnds
        duration = frameEnds.last ?? 0.1; self.cost = cost
    }
}
private actor AnimatedArtworkCache {
    static let shared = AnimatedArtworkCache()
    private let cache: NSCache<NSString, AnimatedArtworkFrames> = {
        let cache = NSCache<NSString, AnimatedArtworkFrames>(); cache.totalCostLimit = 96 * 1024 * 1024; return cache
    }()
    private var pending: [URL: Task<AnimatedArtworkFrames, Error>] = [:]
    func frames(for url: URL) async throws -> AnimatedArtworkFrames {
        if let frames = cache.object(forKey: url.absoluteString as NSString) { return frames }
        if let task = pending[url] { return try await task.value }
        let task = Task { try await Self.decode(url) }
        pending[url] = task
        defer { pending[url] = nil }
        let frames = try await task.value
        cache.setObject(frames, forKey: url.absoluteString as NSString, cost: frames.cost)
        return frames
    }
    private static func decode(_ url: URL) async throws -> AnimatedArtworkFrames {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              data.count <= 24 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw URLError(.cannotDecodeContentData) }
        let count = CGImageSourceGetCount(source)
        guard count > 0 && count <= 600 else { throw URLError(.cannotDecodeContentData) }
        // Bound decoded memory per animation, including large animated profile banners.
        let pixels = min(900, max(64, Int(sqrt(Double(32 * 1024 * 1024 / 4 / count)))))
        var images: [CGImage] = [], ends: [Double] = [], duration = 0.0, cost = 0
        for index in 0..<count {
            try Task.checkCancellation()
            let image: CGImage? = autoreleasepool {
                CGImageSourceCreateThumbnailAtIndex(source, index, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: pixels,
                    kCGImageSourceCreateThumbnailWithTransform: true
                ] as CFDictionary)
            }
            guard let image else { throw URLError(.cannotDecodeContentData) }
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let png = properties?[kCGImagePropertyPNGDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double)
                ?? (png?[kCGImagePropertyAPNGUnclampedDelayTime] as? Double)
                ?? (png?[kCGImagePropertyAPNGDelayTime] as? Double) ?? 0.1
            duration += delay < 0.02 ? 0.1 : delay
            images.append(image); ends.append(duration); cost += image.bytesPerRow * image.height
        }
        return AnimatedArtworkFrames(images: images, frameEnds: ends, cost: cost)
    }
}
private struct AnimatedArtwork: View {
    let url: URL
    let accent: Color
    var contentMode: ContentMode = .fill
    var focusOnFaces = false
    var faces: [[Double]] = []
    var faceFallbackY = 0.28
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isLuminanceReduced) private var luminanceReduced
    @State private var frames: AnimatedArtworkFrames?
    @State private var started = Date()
    @State private var failed = false
    @State private var attempt = 0
    var body: some View {
        GeometryReader { geometry in
            if let frames {
                TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || luminanceReduced || frames.images.count == 1)) { context in
                    let time = max(0, context.date.timeIntervalSince(started)).truncatingRemainder(dividingBy: frames.duration)
                    let index = reduceMotion || luminanceReduced ? 0 : (frames.frameEnds.firstIndex { time < $0 } ?? 0)
                    if focusOnFaces && contentMode == .fill {
                        ArtworkImage(image: Image(decorative: frames.images[index], scale: 1), faces: faces, faceFallbackY: faceFallbackY)
                            .frame(width: geometry.size.width, height: geometry.size.height)
                    } else {
                        Image(decorative: frames.images[index], scale: 1).resizable().aspectRatio(contentMode: contentMode)
                            .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                    }
                }
            } else if failed {
                Button { attempt += 1 } label: {
                    Image(systemName: "arrow.clockwise").foregroundStyle(accent).frame(maxWidth: .infinity, maxHeight: .infinity)
                }.buttonStyle(.plain).accessibilityLabel("Retry animated image")
            } else {
                Image.asunaLogo.resizable().scaledToFit().padding(4).opacity(0.35)
            }
        }.clipped().task(id: "\(url.absoluteString):\(attempt)") {
            frames = nil; failed = false
            do {
                let loaded = try await AnimatedArtworkCache.shared.frames(for: url)
                try Task.checkCancellation(); started = Date(); frames = loaded
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}
