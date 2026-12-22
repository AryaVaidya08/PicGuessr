//
//  SupabaseManager.swift
//  PicGuessr
//

import Supabase
import Foundation
import UIKit

// MARK: - Response models

struct Game: Codable, Identifiable {
    let id: UUID
    let code: String
    let hostUuid: UUID
    let hostName: String
    let rounds: Int
    let mediaType: String
    let status: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, code, rounds, status
        case hostUuid  = "host_uuid"
        case hostName  = "host_name"
        case mediaType = "media_type"
        case createdAt = "created_at"
    }
}

struct Player: Codable, Identifiable {
    let id: UUID
    let gameCode: String
    let playerUuid: UUID
    let username: String
    let isHost: Bool
    let score: Int
    let joinedAt: Date
    var imagesReady: Bool

    enum CodingKeys: String, CodingKey {
        case id, username, score
        case gameCode    = "game_code"
        case playerUuid  = "player_uuid"
        case isHost      = "is_host"
        case joinedAt    = "joined_at"
        case imagesReady = "images_ready"
    }
}

/// One photo from a player's camera roll. `storagePath` is nil until the image
/// is actually uploaded (which only happens for images selected for a round).
struct GameImage: Codable, Identifiable {
    let id: UUID
    let gameCode: String
    let playerUuid: UUID
    let localIdentifier: String  // PHAsset.localIdentifier — persists across sessions
    var storagePath: String?     // nil until uploaded
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case gameCode        = "game_code"
        case playerUuid      = "player_uuid"
        case localIdentifier = "local_identifier"
        case storagePath     = "storage_path"
        case createdAt       = "created_at"
    }
}

struct AnswerOption: Codable, Identifiable {
    let playerUuid: String
    let username: String
    var id: String { playerUuid }

    enum CodingKeys: String, CodingKey {
        case playerUuid = "player_uuid"
        case username
    }
}

/// One entry in the pre-built round schedule stored in game_state.
/// `storagePath` starts nil and is populated by the host after all uploads complete.
/// Storage path convention: {gameCode}/{playerUUID}/r{roundIndex}.jpg
struct RoundScheduleEntry: Codable {
    let roundIndex: Int          // 0-based index in the schedule
    var storagePath: String?     // nil in "uploading" phase
    let correctPlayerUuid: String
    let answerOptions: [AnswerOption]

    enum CodingKeys: String, CodingKey {
        case roundIndex        = "round_index"
        case storagePath       = "storage_path"
        case correctPlayerUuid = "correct_player_uuid"
        case answerOptions     = "answer_options"
    }
}

struct GameState: Codable {
    let gameCode: String
    var currentRound: Int
    var totalRounds: Int
    var roundStartedAt: Date?
    var currentImagePath: String?
    var correctPlayerUuid: String?
    var answerOptions: [AnswerOption]
    var phase: String   // "uploading" | "question" | "leaderboard" | "finished"
    var leaderboardStartedAt: Date?
    var roundSchedule: [RoundScheduleEntry]

    enum CodingKeys: String, CodingKey {
        case gameCode             = "game_code"
        case currentRound         = "current_round"
        case totalRounds          = "total_rounds"
        case roundStartedAt       = "round_started_at"
        case currentImagePath     = "current_image_path"
        case correctPlayerUuid    = "correct_player_uuid"
        case answerOptions        = "answer_options"
        case phase
        case leaderboardStartedAt = "leaderboard_started_at"
        case roundSchedule        = "round_schedule"
    }
}

struct RoundAnswer: Codable, Identifiable {
    let id: UUID
    let gameCode: String
    let roundIndex: Int
    let playerUuid: String
    var guessedPlayerUuid: String?
    var answeredAt: Date?
    var pointsEarned: Int

    enum CodingKeys: String, CodingKey {
        case id
        case gameCode          = "game_code"
        case roundIndex        = "round_index"
        case playerUuid        = "player_uuid"
        case guessedPlayerUuid = "guessed_player_uuid"
        case answeredAt        = "answered_at"
        case pointsEarned      = "points_earned"
    }
}

