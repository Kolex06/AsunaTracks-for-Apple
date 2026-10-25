import Foundation

@main struct NativeFeaturesTests {
    static func main() throws {
        let bio = """
        Hello <script>alert('unsafe')</script>
        img(https://example.com/line.gif)
        img520(https://example.com/discord.png)
        <a href="https://example.com/spotify?user=1&x=2"><img src="https://example.com/card.png" alt="Spotify"></a>
        webm(https://example.com/video.webm)
        <img src="javascript:alert(1)">
        """
        let html = ProfileBio.fragment(bio)
        precondition(html.contains("&lt;script&gt;") && !html.contains("<script>"))
        precondition(html.components(separatedBy: "<figure").count - 1 == 4)
        precondition(html.contains("max-width:520px"))
        precondition(html.contains("<video controls playsinline"))
        precondition(html.contains("<a href=\"https://example.com/spotify?user=1&amp;x=2\">"))
        precondition(!html.contains("src=\"javascript:"))
        precondition(ProfileBio.safeURL("file:///tmp/private") == nil)
        precondition(ProfileBio.safeURL("data:text/html,unsafe") == nil)
        let sound = ProfileBio.fragment("Before webm-sound(https://files.catbox.moe/up7ppk.webm?test=1&other=2) after")
        precondition(sound.contains("data-sound-webm") && sound.contains("autoplay") && !sound.contains("Play with sound") && !sound.contains(" controls playsinline"))
        precondition(!sound.contains(" muted") && !sound.contains("webm-sound("))
        precondition(sound.contains("test=1&amp;other=2") && sound.contains("playsinline") && sound.contains("preload=\"auto\""))
        precondition(ProfileBio.fragment("WEBM-SOUND(https://example.com/audio.webm)").contains("data-sound-webm"))
        precondition(ProfileBio.fragment("webm(https://example.com/muted.webm)").contains(" muted"))
        precondition(!ProfileBio.fragment("webm-sound(https://example.com/file.html)").contains("<video"))
        let item = ProgressItem(id: "manga:29", mediaID: 29, mediaType: "manga", title: "A story", imageURL: nil, progress: 12, total: 100, unit: "chapters", status: "reading")
        precondition(item.url.absoluteString == "asunatracks://media/manga/29")
        var coverA = item
        coverA = ProgressItem(id: item.id, mediaID: item.mediaID, mediaType: item.mediaType, title: item.title,
            imageURL: "https://example.com/first.jpg", progress: item.progress, total: item.total, unit: item.unit, status: item.status)
        let coverB = ProgressItem(id: item.id, mediaID: item.mediaID, mediaType: item.mediaType, title: item.title,
            imageURL: "https://example.com/updated.jpg", progress: item.progress, total: item.total, unit: item.unit, status: item.status)
        precondition(ProgressCache.coverFileName(for: coverA) != ProgressCache.coverFileName(for: coverB), "Changed website covers must invalidate widget artwork")
        precondition(ProgressCache.coverFileName(for: coverA) == ProgressCache.coverFileName(for: coverA))
        func row(_ id: Int, _ date: String?) throws -> ListEntry {
            let media = try Coding.decoder.decode(Media.self, from: JSONSerialization.data(withJSONObject: ["id": id, "media_type": "anime", "title": "Test"]))
            return ListEntry(media: media, status: "watching", progress: 1, updatedAt: date)
        }
        let sorted = ProgressPublisher.recentEntries(try [row(1, nil), row(2, "2026-10-23T10:00:00Z"), row(3, "2026-10-23T12:00:00Z"), row(4, "2026-10-23T10:00:00Z"), row(5, "unknown")])
        precondition(sorted.map { $0.media.id } == [3, 2, 4, 1, 5], "Newest widgets preserve server order for ties and unknown dates")
        let snapshot = ProgressSnapshot(username: "tester", updatedAt: Date(timeIntervalSince1970: 100), items: [item])
        let decoded = try JSONDecoder().decode(ProgressSnapshot.self, from: JSONEncoder().encode(snapshot))
        precondition(decoded.items == [item] && decoded.username == "tester")
        let encoder = JSONEncoder()
        let encoded = String(data: try encoder.encode(snapshot), encoding: .utf8)!
        precondition(!encoded.contains("password") && !encoded.contains("cookie") && !encoded.contains("token"))
        print("Rich profile rendering and widget snapshot tests passed")
    }
}
