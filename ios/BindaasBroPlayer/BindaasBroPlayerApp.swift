import SwiftUI
import AVFoundation

@main
struct BindaasBroPlayerApp: App {
    @StateObject private var controller = PlayerController()

    init() {
        // Configure 200 MB disk / 48 MB memory URLCache (matches Android Coil cache)
        URLCache.shared = URLCache(
            memoryCapacity: 48 * 1024 * 1024,
            diskCapacity: 200 * 1024 * 1024,
            diskPath: "bindaas_image_cache"
        )
        // Enable audio playback in silent mode, background & Picture-in-Picture
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // Best-effort session setup
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(controller)
                .preferredColorScheme(.dark)
                .tint(GoldPalette.goldBright)
        }
    }
}
