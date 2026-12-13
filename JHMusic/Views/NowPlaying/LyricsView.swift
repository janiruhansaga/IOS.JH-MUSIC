import SwiftUI
import UniformTypeIdentifiers

struct LyricsView: View {
    let track: Track

    @State private var result: LyricsResult?
    @State private var isLoading = true
    @State private var showLRCImporter = false
    @State private var showManualSearch = false
    @State private var showCustomEditor = false
    @State private var showQuoteCardMaker = false

    @State private var manualTitle = ""
    @State private var manualArtist = ""
    @State private var customLyricsDraft = ""
    @State private var importError: String?

    private let player = AudioPlayerEngine.shared

    private var activeLineIndex: Int? {
        guard let lines = result?.syncedLines, !lines.isEmpty else { return nil }
        let now = player.currentTime + 0.15
        return lines.lastIndex(where: { $0.timestamp <= now })
    }

    private var quotableLines: [String] {
        if let synced = result?.syncedLines, !synced.isEmpty {
            return synced.map(\.text)
        }
        if let plain = result?.plainLyrics {
            return plain
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return []
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                if let source = result?.source {
                    Label(source.rawValue, systemImage: result?.isSynced == true ? "waveform.badge.mic" : "doc.plaintext")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(JHColors.accentSecondary)
                        .lineLimit(1)
                } else {
                    Text("Lyrics")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.65))
                }

                Spacer()

                if !quotableLines.isEmpty {
                    Button {
                        Haptics.light()
                        showQuoteCardMaker = true
                    } label: {
                        Image(systemName: "photo.artframe")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .accessibilityLabel("Create Lyrics Quote Card")
                }

                Menu {
                    Button {
                        manualTitle = track.title
                        manualArtist = track.artist
                        showManualSearch = true
                    } label: {
                        Label("Manual Lyrics Search", systemImage: "magnifyingglass")
                    }

                    Button {
                        if let existing = result?.plainLyrics {
                            customLyricsDraft = existing
                        } else if let synced = result?.syncedLines, !synced.isEmpty {
                            customLyricsDraft = synced.map { "[\($0.formattedTimestamp).00] \($0.text)" }.joined(separator: "\n")
                        } else {
                            customLyricsDraft = ""
                        }
                        showCustomEditor = true
                    } label: {
                        Label("Edit / Paste Custom Lyrics", systemImage: "square.and.pencil")
                    }

                    Button {
                        showLRCImporter = true
                    } label: {
                        Label("Import Local .lrc File", systemImage: "doc.badge.plus")
                    }

                    if !quotableLines.isEmpty {
                        Divider()
                        Button {
                            showQuoteCardMaker = true
                        } label: {
                            Label("Create Lyrics Quote Card", systemImage: "photo.artframe")
                        }
                    }
                } label: {
                    Label("Options", systemImage: "ellipsis.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }

            if let importError {
                Text(importError)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }

            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView().tint(.white)
                        Text("Fetching synced lyrics from LRCLIB...")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let result, result.isSynced {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 18) {
                                ForEach(Array(result.syncedLines.enumerated()), id: \.element.id) { index, line in
                                    let isActive = index == activeLineIndex
                                    Button {
                                        Haptics.selection()
                                        player.seek(to: line.timestamp)
                                    } label: {
                                        Text(line.text)
                                            .font(isActive ? .title2.weight(.bold) : .title3.weight(.semibold))
                                            .foregroundStyle(isActive ? .white : .white.opacity(0.38))
                                            .multilineTextAlignment(.leading)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .scaleEffect(isActive ? 1.02 : 1.0, anchor: .leading)
                                            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isActive)
                                    }
                                    .buttonStyle(.plain)
                                    .id(line.id)
                                    .accessibilityHint("Tap to jump to \(line.formattedTimestamp)")
                                }
                            }
                            .padding(.vertical, 40)
                            .padding(.horizontal, 4)
                        }
                        .onChange(of: activeLineIndex) { _, newIdx in
                            guard let idx = newIdx, idx < result.syncedLines.count else { return }
                            player.updateActiveLyricLine(result.syncedLines[idx].text)
                            withAnimation(.easeInOut(duration: 0.4)) {
                                proxy.scrollTo(result.syncedLines[idx].id, anchor: .center)
                            }
                        }
                    }
                } else if let plain = result?.plainLyrics, !plain.isEmpty {
                    ScrollView(.vertical, showsIndicators: false) {
                        Text(plain)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineSpacing(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                    }
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "text.quote")
                            .font(.system(size: 36))
                            .foregroundStyle(.white.opacity(0.45))
                        Text("No lyrics found automatically.")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.75))
                        HStack(spacing: 10) {
                            Button {
                                manualTitle = track.title
                                manualArtist = track.artist
                                showManualSearch = true
                            } label: {
                                Label("Manual Search", systemImage: "magnifyingglass")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.black)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(JHColors.accentGradient, in: Capsule())
                            }
                            Button {
                                customLyricsDraft = ""
                                showCustomEditor = true
                            } label: {
                                Label("Paste Lyrics", systemImage: "square.and.pencil")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(.ultraThinMaterial, in: Capsule())
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .padding(16)
        .jhSurface(cornerRadius: 24, style: .liquidGlass)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: track.id) {
            isLoading = true
            importError = nil
            result = await LyricsService.shared.fetchLyrics(for: track)
            isLoading = false
        }
        .alert("Manual Lyrics Search", isPresented: $showManualSearch) {
            TextField("Song Title", text: $manualTitle)
            TextField("Artist Name (optional)", text: $manualArtist)
            Button("Search") {
                isLoading = true
                Task {
                    let found = await LyricsService.shared.manualSearchLyrics(
                        title: manualTitle,
                        artist: manualArtist,
                        for: track.id
                    )
                    result = found
                    importError = found == nil ? "No lyrics found for that search." : nil
                    isLoading = false
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showCustomEditor) {
            NavigationStack {
                ZStack {
                    JHColors.baseBackground.ignoresSafeArea()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Paste plain text or timed LRC lyrics (e.g. [00:15.20] Line one)")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.68))
                        TextEditor(text: $customLyricsDraft)
                            .scrollContentBackground(.hidden)
                            .foregroundStyle(.white)
                            .padding(10)
                            .background(JHColors.standardCard, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .padding(16)
                }
                .navigationTitle("Custom Lyrics")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") { showCustomEditor = false }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Save") {
                            Task {
                                if let saved = try? await LyricsService.shared.saveCustomLyrics(content: customLyricsDraft, for: track.id) {
                                    result = saved
                                    Haptics.success()
                                }
                                showCustomEditor = false
                            }
                        }
                        .fontWeight(.bold)
                    }
                }
            }
            .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showQuoteCardMaker) {
            LyricsQuoteCardSheet(track: track, availableLines: quotableLines)
        }
        .fileImporter(
            isPresented: $showLRCImporter,
            allowedContentTypes: [
                UTType(filenameExtension: "lrc") ?? .plainText,
                .plainText
            ],
            allowsMultipleSelection: false
        ) { fileResult in
            switch fileResult {
            case .success(let urls):
                guard let url = urls.first else { return }
                Task {
                    do {
                        let imported = try await LyricsService.shared.importLocalLRC(from: url, for: track.id)
                        result = imported
                        importError = nil
                        Haptics.success()
                    } catch {
                        importError = "Could not import .lrc: \(error.localizedDescription)"
                    }
                }
            case .failure(let error):
                importError = error.localizedDescription
            }
        }
    }
}
