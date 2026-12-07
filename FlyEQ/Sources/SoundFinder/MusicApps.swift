import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// The music apps installed on this device, for Find my sound: it needs music playing, so it offers a way there.
struct MusicApp: Identifiable {
    let name: String
    #if os(iOS)
    let url: URL
    #else
    let appURL: URL
    #endif
    var id: String { name }

    func open() {
        #if os(iOS)
        UIApplication.shared.open(url)
        #else
        NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        #endif
    }

    #if os(macOS)
    var icon: NSImage { NSWorkspace.shared.icon(forFile: appURL.path) }
    #endif

    /// Installed music apps, Apple's own first. iOS: by URL scheme (declared in LSApplicationQueriesSchemes),
    /// macOS: by bundle identifier.
    @MainActor static var installed: [MusicApp] {
        #if DEBUG && os(iOS)
        // The simulator has no music apps: `-fakeMusicApps` shows the menu anyway.
        if ProcessInfo.processInfo.arguments.contains("-fakeMusicApps") {
            return [MusicApp(name: "Apple Music", url: URL(string: "music://")!),
                    MusicApp(name: "Spotify", url: URL(string: "spotify://")!)]
        }
        #endif
        #if os(iOS)
        let candidates = [("Apple Music", "music://"), ("Spotify", "spotify://"), ("YouTube Music", "youtubemusic://"),
                          ("Amazon Music", "amznmp3://"), ("Deezer", "deezer://"), ("TIDAL", "tidal://"),
                          ("SoundCloud", "soundcloud://"), ("Pandora", "pandora://")]
        return candidates.compactMap { name, scheme in
            guard let url = URL(string: scheme), UIApplication.shared.canOpenURL(url) else { return nil }
            return MusicApp(name: name, url: url)
        }
        #else
        let candidates = [("Music", "com.apple.Music"), ("Spotify", "com.spotify.client"), ("TIDAL", "com.tidal.desktop"),
                          ("Deezer", "com.deezer.deezer-desktop"), ("Amazon Music", "com.amazon.music"),
                          ("Qobuz", "com.qobuz.QobuzDesktop")]
        return candidates.compactMap { name, id in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { MusicApp(name: name, appURL: $0) }
        }
        #endif
    }
}

/// Opens a music app: straight away when there is one, as a menu when there are several, hidden when there is none.
struct MusicAppButton<Label: View>: View {
    /// With no music app found, show the label anyway (as plain text) instead of nothing.
    var labelWithoutApps = false
    @ViewBuilder var label: (_ single: MusicApp?) -> Label
    @State private var apps = MusicApp.installed

    var body: some View {
        Group {
            if apps.count == 1, let app = apps.first {
                Button { app.open() } label: { label(app) }
            } else if apps.count > 1 {
                Menu {
                    ForEach(apps) { app in
                        Button { app.open() } label: {
                            #if os(macOS)
                            SwiftUI.Label { Text(app.name) } icon: { Image(nsImage: app.icon) }
                            #else
                            Text(app.name)
                            #endif
                        }
                    }
                } label: { label(nil) }
            } else if labelWithoutApps {
                label(nil)
            }
        }
    }
}
