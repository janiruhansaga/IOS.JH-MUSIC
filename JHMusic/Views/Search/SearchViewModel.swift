import Foundation
import SwiftData

@MainActor
@Observable
final class SearchViewModel {
    var query: String = ""
    var selectedFilter: SearchFilter = .songs
    var suggestions: [String] = []
    var results = SearchResultsBundle()
    var isSearching: Bool = false
    var hasSearched: Bool = false
    var errorMessage: String?

    private var suggestionTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?

    func onQueryChanged(_ newValue: String) {
        suggestionTask?.cancel()
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            suggestions = []
            hasSearched = false
            results = SearchResultsBundle()
            errorMessage = nil
            return
        }

        suggestionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled, let self else { return }
            let fetched = await InnerTubeClient.shared.fetchSearchSuggestions(query: trimmed)
            guard !Task.isCancelled else { return }
            self.suggestions = fetched
        }
    }

    func executeSearch(modelContext: ModelContext, overrideQuery: String? = nil) {
        if let overrideQuery {
            query = overrideQuery
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        LibraryRepository.saveSearchQuery(trimmed, in: modelContext)
        suggestions = []
        searchTask?.cancel()
        isSearching = true
        hasSearched = true
        errorMessage = nil

        let filter = selectedFilter
        searchTask = Task { [weak self] in
            guard let self else { return }
            let bundle = await InnerTubeClient.shared.search(query: trimmed, filter: filter)
            guard !Task.isCancelled else { return }
            self.results = bundle
            self.isSearching = false
            if bundle.tracks.isEmpty && bundle.albums.isEmpty && bundle.artists.isEmpty {
                self.errorMessage = "No \(filter.rawValue.lowercased()) found for \"\(trimmed)\"."
            }
        }
    }

    func selectFilter(_ filter: SearchFilter, modelContext: ModelContext) {
        selectedFilter = filter
        Haptics.selection()
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            executeSearch(modelContext: modelContext)
        }
    }
}
