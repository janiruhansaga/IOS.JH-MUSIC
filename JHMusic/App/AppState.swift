import Foundation
import SwiftUI

enum MainTab: Int, CaseIterable, Identifiable {
    case home = 0
    case search = 1
    case library = 2
    case settings = 3

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "Home"
        case .search: return "Search"
        case .library: return "Library"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .home: return "house.fill"
        case .search: return "magnifyingglass"
        case .library: return "music.note.house.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    var selectedTab: MainTab = .home
    var shouldFocusSearch: Bool = false

    // Modal Presentations
    var isNowPlayingPresented: Bool = false
    var isCommuteAlarmPresented: Bool = false
    var isEqualizerPresented: Bool = false
    var trackToAddToPlaylist: Track?

    // UI Theme Style (Apple Liquid Glass UI vs Standard Dark UI)
    var uiThemeStyle: UIThemeStyle = .liquidGlass {
        didSet {
            UserDefaults.standard.set(uiThemeStyle.rawValue, forKey: "jh_ui_theme_style")
        }
    }

    // Transient Toast Banner
    var toastMessage: String?
    private var toastTask: Task<Void, Never>?

    private init() {
        if let raw = UserDefaults.standard.string(forKey: "jh_ui_theme_style"),
           let style = UIThemeStyle(rawValue: raw) {
            uiThemeStyle = style
        }
    }

    var isLiquidGlass: Bool {
        uiThemeStyle == .liquidGlass
    }

    func openSearchFocused() {
        selectedTab = .search
        shouldFocusSearch = true
        Haptics.selection()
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
