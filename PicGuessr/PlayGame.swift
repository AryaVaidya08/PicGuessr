//
//  PlayGame.swift
//  PicGuessr
//
//  Full-screen photo guessing game.
//  Phases cycle: question (5 s) → leaderboard (7 s) → repeat → finished.
//  The host's client drives phase advancement; all clients poll every 0.5 s.
//

import SwiftUI
import Combine
import Photos
import AVFoundation
import AVKit

struct PlayGame: View {

    @EnvironmentObject var session: GameSession

    // ── DB state ──────────────────────────────────────────────────
    @State private var gameState: GameState?
    @State private var players:   [Player] = []

    // ── Current-round answer (local) ──────────────────────────────
    @State private var myAnswer:   String? = nil   // UUID string of guessed player
    @State private var answeredAt: Date?   = nil

    // ── Timer display ─────────────────────────────────────────────
    @State private var questionTimeLeft: Double = 5.0

    // ── Leaderboard ───────────────────────────────────────────────
    @State private var leaderboard: [LeaderboardEntry] = []

    // ── Navigation ────────────────────────────────────────────────
    @State private var goToFinished = false

    // ── Upload phase ──────────────────────────────────────────────
    @State private var hasStartedUploading = false

    // ── Host upload monitoring ────────────────────────────────────
    @State private var hostUploadedCount    = 0
    @State private var hostTotalCount       = 0
    @State private var uploadLogs: [String] = []
    @State private var lastProgressCheck    = Date.distantPast

    // ── Stable timer anchor (set once per round, not updated by every poll) ──
    @State private var localRoundStartedAt: Date? = nil

    // ── Host dedup (prevent double-advancing) ─────────────────────
    @State private var lastAdvancedRound        = -1
    @State private var lastFinishedLeaderboard  = -1
    @State private var hasCalledFinalize        = false

    // ── All-answered early advance (throttled) ────────────────────
    @State private var lastAnswerCheckDate = Date.distantPast

    // ── Polling ───────────────────────────────────────────────────
    @State private var pollTask: Task<Void, Never>?

