import Foundation
import CoreLocation
import MapKit
import AVFoundation
import UserNotifications
import UIKit

private final class CommuteLocationDelegateProxy: NSObject, CLLocationManagerDelegate {
    var onAuthChange: ((CLAuthorizationStatus) -> Void)?
    var onLocationUpdate: ((CLLocation) -> Void)?

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onAuthChange?(manager.authorizationStatus)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        onLocationUpdate?(latest)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        print("[CommuteAlarmService] Location update error: \(error.localizedDescription)")
    }
}

@MainActor
@Observable
final class CommuteAlarmService {
    static let shared = CommuteAlarmService()

    // MARK: - Published State
    var isTracking: Bool = false
    var activeDestination: CommuteDestination?
    var triggerRadiusMeters: Double = 100 {
        didSet { UserDefaults.standard.set(triggerRadiusMeters, forKey: "jh_commute_radius") }
    }
    var announcementLanguage: AnnouncementLanguage = .both {
        didSet { UserDefaults.standard.set(announcementLanguage.rawValue, forKey: "jh_commute_lang") }
    }

    var currentLocation: CLLocation?
    var distanceMeters: Double?
    var estimatedETASeconds: TimeInterval?
    var authorizationStatus: CLAuthorizationStatus = .notDetermined
    var hasArrived: Bool = false
    var arrivedDestinationName: String = ""
    var searchResults: [CommuteDestination] = []
    var isSearchingPlaces: Bool = false
    var searchError: String?

    /// Invoked when the passenger enters the trigger radius so AudioPlayerEngine pauses playback.
    var onArrivalPauseMusic: (() -> Void)?

    private let locationManager = CLLocationManager()
    private let delegateProxy = CommuteLocationDelegateProxy()
    private let speechSynthesizer = AVSpeechSynthesizer()
    private var smoothedSpeedMPS: Double = 8.3 // ~30 km/h fallback bus/train speed before GPS speed stabilizes
    private var placeSearchTask: Task<Void, Never>?

