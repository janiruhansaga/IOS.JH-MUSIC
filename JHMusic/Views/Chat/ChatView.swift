import SwiftUI

struct ChatView: View {
    @State private var selectedKind: ChatRoomKind = .direct
    @State private var showAddFriendAlert = false
    @State private var friendHandleInput = ""
    @State private var showCreateRoomAlert = false
    @State private var newRoomName = ""
    @State private var newRoomKind: ChatRoomKind = .group

    private let security = SecurityService.shared
    private let social = SocialChatService.shared
    private let appState = AppState.shared
    private let player = AudioPlayerEngine.shared

    var body: some View {
        NavigationStack {
            ZStack {
                DynamicArtworkBackdrop(
                    artworkURL: player.currentTrack?.artworkURL,
                    trackId: player.currentTrack?.id,
                    style: appState.uiThemeStyle,
                    intensity: 0.25
                )

                if security.isBiometricChatLockEnabled && !security.isChatVaultUnlocked {
                    biometricLockGate
                } else {
                    chatMainContent
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .alert("Add Friend", isPresented: $showAddFriendAlert) {
                TextField("Friend name or @handle", text: $friendHandleInput)
                Button("Add & Open DM") {
                    social.sendFriendRequest(handle: friendHandleInput)
                    friendHandleInput = ""
                    selectedKind = .direct
                    appState.showToast("Friend added to Chat Vault")
                }
                Button("Cancel", role: .cancel) { friendHandleInput = "" }
            }
            .alert("Create Chat Room", isPresented: $showCreateRoomAlert) {
                TextField("Room Name", text: $newRoomName)
                Button("Create Group") {
                    let trimmed = newRoomName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    social.createRoom(name: trimmed, kind: .group)
                    selectedKind = .group
                    newRoomName = ""
                }
                Button("Create Public Community") {
                    let trimmed = newRoomName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    social.createRoom(name: trimmed, kind: .community)
                    selectedKind = .community
                    newRoomName = ""
                }
                Button("Cancel", role: .cancel) { newRoomName = "" }
            }
        }
    }

    // MARK: - Biometric Vault Lock Screen

    private var biometricLockGate: some View {
        VStack(spacing: 22) {
            ZStack {
                Circle()
                    .fill(JHColors.accent.opacity(0.22))
                    .frame(width: 96, height: 96)
                Image(systemName: security.biometricTypeName == "Face ID" ? "faceid" : "lock.shield.fill")
                    .font(.system(size: 42, weight: .semibold))
                    .foregroundStyle(JHColors.accentSecondary)
            }

            VStack(spacing: 6) {
                Text("Secure Chat Vault")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.white)
                Text("Protected with \(security.biometricTypeName). Authenticate to view Direct Messages, Groups, and Communities.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.68))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            if let err = security.biometricError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
            }

            Button {
                Task { await security.authenticateChatVault() }
            } label: {
                Label("Unlock with \(security.biometricTypeName)", systemImage: "lock.open.fill")
                    .font(.headline)
                    .foregroundStyle(.black)
                    .padding(.horizontal, 28)
                    .frame(height: 50)
                    .background(JHColors.accentGradient, in: Capsule())
            }
        }
        .padding(24)
        .jhSurface(cornerRadius: 26, style: appState.uiThemeStyle)
        .padding(.horizontal, 22)
    }

    // MARK: - Unlocked Chat Hub

    private var chatMainContent: some View {
        VStack(spacing: 14) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chat Vault")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(appState.shareListeningActivity ? "Live Listening Sharing ON" : "Listening Sharing Hidden")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(appState.shareListeningActivity ? .green : .white.opacity(0.5))
                }

                Spacer()

                Button {
                    appState.shareListeningActivity.toggle()
                    Haptics.selection()
                    appState.showToast(appState.shareListeningActivity ? "Sharing live song with friends" : "Live listening status hidden")
                } label: {
                    Image(systemName: appState.shareListeningActivity ? "waveform.badge.magnifyingglass" : "eye.slash.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(appState.shareListeningActivity ? .green : .white.opacity(0.75))
                        .frame(width: 40, height: 40)
                        .jhSurface(cornerRadius: 14, style: appState.uiThemeStyle)
                }
                .accessibilityLabel("Toggle listening activity privacy")

                if security.isBiometricChatLockEnabled {
                    Button {
                        security.lockChatVault()
                        Haptics.light()
                    } label: {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(JHColors.accentSecondary)
                            .frame(width: 40, height: 40)
                            .jhSurface(cornerRadius: 14, style: appState.uiThemeStyle)
                    }
                    .accessibilityLabel("Lock Chat Vault")
                }

                Menu {
                    Button {
                        showAddFriendAlert = true
                    } label: {
                        Label("Add Friend / New DM", systemImage: "person.badge.plus")
                    }
                    Button {
                        showCreateRoomAlert = true
                    } label: {
                        Label("New Group or Community", systemImage: "person.3.fill")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .jhSurface(cornerRadius: 14, style: appState.uiThemeStyle)
                }
            }
            .padding(.horizontal, 16)

            // Room Kind Filter
            Picker("Rooms", selection: $selectedKind) {
                ForEach(ChatRoomKind.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 12) {
                    // Pending Friend Requests
                    if !social.pendingRequests.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Friend Requests")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(JHColors.accentSecondary)
                            ForEach(social.pendingRequests) { req in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(req.fromName).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                                        Text(req.fromHandle).font(.caption2).foregroundStyle(.white.opacity(0.6))
                                    }
                                    Spacer()
                                    Button("Accept") { social.acceptFriendRequest(req) }
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.black)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(JHColors.accentGradient, in: Capsule())
                                    Button("Ignore") { social.declineFriendRequest(req) }
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.65))
                                }
                            }
                        }
                        .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle, padding: 14)
                    }

                    // Active Friends Live Listening Strip
                    if !social.friends.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(social.friends) { friend in
                                    VStack(spacing: 6) {
                                        ZStack(alignment: .bottomTrailing) {
                                            Circle()
                                                .fill(JHColors.accentGradient)
                                                .frame(width: 48, height: 48)
                                                .overlay(
                                                    Text(String(friend.displayName.prefix(1)).uppercased())
                                                        .font(.headline.weight(.bold))
                                                        .foregroundStyle(.white)
                                                )
                                            Circle()
                                                .fill(friend.isOnline ? .green : .gray)
                                                .frame(width: 12, height: 12)
                                                .overlay(Circle().stroke(Color.black, lineWidth: 2))
                                        }
                                        Text(friend.displayName)
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                    }
                                    .frame(width: 68)
                                }
                            }
                        }
                    }

                    // Filtered Rooms List
                    let filtered = social.rooms.filter { $0.kind == selectedKind }
                    if filtered.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: selectedKind == .direct ? "person.2.wave.2" : "bubble.left.and.bubble.right")
                                .font(.system(size: 36))
                                .foregroundStyle(JHColors.accentSecondary)
                            Text("No \(selectedKind.rawValue) Yet")
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text("Tap + above to add a friend or start a new \(selectedKind.rawValue.lowercased()) chat.")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .jhSurface(cornerRadius: 20, style: appState.uiThemeStyle, padding: 26)
                    } else {
                        ForEach(filtered) { room in
                            NavigationLink {
                                ChatRoomView(roomId: room.id)
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        Circle()
                                            .fill(JHColors.accent.opacity(0.24))
                                            .frame(width: 50, height: 50)
                                        Image(systemName: room.kind == .community ? "globe" : (room.kind == .group ? "person.3.fill" : "person.fill"))
                                            .font(.title3)
                                            .foregroundStyle(JHColors.accentSecondary)
                                    }

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(room.name)
                                            .font(.subheadline.weight(.bold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(room.messages.last?.text.isEmpty == false ? room.messages.last!.text : room.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(.white.opacity(0.65))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(.white.opacity(0.45))
                                }
                                .padding(12)
                                .jhSurface(cornerRadius: 18, style: appState.uiThemeStyle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, player.currentTrack == nil ? 96 : 168)
            }
        }
        .padding(.top, 8)
    }
}