struct LeaderboardEntry: Identifiable {
    let id: String
    let username: String
    let totalScore: Int
    let roundScore: Int
}

// MARK: - Insert / update payloads

private struct GameInsert: Encodable {
    let code: String; let hostUuid: UUID; let hostName: String
    let rounds: Int; let mediaType: String; let status: String
    enum CodingKeys: String, CodingKey {
        case code, rounds, status
        case hostUuid  = "host_uuid"; case hostName  = "host_name"; case mediaType = "media_type"
    }
}

private struct PlayerInsert: Encodable {
    let gameCode: String; let playerUuid: UUID; let username: String
    let isHost: Bool; let score: Int
    enum CodingKeys: String, CodingKey {
        case username, score
        case gameCode   = "game_code"; case playerUuid = "player_uuid"; case isHost = "is_host"
    }
}

private struct GameStatusUpdate: Encodable { let status: String }

private struct ImagesReadyUpdate: Encodable {
    let imagesReady: Bool
    enum CodingKeys: String, CodingKey { case imagesReady = "images_ready" }
}

/// Records that a player accepted a batch — stores local identifier only, no file upload yet.
private struct GameImageInsert: Encodable {
    let gameCode: String; let playerUuid: UUID; let localIdentifier: String
    enum CodingKeys: String, CodingKey {
        case gameCode        = "game_code"
        case playerUuid      = "player_uuid"
        case localIdentifier = "local_identifier"
    }
}

private struct StoragePathUpdate: Encodable {
    let storagePath: String
    enum CodingKeys: String, CodingKey { case storagePath = "storage_path" }
}

private struct GameStateInsert: Encodable {
    let gameCode: String; let currentRound: Int; let totalRounds: Int
    let currentImagePath: String; let correctPlayerUuid: String
    let answerOptions: [AnswerOption]; let phase: String
    let roundSchedule: [RoundScheduleEntry]
    enum CodingKeys: String, CodingKey {
        case gameCode          = "game_code"; case currentRound  = "current_round"
        case totalRounds       = "total_rounds"
        case currentImagePath  = "current_image_path"
        case correctPlayerUuid = "correct_player_uuid"
        case answerOptions     = "answer_options"; case phase
        case roundSchedule     = "round_schedule"
    }
}

private struct LeaderboardPhaseUpdate: Encodable {
    let phase: String; let leaderboardStartedAt: Date
    enum CodingKeys: String, CodingKey {
        case phase; case leaderboardStartedAt = "leaderboard_started_at"
    }
}

private struct NextRoundUpdate: Encodable {
    let currentRound: Int; let roundStartedAt: Date
    let currentImagePath: String; let correctPlayerUuid: String
    let answerOptions: [AnswerOption]; let phase: String
    enum CodingKeys: String, CodingKey {
        case currentRound      = "current_round"; case roundStartedAt    = "round_started_at"
        case currentImagePath  = "current_image_path"
        case correctPlayerUuid = "correct_player_uuid"
        case answerOptions     = "answer_options"; case phase
    }
}

/// Used by the host to flip the "uploading" phase to "question" once all paths are ready.
private struct FinalizeGameStateUpdate: Encodable {
    let roundSchedule: [RoundScheduleEntry]
    let currentImagePath: String; let correctPlayerUuid: String
    let answerOptions: [AnswerOption]; let phase: String; let roundStartedAt: Date
    enum CodingKeys: String, CodingKey {
        case roundSchedule     = "round_schedule"
        case currentImagePath  = "current_image_path"
        case correctPlayerUuid = "correct_player_uuid"
        case answerOptions     = "answer_options"; case phase
        case roundStartedAt    = "round_started_at"
    }
}

