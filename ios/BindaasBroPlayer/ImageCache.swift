import SwiftUI
import UIKit

final class MemoryImageCache {
    static let shared = MemoryImageCache()
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 400
        cache.totalCostLimit = 96 * 1024 * 1024
    }

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func insert(_ image: UIImage, forKey key: String) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: key as NSString, cost: cost)
    }
}

/// Fast memory + 200MB disk cached image loader supporting IPTV logos/posters over HTTP and self-signed HTTPS.
struct CachedAsyncImage<Placeholder: View>: View {
    let urlString: String
    var contentMode: ContentMode = .fill
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var uiImage: UIImage?
    @State private var loadedKey: String = ""

    init(
        urlString: String,
        contentMode: ContentMode = .fill,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.urlString = urlString
        self.contentMode = contentMode
        self.placeholder = placeholder
    }

    var body: some View {
        Group {
            if let img = uiImage, loadedKey == urlString {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: urlString) {
            await load()
        }
    }

    @MainActor
    private func load() async {
        let key = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, let url = URL(string: key) else {
            uiImage = nil
            loadedKey = key
            return
        }
        if let cached = MemoryImageCache.shared.image(forKey: key) {
            uiImage = cached
            loadedKey = key
            return
        }
        var req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 8)
        req.setValue("BindaasBroPlayer/3.5.2 (iOS)", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await NetworkClient.imageSession.data(for: req)
            guard !Task.isCancelled else { return }
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) { return }
            if let img = UIImage(data: data) {
                MemoryImageCache.shared.insert(img, forKey: key)
                uiImage = img
                loadedKey = key
            }
        } catch {
            // Keep placeholder silently on broken logo URLs
        }
    }
}
