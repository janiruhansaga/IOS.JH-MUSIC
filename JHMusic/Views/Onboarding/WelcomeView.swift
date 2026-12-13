import SwiftUI
import AuthenticationServices

struct WelcomeView: View {
    private let auth = AuthService.shared
    private let appState = AppState.shared

    @State private var animateGlow = false

    var body: some View {
        ZStack {
            JHColors.baseBackground.ignoresSafeArea()

            // Ambient Liquid Glass Orbs
            ZStack {
                Circle()
                    .fill(JHColors.accent.opacity(0.38))
                    .frame(width: 320, height: 320)
                    .blur(radius: 90)
                    .offset(x: animateGlow ? -90 : -130, y: animateGlow ? -220 : -260)

                Circle()
                    .fill(JHColors.accentSecondary.opacity(0.28))
                    .frame(width: 280, height: 280)
                    .blur(radius: 90)
                    .offset(x: animateGlow ? 120 : 80, y: animateGlow ? 160 : 210)
            }
            .ignoresSafeArea()
            .onAppear {
                withAnimation(.easeInOut(duration: 5).repeatForever(autoreverses: true)) {
                    animateGlow = true
                }
            }

            GeometryReader { geo in
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 24) {
                        Spacer(minLength: 16)

                        // Brand Icon & Title
                        VStack(spacing: 14) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 28, style: .continuous)
                                    .fill(JHColors.accentGradient)
                                    .frame(width: 86, height: 86)
                                    .shadow(color: JHColors.accent.opacity(0.55), radius: 24, y: 10)

                                Image(systemName: "waveform.circle.fill")
                                    .font(.system(size: 44, weight: .bold))
                                    .foregroundStyle(.white)
                            }

                            Text("JH Music")
                                .font(.system(size: 36, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)

                            Text("Live Music Streaming, Offline Downloads,\n5-Band EQ & Smart Commute Stop Alarm")
                                .font(.subheadline)
                                .foregroundStyle(.white.opacity(0.75))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 20)
                        }

                        // Highlights Glass Card
                        VStack(alignment: .leading, spacing: 14) {
                            FeatureBullet(
                                icon: "sparkles.tv.fill",
                                title: "Live YouTube Music & Fresh Drops",
                                subtitle: "Instant streaming with today's releases & Sinhala drops"
                            )
                            FeatureBullet(
                                icon: "bus.fill",
                                title: "Bus & Train Stop Alarm",
                                subtitle: "GPS background tracking pauses music & announces your stop"
                            )
                            FeatureBullet(
                                icon: "slider.vertical.3",
                                title: "Offline Playback, Synced Lyrics & EQ",
                                subtitle: "5-band equalizer, bass boost & zero-account Guest Mode"
                            )
                        }
                        .jhSurface(cornerRadius: 24, style: .liquidGlass, padding: 18)
                        .padding(.horizontal, 20)

                        Spacer(minLength: 12)

                        // Auth Error Banner
                        if let error = auth.authError {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 24)
                        }

                        // Action Buttons
                        VStack(spacing: 12) {
                            // 1. Continue with Google
                            Button {
                                Task { await auth.signInWithGoogle() }
                            } label: {
                                HStack(spacing: 10) {
                                    if auth.isAuthenticating {
                                        ProgressView()
                                            .tint(.black)
                                    } else {
                                        Image(systemName: "g.circle.fill")
                                            .font(.title3)
                                    }
                                    Text("Continue with Google")
                                        .font(.headline)
                                }
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                                .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }
                            .disabled(auth.isAuthenticating)

                            // Optional Sign in with Apple
                            SignInWithAppleButton(.continue) { request in
                                request.requestedScopes = [.fullName, .email]
                            } onCompletion: { result in
                                auth.handleAppleSignInResult(result)
                            }
                            .signInWithAppleButtonStyle(.whiteOutline)
                            .frame(height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                            // 2. Continue as Guest
                            Button {
                                auth.continueAsGuest()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "person.fill.checkmark")
                                    Text("Continue as Guest")
                                        .font(.headline)
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                                .jhSurface(cornerRadius: 16, style: .liquidGlass)
                            }

                            Text("Guest Mode keeps everything privately on your device with zero cloud calls. You can sign in anytime in Settings.")
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.55))
                                .multilineTextAlignment(.center)
                                .padding(.top, 4)
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 22)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: geo.size.height)
                }
            }
        }
    }
}

private struct FeatureBullet: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(JHColors.accentSecondary)
                .frame(width: 34, height: 34)
                .background(JHColors.accent.opacity(0.2), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.68))
            }
        }
    }
}
