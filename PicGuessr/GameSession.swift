//
//  GameSession.swift
//  PicGuessr
//
//  Shared observable state injected as an @EnvironmentObject from PicGuessrApp.
//  Holds the current player's identity and the active game info.
//

import Foundation
import Combine

class GameSession: ObservableObject {

    // Each device gets one permanent UUID stored in UserDefaults (no auth needed).
    let playerUUID: UUID

    // Set on the Home screen before navigating anywhere.
    @Published var username: String = ""

    // Set after a game is created or joined.
    @Published var gameCode: String = ""
    @Published var isHost: Bool = false

    // Set to true when the lobby expires or player leaves — triggers cascade dismiss to root.
    @Published var shouldDismissToRoot: Bool = false

    // Local identifiers of the photo/video batch the player accepted during media selection.
    // Persisted in memory only — used by PlayGame to upload only the assigned media.
    @Published var acceptedLocalIdentifiers: [String] = []

    // Media type for the current game ("photos" or "videos"). Set by CreateGame / JoinGame.
    @Published var mediaType: String = "photos"

    init() {
        let key = "picguessr_player_uuid"
        if let saved = UserDefaults.standard.string(forKey: key),
           let uuid = UUID(uuidString: saved) {
            playerUUID = uuid
        } else {
            let fresh = UUID()
            UserDefaults.standard.set(fresh.uuidString, forKey: key)
            playerUUID = fresh
        }
    }
}

// MARK: - Preview helper

extension GameSession {
    static var preview: GameSession {
        let s = GameSession()
        s.username = "Arya"
        s.gameCode = "482910"
        s.isHost   = true
        return s
    }
}
