import SwiftUI
import PhotosUI
import UIKit

struct ChatRoomView: View {
    let roomId: String

    @State private var messageText = ""
    @State private var replyingTo: ChatMessage? = nil
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var sendAsOneTimePhoto = false
    @State private var viewingPhotoMessage: ChatMessage? = nil
    @State private var showRoomSettings = false

    private let social = SocialChatService.shared
    private let player = AudioPlayerEngine.shared
    private let appState = AppState.shared

    private var room: ChatRoom? {
        social.rooms.first(where: { $0.id == roomId })
    }

    private var canSendMessages: Bool {
        guard let room else { return false }
        if !room.settings.adminsOnlyMessaging { return true }
        return room.adminIds.contains(social.currentUserId)
    }

    var body: some View {
        ZStack {
            JHColors.baseBackground.ignoresSafeArea()

            if let room {
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 10) {
                                ForEach(room.messages) { msg in
                                    messageBubble(msg)
                                        .id(msg.id)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                        }
                        .onChange(of: room.messages.count) { _, _ in
                            if let lastId = room.messages.last?.id {
                                withAnimation {
                                    proxy.scrollTo(lastId, anchor: .bottom)
                                }
                            }
                        }
                    }

                    composerBar(room: room)
                }
            }
        }
        .navigationTitle(room?.name ?? "Chat")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showRoomSettings = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                }
            }
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    social.sendPhotoMessage(
                        in: roomId,
                        imageData: data,
                        isOneTimeView: sendAsOneTimePhoto,
                        caption: sendAsOneTimePhoto ? "One-Time View Photo" : "Photo"
                    )
                }
                selectedPhotoItem = nil
            }
        }
        .sheet(item: $viewingPhotoMessage) { msg in
            oneTimePhotoViewer(msg: msg)
        }
        .sheet(isPresented: $showRoomSettings) {
            if let room {
                roomSettingsSheet(room: room)
            }
        }
        .onDisappear {
            social.stopVoicePlayback()
        }
    }

    // MARK: - Message Bubble

    private func messageBubble(_ msg: ChatMessage) -> some View {
        let isMe = msg.senderId == social.currentUserId
        return HStack {
            if isMe { Spacer(minLength: 48) }

            VStack(alignment: isMe ? .trailing : .leading, spacing: 5) {
                if !isMe {
                    Text(msg.senderName)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(JHColors.accentSecondary)
                }

                if let replyText = msg.replyPreviewText {
                    Text("↩ \(replyText)")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.68))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }

                switch msg.kind {
                case .text:
                    Text(msg.text)
                        .font(.subheadline)
                        .foregroundStyle(.white)

                case .sharedTrack:
                    if let track = msg.sharedTrack {
                        Button {
                            player.play(track: track)
                        } label: {
                            HStack(spacing: 10) {
                                ArtworkImageView(url: track.artworkURL, trackId: track.id, cornerRadius: 8)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                        .lineLimit(1)
                                    Text(track.artist)
                                        .font(.caption2)
                                        .foregroundStyle(.white.opacity(0.75))
                                        .lineLimit(1)
                                }
                                Image(systemName: "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(JHColors.accentSecondary)
                            }
                            .padding(8)
                            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                    }
                    if !msg.text.isEmpty {
                        Text(msg.text).font(.caption).foregroundStyle(.white.opacity(0.9))
                    }

                case .photo:
                    if msg.isOneTimeView {
                        Button {
                            guard !msg.hasBeenViewed else { return }
                            viewingPhotoMessage = msg
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: msg.hasBeenViewed ? "eye.slash.fill" : "1.circle.fill")
                                    .foregroundStyle(msg.hasBeenViewed ? .gray : JHColors.accentSecondary)
                                Text(msg.hasBeenViewed ? "Opened • One-Time Photo" : "Tap to View Once")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(msg.hasBeenViewed ? .white.opacity(0.5) : .white)
                            }
                            .padding(10)
                            .background(Color.black.opacity(0.28), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(msg.hasBeenViewed)
                    } else if let name = msg.mediaFileName,
                              let data = try? Data(contentsOf: social.chatMediaDirectory.appendingPathComponent(name)),
                              let img = UIImage(data: data) {
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 190, height: 190)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                case .voice:
                    let isPlayingThis = social.playingVoiceMessageId == msg.id
                    Button {
                        social.togglePlayVoiceMessage(msg)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isPlayingThis ? "stop.circle.fill" : "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(JHColors.accentSecondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Voice Message")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                Text(String(format: "0:%02d", Int(msg.voiceDuration.rounded())))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.24), in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
            .background(
                isMe ? JHColors.accent.opacity(0.38) : JHColors.standardCard,
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
            .contextMenu {
                Button {
                    replyingTo = msg
                } label: {
                    Label("Reply", systemImage: "arrowshape.turn.up.left")
                }
                Button {
                    messageText += "@\(msg.senderName.replacingOccurrences(of: " ", with: "")) "
                } label: {
                    Label("Mention @\(msg.senderName)", systemImage: "at")
                }
            }

            if !isMe { Spacer(minLength: 48) }
        }
    }

    // MARK: - Composer Bar

    private func composerBar(room: ChatRoom) -> some View {
        VStack(spacing: 8) {
            if let reply = replyingTo {
                HStack {
                    Text("Replying to \(reply.senderName): \(reply.text)")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(1)
                    Spacer()
                    Button { replyingTo = nil } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.white.opacity(0.6))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.white.opacity(0.08))
            }

            if social.isRecordingVoice {
                HStack(spacing: 12) {
                    Circle().fill(Color.red).frame(width: 10, height: 10)
                    Text(String(format: "Recording Voice... 0:%02d", Int(social.recordingDuration)))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                    Spacer()
                    Button("Cancel", role: .destructive) {
                        social.finishVoiceRecording(in: roomId, cancel: true)
                    }
                    .font(.caption.weight(.bold))
                    Button("Send") {
                        social.finishVoiceRecording(in: roomId, cancel: false)
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(JHColors.accentGradient, in: Capsule())
                }
                .padding(12)
                .background(JHColors.standardCard)
            } else if !canSendMessages {
                Text("Only room admins can send messages in this room.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.6))
                    .padding(14)
            } else {
                HStack(spacing: 8) {
                    // Photo Picker + One-Time View Toggle Menu
                    Menu {
                        Toggle("Send as One-Time View Photo", isOn: $sendAsOneTimePhoto)
                        if let current = player.currentTrack {
                            Button {
                                social.sendTextMessage(in: roomId, text: "Listening to this right now!", replyTo: replyingTo, sharedTrack: current)
                                replyingTo = nil
                            } label: {
                                Label("Share Current Song", systemImage: "music.note")
                            }
                        }
                    } label: {
                        Image(systemName: sendAsOneTimePhoto ? "1.circle.fill" : "plus.circle.fill")
                            .font(.title3)
                            .foregroundStyle(JHColors.accentSecondary)
                    }

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Image(systemName: "photo.fill")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.8))
                            .frame(width: 32, height: 32)
                    }

                    TextField("Message or @mention...", text: $messageText)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background(Color.white.opacity(0.08), in: Capsule())

                    if messageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            social.startVoiceRecording()
                        } label: {
                            Image(systemName: "mic.fill")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.black)
                                .frame(width: 38, height: 38)
                                .background(JHColors.accentGradient, in: Circle())
                        }
                        .accessibilityLabel("Record Voice Message")
                    } else {
                        Button {
                            social.sendTextMessage(in: roomId, text: messageText, replyTo: replyingTo)
                            messageText = ""
                            replyingTo = nil
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(.black)
                                .frame(width: 38, height: 38)
                                .background(JHColors.accentGradient, in: Circle())
                        }
                        .accessibilityLabel("Send Message")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(.ultraThinMaterial)
            }
        }
    }

    private func oneTimePhotoViewer(msg: ChatMessage) -> some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let name = msg.mediaFileName,
                   let data = try? Data(contentsOf: social.chatMediaDirectory.appendingPathComponent(name)),
                   let img = UIImage(data: data) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                }
            }
            .navigationTitle("One-Time View Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") {
                        social.markOneTimePhotoViewed(roomId: roomId, messageId: msg.id)
                        viewingPhotoMessage = nil
                    }
                }
            }
            .onDisappear {
                social.markOneTimePhotoViewed(roomId: roomId, messageId: msg.id)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func roomSettingsSheet(room: ChatRoom) -> some View {
        NavigationStack {
            Form {
                Section("Permissions") {
                    Toggle("Admins-Only Messaging", isOn: Binding(
                        get: { room.settings.adminsOnlyMessaging },
                        set: { val in
                            var copy = room.settings
                            copy.adminsOnlyMessaging = val
                            social.updateRoomSettings(roomId: room.id, settings: copy)
                        }
                    ))
                    Toggle("Allow Member Invites", isOn: Binding(
                        get: { room.settings.allowMemberInvites },
                        set: { val in
                            var copy = room.settings
                            copy.allowMemberInvites = val
                            social.updateRoomSettings(roomId: room.id, settings: copy)
                        }
                    ))
                    Toggle("Allow Public Join", isOn: Binding(
                        get: { room.settings.allowPublicJoin },
                        set: { val in
                            var copy = room.settings
                            copy.allowPublicJoin = val
                            social.updateRoomSettings(roomId: room.id, settings: copy)
                        }
                    ))
                }
                Section("Members (\(room.members.count))") {
                    ForEach(room.members, id: \.self) { member in
                        Label(member, systemImage: "person.circle.fill")
                    }
                }
            }
            .navigationTitle("Room Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { showRoomSettings = false }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
