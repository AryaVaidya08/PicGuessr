//
//  GameLobby.swift
//  PicGuessr
//
//  Shows connected players and game settings while waiting for the host to start.
//  Players each choose 16 images; once everyone is ready the host can start the game.
//

import SwiftUI

struct GameLobby: View {

    @EnvironmentObject var session: GameSession
    @Environment(\.dismiss) var dismiss

    // ── Live state (populated by polling) ─────────────────────────
    @State private var players: [Player] = []
    @State private var game: Game?

    // ── Timer / polling ───────────────────────────────────────────
    @State private var pollingTask: Task<Void, Never>?
    @State private var timerTask:   Task<Void, Never>?
    @State private var secondsLeft  = 10 * 60

    // ── Navigation ────────────────────────────────────────────────
    @State private var goToGame           = false
    @State private var showMediaSelection = false

    // ── UI state ──────────────────────────────────────────────────
    @State private var isStarting       = false
    @State private var errorMessage: String?
    @State private var showLeaveConfirm = false

    // MARK: Derived

    private var myPlayer: Player?  { players.first { $0.playerUuid == session.playerUUID } }
    private var iAmReady: Bool     { myPlayer?.imagesReady ?? false }
    private var isVideoGame: Bool  { game?.mediaType == "videos" }

    private var canStart: Bool {
        players.count >= 1 && players.allSatisfy { $0.imagesReady }
    }

    private var notReadyCount: Int { players.filter { !$0.imagesReady }.count }

