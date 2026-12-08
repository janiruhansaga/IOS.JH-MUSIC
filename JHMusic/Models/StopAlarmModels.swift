import Foundation
import CoreLocation

struct CommuteDestination: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    let subtitle: String
    let latitude: Double
    let longitude: Double

    init(
        id: String = UUID().uuidString,
        name: String,
        subtitle: String = "",
        latitude: Double,
        longitude: Double
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var location: CLLocation {
        CLLocation(latitude: latitude, longitude: longitude)
    }
}

enum AnnouncementLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case sinhala = "Sinhala"
    case english = "English"
    case both = "Both"

    var id: String { rawValue }

    var displaySubtitle: String {
        switch self {
        case .sinhala: return "සිංහල (si-LK)"
        case .english: return "English (en-US)"
        case .both: return "Sinhala + English"
        }
    }
}

struct CommuteRadiusPreset: Identifiable, Hashable {
    let id: Double
    let label: String

    static let presets: [CommuteRadiusPreset] = [
        CommuteRadiusPreset(id: 100, label: "100m"),
        CommuteRadiusPreset(id: 250, label: "250m"),
        CommuteRadiusPreset(id: 500, label: "500m"),
        CommuteRadiusPreset(id: 1000, label: "1km")
    ]
}