private struct AnswerUpsert: Encodable {
    let gameCode: String; let roundIndex: Int; let playerUuid: String
    let guessedPlayerUuid: String; let answeredAt: Date; let pointsEarned: Int
    enum CodingKeys: String, CodingKey {
        case gameCode          = "game_code"; case roundIndex        = "round_index"
        case playerUuid        = "player_uuid"
        case guessedPlayerUuid = "guessed_player_uuid"
        case answeredAt        = "answered_at"; case pointsEarned    = "points_earned"
    }
}

private struct PhaseUpdate: Encodable { let phase: String }

// MARK: - Errors

enum GameError: LocalizedError {
    case gameNotFound, gameAlreadyStarted, noImagesFound, usernameTaken, unknownError(String)
    var errorDescription: String? {
        switch self {
        case .gameNotFound:        return "Game not found. Double-check the code and try again."
        case .gameAlreadyStarted:  return "That game has already started."
        case .noImagesFound:       return "No images found. All players must select images first."
        case .usernameTaken:       return "That name is already taken in this lobby. Choose a different name."
        case .unknownError(let m): return m
        }
    }
}

// MARK: - SupabaseManager

class SupabaseManager {

    static let shared = SupabaseManager()

    static let client = SupabaseClient(
        supabaseURL: URL(string: "https://xtepkxmpcxkhqunasxtq.supabase.co")!,
        supabaseKey: "sb_publishable_9w4BUPZXdBF2ZW0SeXJ-Ig_WotvYIyf",
        options: SupabaseClientOptions(
            auth: SupabaseClientOptions.AuthOptions(
                autoRefreshToken: false,
                emitLocalSessionAsInitialSession: true
            )
        )
    )

    // MARK: Test

    static func testConnection() async -> String {
        do {
            let games: [Game] = try await client.from("games").select().limit(1).execute().value
            return "✅ Connected. Found \(games.count) game(s)."
        } catch { return "❌ \(error.localizedDescription)" }
    }

    // MARK: Lobby — Create / Join / Fetch / Kick / Leave / Delete

    static func createGame(hostName: String, hostUUID: UUID, rounds: Int, mediaType: String) async throws -> String {
        // Keep generating codes until we find one not already in the DB
        var code: String
        repeat {
            code = String(Int.random(in: 100000...999999))
            let existing: [Game] = try await client.from("games").select("code")
                .eq("code", value: code).limit(1).execute().value
            if existing.isEmpty { break }
        } while true
        try await client.from("games").insert(
            GameInsert(code: code, hostUuid: hostUUID, hostName: hostName,
                       rounds: rounds, mediaType: mediaType, status: "lobby")
        ).execute()
        try await client.from("players").insert(
            PlayerInsert(gameCode: code, playerUuid: hostUUID, username: hostName, isHost: true, score: 0)
        ).execute()
        return code
    }

    static func joinGame(code: String, username: String, playerUUID: UUID) async throws {
        let games: [Game] = try await client.from("games").select().eq("code", value: code).execute().value
        guard let game = games.first else { throw GameError.gameNotFound }
        guard game.status == "lobby"  else { throw GameError.gameAlreadyStarted }
        let existing: [Player] = try await client.from("players").select().eq("game_code", value: code).execute().value
        let nameTaken = existing.contains { $0.username.lowercased() == username.lowercased() }
        guard !nameTaken else { throw GameError.usernameTaken }
        try await client.from("players").insert(
            PlayerInsert(gameCode: code, playerUuid: playerUUID, username: username, isHost: false, score: 0)
        ).execute()
    }

    static func fetchPlayers(gameCode: String) async throws -> [Player] {
        return try await client.from("players").select()
            .eq("game_code", value: gameCode).order("joined_at", ascending: true).execute().value
    }

    static func fetchGame(code: String) async throws -> Game? {
        let games: [Game] = try await client.from("games").select().eq("code", value: code).execute().value
        return games.first
    }

    static func kickPlayer(playerUUID: UUID, gameCode: String) async throws {
        try await client.from("players").delete()
            .eq("player_uuid", value: playerUUID.uuidString).eq("game_code", value: gameCode).execute()
    }

