import Foundation

@main struct BannerFaceFocusTests {
    static func main() {
        // Expected positions come from the website's actual bannerFaceCrop function.
        let reference: [(String, [[Double]], Double, Int, Double, Double)] = [
            ("upper face", [[0.4, 0.05, 0.6, 0.25]], 0.2, 1, 0.28, 0.05625),
            ("lower face", [[0.4, 0.8, 0.6, 0.95]], 0.2, 1, 0.28, 0.951875),
            ("right face", [[0.8, 0.3, 0.95, 0.5]], 0.2, 0, 0.5, 0.966875),
            ("group of faces", [[0.15, 0.1, 0.3, 0.25], [0.5, 0.45, 0.7, 0.65]], 0.65, 1, 0.28, 0.12285714285714289),
            ("complete face before partial face", [[0.1, 0.05, 0.15, 0.12], [0.5, 0.6, 0.8, 0.95]], 0.25, 1, 0.28, 0),
        ]
        for (name, faces, visible, axis, fallback, expected) in reference {
            let actual = BannerFaceFocus.position(faces: faces, visible: visible, axis: axis, fallback: fallback)
            precondition(abs(actual - expected) < 0.00000001, "Website crop differs for \(name): \(actual)")
        }
        let invalid: [[Double]] = [[0, 0, 1], [-0.1, 0, 0.5, 0.5], [0.5, 0, 0.1, 1], [0, .nan, 1, 1], [0, 0, .infinity, 1]]
        for visible in [0.1, 0.25, 0.5, 0.8, 0.99] {
            precondition(BannerFaceFocus.position(faces: [], visible: visible, axis: 1, fallback: 0.28) == 0.28)
            precondition(BannerFaceFocus.position(faces: invalid, visible: visible, axis: 1, fallback: 0.28) == 0.28)
            precondition(BannerFaceFocus.position(faces: [], visible: visible, axis: 1, fallback: 0.5) == 0.5)
            for axis in [0, 1] {
                for (_, faces, _, _, _, _) in reference {
                    let focus = BannerFaceFocus.position(faces: faces, visible: visible, axis: axis, fallback: 0.28)
                    precondition(focus.isFinite && (0...1).contains(focus), "Crop must remain inside the image after a resize")
                }
            }
        }
        for visible in [0, 1, 2, .nan, .infinity] {
            precondition(BannerFaceFocus.position(faces: reference[0].1, visible: visible, axis: 1, fallback: 0.28) == 0.28)
        }
        precondition(BannerFaceFocus.position(faces: [], visible: 0.2, axis: 1, fallback: .nan) == 0.5)
        print("PASS: website crop parity, headroom, groups, resize bounds, invalid detections, and no-face fallbacks")
    }
}