    private init() {
        loadPreferences()
        delegateProxy.onAuthChange = { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.authorizationStatus = status
                if status == .authorizedWhenInUse {
                    self.locationManager.requestAlwaysAuthorization()
                }
                if self.isTracking && (status == .authorizedAlways || status == .authorizedWhenInUse) {
                    self.locationManager.allowsBackgroundLocationUpdates = true
                    self.locationManager.startUpdatingLocation()
                }
            }
        }
        delegateProxy.onLocationUpdate = { [weak self] location in
            Task { @MainActor [weak self] in
                self?.handleLocationUpdate(location)
            }
        }
        locationManager.delegate = delegateProxy
        locationManager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        locationManager.distanceFilter = 5
        locationManager.pausesLocationUpdatesAutomatically = false
        authorizationStatus = locationManager.authorizationStatus
    }

    private func loadPreferences() {
        let savedRadius = UserDefaults.standard.double(forKey: "jh_commute_radius")
        if savedRadius >= 50 {
            triggerRadiusMeters = savedRadius
        } else {
            triggerRadiusMeters = 100
        }
        if let langRaw = UserDefaults.standard.string(forKey: "jh_commute_lang"),
           let lang = AnnouncementLanguage(rawValue: langRaw) {
            announcementLanguage = lang
        }
    }

    // MARK: - Permissions

    func requestLocationPermissions() {
        switch locationManager.authorizationStatus {
        case .notDetermined:
            locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            locationManager.requestAlwaysAuthorization()
        default:
            break
        }
        requestNotificationPermission()
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    // MARK: - Start / Stop Commute Alarm

    func startAlarm(for destination: CommuteDestination) {
        requestLocationPermissions()
        activeDestination = destination
        hasArrived = false
        arrivedDestinationName = ""
        isTracking = true

        // Enable background location updates (supported by UIBackgroundModes: location in Info.plist)
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        locationManager.startUpdatingLocation()

        if let loc = currentLocation {
            updateMetrics(from: loc)
        }
        Haptics.success()
    }

    func stopAlarm() {
        isTracking = false
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false
        locationManager.showsBackgroundLocationIndicator = false
        activeDestination = nil
        distanceMeters = nil
        estimatedETASeconds = nil
        speechSynthesizer.stopSpeaking(at: .immediate)
    }

    func dismissArrivalAlert(resumeMusic: Bool) {
        hasArrived = false
        speechSynthesizer.stopSpeaking(at: .immediate)
        stopAlarm()
        if resumeMusic {
            AudioPlayerEngine.shared.configureAudioSession()
            AudioPlayerEngine.shared.resume()
        }
    }

    // MARK: - Formatted Live Readouts

    var formattedDistance: String {
        guard let dist = distanceMeters else { return "Acquiring GPS..." }
        if dist < 1000 {
            return "\(Int(dist.rounded())) m"
        }
        return String(format: "%.2f km", dist / 1000.0)
    }

    var formattedETA: String {
        guard let eta = estimatedETASeconds, eta.isFinite else { return "--" }
        if eta < 60 {
            return "< 1 min"
        }
        let mins = Int((eta / 60.0).rounded())
        if mins < 60 {
            return "\(mins) min"
        }
        let hrs = mins / 60
        let remMins = mins % 60
        return "\(hrs)h \(remMins)m"
    }

    // MARK: - Location Updates Handling

    private func handleLocationUpdate(_ location: CLLocation) {
        currentLocation = location
        if location.speed > 0.8 {
            // Smooth rolling speed average for stable ETA
            smoothedSpeedMPS = (smoothedSpeedMPS * 0.6) + (location.speed * 0.4)
        }
        guard isTracking, activeDestination != nil else { return }
        updateMetrics(from: location)
    }

    private func updateMetrics(from location: CLLocation) {
        guard let dest = activeDestination else { return }
        let dist = location.distance(from: dest.location)
        distanceMeters = dist
        let speed = max(smoothedSpeedMPS, 2.5)
        estimatedETASeconds = dist / speed

        if dist <= triggerRadiusMeters && !hasArrived {
            triggerArrival(for: dest)
        }
    }

    // MARK: - Arrival Action (Pause Music -> Haptic -> Notification -> Voice Announcement -> Alert)

    private func triggerArrival(for destination: CommuteDestination) {
        hasArrived = true
        arrivedDestinationName = destination.name
        isTracking = false
        locationManager.stopUpdatingLocation()
        locationManager.allowsBackgroundLocationUpdates = false

        // 1. Automatically pause currently playing music
        onArrivalPauseMusic?()
        AudioPlayerEngine.shared.pause()

        // 2. Strong haptic vibration pattern
        Haptics.arrivalAlert()

        // 3. Fire high-priority local notification
        sendArrivalNotification(for: destination)

        // 4. Announce arrival aloud via offline AVSpeechSynthesizer
        announceArrival(stopName: destination.name, language: announcementLanguage)
    }

    private func sendArrivalNotification(for destination: CommuteDestination) {
        let content = UNMutableNotificationContent()
        content.title = "Approaching Your Stop!"
        content.subtitle = destination.name
        content.body = "You are within \(Int(triggerRadiusMeters))m of \(destination.name). Music has been paused."
        content.sound = .default
        if #available(iOS 15.0, *) {
            content.interruptionLevel = .timeSensitive
        }

        let request = UNNotificationRequest(
            identifier: "jh_commute_arrival_\(UUID().uuidString)",
            content: content,
            trigger: nil // Deliver immediately
        )
        UNUserNotificationCenter.current().add(request)
    }

    func testVoice(language: AnnouncementLanguage? = nil) {
        let targetLang = language ?? announcementLanguage
        let sampleStop = activeDestination?.name ?? "Colombo Fort Station"
        announceArrival(stopName: sampleStop, language: targetLang)
    }

    func announceArrival(stopName: String, language: AnnouncementLanguage) {
        // Ensure audio session allows clear spoken output even when backgrounded
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
            try session.setActive(true)
        } catch {
            print("[CommuteAlarmService] Speech audio session error: \(error)")
        }

        speechSynthesizer.stopSpeaking(at: .immediate)

        let sinhalaText = "ඔබගේ නැවතුමට ළඟා වී ඇත. \(stopName)."
        let englishText = "Attention! You are approaching your stop, \(stopName)."

        switch language {
        case .sinhala:
            speak(text: sinhalaText, languageCode: "si-LK")
        case .english:
            speak(text: englishText, languageCode: "en-US")
        case .both:
            speak(text: sinhalaText, languageCode: "si-LK")
            speak(text: englishText, languageCode: "en-US")
        }
    }

    private func speak(text: String, languageCode: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: languageCode)
            ?? AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        utterance.pitchMultiplier = 1.0
        utterance.volume = 1.0
        utterance.postUtteranceDelay = 0.35
        speechSynthesizer.speak(utterance)
    }

    // MARK: - Destination Search (Map Links / Coordinates -> MKLocalSearch -> Nominatim Fallback)

    func searchPlaces(query: String) {
        placeSearchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            searchError = nil
            isSearchingPlaces = false
            return
        }

        // 1. Direct coordinate or Google Maps / Apple Maps URL detection
        if let parsed = parseCoordinatesOrMapsLink(trimmed) {
            searchResults = [parsed]
            searchError = nil
            isSearchingPlaces = false
            return
        }

        isSearchingPlaces = true
        searchError = nil

        placeSearchTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: 280_000_000)
            guard !Task.isCancelled else { return }

            // 2. Primary: Apple MKLocalSearch
            let mkResults = await self.performMKLocalSearch(query: trimmed)
            guard !Task.isCancelled else { return }

            if !mkResults.isEmpty {
                self.searchResults = mkResults
                self.isSearchingPlaces = false
                return
            }

            // 3. Fallback: OpenStreetMap Nominatim
            let nominatimResults = await self.performNominatimSearch(query: trimmed)
            guard !Task.isCancelled else { return }

            self.searchResults = nominatimResults
            if nominatimResults.isEmpty {
                self.searchError = "No stops or places found for \"\(trimmed)\". Try pasting a Google/Apple Maps link or coordinates."
            }
            self.isSearchingPlaces = false
        }
    }

    private func performMKLocalSearch(query: String) async -> [CommuteDestination] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let current = currentLocation {
            request.region = MKCoordinateRegion(
                center: current.coordinate,
                latitudinalMeters: 80_000,
                longitudinalMeters: 80_000
            )
        }
        let search = MKLocalSearch(request: request)
        do {
            let response = try await search.start()
            return response.mapItems.prefix(10).map { item in
                let coord = item.placemark.coordinate
                let name = item.name ?? item.placemark.name ?? query
                let subtitleParts = [
                    item.placemark.thoroughfare,
                    item.placemark.locality,
                    item.placemark.administrativeArea,
                    item.placemark.country
                ].compactMap { $0 }.filter { !$0.isEmpty }
                return CommuteDestination(
                    id: "mk_\(coord.latitude)_\(coord.longitude)_\(name)",
                    name: name,
                    subtitle: subtitleParts.joined(separator: ", "),
                    latitude: coord.latitude,
                    longitude: coord.longitude
                )
            }
        } catch {
            return []
        }
    }

    private struct NominatimPlace: Decodable {
        let place_id: Int
        let display_name: String
        let lat: String
        let lon: String
        let name: String?
    }

    private func performNominatimSearch(query: String) async -> [CommuteDestination] {
        var components = URLComponents(string: "https://nominatim.openstreetmap.org/search")
        components?.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: "8"),
            URLQueryItem(name: "addressdetails", value: "1")
        ]
        guard let url = components?.url else { return [] }
        var request = URLRequest(url: url)
        request.setValue("JHMusic-iOS/1.0 (CommuteStopAlarm)", forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let places = try? JSONDecoder().decode([NominatimPlace].self, from: data) else {
            return []
        }

        return places.compactMap { place in
            guard let lat = Double(place.lat), let lon = Double(place.lon) else { return nil }
            let parts = place.display_name.components(separatedBy: ", ")
            let title = (place.name?.isEmpty == false ? place.name! : parts.first) ?? query
            let subtitle = parts.dropFirst().prefix(3).joined(separator: ", ")
            return CommuteDestination(
                id: "osm_\(place.place_id)",
                name: title,
                subtitle: subtitle,
                latitude: lat,
                longitude: lon
            )
        }
    }

    /// Parses raw coordinates ("6.9271, 79.8612"), Google Maps URLs, and Apple Maps URLs.
    func parseCoordinatesOrMapsLink(_ input: String) -> CommuteDestination? {
        let patterns: [String] = [
            #"@(-?\d+\.\d+),(-?\d+\.\d+)"#,              // Google Maps @lat,lng
            #"!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)"#,          // Google Maps !3dlat!4dlng
            #"[?&](?:q|ll|destination)=(-?\d+\.\d+),(-?\d+\.\d+)"#, // Apple/Google Maps query params
            #"^\s*(-?\d+\.\d+)\s*,\s*(-?\d+\.\d+)\s*$"#  // Raw "lat, lng"
        ]

        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: input, range: NSRange(input.startIndex..<input.endIndex, in: input)),
               match.numberOfRanges >= 3 {
                let ns = input as NSString
                if let lat = Double(ns.substring(with: match.range(at: 1))),
                   let lon = Double(ns.substring(with: match.range(at: 2))),
                   (-90...90).contains(lat), (-180...180).contains(lon) {
                    var label = "Pinned Stop"
                    if let url = URL(string: input),
                       let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                       let qName = comps.queryItems?.first(where: { $0.name == "q" })?.value,
                       !qName.contains(",") {
                        label = qName.replacingOccurrences(of: "+", with: " ")
                    }
                    return CommuteDestination(
                        id: "coord_\(lat)_\(lon)",
                        name: label,
                        subtitle: String(format: "%.5f, %.5f", lat, lon),
                        latitude: lat,
                        longitude: lon
                    )
                }
            }
        }
        return nil
    }
}