    static func leaveGame(playerUUID: UUID, gameCode: String) async throws {
        try await client.from("players").delete()
            .eq("player_uuid", value: playerUUID.uuidString).eq("game_code", value: gameCode).execute()
    }

    static func deleteGame(code: String) async throws {
        try await client.from("games").delete().eq("code", value: code).execute()
    }

    // MARK: Image Selection (local only — no DB write needed until upload phase)

    static func markImagesReady(playerUUID: UUID, gameCode: String) async throws {
        try await client.from("players")
            .update(ImagesReadyUpdate(imagesReady: true))
            .eq("player_uuid", value: playerUUID.uuidString).eq("game_code", value: gameCode).execute()
    }

    static func fetchGameImages(gameCode: String, playerUUID: UUID? = nil) async throws -> [GameImage] {
        var query = client.from("game_images").select().eq("game_code", value: gameCode)
        if let playerUUID { query = query.eq("player_uuid", value: playerUUID.uuidString) }
        return try await query.execute().value
    }

    static func getImagePublicURL(path: String) -> URL? {
        return try? client.storage.from("game-images").getPublicURL(path: path)
    }

    /// Uploads a compressed image to the deterministic round path in Storage.
    /// Path convention: {gameCode}/{playerUUID}/r{roundIndex}.jpg
    static func uploadRoundImage(gameCode: String, roundIndex: Int, playerUUID: UUID, data: Data) async throws {
        let path = "\(gameCode)/\(playerUUID.uuidString)/r\(roundIndex).jpg"
        print("[SM] uploadRoundImage path=\(path) size=\(data.count)b")
        try await client.storage.from("game-images")
            .upload(path, data: data, options: FileOptions(contentType: "image/jpeg"))
        print("[SM] uploadRoundImage OK")
    }

    /// Uploads a trimmed/exported video to the deterministic round path in Storage.
    /// Path convention: {gameCode}/{playerUUID}/r{roundIndex}.mp4
    static func uploadRoundVideo(gameCode: String, roundIndex: Int, playerUUID: UUID, data: Data) async throws {
        let path = "\(gameCode)/\(playerUUID.uuidString)/r\(roundIndex).mp4"
        print("[SM] uploadRoundVideo path=\(path) size=\(data.count / 1024)KB")
        try await client.storage.from("game-images")
            .upload(path, data: data, options: FileOptions(contentType: "video/mp4"))
        print("[SM] uploadRoundVideo OK")
    }

    // MARK: Game Initialization (host only)

    /// Builds the round schedule from the player list, assigning players to rounds in a shuffled
    /// repeating cycle. Images are not involved here — each player's device uploads only the image(s)
    /// assigned to them during the "uploading" phase in PlayGame.
    static func initializeAndStartGame(gameCode: String, rounds: Int, players: [Player]) async throws {
        guard !players.isEmpty else { throw GameError.unknownError("No players in game.") }

        // Build assignment list: shuffle players, repeat cycle until we have `rounds` entries
        var pool = players.shuffled()
        var assignments: [Player] = []
        while assignments.count < rounds {
            if pool.isEmpty { pool = players.shuffled() }
            assignments.append(pool.removeFirst())
        }

        let schedule: [RoundScheduleEntry] = assignments.enumerated().map { (idx, player) in
            let correctUUID = player.playerUuid.uuidString
            var options = players
                .filter { $0.playerUuid != player.playerUuid }
                .shuffled()
                .prefix(min(3, players.count - 1))
                .map { AnswerOption(playerUuid: $0.playerUuid.uuidString, username: $0.username) }
            options.append(AnswerOption(playerUuid: correctUUID, username: player.username))
            options.shuffle()
            // storagePath is nil — will be populated by finalizeUploadsAndStart
            return RoundScheduleEntry(roundIndex: idx, storagePath: nil,
                                      correctPlayerUuid: correctUUID, answerOptions: options)
        }

        try await client.from("game_state").insert(
            GameStateInsert(gameCode: gameCode, currentRound: 0, totalRounds: rounds,
                            currentImagePath: "", correctPlayerUuid: "",
                            answerOptions: [], phase: "uploading", roundSchedule: schedule)
        ).execute()

        try await client.from("games")
            .update(GameStatusUpdate(status: "playing")).eq("code", value: gameCode).execute()
    }

