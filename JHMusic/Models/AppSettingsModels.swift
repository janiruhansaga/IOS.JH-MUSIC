import Foundation
import SwiftUI

enum UIThemeStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case liquidGlass = "Apple Liquid Glass UI"
    case standardDark = "Standard Dark UI"

    var id: String { rawValue }

    var subtitle: String {
        switch self {
        case .liquidGlass:
            return "Translucent frosted glass cards, luminous specular borders & dynamic artwork glow"
        case .standardDark:
            return "High-contrast matte dark surfaces with crisp dividers for battery efficiency"
        }
    }
}

enum AppColorPalette: String, Codable, CaseIterable, Identifiable, Sendable {
    case crimsonNight = "Crimson Night"
    case oceanPulse = "Ocean Pulse"
    case royalViolet = "Royal Violet"
    case emeraldNeon = "Emerald Neon"
    case sunsetGold = "Sunset Gold"
    case roseQuartz = "Rose Quartz"
    case silverMono = "Silver Mono"

    var id: String { rawValue }

    var primaryColor: Color {
        switch self {
        case .crimsonNight: return Color(red: 0.94, green: 0.22, blue: 0.36)
        case .oceanPulse:   return Color(red: 0.14, green: 0.58, blue: 0.98)
        case .royalViolet:  return Color(red: 0.52, green: 0.43, blue: 0.96)
        case .emeraldNeon:  return Color(red: 0.10, green: 0.85, blue: 0.56)
        case .sunsetGold:   return Color(red: 0.98, green: 0.62, blue: 0.18)
        case .roseQuartz:   return Color(red: 0.96, green: 0.46, blue: 0.68)
        case .silverMono:   return Color(red: 0.78, green: 0.82, blue: 0.88)
        }
    }

    var secondaryColor: Color {
        switch self {
        case .crimsonNight: return Color(red: 1.00, green: 0.48, blue: 0.42)
        case .oceanPulse:   return Color(red: 0.18, green: 0.90, blue: 0.96)
        case .royalViolet:  return Color(red: 0.22, green: 0.78, blue: 0.96)
        case .emeraldNeon:  return Color(red: 0.45, green: 0.98, blue: 0.72)
        case .sunsetGold:   return Color(red: 1.00, green: 0.84, blue: 0.34)
        case .roseQuartz:   return Color(red: 0.98, green: 0.72, blue: 0.84)
        case .silverMono:   return Color(red: 0.95, green: 0.96, blue: 0.98)
        }
    }

    var warmColor: Color {
        switch self {
        case .crimsonNight: return Color(red: 1.00, green: 0.34, blue: 0.50)
        case .oceanPulse:   return Color(red: 0.36, green: 0.72, blue: 1.00)
        case .royalViolet:  return Color(red: 0.98, green: 0.36, blue: 0.56)
        case .emeraldNeon:  return Color(red: 0.20, green: 0.94, blue: 0.64)
        case .sunsetGold:   return Color(red: 0.98, green: 0.42, blue: 0.28)
        case .roseQuartz:   return Color(red: 0.96, green: 0.38, blue: 0.62)
        case .silverMono:   return Color(red: 0.88, green: 0.90, blue: 0.94)
        }
    }

    var gradient: LinearGradient {
        LinearGradient(
            colors: [primaryColor, secondaryColor],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

enum SnowfallMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case onAppOpen = "On App Open"
    case alwaysOn = "Always On"
    case periodic = "Periodic"

    var id: String { rawValue }
}

struct SnowfallSettings: Codable, Equatable, Sendable {
    var isEnabled: Bool = true
    var mode: SnowfallMode = .onAppOpen
    var periodicIntervalSeconds: Double = 60 // 10...600
    var snowflakeScale: Double = 1.0 // 0.5...2.2
    var showFestiveBanner: Bool = true
    var showSantaSleighIntro: Bool = true
}

enum ShakeSensitivity: String, Codable, CaseIterable, Identifiable, Sendable {
    case gentle = "Gentle"
    case normal = "Normal"
    case firm = "Firm"

    var id: String { rawValue }

    var accelerationThreshold: Double {
        switch self {
        case .gentle: return 1.85
        case .normal: return 2.45
        case .firm:   return 3.20
        }
    }
}

enum BackupFrequency: String, Codable, CaseIterable, Identifiable, Sendable {
    case off = "Off"
    case daily = "Daily"
    case weekly = "Weekly"

    var id: String { rawValue }
}

struct BackupSettings: Codable, Equatable, Sendable {
    var isConnected: Bool = false
    var providerName: String = "iCloud Drive"
    var autoFrequency: BackupFrequency = .weekly
    var wifiOnly: Bool = true
    var includePlaylistsAndFavorites: Bool = true
    var includeSearchHistory: Bool = true
    var lastBackupDate: Date? = nil
    var lastBackupSizeBytes: Int64 = 0
}

struct AppUpdateInfo: Codable, Equatable, Sendable {
    let version: String
    let buildNumber: Int?
    let releaseNotes: String
    let downloadURL: String
    let isMandatory: Bool?

    enum CodingKeys: String, CodingKey {
        case version
        case buildNumber = "build_number"
        case releaseNotes = "release_notes"
        case downloadURL = "download_url"
        case isMandatory = "is_mandatory"
    }
}

struct UserProfile: Codable, Equatable, Sendable {
    let uid: String
    let displayName: String
    let email: String?
    let photoURLString: String?
    let provider: String // "google" or "apple"
}
