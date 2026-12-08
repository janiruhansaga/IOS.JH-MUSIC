# JH Music (Native iOS 17+ SwiftUI)

A production-ready native iOS music streaming & offline player built with **Swift**, **SwiftUI (iOS 17+)**, **MVVM**, **Swift Concurrency (`async`/`await`)**, **SwiftData**, **AVFoundation / AVAudioEngine**, **MediaPlayer**, **CoreLocation**, **MapKit**, and **AVSpeechSynthesizer**.

## Highlights

- **Apple Liquid Glass UI & Standard Dark UI**: Toggleable in Settings between translucent `.ultraThinMaterial` glass surfaces with specular luminous borders and dynamic blurred artwork backdrops, or matte high-contrast Standard Dark UI.
- **Zero-Account Guest Mode + Optional Cloud Sync**: Start immediately as a Guest (zero cloud calls; 100% private SwiftData storage), or sign in with Google (Firebase Auth + GoogleSignIn-iOS) or Apple (`AuthenticationServices`) to sync Favorites & Custom Playlists via Cloud Firestore.
- **Direct On-Device InnerTube Streaming Engine (No API Key Required)**:
  - Live **New Releases** (parallel fetch of `FEmusic_new_releases_videos`, `FEmusic_new_releases`, `FEmusic_explore` merged with upload-date-sorted YouTube music drops).
  - **Just Dropped • Sinhala** (`gl = LK`, upload-date sorted).
  - **Because You Listened** (`youtubei/v1/next` seeded from most recently played online track).
  - Personalized & regional shelves (`FEmusic_home`, `FEmusic_explore`) and 10 live **Mood & Genre chips**.
  - **Search** with real-time `music/get_search_suggestions`, SwiftData Search History, and filter chips (**Songs**, **Latest** sorted strictly by Upload Date with publish timestamps, **Videos**, **Albums**, **Artists**).
- **Hybrid Audio Engine & Lock Screen Controls**:
  - Instant streaming via `AVPlayer` + concurrent cache handoff to `AVAudioEngine` + `AVAudioUnitEQ` (5-band parametric EQ at `60Hz / 230Hz / 910Hz / 3.6kHz / 14kHz` + dedicated 80Hz Low-Shelf Bass Boost).
  - Full background playback (`UIBackgroundModes: audio`), Lock Screen / Control Center / Dynamic Island metadata & scrubbing via `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter`.
- **Synced Lyrics**: Auto-fetched from LRCLIB (synced LRC + plain fallback), real-time auto-scroll, tap-to-seek, plus **Import Local `.lrc` File**.
- **Bus & Train Destination Stop Alarm**:
  - Search stops via Apple `MKLocalSearch` + OpenStreetMap Nominatim fallback + pasted Google/Apple Maps URLs or coordinates + saved **Recent Stops**.
  - Background GPS tracking (`UIBackgroundModes: location`) with live animated radar, distance, and ETA.
  - Entering the alert radius (default `100m`, configurable `50m–2km`) automatically pauses music, triggers strong haptics, sends a high-priority local notification, announces arrival offline via `AVSpeechSynthesizer` (**Sinhala**, **English**, or **Both**), and presents an Arrival Alert dialog.
- **Library, Offline Downloads, Local Audio & Playlist Importers**:
  - Offline Downloads (`Documents/OfflineAudio/`), preserved when clearing streaming cache.
  - Local Device Audio importer (`MP3`, `M4A`, `WAV`) via iOS Files picker.
  - **Public Spotify Playlist Importer** and **YouTube / YouTube Music Playlist Importer** with live progress UI.
- **In-App Update Checker**: Checks a configurable remote `version.json` on launch and manually from Settings.

## Opening & Running in Xcode

1. Open `JHMusic.xcodeproj` in **Xcode 15.3+** / **Xcode 16+** on macOS.
2. Select your Development Team under **Signing & Capabilities** for the `JHMusic` target.
3. Verify **Background Modes** capability includes **Audio, AirPlay, and Picture in Picture** and **Location updates** (already configured in `JHMusic/Resources/Info.plist`).
4. Build and run on an iOS 17+ simulator or physical iPhone.