    /// Returns (uploaded, total) counts by listing storage files for each player assigned in the schedule.
    /// Checks for .jpg (photos) or .mp4 (videos) based on mediaType.
    static func checkUploadProgress(gameCode: String, schedule: [RoundScheduleEntry], mediaType: String = "photos") async -> (uploaded: Int, total: Int) {
        let ext   = mediaType == "videos" ? "mp4" : "jpg"
        let total = schedule.count
        guard total > 0 else { return (0, 0) }

        var uploaded = 0
        let playerUUIDs = Set(schedule.map { $0.correctPlayerUuid })

        for playerUUID in playerUUIDs {
            let folderPath = "\(gameCode)/\(playerUUID)"
            if let files = try? await client.storage.from("game-images").list(path: folderPath) {
                let fileNames = Set(files.map { $0.name })
                for entry in schedule where entry.correctPlayerUuid == playerUUID {
                    if fileNames.contains("r\(entry.roundIndex).\(ext)") {
                        uploaded += 1
                    }
                }
            }
        }
        print("[SM] checkUploadProgress: \(uploaded)/\(total)")
        return (uploaded, total)
    }

    /// Returns true once every round slot has an uploaded file in Storage.
    static func allScheduledImagesUploaded(gameCode: String, schedule: [RoundScheduleEntry], mediaType: String = "photos") async -> Bool {
        let (uploaded, total) = await checkUploadProgress(gameCode: gameCode, schedule: schedule, mediaType: mediaType)
        return total > 0 && uploaded == total
    }

    /// Called by the host once all uploads are confirmed. Fills in deterministic storage paths and
    /// transitions game_state from "uploading" → "question".
    static func finalizeUploadsAndStart(gameCode: String, mediaType: String = "photos") async throws {
        guard let gs = try await fetchGameState(gameCode: gameCode) else { return }

        let ext = mediaType == "videos" ? "mp4" : "jpg"
        var updatedSchedule = gs.roundSchedule
        for i in 0..<updatedSchedule.count {
            let e = updatedSchedule[i]
            updatedSchedule[i] = RoundScheduleEntry(
                roundIndex: e.roundIndex,
                storagePath: "\(gameCode)/\(e.correctPlayerUuid)/r\(e.roundIndex).\(ext)",
                correctPlayerUuid: e.correctPlayerUuid,
                answerOptions: e.answerOptions
            )
        }

        guard let first = updatedSchedule.first, let firstPath = first.storagePath else {
            throw GameError.unknownError("First media path missing.")
        }

        // 3-second sync buffer so every device loads the image before the countdown starts
        let startAt = Date().addingTimeInterval(3)
        try await client.from("game_state")
            .update(FinalizeGameStateUpdate(
                roundSchedule: updatedSchedule,
                currentImagePath: firstPath, correctPlayerUuid: first.correctPlayerUuid,
                answerOptions: first.answerOptions, phase: "question", roundStartedAt: startAt
            ))
            .eq("game_code", value: gameCode).execute()
    }

    // MARK: Game State

    static func fetchGameState(gameCode: String) async throws -> GameState? {
        let results: [GameState] = try await client.from("game_state").select()
            .eq("game_code", value: gameCode).execute().value
        return results.first
    }

    static func advanceToLeaderboard(gameCode: String) async throws {
        try await client.from("game_state")
            .update(LeaderboardPhaseUpdate(phase: "leaderboard", leaderboardStartedAt: Date()))
            .eq("game_code", value: gameCode).execute()
    }