    private var formattedTime: String {
        String(format: "%d:%02d", secondsLeft / 60, secondsLeft % 60)
    }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            codeHeader
            settingsSummary
            playerList
            actionBar
        }
        .navigationTitle("Lobby")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar(content: leaveToolbar)
        .onAppear {
            startPolling()
            startTimer()
        }
        .onDisappear {
            pollingTask?.cancel()
            timerTask?.cancel()
        }
        .navigationDestination(isPresented: $goToGame) {
            PlayGame()
        }
        .sheet(isPresented: $showMediaSelection) {
            if isVideoGame {
                VideoSelection()
                    .environmentObject(session)
            } else {
                ImageSelection()
                    .environmentObject(session)
            }
        }
        .alert("Error", isPresented: Binding(
            get:  { errorMessage != nil },
            set:  { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("Leave Game?", isPresented: $showLeaveConfirm) {
            Button("Leave", role: .destructive) { leaveGame() }
            Button("Stay",  role: .cancel) {}
        } message: {
            Text(session.isHost
                 ? "Leaving will delete the game for everyone."
                 : "Are you sure you want to leave the lobby?")
        }
        .onChange(of: session.shouldDismissToRoot) { _, new in
            if new { dismiss() }
        }
    }

    // MARK: Subviews

    @ViewBuilder
    private var codeHeader: some View {
        VStack(spacing: 4) {
            Text("GAME CODE")
                .font(.caption2.weight(.semibold))
                .foregroundColor(.secondary)
                .tracking(2)
            Text(session.gameCode)
                .font(.system(size: 52, weight: .black, design: .monospaced))
                .foregroundColor(.blue)
        }
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .background(Color(.systemGray6))
    }

    @ViewBuilder
    private var settingsSummary: some View {
        if let g = game {
            VStack(spacing: 0) {
                HStack(spacing: 28) {
                    Label(
                        g.mediaType == "photos" ? "Photos" : "Videos",
                        systemImage: g.mediaType == "photos" ? "photo" : "video"
                    )
                    Label("\(g.rounds) Rounds", systemImage: "repeat")
                }
                .font(.subheadline)
                .foregroundColor(.secondary)
                .padding(.vertical, 10)
                Divider()
            }
        }
    }

    private var playerList: some View {
        List {
            Section {
                ForEach(players) { player in
                    playerRow(player)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            if session.isHost && player.playerUuid != session.playerUUID {
                                Button(role: .destructive) {
                                    kickPlayer(player)
                                } label: {
                                    Label("Kick", systemImage: "person.fill.xmark")
                                }
                            }
                        }
                }
            } header: {
                Text("\(players.count) Player\(players.count == 1 ? "" : "s") Connected")
            } footer: {
                if session.isHost {
                    if players.count < 2 {
                        Text("Need \(2 - players.count) more player\(2 - players.count == 1 ? "" : "s") to start.")
                    } else if notReadyCount > 0 {
                        Text("\(notReadyCount) player\(notReadyCount == 1 ? " hasn't" : "s haven't") chosen images yet.")
                    }
                }
            }
        }
    }

    private func playerRow(_ player: Player) -> some View {
        HStack(spacing: 12) {
            Image(systemName: player.isHost ? "crown.fill" : "person.fill")
                .foregroundColor(player.isHost ? .yellow : .gray)
            Text(player.username)
                .font(.body)
            if player.playerUuid == session.playerUUID {
                Text("(you)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            // Ready indicator
            if player.imagesReady {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
            } else {
                Image(systemName: "clock")
                    .foregroundColor(.orange)
                    .opacity(0.7)
            }
            if player.isHost {
                Text("HOST")
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.blue.opacity(0.15))
                    .foregroundColor(.blue)
                    .cornerRadius(4)
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private var actionBar: some View {
        VStack(spacing: 10) {
            // "Choose Media" button for current player (until they're ready)
            if !iAmReady {
                Button(action: { showMediaSelection = true }) {
                    Label(
                        isVideoGame ? "Choose Your Videos" : "Choose Your Images",
                        systemImage: isVideoGame ? "video.on.rectangle" : "photo.on.rectangle.angled"
                    )
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(14)
                    .font(.headline.weight(.semibold))
                }
            }

            if session.isHost {
                Text("Lobby closes in \(formattedTime)")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Button(action: startGame) {
                    if isStarting {
                        HStack(spacing: 8) {
                            ProgressView().tint(.white)
                            Text("Starting…")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.gray.opacity(0.35))
                        .foregroundColor(.white)
                        .cornerRadius(14)
                        .font(.headline.weight(.semibold))
                    } else {
                        Text("Start Game")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(canStart ? Color.green : Color.gray.opacity(0.35))
                            .foregroundColor(.white)
                            .cornerRadius(14)
                            .font(.headline.weight(.semibold))
                    }
                }
                .disabled(!canStart || isStarting)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text(iAmReady ? "Waiting for others…" : "Choose images to get ready")
                        .foregroundColor(.secondary)
                        .font(.subheadline)
                }
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .background(Color(.systemGray6))
                .cornerRadius(14)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private func leaveToolbar() -> some ToolbarContent {
        ToolbarItem(placement: .navigationBarLeading) {
            Button("Leave") { showLeaveConfirm = true }
                .foregroundColor(.red)
        }
    }

    // MARK: Polling

    private func startPolling() {
        pollingTask = Task {
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    private func refresh() async {
        if let fetched = try? await SupabaseManager.fetchPlayers(gameCode: session.gameCode) {
            await MainActor.run {
                players = fetched
                let stillHere = fetched.contains { $0.playerUuid == session.playerUUID }
                if !stillHere {
                    session.shouldDismissToRoot = true
                    dismiss()
                }
            }
        }
        if let fetched = try? await SupabaseManager.fetchGame(code: session.gameCode) {
            await MainActor.run {
                game = fetched
                if fetched.status == "playing" && !goToGame {
                    goToGame = true
                }
            }
        }
    }

    // MARK: Countdown

    private func startTimer() {
        timerTask = Task {
            while !Task.isCancelled && secondsLeft > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                await MainActor.run { secondsLeft -= 1 }
            }
            if secondsLeft == 0 {
                await MainActor.run { leaveGame() }
            }
        }
    }

    // MARK: Actions

    private func kickPlayer(_ player: Player) {
        Task {
            try? await SupabaseManager.kickPlayer(playerUUID: player.playerUuid, gameCode: session.gameCode)
            await refresh()
        }
    }

    private func startGame() {
        guard let g = game else { return }
        isStarting = true
        Task {
            do {
                try await SupabaseManager.initializeAndStartGame(
                    gameCode: session.gameCode,
                    rounds:   g.rounds,
                    players:  players
                )
                await MainActor.run { goToGame = true }
            } catch {
                await MainActor.run {
                    isStarting    = false
                    errorMessage  = error.localizedDescription
                }
            }
        }
    }

    private func leaveGame() {
        pollingTask?.cancel()
        timerTask?.cancel()
        Task {
            if session.isHost {
                try? await SupabaseManager.deleteGame(code: session.gameCode)
            } else {
                try? await SupabaseManager.leaveGame(playerUUID: session.playerUUID, gameCode: session.gameCode)
            }
            await MainActor.run {
                session.shouldDismissToRoot = true
                dismiss()
            }
        }
    }
}

#Preview {
    NavigationStack {
        GameLobby()
            .environmentObject(GameSession.preview)
    }
}
