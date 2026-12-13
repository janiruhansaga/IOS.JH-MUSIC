import Foundation
import AVFoundation
import SwiftData
import UserNotifications
#if canImport(FirebaseFirestore)
import FirebaseFirestore
#endif

// MARK: - Social & Chat Models

struct LiveFriendActivity: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var displayName: String
    var handle: String
    var isOnline: Bool
    var currentTrack: Track?
    var lastUpdated: Date
}

struct CommunityPublicPlaylist: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
    var authorName: String
    var details: String
    var likesCount: Int
    var rank: Int
    var tracks: [Track]
}

enum ChatRoomKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case direct = "Direct"
    case group = "Groups"
    case community = "Communities"

    var id: String { rawValue }
}

struct ChatRoomSettings: Codable, Equatable, Sendable {
    var adminsOnlyMessaging: Bool = false
    var allowMemberInvites: Bool = true
    var allowPublicJoin: Bool = true
}

enum ChatMessageKind: String, Codable, Sendable {
    case text
    case photo
    case voice
    case sharedTrack
}

struct ChatMessage: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let senderId: String
    let senderName: String
    var kind: ChatMessageKind
    var text: String
    var replyToMessageId: String?
    var replyPreviewText: String?
    var mentions: [String]
    var mediaFileName: String?
    var isOneTimeView: Bool
    var hasBeenViewed: Bool
    var voiceDuration: TimeInterval
    var sharedTrack: Track?
    var createdAt: Date

    init(
        id: String = UUID().uuidString,
        senderId: String,
        senderName: String,
        kind: ChatMessageKind = .text,
        text: String = "",
        replyToMessageId: String? = nil,
        replyPreviewText: String? = nil,
        mentions: [String] = [],
        mediaFileName: String? = nil,
        isOneTimeView: Bool = false,
        hasBeenViewed: Bool = false,
        voiceDuration: TimeInterval = 0,
        sharedTrack: Track? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.senderId = senderId
        self.senderName = senderName
        self.kind = kind
        self.text = text
        self.replyToMessageId = replyToMessageId
        self.replyPreviewText = replyPreviewText
        self.mentions = mentions
        self.mediaFileName = mediaFileName
        self.isOneTimeView = isOneTimeView
        self.hasBeenViewed = hasBeenViewed
        self.voiceDuration = voiceDuration
        self.sharedTrack = sharedTrack
        self.createdAt = createdAt
    }
}

struct ChatRoom: Identifiable, Codable, Hashable, Sendable {
    let id: String
    var name: String
    var kind: ChatRoomKind
    var subtitle: String
    var members: [String]
    var adminIds: [String]
    var settings: ChatRoomSettings
    var messages: [ChatMessage]
    var updatedAt: Date

    static func == (lhs: ChatRoom, rhs: ChatRoom) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct FriendRequestItem: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let fromName: String
    let fromHandle: String
    let sentAt: Date
}

// MARK: - SocialChatService

@MainActor
@Observable
final class SocialChatService {
    static let shared = SocialChatService()

    var friends: [LiveFriendActivity] = []
    var pendingRequests: [FriendRequestItem] = []
    var rooms: [ChatRoom] = []
    var communityPlaylists: [CommunityPublicPlaylist] = []

    // Voice Recording / Playback inside Chat (auto-pauses JH Music)
    var isRecordingVoice: Bool = false
    var recordingDuration: TimeInterval = 0
    var playingVoiceMessageId: String? = nil

    private var audioRecorder: AVAudioRecorder?
    private var voicePlayer: AVAudioPlayer?
    private var recordTimer: Timer?
    private var currentRecordingFileName: String?
    private var presenceTimer: Timer?

    private var chatStorageURL: URL {
        FilePaths.documentsDirectory.appendingPathComponent("jh_chat_vault.json")
    }

