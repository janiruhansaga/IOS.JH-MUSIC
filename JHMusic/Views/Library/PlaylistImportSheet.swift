import SwiftUI
import SwiftData

enum PlaylistImportSource: String, Identifiable {
    case spotify = "Spotify"
    case youtube = "YouTube / YouTube Music"

    var id: String { rawValue }

    var placeholderURL: String {
        switch self {
        case .spotify:
            return "https://open.spotify.com/playlist/..."
        case .youtube:
            return "https://music.youtube.com/playlist?list=..."
        }
    }

    var helperText: String {
        switch self {
        case .spotify:
            return "Paste any public Spotify playlist link. JH Music parses each track's title & artist, matches them live on YouTube Music, and saves a new local playlist."
        case .youtube:
            return "Paste any public YouTube or YouTube Music playlist URL. JH Music fetches all full songs and saves them into a new local playlist."
        }
    }
}

struct PlaylistImportSheet: View {
    let source: PlaylistImportSource

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var urlInput = ""
    @State private var isImporting = false
    @State private var progress = PlaylistImportProgress()
    @State private var errorMessage: String?
    @State private var importTask: Task<Void, Never>?

    private let appState = AppState.shared

    var body: some View {
        NavigationStack {
            ZStack {
                JHColors.baseBackground.ignoresSafeArea()

                VStack(spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Import from \(source.rawValue)", systemImage: source == .spotify ? "music.note.tv.fill" : "play.rectangle.fill")
                            .font(.headline)
                            .foregroundStyle(.white)

                        Text(source.helperText)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))

                        TextField(source.placeholderURL, text: $urlInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)

                    if isImporting || progress.isCompleted {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(progress.playlistTitle.isEmpty ? "Importing..." : progress.playlistTitle)
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                Spacer()
                                if progress.totalCount > 0 {
                                    Text("\(progress.processedCount)/\(progress.totalCount)")
                                        .font(.caption.monospacedDigit().weight(.bold))
                                        .foregroundStyle(JHColors.accentSecondary)
                                }
                            }

                            ProgressView(value: progress.totalCount > 0 ? progress.fraction : 0.15)
                                .tint(JHColors.accentSecondary)

                            if !progress.currentItemTitle.isEmpty {
                                Text(progress.currentItemTitle)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(2)
                            }

                            HStack(spacing: 14) {
                                Label("Matched: \(progress.matchedCount)", systemImage: "checkmark.circle.fill")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.green)

                                if progress.failedCount > 0 {
                                    Label("Skipped: \(progress.failedCount)", systemImage: "exclamationmark.circle")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 16)
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                    }

                    Spacer()

                    if progress.isCompleted {
                        Button {
                            dismiss()
                        } label: {
                            Text("Done")
                                .font(.headline)
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(JHColors.accentGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    } else {
                        Button {
                            startImport()
                        } label: {
                            HStack(spacing: 8) {
                                if isImporting {
                                    ProgressView().tint(.black)
                                }
                                Text(isImporting ? "Importing Playlist..." : "Start Import")
                                    .font(.headline)
                            }
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .frame(height: 52)
                            .background(
                                urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImporting
                                    ? AnyShapeStyle(Color.white.opacity(0.25))
                                    : AnyShapeStyle(JHColors.accentGradient),
                                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                            )
                        }
                        .disabled(urlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isImporting)
                    }
                }
                .padding(16)
            }
            .navigationTitle("\(source.rawValue) Importer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") {
                        importTask?.cancel()
                        dismiss()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            importTask?.cancel()
        }
    }

    private func startImport() {
        let trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        errorMessage = nil
        isImporting = true
        progress = PlaylistImportProgress()

        importTask = Task {
            do {
                let result: (title: String, tracks: [Track])
                switch source {
                case .spotify:
                    result = try await PlaylistImporterService.shared.importSpotifyPlaylist(urlString: trimmed) { p in
                        Task { @MainActor in
                            self.progress = p
                        }
                    }
                case .youtube:
                    result = try await PlaylistImporterService.shared.importYouTubePlaylist(urlString: trimmed) { p in
                        Task { @MainActor in
                            self.progress = p
                        }
                    }
                }

                guard !result.tracks.isEmpty else {
                    errorMessage = "No matching tracks could be saved."
                    isImporting = false
                    return
                }

                LibraryRepository.createPlaylist(
                    name: result.title,
                    details: "Imported from \(source.rawValue) (\(result.tracks.count) tracks)",
                    initialTracks: result.tracks,
                    in: modelContext
                )
                isImporting = false
                Haptics.success()
                appState.showToast("Saved playlist \"\(result.title)\"")
            } catch {
                if !(error is CancellationError) {
                    errorMessage = error.localizedDescription
                }
                isImporting = false
            }
        }
    }
}
