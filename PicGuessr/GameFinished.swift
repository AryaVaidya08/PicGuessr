//
//  GameFinished.swift
//  PicGuessr
//
//  Final scoreboard. Fetches all round answers, computes totals, and shows the winner.
//

import SwiftUI

struct GameFinished: View {

    @EnvironmentObject var session: GameSession

    @State private var leaderboard: [LeaderboardEntry] = []
    @State private var isLoading = true
    @State private var didRecordStats = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            if isLoading {
                loadingView
            } else {
                resultsView
            }
        }
        .navigationBarHidden(true)
        .onAppear { Task { await loadFinalScores() } }
        
        
    }

    // MARK: Subviews

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView().tint(.white).scaleEffect(1.5)
            Text("Tallying scores…").foregroundColor(.secondary)
        }
    }

    private var resultsView: some View {
        ZStack {
            VStack(spacing: 0) {
                headerSection
                Divider()
                scoreList
                actionButtons
            }
            ConfettiOverlay()
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private var headerSection: some View {
        VStack(spacing: 10) {
            Text("Game Over")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
                .tracking(2)

            if let winner = leaderboard.first {
                VStack(spacing: 6) {
                    Text(winner.username)
                        .font(.title.weight(.black))
                    Text("\(winner.totalScore) points")
                        .font(.subheadline)
                        .foregroundColor(.yellow)
                }
            }
        }
        .padding(.top, 48)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
    }

    private var scoreList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(leaderboard.prefix(5).enumerated()), id: \.element.id) { idx, entry in
                    scoreRow(rank: idx + 1, entry: entry)
                    if idx < min(4, leaderboard.count - 1) {
                        Divider().padding(.horizontal)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func scoreRow(rank: Int, entry: LeaderboardEntry) -> some View {
        HStack(spacing: 14) {
            Text("\(rank)")
                .font(.system(size: 22, weight: .black, design: .rounded))
                .foregroundColor(rankColor(rank))
                .frame(width: 32, alignment: .center)

            Text(entry.username)
                .font(.body.weight(.medium))
                .lineLimit(1)

            if entry.id == session.playerUUID.uuidString {
                Text("(you)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Spacer()

            Text("\(entry.totalScore) pts")
                .font(.headline.weight(.bold))
                .foregroundColor(rank == 1 ? .yellow : .primary)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(rank == 1 ? Color.yellow.opacity(0.07) : Color.clear)
    }

    private var actionButtons: some View {
        VStack(spacing: 12) {
            Button(action: goHome) {
                Text("Home")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(14)
                    .font(.headline.weight(.semibold))
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
    }

    // MARK: Data loading

    private func loadFinalScores() async {
        async let answersResult = SupabaseManager.fetchAllAnswers(gameCode: session.gameCode)
        async let playersResult = SupabaseManager.fetchPlayers(gameCode: session.gameCode)

        let answers = (try? await answersResult) ?? []
        let players = (try? await playersResult) ?? []

        // Use a sentinel round index that won't match (so roundScore stays 0 for final view)
        let board = SupabaseManager.computeLeaderboard(
            players: players,
            allAnswers: answers,
            currentRoundIndex: -1
        )
        await MainActor.run {
            leaderboard = board
            isLoading   = false
        }

        // Record stats once per game session
        let alreadyRecorded = await MainActor.run { didRecordStats }
        guard !alreadyRecorded else { return }
        await MainActor.run { didRecordStats = true }

        let myUUIDString   = session.playerUUID.uuidString
        let rank           = (board.firstIndex { $0.id == myUUIDString } ?? board.count) + 1
        let myEntry        = board.first { $0.id == myUUIDString }
        let score          = myEntry?.totalScore ?? 0
        let myAnswers      = answers.filter { $0.playerUuid == myUUIDString }
        let roundsPlayed   = myAnswers.count
        let correctAnswers = myAnswers.filter { $0.pointsEarned > 0 }.count

        StatsManager.shared.recordGame(
            rank:           rank,
            roundsPlayed:   roundsPlayed,
            scoreEarned:    score,
            correctAnswers: correctAnswers
        )
    }

    // MARK: Navigation

    private func goHome() {
        let code   = session.gameCode
        let isHost = session.isHost

        // Kick off backend cleanup before showing the ad so both happen concurrently.
        if isHost {
            Task { try? await SupabaseManager.cleanupGame(code: code) }
        }

        // Show full-screen interstitial, then dismiss to root.
        // AdManager.showInterstitialAd is a no-op stub until AdMob SDK is integrated.
        AdManager.shared.showInterstitialAd {
            session.gameCode                 = ""
            session.isHost                   = false
            session.acceptedLocalIdentifiers = []
            session.shouldDismissToRoot      = true
        }
    }

    // MARK: Rank color

    private func rankColor(_ rank: Int) -> Color {
        switch rank {
        case 1:  Color(red: 1.00, green: 0.84, blue: 0.00) // gold
        case 2:  Color(red: 0.75, green: 0.75, blue: 0.75) // silver
        case 3:  Color(red: 0.80, green: 0.50, blue: 0.20) // bronze
        default: .secondary
        }
    }
}

#Preview {
    GameFinished().environmentObject(GameSession.preview)
}