    var chatMediaDirectory: URL {
        let url = FilePaths.documentsDirectory.appendingPathComponent("ChatMedia", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }

    var currentUserId: String {
        AuthService.shared.currentUser?.uid ?? "local_me"
    }

    var currentUserName: String {
        AuthService.shared.currentUser?.displayName ?? "You"
    }

    private struct VaultSnapshot: Codable {
        var rooms: [ChatRoom]
        var friends: [LiveFriendActivity]
        var pendingRequests: [FriendRequestItem]
    }

    private init() {
        loadLocalVault()
        startPresenceHeartbeat()
    }

    // MARK: - Presence & Active Users

    func startPresenceHeartbeat() {
        refreshActiveUsersCount()
        presenceTimer?.invalidate()
        presenceTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshActiveUsersCount()
            }
        }
    }

    func refreshActiveUsersCount() {
        #if canImport(FirebaseFirestore)
        if AuthService.shared.isFirebaseConfigured {
            let db = Firestore.firestore()
            let cutoff = Date().addingTimeInterval(-300)
            Task {
                if let snap = try? await db.collection("presence")
                    .whereField("lastSeen", isGreaterThan: Timestamp(date: cutoff))
                    .getDocuments() {
                    AppState.shared.activeUsersOnline = max(1, snap.documents.count)
                }
            }
            return
        }
        #endif
        let onlineFriends = friends.filter(\.isOnline).count
        AppState.shared.activeUsersOnline = max(1, 1 + onlineFriends)
    }

    func broadcastListeningPresence(track: Track?) {
        guard AppState.shared.shareListeningActivity else { return }
        #if canImport(FirebaseFirestore)
        guard AuthService.shared.isSignedIn, AuthService.shared.isFirebaseConfigured, let user = AuthService.shared.currentUser else { return }
        let db = Firestore.firestore()
        var payload: [String: Any] = [
            "uid": user.uid,
            "displayName": user.displayName,
            "isOnline": true,
            "lastSeen": Timestamp(date: Date())
        ]
        if let track {
            payload["trackId"] = track.id
            payload["trackTitle"] = track.title
            payload["trackArtist"] = track.artist
            payload["trackArtwork"] = track.artworkURL?.absoluteString ?? ""
        } else {
            payload["trackId"] = ""
        }
        db.collection("presence").document(user.uid).setData(payload, merge: true)
        #endif
    }

    // MARK: - Community Public Playlists

    func syncPublicPlaylists(localPublicPlaylists: [PlaylistEntity]) async {
        var combined: [CommunityPublicPlaylist] = []
        for pl in localPublicPlaylists where pl.isPublic && !pl.entries.isEmpty {
            combined.append(
                CommunityPublicPlaylist(
                    id: pl.playlistId,
                    name: pl.name,
                    authorName: pl.authorName,
                    details: pl.details,
                    likesCount: max(1, pl.likesCount),
                    rank: 0,
                    tracks: pl.sortedTracks
                )
            )
        }

        #if canImport(FirebaseFirestore)
        if AuthService.shared.isFirebaseConfigured {
            let db = Firestore.firestore()
            // Push local public playlists if signed in
            if AuthService.shared.isSignedIn {
                for pl in localPublicPlaylists where pl.isPublic {
                    let tracksData: [[String: Any]] = pl.sortedTracks.map { t in
                        [
                            "id": t.id,
                            "title": t.title,
                            "artist": t.artist,
                            "duration": t.duration,
                            "artworkURLString": t.artworkURL?.absoluteString ?? ""
                        ]
                    }
                    try? await db.collection("public_playlists").document(pl.playlistId).setData([
                        "id": pl.playlistId,
                        "name": pl.name,
                        "authorName": pl.authorName,
                        "details": pl.details,
                        "likesCount": pl.likesCount,
                        "tracks": tracksData,
                        "updatedAt": Timestamp(date: Date())
                    ], merge: true)
                }
            }

            if let snapshot = try? await db.collection("public_playlists")
                .order(by: "likesCount", descending: true)
                .limit(to: 20)
                .getDocuments() {
                let existingIDs = Set(combined.map(\.id))
                for doc in snapshot.documents {
                    let data = doc.data()
                    let pid = (data["id"] as? String) ?? doc.documentID
                    guard !existingIDs.contains(pid) else { continue }
                    let rawTracks = data["tracks"] as? [[String: Any]] ?? []
                    let tracks: [Track] = rawTracks.compactMap { item in
                        guard let id = item["id"] as? String else { return nil }
                        return Track(
                            id: id,
                            title: (item["title"] as? String) ?? "Unknown",
                            artist: (item["artist"] as? String) ?? "Unknown",
                            duration: (item["duration"] as? Double) ?? 0,
                            artworkURL: (item["artworkURLString"] as? String).flatMap(URL.init(string:))
                        )
                    }
                    if !tracks.isEmpty {
                        combined.append(CommunityPublicPlaylist(
                            id: pid,
                            name: (data["name"] as? String) ?? "Community Playlist",
                            authorName: (data["authorName"] as? String) ?? "JH Listener",
                            details: (data["details"] as? String) ?? "",
                            likesCount: (data["likesCount"] as? Int) ?? 1,
                            rank: 0,
                            tracks: tracks
                        ))
                    }
                }
            }
        }
        #endif

        let ranked = combined
            .sorted { $0.likesCount > $1.likesCount }
            .enumerated()
            .map { idx, item -> CommunityPublicPlaylist in
                var copy = item
                copy.rank = idx + 1
                return copy
            }
        communityPlaylists = ranked
    }

    // MARK: - Friends & Rooms Management

    func sendFriendRequest(handle: String) {
        let clean = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let newFriend = LiveFriendActivity(
            id: "friend_\(UUID().uuidString)",
            displayName: clean,
            handle: "@\(clean.lowercased().replacingOccurrences(of: " ", with: ""))",
            isOnline: true,
            currentTrack: nil,
            lastUpdated: Date()
        )
        friends.insert(newFriend, at: 0)
        // Automatically open a 1-on-1 Direct Message room
        let dm = ChatRoom(
            id: "dm_\(newFriend.id)",
            name: newFriend.displayName,
            kind: .direct,
            subtitle: newFriend.handle,
            members: [currentUserName, newFriend.displayName],
            adminIds: [currentUserId],
            settings: ChatRoomSettings(adminsOnlyMessaging: false, allowMemberInvites: false, allowPublicJoin: false),
            messages: [],
            updatedAt: Date()
        )
        rooms.insert(dm, at: 0)
        saveLocalVault()
        refreshActiveUsersCount()
    }

    func acceptFriendRequest(_ req: FriendRequestItem) {
        pendingRequests.removeAll { $0.id == req.id }
        sendFriendRequest(handle: req.fromName)
    }

    func declineFriendRequest(_ req: FriendRequestItem) {
        pendingRequests.removeAll { $0.id == req.id }
        saveLocalVault()
    }

    @discardableResult
    func createRoom(name: String, kind: ChatRoomKind, subtitle: String = "") -> ChatRoom {
        let room = ChatRoom(
            id: "room_\(UUID().uuidString)",
            name: name,
            kind: kind,
            subtitle: subtitle.isEmpty ? (kind == .community ? "Public JH Music Community" : "Group Chat") : subtitle,
            members: [currentUserName],
            adminIds: [currentUserId],
            settings: ChatRoomSettings(
                adminsOnlyMessaging: false,
                allowMemberInvites: true,
                allowPublicJoin: kind == .community
            ),
            messages: [],
            updatedAt: Date()
        )
        rooms.insert(room, at: 0)
        saveLocalVault()
        return room
    }

    func updateRoomSettings(roomId: String, settings: ChatRoomSettings) {
        guard let idx = rooms.firstIndex(where: { $0.id == roomId }) else { return }
        rooms[idx].settings = settings
        saveLocalVault()
    }

    func sendTextMessage(
        in roomId: String,
        text: String,
        replyTo: ChatMessage? = nil,
        sharedTrack: Track? = nil
    ) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!trimmed.isEmpty || sharedTrack != nil),
              let idx = rooms.firstIndex(where: { $0.id == roomId }) else { return }

        let mentions = extractMentions(from: trimmed)
        let msg = ChatMessage(
            senderId: currentUserId,
            senderName: currentUserName,
            kind: sharedTrack != nil ? .sharedTrack : .text,
            text: trimmed,
            replyToMessageId: replyTo?.id,
            replyPreviewText: replyTo.map { "\($0.senderName): \($0.text.isEmpty ? $0.kind.rawValue : $0.text)" },
            mentions: mentions,
            sharedTrack: sharedTrack
        )
        rooms[idx].messages.append(msg)
        rooms[idx].updatedAt = Date()
        saveLocalVault()
        Haptics.light()
    }

    func sendPhotoMessage(in roomId: String, imageData: Data, isOneTimeView: Bool, caption: String = "") {
        guard let idx = rooms.firstIndex(where: { $0.id == roomId }) else { return }
        let fileName = "photo_\(UUID().uuidString).jpg"
        let dest = chatMediaDirectory.appendingPathComponent(fileName)
        do {
            try imageData.write(to: dest)
            let msg = ChatMessage(
                senderId: currentUserId,
                senderName: currentUserName,
                kind: .photo,
                text: caption,
                mediaFileName: fileName,
                isOneTimeView: isOneTimeView,
                hasBeenViewed: false
            )
            rooms[idx].messages.append(msg)
            rooms[idx].updatedAt = Date()
            saveLocalVault()
            Haptics.success()
        } catch {
            print("[SocialChatService] Failed saving photo: \(error)")
        }
    }

    func markOneTimePhotoViewed(roomId: String, messageId: String) {
        guard let rIdx = rooms.firstIndex(where: { $0.id == roomId }),
              let mIdx = rooms[rIdx].messages.firstIndex(where: { $0.id == messageId }) else { return }
        rooms[rIdx].messages[mIdx].hasBeenViewed = true
        saveLocalVault()
    }

    // MARK: - Voice Messages (Auto-Pauses Music While Recording or Playing)

    func startVoiceRecording() {
        AudioPlayerEngine.shared.pause()
        stopVoicePlayback()

        let fileName = "voice_\(UUID().uuidString).m4a"
        let fileURL = chatMediaDirectory.appendingPathComponent(fileName)
        currentRecordingFileName = fileName

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)

            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue
            ]
            audioRecorder = try AVAudioRecorder(url: fileURL, settings: settings)
            audioRecorder?.record()
            isRecordingVoice = true
            recordingDuration = 0
            Haptics.medium()

            recordTimer?.invalidate()
            recordTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.recordingDuration += 0.2
                }
            }
        } catch {
            print("[SocialChatService] Voice recording error: \(error)")
            isRecordingVoice = false
        }
    }

    func finishVoiceRecording(in roomId: String, cancel: Bool = false) {
        recordTimer?.invalidate()
        recordTimer = nil
        audioRecorder?.stop()
        audioRecorder = nil
        let dur = max(1.0, recordingDuration)
        isRecordingVoice = false
        recordingDuration = 0
        AudioPlayerEngine.shared.configureAudioSession()

        guard let fileName = currentRecordingFileName else { return }
        currentRecordingFileName = nil

        if cancel {
            try? FileManager.default.removeItem(at: chatMediaDirectory.appendingPathComponent(fileName))
            return
        }

        guard let idx = rooms.firstIndex(where: { $0.id == roomId }) else { return }
        let msg = ChatMessage(
            senderId: currentUserId,
            senderName: currentUserName,
            kind: .voice,
            text: "Voice Message",
            mediaFileName: fileName,
            voiceDuration: dur
        )
        rooms[idx].messages.append(msg)
        rooms[idx].updatedAt = Date()
        saveLocalVault()
        Haptics.success()
    }

    func togglePlayVoiceMessage(_ message: ChatMessage) {
        if playingVoiceMessageId == message.id {
            stopVoicePlayback()
            return
        }
        guard let fileName = message.mediaFileName else { return }
        let url = chatMediaDirectory.appendingPathComponent(fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return }

        // Automatically pause JH Music while playing a voice message
        AudioPlayerEngine.shared.pause()
        stopVoicePlayback()

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            voicePlayer = player
            player.play()
            playingVoiceMessageId = message.id
            let dur = player.duration
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64((dur + 0.15) * 1_000_000_000))
                if self?.playingVoiceMessageId == message.id {
                    self?.playingVoiceMessageId = nil
                }
            }
        } catch {
            playingVoiceMessageId = nil
        }
    }

    func stopVoicePlayback() {
        voicePlayer?.stop()
        voicePlayer = nil
        playingVoiceMessageId = nil
    }

    // MARK: - Helpers & Persistence

    private func extractMentions(from text: String) -> [String] {
        let pattern = #"@([A-Za-z0-9_]+)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
        }
    }

    private func loadLocalVault() {
        if let data = try? Data(contentsOf: chatStorageURL),
           let snap = try? JSONDecoder().decode(VaultSnapshot.self, from: data) {
            rooms = snap.rooms
            friends = snap.friends
            pendingRequests = snap.pendingRequests
            return
        }
        // Seed default public community room structure (no fake songs)
        rooms = [
            ChatRoom(
                id: "community_jh_global",
                name: "JH Music Global Lounge",
                kind: .community,
                subtitle: "Public Community • Share tracks, lyrics & playlists",
                members: [currentUserName],
                adminIds: [currentUserId],
                settings: ChatRoomSettings(adminsOnlyMessaging: false, allowMemberInvites: true, allowPublicJoin: true),
                messages: [
                    ChatMessage(
                        senderId: "system_jh",
                        senderName: "JH Music",
                        kind: .text,
                        text: "Welcome to JH Music Chat Vault! Tap + to add friends, create a group, or share a song, photo, or voice note."
                    )
                ],
                updatedAt: Date()
            )
        ]
        saveLocalVault()
    }

    private func saveLocalVault() {
        let snap = VaultSnapshot(rooms: rooms, friends: friends, pendingRequests: pendingRequests)
        if let data = try? JSONEncoder().encode(snap) {
            try? data.write(to: chatStorageURL, options: [.atomic])
        }
    }
}
