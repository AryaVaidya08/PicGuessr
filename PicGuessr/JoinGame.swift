//
//  JoinGame.swift
//  PicGuessr
//
//  Players enter the 6-digit room code to join a game.
//

import SwiftUI

struct JoinGame: View {

    @EnvironmentObject var session: GameSession
    @Environment(\.dismiss) var dismiss

    @State private var code         = ""
    @State private var isJoining    = false
    @State private var errorMessage: String?
    @State private var goToLobby    = false

    private var isValidCode: Bool {
        code.count == 6 && code.allSatisfy(\.isNumber)
    }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // ── Prompt ────────────────────────────────────────────
            Text("Enter the 6-digit game code")
                .font(.title3)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.bottom, 32)

            // ── Code input ────────────────────────────────────────
            TextField("000000", text: $code)
                .keyboardType(.numberPad)
                .font(.system(size: 52, weight: .bold, design: .monospaced))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 240)
                .padding(.bottom, 40)
                .onChange(of: code) { _, newValue in
                    let filtered = String(newValue.filter(\.isNumber).prefix(6))
                    if filtered != newValue { code = filtered }
                }

            // ── Join button ───────────────────────────────────────
            Button(action: joinGame) {
                HStack {
                    if isJoining {
                        ProgressView()
                            .padding(.trailing, 4)
                        Text("Joining…")
                    } else {
                        Text("Join Game")
                            .fontWeight(.semibold)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(isValidCode && !isJoining ? Color.green : Color.gray.opacity(0.35))
                .foregroundColor(.white)
                .cornerRadius(14)
                .font(.headline)
            }
            .disabled(!isValidCode || isJoining)
            .padding(.horizontal, 40)

            Spacer()
        }
        .navigationTitle("Join Game")
        .navigationBarTitleDisplayMode(.large)
        .onChange(of: session.shouldDismissToRoot) { _, newValue in
            if newValue { dismiss() }
        }
        .navigationDestination(isPresented: $goToLobby) {
            GameLobby()
        }
        .alert("Error", isPresented: Binding(
            get:  { errorMessage != nil },
            set:  { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Actions

    private func joinGame() {
        isJoining = true

        Task {
            do {
                try await SupabaseManager.joinGame(
                    code:       code,
                    username:   session.username,
                    playerUUID: session.playerUUID
                )
                let game = try? await SupabaseManager.fetchGame(code: code)
                await MainActor.run {
                    session.gameCode  = code
                    session.isHost    = false
                    session.mediaType = game?.mediaType ?? "photos"
                    isJoining         = false
                    goToLobby         = true
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isJoining    = false
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        JoinGame()
            .environmentObject(GameSession())
    }
}
