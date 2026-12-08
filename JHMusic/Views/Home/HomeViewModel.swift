import Foundation
import SwiftData

@MainActor
@Observable
final class HomeViewModel {
    var selectedMood: MoodChip = .all
    var newReleases: [Track] = []
    var sinhalaDrops: [Track] = []
    var becauseYouListened: [Track] = []
    var seededTrackTitle: String?
    var homeShelves: [HomeShelf] = []
    var moodShelves: [HomeShelf] = []

    var isLoading: Bool = false
    var isLoadingMood: Bool = false
    var errorMessage: String?

    private var hasLoadedInitial = false

    func loadInitialIfNeeded(modelContext: ModelContext) async {
        guard !hasLoadedInitial else { return }
        hasLoadedInitial = true
        await refreshHome(modelContext: modelContext)
    }

    func refreshHome(modelContext: ModelContext) async {
        isLoading = true
        errorMessage = nil

        let seedTrack = LibraryRepository.mostRecentOnlineTrack(in: modelContext)
        seededTrackTitle = seedTrack?.title

        async let newReleasesTask = InnerTubeClient.shared.fetchNewReleases()
        async let sinhalaTask = InnerTubeClient.shared.fetchJustDroppedSinhala()
        async let shelvesTask = InnerTubeClient.shared.fetchHomeAndExploreShelves()
        async let relatedTask: [Track] = {
            if let seed = seedTrack {
                return await InnerTubeClient.shared.fetchRelatedTracks(videoId: seed.id, limit: 18)
            }
            return []
        }()

        let (releases, sinhala, shelves, related) = await (newReleasesTask, sinhalaTask, shelvesTask, relatedTask)

        newReleases = releases
        sinhalaDrops = sinhala
        homeShelves = shelves
        becauseYouListened = related

        if releases.isEmpty && sinhala.isEmpty && shelves.isEmpty {
            errorMessage = "Unable to load live music feeds. Check your internet connection and tap Retry."
        }

        isLoading = false
    }

    func selectMood(_ mood: MoodChip, modelContext: ModelContext) async {
        selectedMood = mood
        Haptics.selection()

        if mood == .all {
            moodShelves = []
            if newReleases.isEmpty && homeShelves.isEmpty {
                await refreshHome(modelContext: modelContext)
            }
            return
        }

        isLoadingMood = true
        errorMessage = nil
        let fetched = await InnerTubeClient.shared.fetchMoodShelves(for: mood)
        moodShelves = fetched
        if fetched.isEmpty {
            errorMessage = "Could not load \(mood.rawValue) tracks right now."
        }
        isLoadingMood = false
    }

    func refreshBecauseYouListened(for track: Track) async {
        guard !track.isLocal else { return }
        seededTrackTitle = track.title
        let related = await InnerTubeClient.shared.fetchRelatedTracks(videoId: track.id, limit: 18)
        if !related.isEmpty {
            becauseYouListened = related
        }
    }

    var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good Morning"
        case 12..<17: return "Good Afternoon"
        case 17..<22: return "Good Evening"
        default: return "Late Night Vibes"
        }
    }
}
