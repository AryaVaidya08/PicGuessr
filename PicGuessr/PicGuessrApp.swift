//
//  PicGuessrApp.swift
//  PicGuessr
//

import SwiftUI
import UIKit

@main
struct PicGuessrApp: App {

    @StateObject private var session        = GameSession()
    @StateObject private var networkMonitor = NetworkMonitor()
    @StateObject private var updateChecker  = AppUpdateChecker()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ZStack(alignment: .top) {
                HomePage()
                    .environmentObject(session)
                    .preferredColorScheme(.dark)

                // ── Offline banner ─────────────────────────────────
                if !networkMonitor.isConnected {
                    OfflineBanner()
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(999)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: networkMonitor.isConnected)
            // ── Version check on launch ────────────────────────────
            .task { await updateChecker.checkForUpdate() }
            // ── Force-update alert (no dismiss option) ─────────────
            .alert("Update Required", isPresented: $updateChecker.updateRequired) {
                Button("Update Now") {
                    if let url = updateChecker.storeURL {
                        UIApplication.shared.open(url)
                    }
                    // Re-present the alert so the user cannot dismiss without updating
                    updateChecker.updateRequired = true
                }
            } message: {
                Text("A new version of PicGuessr is available. Please update to continue playing.")
            }
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                cleanupOnBackground()
            }
        }
    }

    // MARK: - Background cleanup

    /// Called when the app moves to the background (covers both app-switching and termination).
    /// Removes the player from any active game — or deletes the entire game if they are the host
    /// and still in the lobby.
    ///
    /// TODO: When building the in-game screen, add a "host mid-game" branch here that
    /// transfers host status to the next player in the players list instead of deleting the game.
    private func cleanupOnBackground() {
        guard !session.gameCode.isEmpty else { return }

        let code       = session.gameCode
        let isHost     = session.isHost
        let playerUUID = session.playerUUID

        // Clear session immediately so polling/UI won't double-trigger cleanup on foreground return.
        session.gameCode            = ""
        session.isHost              = false
        session.shouldDismissToRoot = true  // dismisses lobby UI if user returns to the app

        // Request extra background execution time so the network call has a chance to finish
        // before iOS suspends the process (~30 s budget).
        var bgTask: UIBackgroundTaskIdentifier = .invalid
        bgTask = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(bgTask)
        }

        Task {
            if isHost {
                try? await SupabaseManager.deleteGame(code: code)
            } else {
                try? await SupabaseManager.leaveGame(playerUUID: playerUUID, gameCode: code)
            }
            UIApplication.shared.endBackgroundTask(bgTask)
        }
    }
}