    static func advanceToNextRound(gameCode: String, newRound: Int, entry: RoundScheduleEntry) async throws {
        guard let path = entry.storagePath else {
            throw GameError.unknownError("Image path missing for round \(newRound).")
        }
        // Start 3 seconds in the future so all devices have time to receive the
        // new game_state before the countdown begins (sync buffer).
        let startAt = Date().addingTimeInterval(3)
        try await client.from("game_state")
            .update(NextRoundUpdate(currentRound: newRound, roundStartedAt: startAt,
                                   currentImagePath: path, correctPlayerUuid: entry.correctPlayerUuid,
                                   answerOptions: entry.answerOptions, phase: "question"))
            .eq("game_code", value: gameCode).execute()
    }

    static func finishGame(gameCode: String) async throws {
        try await client.from("game_state").update(PhaseUpdate(phase: "finished"))
            .eq("game_code", value: gameCode).execute()
        try await client.from("games").update(GameStatusUpdate(status: "finished"))
            .eq("code", value: gameCode).execute()
    }

    // MARK: Answers

    static func submitAnswer(gameCode: String, roundIndex: Int, playerUUID: String,
                             guessedPlayerUUID: String, answeredAt: Date, pointsEarned: Int) async throws {
        try await client.from("round_answers")
            .upsert(AnswerUpsert(gameCode: gameCode, roundIndex: roundIndex, playerUuid: playerUUID,
                                 guessedPlayerUuid: guessedPlayerUUID, answeredAt: answeredAt,
                                 pointsEarned: pointsEarned),
                    onConflict: "game_code,round_index,player_uuid")
            .execute()
    }

    static func fetchRoundAnswers(gameCode: String, roundIndex: Int) async throws -> [RoundAnswer] {
        return try await client.from("round_answers").select()
            .eq("game_code", value: gameCode).eq("round_index", value: roundIndex).execute().value
    }

    static func fetchAllAnswers(gameCode: String) async throws -> [RoundAnswer] {
        return try await client.from("round_answers").select()
            .eq("game_code", value: gameCode).execute().value
    }

    // MARK: Leaderboard (computed client-side)

    static func computeLeaderboard(players: [Player], allAnswers: [RoundAnswer],
                                   currentRoundIndex: Int) -> [LeaderboardEntry] {
        var totals: [String: Int] = [:]
        var roundScores: [String: Int] = [:]
        for answer in allAnswers {
            totals[answer.playerUuid, default: 0] += answer.pointsEarned
            if answer.roundIndex == currentRoundIndex {
                roundScores[answer.playerUuid] = answer.pointsEarned
            }
        }
        return players.map { p in
            LeaderboardEntry(id: p.playerUuid.uuidString, username: p.username,
                             totalScore: totals[p.playerUuid.uuidString, default: 0],
                             roundScore: roundScores[p.playerUuid.uuidString, default: 0])
        }.sorted { $0.totalScore > $1.totalScore }
    }

    // MARK: Full cleanup (called when host navigates Home from GameFinished)

    /// Deletes the game row (cascades to players, game_state, game_images, round_answers)
    /// and removes all associated Storage files.
    static func cleanupGame(code: String) async throws {
        // Collect storage paths from round schedule before the cascade wipes rows
        let gs    = try? await fetchGameState(gameCode: code)
        let paths = gs?.roundSchedule.compactMap { $0.storagePath } ?? []

        // Delete game row — DB cascade handles everything else
        try await deleteGame(code: code)

        // Remove storage files (best effort — orphaned files are non-critical)
        if !paths.isEmpty {
            try? await client.storage.from("game-images").remove(paths: paths)
        }
    }

    // MARK: Image compression utility

    static func compressImage(_ data: Data, maxDimension: CGFloat = 1080, quality: CGFloat = 0.5) -> Data? {
        guard let uiImage = UIImage(data: data) else { return data }
        let scale   = min(maxDimension / uiImage.size.width, maxDimension / uiImage.size.height, 1.0)
        let newSize = CGSize(width: uiImage.size.width * scale, height: uiImage.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        let resized  = renderer.image { _ in uiImage.draw(in: CGRect(origin: .zero, size: newSize)) }
        return resized.jpegData(compressionQuality: quality)
    }
}
