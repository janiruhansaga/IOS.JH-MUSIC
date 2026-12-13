import Foundation
import SwiftUI

enum MainTab: Int, CaseIterable, Identifiable {
    case home = 0
    case search = 1
    case library = 2
    case chat = 3
    case settings = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .search: return "Search"
        case .library: return "Library"
        case .chat: return "Chat"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "music.note.house.fill"
        case .chat: return "bubble.left.and.bubble.right.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

struct ArtistProfileTarget: Identifiable, Hashable {
    let id: String
    let name: String
    let browseId: String?
    let artworkURL: URL?

    init(name: String, browseId: String? = nil, artworkURL: URL? = nil) {
        self.id = browseId ?? "artist_\(name.lowercased())"
        self.name = name
        self.browseId = browseId
        self.artworkURL = artworkURL
    }
}

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    var selectedTab: MainTab = .home
    var shouldFocusSearch: Bool = false

    // Apple iOS 26 Collapsible Bottom Dock
    var isDockCollapsed: Bool = false

    // Modal Presentations
    var isNowPlayingPresented: Bool = false
    var isCommuteAlarmPresented: Bool = false
    var isEqualizerPresented: Bool = false
    var isDualEarbudPresented: Bool = false
    var isMicFinderPresented: Bool = false
    var isWrappedPresented: Bool = false
    var isSleepTimerPresented: Bool = false
    var trackToAddToPlaylist: Track?
    var selectedArtistTarget: ArtistProfileTarget?
    var pendingExternalMapsURL: String?

    // UI Theme Style (Liquid Glass UI vs Standard Dark UI)
    var uiThemeStyle: UIThemeStyle = .liquidGlass {
        didSet {
            UserDefaults.standard.set(uiThemeStyle.rawValue, forKey: "jh_ui_theme_style")
        }
    }

    // 7 Selectable Color Palettes
    var colorPalette: AppColorPalette = .royalViolet {
        didSet {
            UserDefaults.standard.set(colorPalette.rawValue, forKey: "jh_color_palette")
        }
    }

    // Seasonal Christmas & Snowfall Settings
    var snowfallSettings: SnowfallSettings = SnowfallSettings() {
        didSet {
            if let data = try? JSONEncoder().encode(snowfallSettings) {
                UserDefaults.standard.set(data, forKey: "jh_snowfall_settings")
            }
        }
    }

    // Live Active Users Count
    var activeUsersOnline: Int = 1

    // Privacy & Screen Protection
    var appPrivacyShieldEnabled: Bool = false {
        didSet { UserDefaults.standard.set(appPrivacyShieldEnabled, forKey: "jh_privacy_shield") }
    }
    var shareListeningActivity: Bool = true {
        didSet { UserDefaults.standard.set(shareListeningActivity, forKey: "jh_share_listening") }
    }

    // Transient Toast Banner
    var toastMessage: String?
    private var toastTask: Task<Void, Never>?

    private init() {
        if let raw = UserDefaults.standard.string(forKey: "jh_ui_theme_style"),
           let style = UIThemeStyle(rawValue: raw) {
            uiThemeStyle = style
        }
        if let palRaw = UserDefaults.standard.string(forKey: "jh_color_palette"),
           let pal = AppColorPalette(rawValue: palRaw) {
            colorPalette = pal
        }
        if let snowData = UserDefaults.standard.data(forKey: "jh_snowfall_settings"),
           let decoded = try? JSONDecoder().decode(SnowfallSettings.self, from: snowData) {
            snowfallSettings = decoded
        }
        appPrivacyShieldEnabled = UserDefaults.standard.bool(forKey: "jh_privacy_shield")
        if UserDefaults.standard.object(forKey: "jh_share_listening") != nil {
            shareListeningActivity = UserDefaults.standard.bool(forKey: "jh_share_listening")
        }
    }

    var isLiquidGlass: Bool {
        uiThemeStyle == .liquidGlass
    }

    func openSearchFocused() {
        selectedTab = .search
        isDockCollapsed = false
        shouldFocusSearch = true
        Haptics.selection()
    }

    func openArtistProfile(name: String, browseId: String? = nil, artworkURL: URL? = nil) {
        selectedArtistTarget = ArtistProfileTarget(name: name, browseId: browseId, artworkURL: artworkURL)
    }

    func handleScrollDelta(_ deltaY: CGFloat) {
        // Negative delta = scrolling down (content moving up), positive delta = scrolling up
        if deltaY < -14 && !isDockCollapsed {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                isDockCollapsed = true
            }
        } else if deltaY > 14 && isDockCollapsed {
            withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                isDockCollapsed = false
            }
        }
    }

    func expandDock() {
        guard isDockCollapsed else { return }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
            isDockCollapsed = false
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            toastMessage = message
        }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.toastMessage = nil
            }
        }
    }
}