## Optional: Enabling Google Sign-In & Cloud Firestore Sync

The app compiles and runs out-of-the-box in Guest Mode and Sign in with Apple without any third-party keys. To enable **Google Sign-In + Cloud Firestore**:

1. In Xcode, choose **File → Add Package Dependencies...** and add:
   - `https://github.com/firebase/firebase-ios-sdk` (`FirebaseAuth`, `FirebaseFirestore`)
   - `https://github.com/google/GoogleSignIn-iOS` (`GoogleSignIn`)
2. Download your `GoogleService-Info.plist` from Firebase Console and drag it into `JHMusic/Resources/`.
3. Add your `REVERSED_CLIENT_ID` URL Scheme in **Target → Info → URL Types**.
4. `AuthService.swift` and `CloudSyncService.swift` automatically detect `#if canImport(...)` and activate full Google Sign-In + Firestore sync.

## Project Structure

```text
JHMusic/
├── App/
│   ├── JHMusicApp.swift          # App entry point, SwiftData container, launch hooks
│   └── AppState.swift            # Global navigation, theme, modal & toast state
├── DesignSystem/
│   ├── LiquidGlassTheme.swift    # Apple Liquid Glass & Standard Dark surfaces + backdrop
│   ├── ArtworkImageView.swift    # Cached remote & offline artwork loader
│   └── Haptics.swift             # Tactile & arrival vibration patterns
├── Models/
│   ├── Track.swift               # Track, HomeShelf, MoodChip, SearchFilter, RepeatMode
│   ├── SwiftDataModels.swift     # All 8 local SwiftData @Model entities
│   ├── EqualizerModels.swift     # 5-band EQ presets, Bass Boost & AudioQuality
│   ├── LyricLine.swift           # Synced LRC & plain lyrics models
│   ├── StopAlarmModels.swift     # CommuteDestination & AnnouncementLanguage
│   └── AppSettingsModels.swift   # UIThemeStyle, AppUpdateInfo, UserProfile
├── Services/
│   ├── InnerTubeClient.swift     # Direct YT Music & YouTube InnerTube HTTP client
│   ├── AudioPlayerEngine.swift   # Hybrid AVAudioEngine (EQ) + AVPlayer + MediaPlayer
│   ├── LyricsService.swift       # LRCLIB API + LRC parser + local .lrc importer
│   ├── CommuteAlarmService.swift # CoreLocation + MKLocalSearch + Nominatim + TTS
│   ├── DownloadManager.swift     # True offline audio & artwork downloader
│   ├── CacheManager.swift        # Streaming cache size & safe cache clearing
│   ├── LocalAudioImportService.swift # Local MP3/M4A/WAV Files importer + metadata
│   ├── PlaylistImporterService.swift # Public Spotify & YouTube playlist importers
│   ├── AuthService.swift         # Guest Mode, Google Sign-In & Sign in with Apple
│   ├── CloudSyncService.swift    # Cloud Firestore sync (zero calls in Guest Mode)
│   ├── UpdateCheckerService.swift# Remote version.json semantic update checker
│   ├── LibraryRepository.swift   # SwiftData CRUD helpers for library entities
│   └── FilePaths.swift           # Sandboxed Documents & Caches directories
├── Views/
│   ├── MainTabView.swift         # 4-tab layout, Mini Player, global sheets & alerts
│   ├── Onboarding/WelcomeView.swift
│   ├── MiniPlayer/MiniPlayerBar.swift
│   ├── Home/{HomeView.swift, HomeViewModel.swift}
│   ├── Search/{SearchView.swift, SearchViewModel.swift}
│   ├── NowPlaying/{NowPlayingView.swift, LyricsView.swift, EqualizerView.swift, QueueSheetView.swift}
│   ├── Commute/CommuteStopAlarmView.swift
│   ├── Library/{LibraryView.swift, PlaylistDetailView.swift, AddToPlaylistSheet.swift, PlaylistImportSheet.swift}
│   ├── Settings/SettingsView.swift
│   └── Shared/TrackRowView.swift
└── Resources/
    ├── Info.plist
    └── Assets.xcassets
```