    // 50ms tick for smooth timer bars
    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    // MARK: Body

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            content
        }
        .navigationBarHidden(true)
        .statusBarHidden(true)
        .onAppear  { pollTask = Task { await runPolling() } }
        .onDisappear { pollTask?.cancel() }
        .onReceive(tick) { _ in tickTimers() }
        .navigationDestination(isPresented: $goToFinished) {
            GameFinished()
        }
    }

    @ViewBuilder
    private var content: some View {
        if let gs = gameState {
            if gs.phase == "uploading" {
                uploadingView
                    .transition(.opacity)
            } else if gs.phase == "question" {
                questionView(gs)
                    .transition(.opacity)
                    .id("q-\(gs.currentRound)")
            } else if gs.phase == "leaderboard" {
                leaderboardView(gs)
                    .transition(.opacity)
                    .id("lb-\(gs.currentRound)")
            } else {
                Color.black.ignoresSafeArea()
            }
        } else {
            loadingView
                .transition(.opacity)
        }
    }

    private var mediaLabel: String { session.mediaType == "videos" ? "videos" : "images" }

    private var uploadingView: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text("Preparing \(mediaLabel)…")
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.top, 60)

                if session.isHost {
                    // Progress bar
                    VStack(spacing: 8) {
                        ProgressView(value: hostTotalCount > 0 ? Double(hostUploadedCount) / Double(hostTotalCount) : 0)
                            .progressViewStyle(.linear)
                            .tint(.blue)
                            .frame(width: 260)
                        Text("\(hostUploadedCount) / \(hostTotalCount) \(mediaLabel) uploaded")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    // Dev mode log
                    VStack(alignment: .leading, spacing: 3) {
                        Text("DEV LOG")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundColor(.orange)
                            .padding(.bottom, 2)
                        ForEach(Array(uploadLogs.suffix(30).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 9, design: .monospaced))
                                .foregroundColor(.green)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(10)
                    .background(Color.black.opacity(0.85))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.green.opacity(0.4), lineWidth: 1))
                    .cornerRadius(8)
                    .padding(.horizontal, 16)
                } else {
                    ProgressView().tint(.white).scaleEffect(1.5)
                    Text("Uploading your \(mediaLabel)…")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 40)
                }
            }
            .padding(.bottom, 40)
        }
    }

    // MARK: Question Phase

    @ViewBuilder
    private func questionView(_ gs: GameState) -> some View {
        ZStack {
            // Full-screen background
            gameImage(gs)
                .ignoresSafeArea()

            LinearGradient(
                colors: [Color.black.opacity(0.55), .clear, .clear, Color.black.opacity(0.85)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            GeometryReader { geo in
                VStack {
                    // Timer bar at top safe area
                    timerBar(
                        fraction: questionTimeLeft / 10.0,
                        color: questionColor
                    )
                    .padding(.top, geo.safeAreaInsets.top + 8)
                    .padding(.horizontal, 28)

                    Spacer()

                    // Answer grid at bottom safe area
                    answerGrid(gs, geo: geo)
                        .padding(.bottom, geo.safeAreaInsets.bottom + 8)
                        .padding(.horizontal, 28)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func gameImage(_ gs: GameState) -> some View {
        if let path = gs.currentImagePath, !path.isEmpty,
           let url = SupabaseManager.getImagePublicURL(path: path) {
            if path.hasSuffix(".mp4") {
                LoopingVideoPlayer(url: url)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let img):
                        img.resizable()
                            .scaledToFill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                    case .failure:
                        Color(.systemGray4)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    default:
                        Color.black
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(ProgressView().tint(.white))
                    }
                }
            }
        } else {
            Color.black
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func answerGrid(_ gs: GameState, geo: GeometryProxy) -> some View {
        // Disabled during pre-round sync window (roundStartedAt is in the future)
        let preRound = gs.roundStartedAt.map { Date() < $0 } ?? false
        let locked   = myAnswer != nil || questionTimeLeft <= 0 || preRound
        let btnHeight: CGFloat = 44

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                  spacing: 10) {
            ForEach(gs.answerOptions) { option in
                answerButton(option: option, gs: gs, locked: locked, height: btnHeight)
            }
        }
    }

    @ViewBuilder
    private func answerButton(option: AnswerOption, gs: GameState, locked: Bool, height: CGFloat) -> some View {
        let isMyPick  = myAnswer == option.playerUuid
        let isCorrect = option.playerUuid == gs.correctPlayerUuid
        let revealed  = locked && myAnswer != nil

        let bg: Color = {
            guard revealed else {
                return isMyPick ? Color.blue.opacity(0.70) : Color.white.opacity(0.18)
            }
            if isCorrect { return Color.green.opacity(0.80) }
            if isMyPick  { return Color.red.opacity(0.75)   }
            return Color.white.opacity(0.10)
        }()

        let borderColor: Color = {
            guard revealed else {
                return isMyPick ? Color.white.opacity(0.85) : Color.white.opacity(0.30)
            }
            if isCorrect { return Color.green }
            if isMyPick  { return Color.red   }
            return Color.white.opacity(0.15)
        }()

        Button {
            guard myAnswer == nil, questionTimeLeft > 0,
                  !(gs.roundStartedAt.map { Date() < $0 } ?? false) else { return }
            let now = Date()
            myAnswer   = option.playerUuid
            answeredAt = now
            Task { await submitAnswer(gs: gs, guessedUUID: option.playerUuid, at: now) }
        } label: {
            Text(option.username)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.white)
                .shadow(color: .black.opacity(0.75), radius: 2, x: 0, y: 1)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(bg)
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(borderColor, lineWidth: 1.5)
                )
        }
        .disabled(locked)
        .animation(.easeInOut(duration: 0.15), value: bg)
    }

    // MARK: Leaderboard Phase

    @ViewBuilder
    private func leaderboardView(_ gs: GameState) -> some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 0) {
                leaderboardHeader(gs)
                Divider()
                leaderboardList
                leaderboardFooter(gs)
            }

            // Confetti — only on the final leaderboard
            if gs.currentRound + 1 == gs.totalRounds {
                ConfettiOverlay()
                    .id(gs.currentRound)
            }

            // Invisible prefetch of the next round's image (skip for videos)
            if gs.currentRound + 1 < gs.roundSchedule.count,
               let nextPath = gs.roundSchedule[gs.currentRound + 1].storagePath,
               !nextPath.hasSuffix(".mp4"),
               let nextURL  = SupabaseManager.getImagePublicURL(path: nextPath) {
                AsyncImage(url: nextURL) { _ in Color.clear }
                    .frame(width: 1, height: 1)
                    .opacity(0)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder
    private func leaderboardHeader(_ gs: GameState) -> some View {
        VStack(spacing: 6) {
            Text("Round \(gs.currentRound + 1) of \(gs.totalRounds)")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
                .tracking(1)
            Text("Leaderboard")
                .font(.title2.weight(.bold))
        }
        .padding(.vertical, 16)
    }

    private var leaderboardList: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(leaderboard.prefix(10).enumerated()), id: \.element.id) { idx, entry in
                    leaderboardRow(rank: idx + 1, entry: entry)
                    if idx < min(9, leaderboard.count - 1) {
                        Divider().padding(.horizontal)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func leaderboardRow(rank: Int, entry: LeaderboardEntry) -> some View {
        HStack(spacing: 12) {
            Text("\(rank)")
                .font(.system(size: 20, weight: .black, design: .rounded))
                .foregroundColor(rankColor(rank))
                .frame(width: 28, alignment: .center)

            if rank == 1 {
                Image(systemName: "crown.fill").foregroundColor(.yellow).font(.caption)
            }

            Text(entry.username)
                .font(.body.weight(.medium))

            Spacer()

            VStack(alignment: .trailing, spacing: 1) {
                Text("\(entry.totalScore) pts")
                    .font(.headline.weight(.bold))
                if entry.roundScore > 0 {
                    Text("+\(entry.roundScore)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.green)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(rank == 1 ? Color.yellow.opacity(0.06) : Color.clear)
    }

    @ViewBuilder
    private func leaderboardFooter(_ gs: GameState) -> some View {
        if session.isHost {
            Button {
                Task { await advanceFromLeaderboard(gs: gs) }
            } label: {
                Text("Skip  →")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.blue)
                    .padding(.vertical, 14)
            }
            .padding(.bottom, 4)
        } else {
            Color.clear.frame(height: 20)
        }
    }

    private var loadingView: some View {
        VStack(spacing: 16) {
            ProgressView().tint(.white).scaleEffect(1.5)
            Text("Loading game…").foregroundColor(.secondary)
        }
    }

    // MARK: Timer helpers

    private var questionColor: Color {
        if questionTimeLeft > 3 { return .green }
        if questionTimeLeft > 1.5 { return .yellow }
        return .red
    }

    private func timerBar(fraction: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.2)).frame(height: 8)
                Capsule()
                    .fill(color)
                    .frame(width: geo.size.width * CGFloat(max(0, min(1, fraction))), height: 8)
                    .animation(.linear(duration: 0.05), value: fraction)
            }
        }
        .frame(height: 8)
    }

    private func tickTimers() {
        // Use localRoundStartedAt (set once per round) so server polls don't cause timer jumps.
        // During the 3-second pre-round sync window, elapsed is negative → clamped to 10.0 (full bar).
        if let gs = gameState, gs.phase == "question", let start = localRoundStartedAt {
            questionTimeLeft = max(0, min(10.0, 10.0 - Date().timeIntervalSince(start)))
        }
    }

    // MARK: Dev log

    private func appendLog(_ msg: String) async {
        let ts = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        await MainActor.run {
            uploadLogs.append("[\(ts)] \(msg)")
            if uploadLogs.count > 120 { uploadLogs.removeFirst() }
        }
    }

    // MARK: Polling loop

    private func runPolling() async {
        while !Task.isCancelled {
            await doPoll()
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
    }

    private func doPoll() async {
        async let gsTask  = SupabaseManager.fetchGameState(gameCode: session.gameCode)
        async let plrTask = SupabaseManager.fetchPlayers(gameCode: session.gameCode)
        let newGS  = try? await gsTask
        let newPlr = try? await plrTask

        guard let newGS else { return }

        let prevPhase = await MainActor.run { gameState?.phase }
        let prevRound = await MainActor.run { gameState?.currentRound }

        await MainActor.run {
            if let p = newPlr { players = p }
            let phaseChanged = gameState?.phase != newGS.phase
            let roundChanged = gameState?.currentRound != newGS.currentRound
            if phaseChanged || roundChanged {
                withAnimation(.easeInOut(duration: 0.4)) { gameState = newGS }
            } else {
                gameState = newGS
            }
        }

        // Upload phase: each player uploads only their assigned images
        if newGS.phase == "uploading" {
            // Read and set hasStartedUploading on the MainActor to avoid stale captures
            let alreadyStarted = await MainActor.run { hasStartedUploading }
            print("[PG] Phase=uploading | alreadyStarted=\(alreadyStarted) | scheduleCount=\(newGS.roundSchedule.count)")
            if !alreadyStarted {
                await MainActor.run { hasStartedUploading = true }
                print("[PG] Kicking off uploadMyAssignedImages")
                Task { await uploadMyAssignedImages(gs: newGS) }
            }
        }
        // Host monitors upload completion — throttled to once every 3 seconds via lastProgressCheck
        if session.isHost && newGS.phase == "uploading" {
            let alreadyFinalized = await MainActor.run { hasCalledFinalize }
            let shouldCheck = await MainActor.run { Date().timeIntervalSince(lastProgressCheck) >= 3.0 }
            if !alreadyFinalized && shouldCheck {
                await MainActor.run { lastProgressCheck = Date() }
                let (up, total) = await SupabaseManager.checkUploadProgress(
                    gameCode: session.gameCode, schedule: newGS.roundSchedule, mediaType: session.mediaType)
                await MainActor.run {
                    hostUploadedCount = up
                    hostTotalCount    = total
                }
                await appendLog("Upload check: \(up)/\(total) ready")
                if total > 0 && up == total {
                    await MainActor.run { hasCalledFinalize = true }
                    await appendLog("All uploaded — finalizing…")
                    do {
                        try await SupabaseManager.finalizeUploadsAndStart(gameCode: session.gameCode, mediaType: session.mediaType)
                        await appendLog("Finalize OK — starting question phase")
                    } catch {
                        await MainActor.run { hasCalledFinalize = false }  // allow retry
                        await appendLog("Finalize FAILED: \(error.localizedDescription)")
                    }
                }
            }
        }

        // React to phase transitions
        if prevPhase == "question" && newGS.phase == "leaderboard" {
            await fetchLeaderboard(roundIndex: newGS.currentRound)
        }
        // When entering a question round (new phase or new round number), lock in the
        // timer anchor. This prevents subsequent polls from causing timer jumps.
        let enteringQuestion = newGS.phase == "question" &&
            (prevPhase != "question" || prevRound != newGS.currentRound)
        if enteringQuestion {
            await MainActor.run {
                localRoundStartedAt = newGS.roundStartedAt
                myAnswer         = nil
                answeredAt       = nil
                questionTimeLeft = 10.0
            }
        }
        if newGS.phase == "finished" {
            await fetchLeaderboard(roundIndex: newGS.currentRound - 1)
            await MainActor.run { goToFinished = true }
        }

        if session.isHost { await hostCheck(gs: newGS) }
    }

    private func fetchLeaderboard(roundIndex: Int) async {
        guard let answers = try? await SupabaseManager.fetchAllAnswers(gameCode: session.gameCode) else { return }
        let board = SupabaseManager.computeLeaderboard(
            players: players,
            allAnswers: answers,
            currentRoundIndex: roundIndex
        )
        await MainActor.run { leaderboard = board }
    }

    // MARK: Upload assigned media

    private func uploadMyAssignedImages(gs: GameState) async {
        if session.mediaType == "videos" {
            await uploadMyAssignedVideos(gs: gs)
        } else {
            await uploadMyAssignedPhotos(gs: gs)
        }
    }

    /// Finds rounds assigned to this player in the schedule, picks random images from the locally
    /// accepted batch, compresses them, and uploads each to its deterministic storage path.
    private func uploadMyAssignedPhotos(gs: GameState) async {
        let myUUID = session.playerUUID.uuidString
        await appendLog("Upload start | uuid=\(myUUID.prefix(8))…")

        let myEntries = gs.roundSchedule.filter { $0.correctPlayerUuid == myUUID }
        await appendLog("Assigned to \(myEntries.count) round(s)")

        if myEntries.isEmpty {
            await appendLog("No rounds assigned — nothing to upload")
            return
        }

        let localIds = await MainActor.run { session.acceptedLocalIdentifiers }
        if localIds.isEmpty {
            await appendLog("ERROR: acceptedLocalIdentifiers is empty!")
            return
        }

        // Shuffle local IDs so each game uses a different selection
        var shuffledIds = localIds.shuffled()

        for (i, entry) in myEntries.enumerated() {
            let localId = shuffledIds[i % shuffledIds.count]
            await appendLog("Round \(entry.roundIndex): fetching asset…")

            let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil)
            guard let asset = fetchResult.firstObject else {
                await appendLog("Round \(entry.roundIndex): PHAsset not found, skipping")
                continue
            }

            let rawData = await withCheckedContinuation { (cont: CheckedContinuation<Data?, Never>) in
                let opts = PHImageRequestOptions()
                opts.deliveryMode  = .highQualityFormat
                opts.isSynchronous = false
                PHImageManager.default().requestImageDataAndOrientation(for: asset, options: opts) { data, _, _, _ in
                    cont.resume(returning: data)
                }
            }
            guard let raw = rawData else {
                await appendLog("Round \(entry.roundIndex): image data nil, skipping")
                continue
            }
            guard let compressed = SupabaseManager.compressImage(raw) else {
                await appendLog("Round \(entry.roundIndex): compression failed, skipping")
                continue
            }
            await appendLog("Round \(entry.roundIndex): uploading \(compressed.count / 1024)KB…")

            do {
                try await SupabaseManager.uploadRoundImage(
                    gameCode:   session.gameCode,
                    roundIndex: entry.roundIndex,
                    playerUUID: session.playerUUID,
                    data:       compressed
                )
                await appendLog("Round \(entry.roundIndex): upload OK ✓")
            } catch {
                await appendLog("Round \(entry.roundIndex): FAILED — \(error.localizedDescription)")
            }
        }
        await appendLog("Upload complete for this player")
    }

    // MARK: Upload assigned videos

    private func uploadMyAssignedVideos(gs: GameState) async {
        let myUUID = session.playerUUID.uuidString
        await appendLog("Video upload start | uuid=\(myUUID.prefix(8))…")

        let myEntries = gs.roundSchedule.filter { $0.correctPlayerUuid == myUUID }
        await appendLog("Assigned to \(myEntries.count) round(s)")

        if myEntries.isEmpty {
            await appendLog("No rounds assigned — nothing to upload")
            return
        }

        let localIds = await MainActor.run { session.acceptedLocalIdentifiers }
        if localIds.isEmpty {
            await appendLog("ERROR: acceptedLocalIdentifiers is empty!")
            return
        }

        var shuffledIds = localIds.shuffled()

        for (i, entry) in myEntries.enumerated() {
            let localId = shuffledIds[i % shuffledIds.count]
            await appendLog("Round \(entry.roundIndex): fetching video asset…")

            let fetchResult = PHAsset.fetchAssets(withLocalIdentifiers: [localId], options: nil)
            guard let asset = fetchResult.firstObject, asset.mediaType == .video else {
                await appendLog("Round \(entry.roundIndex): video PHAsset not found, skipping")
                continue
            }

            await appendLog("Round \(entry.roundIndex): requesting AVAsset…")
            guard let avAsset = await requestAVAsset(for: asset) else {
                await appendLog("Round \(entry.roundIndex): AVAsset request failed, skipping")
                continue
            }

            await appendLog("Round \(entry.roundIndex): exporting (trimming if > 10s)…")
            guard let videoData = await exportVideoData(asset: avAsset, maxDuration: 10.0) else {
                await appendLog("Round \(entry.roundIndex): export failed, skipping")
                continue
            }

            await appendLog("Round \(entry.roundIndex): uploading \(videoData.count / 1024)KB…")
            do {
                try await SupabaseManager.uploadRoundVideo(
                    gameCode:   session.gameCode,
                    roundIndex: entry.roundIndex,
                    playerUUID: session.playerUUID,
                    data:       videoData
                )
                await appendLog("Round \(entry.roundIndex): upload OK ✓")
            } catch {
                await appendLog("Round \(entry.roundIndex): FAILED — \(error.localizedDescription)")
            }
        }
        await appendLog("Video upload complete for this player")
    }

    private func requestAVAsset(for asset: PHAsset) async -> AVAsset? {
        await withCheckedContinuation { (cont: CheckedContinuation<AVAsset?, Never>) in
            let opts = PHVideoRequestOptions()
            opts.deliveryMode = .highQualityFormat
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestAVAsset(forVideo: asset, options: opts) { avAsset, _, _ in
                cont.resume(returning: avAsset)
            }
        }
    }

    private func exportVideoData(asset: AVAsset, maxDuration: Double) async -> Data? {
        guard let exportSession = AVAssetExportSession(
            asset: asset,
            presetName: AVAssetExportPresetMediumQuality
        ) else { return nil }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".mp4")
        exportSession.outputURL = tempURL
        exportSession.outputFileType = .mp4

        let durationSeconds = CMTimeGetSeconds(asset.duration)
        if durationSeconds > maxDuration {
            let trimEnd = CMTimeMakeWithSeconds(maxDuration, preferredTimescale: 600)
            exportSession.timeRange = CMTimeRange(start: .zero, duration: trimEnd)
        }

        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            exportSession.exportAsynchronously { cont.resume() }
        }

        guard exportSession.status == .completed else {
            try? FileManager.default.removeItem(at: tempURL)
            return nil
        }
        let data = try? Data(contentsOf: tempURL)
        try? FileManager.default.removeItem(at: tempURL)
        return data
    }

    // MARK: Answer submission

    private func submitAnswer(gs: GameState, guessedUUID: String, at time: Date) async {
        guard let startedAt = gs.roundStartedAt else { return }
        let timeLeft  = max(0, 10.0 - time.timeIntervalSince(startedAt))
        let isCorrect = guessedUUID == gs.correctPlayerUuid
        let points    = isCorrect ? Int(timeLeft * 100) : 0
        try? await SupabaseManager.submitAnswer(
            gameCode:          session.gameCode,
            roundIndex:        gs.currentRound,
            playerUUID:        session.playerUUID.uuidString,
            guessedPlayerUUID: guessedUUID,
            answeredAt:        time,
            pointsEarned:      points
        )
    }

    // MARK: Host advancement

    private func hostCheck(gs: GameState) async {
        if gs.phase == "question", lastAdvancedRound != gs.currentRound {
            let isLastRound = gs.currentRound + 1 >= gs.totalRounds
            // Time-expired advance
            if let start = gs.roundStartedAt, Date().timeIntervalSince(start) >= 10.0 {
                lastAdvancedRound = gs.currentRound
                if isLastRound {
                    try? await SupabaseManager.finishGame(gameCode: session.gameCode)
                } else {
                    try? await SupabaseManager.advanceToLeaderboard(gameCode: session.gameCode)
                }
            }
            // Early advance when every player has answered (throttled to 1.5 s)
            else if Date().timeIntervalSince(lastAnswerCheckDate) >= 1.5, players.count > 0 {
                await MainActor.run { lastAnswerCheckDate = Date() }
                if let answers = try? await SupabaseManager.fetchAllAnswers(gameCode: session.gameCode) {
                    let answeredCount = answers.filter { $0.roundIndex == gs.currentRound }.count
                    if answeredCount >= players.count {
                        lastAdvancedRound = gs.currentRound
                        if isLastRound {
                            try? await SupabaseManager.finishGame(gameCode: session.gameCode)
                        } else {
                            try? await SupabaseManager.advanceToLeaderboard(gameCode: session.gameCode)
                        }
                    }
                }
            }
        }
        if gs.phase == "leaderboard",
           let start = gs.leaderboardStartedAt,
           Date().timeIntervalSince(start) >= 7.0,
           lastFinishedLeaderboard != gs.currentRound {
            await advanceFromLeaderboard(gs: gs)
        }
    }

    private func advanceFromLeaderboard(gs: GameState) async {
        guard lastFinishedLeaderboard != gs.currentRound else { return }
        lastFinishedLeaderboard = gs.currentRound
        let next = gs.currentRound + 1
        if next < gs.totalRounds, next < gs.roundSchedule.count {
            try? await SupabaseManager.advanceToNextRound(
                gameCode: session.gameCode,
                newRound: next,
                entry:    gs.roundSchedule[next]
            )
        } else {
            try? await SupabaseManager.finishGame(gameCode: session.gameCode)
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

// MARK: - Confetti

struct ConfettiOverlay: View {
    @State private var opacity: Double = 1.0

    var body: some View {
        ConfettiView()
            .opacity(opacity)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.easeOut(duration: 0.5).delay(1.2)) {
                    opacity = 0
                }
            }
    }
}

