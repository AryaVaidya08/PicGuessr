//
//  CreateGame.swift
//  PicGuessr
//
//  Host configures game settings and creates the Supabase room.
//

import SwiftUI

struct CreateGame: View {

    @EnvironmentObject var session: GameSession
    @Environment(\.dismiss) var dismiss

    // ── Change this string to update the videos-mode access code ──
    private let videoUnlockCode = "PICVID"

    // ── Settings state ────────────────────────────────────────────
    @State private var mediaType      = "photos"          // "photos" | "videos"
    @State private var roundOption    = RoundOption.ten
    @State private var customRounds   = ""

    // ── UI state ──────────────────────────────────────────────────
    @State private var isCreating     = false
    @State private var errorMessage: String?
    @State private var goToLobby      = false

    // ── Video unlock ──────────────────────────────────────────────
    @State private var videosUnlocked      = false
    @State private var showVideoCodeAlert  = false
    @State private var videoCodeInput      = ""

    // MARK: Round options

    enum RoundOption: String, CaseIterable, Identifiable {
        case five    = "5"
        case ten     = "10"
        case twenty  = "20"
        case custom  = "Custom"

        var id: String { rawValue }

        var count: Int? {
            switch self {
            case .five:   return 5
            case .ten:    return 10
            case .twenty: return 20
            case .custom: return nil
            }
        }
    }

    private var resolvedRounds: Int? {
        roundOption == .custom ? Int(customRounds) : roundOption.count
    }

    private var canCreate: Bool {
        guard !isCreating else { return false }
        if roundOption == .custom {
            guard let r = Int(customRounds), r > 0, r <= 50 else { return false }
        }
        return true
    }

    // MARK: Body

    var body: some View {
        Form {

            // ── Media type ────────────────────────────────────────
            Section("Media Type") {
                Picker("Media", selection: $mediaType) {
                    Label("Photos", systemImage: "photo").tag("photos")
                    Label("Videos 🔒", systemImage: "video").tag("videos")
                }
                .pickerStyle(.segmented)
                .padding(.vertical, 4)
            }
            .onChange(of: mediaType) { _, newValue in
                if newValue == "videos" && !videosUnlocked {
                    mediaType = "photos"
                    videoCodeInput = ""
                    showVideoCodeAlert = true
                }
            }

            // ── Rounds ────────────────────────────────────────────
            Section("Number of Rounds") {
                Picker("Rounds", selection: $roundOption) {
                    ForEach(RoundOption.allCases) { opt in
                        Text(opt.rawValue).tag(opt)
                    }
                }
                .pickerStyle(.segmented)

                if roundOption == .custom {
                    TextField("Enter round count (max 50)", text: $customRounds)
                        .keyboardType(.numberPad)
                }
            }

            // ── Create button ─────────────────────────────────────
            Section {
                Button(action: createGame) {
                    HStack {
                        Spacer()
                        if isCreating {
                            ProgressView()
                                .padding(.trailing, 6)
                            Text("Creating…")
                        } else {
                            Text("Create Game")
                                .fontWeight(.semibold)
                        }
                        Spacer()
                    }
                }
                .disabled(!canCreate)
            }
        }
        .navigationTitle("New Game")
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
        .alert("Enter Access Code", isPresented: $showVideoCodeAlert) {
            TextField("Code", text: $videoCodeInput)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.characters)
            Button("Unlock") {
                if videoCodeInput.uppercased() == videoUnlockCode {
                    videosUnlocked = true
                    mediaType = "videos"
                }
                videoCodeInput = ""
            }
            Button("Cancel", role: .cancel) { videoCodeInput = "" }
        } message: {
            Text("Enter the access code to enable video mode.")
        }
    }

    // MARK: Actions

    private func createGame() {
        guard let rounds = resolvedRounds else { return }
        isCreating = true

        Task {
            do {
                let code = try await SupabaseManager.createGame(
                    hostName:  session.username,
                    hostUUID:  session.playerUUID,
                    rounds:    rounds,
                    mediaType: mediaType
                )
                await MainActor.run {
                    session.gameCode  = code
                    session.isHost    = true
                    session.mediaType = mediaType
                    isCreating        = false
                    goToLobby         = true
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isCreating   = false
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        CreateGame()
            .environmentObject(GameSession())
    }
}
