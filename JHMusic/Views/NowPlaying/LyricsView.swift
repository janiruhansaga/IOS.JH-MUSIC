import SwiftUI
import UniformTypeIdentifiers

struct LyricsView: View {
    let track: Track

    @State private var result: LyricsResult?
    @State private var isLoading = true
    @State private var showLRCImporter = false
    @State private var importError: String?

    private let player = AudioPlayerEngine.shared

    private var activeLineIndex: Int? {
        guard let lines = result?.syncedLines, !lines.isEmpty else { return nil }
        let now = player.currentTime + 0.15
        return lines.lastIndex(where: { $0.timestamp <= now })
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                if let source = result?.source {
                    Label(source.rawValue, systemImage: result?.isSynced == true ? "waveform.badge.mic" : "doc.plaintext")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(JHColors.accentSecondary)
                } else {
                    Text("Lyrics")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.65))
                }

                Spacer()

                Button {
                    showLRCImporter = true
                } label: {
                    Label("Import .lrc", systemImage: "doc.badge.plus")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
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
                        ProgressView()
                            .tint(.white)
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
                    VStack(spacing: 14) {
                        Image(systemName: "text.quote")
                            .font(.system(size: 38))
                            .foregroundStyle(.white.opacity(0.45))
                        Text("No lyrics found on LRCLIB for this track.")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.75))
                            .multilineTextAlignment(.center)
                        Button {
                            showLRCImporter = true
                        } label: {
                            Label("Import Local .lrc File", systemImage: "folder.badge.plus")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.black)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 10)
                                .background(JHColors.accentGradient, in: Capsule())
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