struct ConfettiView: View {

    private struct Particle {
        let x: CGFloat
        let color: Color
        let size: CGFloat
        let speed: Double    // fraction of screen height per second
        let rotSpeed: Double // radians per second
        let phase: Double    // y-offset phase 0…1
        let isRect: Bool
    }

    private let particles: [Particle] = {
        let colors: [Color] = [.red, .blue, .green, .yellow, .pink, .orange, .purple, .cyan, .mint]
        return (0..<80).map { _ in
            Particle(
                x:        .random(in: 0...1),
                color:    colors.randomElement()!,
                size:     .random(in: 7...13),
                speed:    .random(in: 0.30...0.60),
                rotSpeed: .random(in: 0.8...3.5),
                phase:    .random(in: 0...1),
                isRect:   .random()
            )
        }
    }()

    var body: some View {
        TimelineView(.animation) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                for p in particles {
                    let rawY = (t * p.speed + p.phase).truncatingRemainder(dividingBy: 1.0)
                    let y    = rawY * (size.height + 20)
                    let x    = p.x * size.width
                    let rot  = CGFloat(t * p.rotSpeed)
                    let xfm  = CGAffineTransform(translationX: x, y: y).rotated(by: rot)
                    let path: Path = p.isRect
                        ? Path(CGRect(x: -p.size / 2, y: -p.size * 0.3,
                                      width: p.size, height: p.size * 0.55)).applying(xfm)
                        : Path(ellipseIn: CGRect(x: -p.size / 2, y: -p.size / 2,
                                                 width: p.size, height: p.size)).applying(xfm)
                    ctx.fill(path, with: .color(p.color.opacity(0.88)))
                }
            }
        }
    }
}

