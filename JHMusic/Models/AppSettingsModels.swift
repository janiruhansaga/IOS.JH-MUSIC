import Foundation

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
