import Foundation

@MainActor
@Observable
final class UpdateCheckerService {
    static let shared = UpdateCheckerService()

    static let defaultVersionURL = "https://raw.githubusercontent.com/jh-music-app/releases/main/version.json"

    var versionCheckURLString: String {
        didSet {
            UserDefaults.standard.set(versionCheckURLString, forKey: "jh_update_version_url")
        }
    }

    var availableUpdate: AppUpdateInfo?
    var showUpdateAlert: Bool = false
    var isChecking: Bool = false
    var lastCheckedDate: Date?
    var statusMessage: String?

    var currentAppVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    var currentBuildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    private init() {
        let saved = UserDefaults.standard.string(forKey: "jh_update_version_url")
        self.versionCheckURLString = (saved?.isEmpty == false) ? saved! : Self.defaultVersionURL
    }

    func checkForUpdates(isManual: Bool = false) async {
        guard !isChecking else { return }
        guard let url = URL(string: versionCheckURLString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            if isManual {
                statusMessage = "Invalid update manifest URL."
            }
            return
        }

        isChecking = true
        statusMessage = nil
        defer {
            isChecking = false
            lastCheckedDate = Date()
        }

        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 12

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                if isManual {
                    statusMessage = "Update server did not respond (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0))."
                }
                return
            }

            let info = try JSONDecoder().decode(AppUpdateInfo.self, from: data)
            if Self.isVersion(info.version, newerThan: currentAppVersion) {
                availableUpdate = info
                showUpdateAlert = true
                statusMessage = "Version \(info.version) is available!"
            } else {
                availableUpdate = nil
                if isManual {
                    statusMessage = "You're up to date (v\(currentAppVersion))."
                }
            }
        } catch {
            if isManual {
                statusMessage = "Could not check for updates: \(error.localizedDescription)"
            }
        }
    }

    static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let rParts = remote.split(separator: ".").compactMap { Int($0) }
        let lParts = local.split(separator: ".").compactMap { Int($0) }
        let maxLen = max(rParts.count, lParts.count)
        for i in 0..<maxLen {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r != l { return r > l }
        }
        return false
    }
}