// MARK: - Looping Video Player

/// A UIViewRepresentable that plays a remote or local video URL in a looping, fill-screen AVPlayerLayer.
/// Shorter-than-10s clips loop naturally; longer clips are pre-trimmed before upload.
private struct LoopingVideoPlayer: UIViewRepresentable {

    let url: URL

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        let item   = AVPlayerItem(url: url)
        let player = AVQueuePlayer(items: [item])
        let looper = AVPlayerLooper(player: player, templateItem: item)
        view.setPlayer(player)
        player.isMuted = true
        player.play()
        context.coordinator.player = player
        context.coordinator.looper  = looper
        return view
    }

    func updateUIView(_ uiView: PlayerContainerView, context: Context) {}

    // MARK: Container view — resizes the AVPlayerLayer on layout

    final class PlayerContainerView: UIView {
        private var playerLayer: AVPlayerLayer?

        func setPlayer(_ player: AVPlayer) {
            let layer = AVPlayerLayer(player: player)
            layer.videoGravity = .resizeAspectFill
            self.layer.addSublayer(layer)
            playerLayer = layer
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            playerLayer?.frame = bounds
        }
    }

    // MARK: Coordinator — keeps strong refs so ARC doesn't tear down playback

    final class Coordinator {
        var player: AVQueuePlayer?
        var looper: AVPlayerLooper?

        deinit {
            looper?.disableLooping()
            player?.pause()
        }
    }
}

#Preview {
    PlayGame().environmentObject(GameSession.preview)
}
