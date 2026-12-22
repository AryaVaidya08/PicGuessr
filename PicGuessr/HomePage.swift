//
//  HomePage.swift
//  PicGuessr
//
//  Entry screen: player enters their name then creates or joins a game.
//

import SwiftUI

struct HomePage: View {

    @EnvironmentObject var session: GameSession

    @State private var username: String = ""
    @State private var showCreateGame = false
    @State private var showJoinGame   = false
    @State private var showStats      = false

    // Backend smoke-test
    @State private var testResult: String?
    @State private var showTestAlert  = false

    private var isValidUsername: Bool {
        !username.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer()

                // ── Title ──────────────────────────────────────────
                VStack(spacing: 6) {
                    Text("Welcome to")
                        .font(.title2)
                        .foregroundColor(.secondary)
                    Text("PicGuessr")
                        .font(.system(size: 48, weight: .heavy))
                        .foregroundColor(.blue)
                }
                .padding(.bottom, 48)

                // ── Name Input ─────────────────────────────────────
                VStack(alignment: .leading, spacing: 6) {
                    Text("Your Name")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 40)

                    TextField("Enter your name", text: $username)
                        .textFieldStyle(.roundedBorder)
                        .padding(.horizontal, 40)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.words)
                        .font(.body)
                        .submitLabel(.done)
                        .onChange(of: username) { _, new in
                            if new.count > 25 { username = String(new.prefix(25)) }
                        }
                }
                .padding(.bottom, 32)

                // ── Buttons ────────────────────────────────────────
                VStack(spacing: 14) {
                    Button {
                        session.username = username.trimmingCharacters(in: .whitespaces)
                        showCreateGame = true
                    } label: {
                        Label("Create Game", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(isValidUsername ? Color.blue : Color.gray.opacity(0.35))
                            .foregroundColor(.white)
                            .cornerRadius(14)
                            .font(.headline)
                    }
                    .disabled(!isValidUsername)
                    .padding(.horizontal, 40)

                    Button {
                        session.username = username.trimmingCharacters(in: .whitespaces)
                        showJoinGame = true
                    } label: {
                        Label("Join Game", systemImage: "person.badge.plus.fill")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(isValidUsername ? Color.green : Color.gray.opacity(0.35))
                            .foregroundColor(.white)
                            .cornerRadius(14)
                            .font(.headline)
                    }
                    .disabled(!isValidUsername)
                    .padding(.horizontal, 40)
                }

                Spacer()

                // ── Debug ──────────────────────────────────────────
                Button("Test Backend Connection") {
                    Task {
                        let result = await SupabaseManager.testConnection()
                        await MainActor.run {
                            testResult    = result
                            showTestAlert = true
                        }
                    }
                }
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.bottom, 32)
            }
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { session.shouldDismissToRoot = false }
            // ── Pop entire stack when any child triggers shouldDismissToRoot ──
            .onChange(of: session.shouldDismissToRoot) { _, new in
                if new {
                    showCreateGame = false
                    showJoinGame   = false
                }
            }
            // ── Navigation destinations ────────────────────────────
            .navigationDestination(isPresented: $showCreateGame) {
                CreateGame()
            }
            .navigationDestination(isPresented: $showJoinGame) {
                JoinGame()
            }
            // ── Stats sheet ────────────────────────────────────────
            .sheet(isPresented: $showStats) {
                StatsSheet()
            }
            // ── Alerts ─────────────────────────────────────────────
            .alert("Backend Test", isPresented: $showTestAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(testResult ?? "")
            }
            // ── Stats toolbar button ───────────────────────────────
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showStats = true } label: {
                        Image(systemName: "chart.bar.fill")
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }
}

#Preview {
    HomePage()
        .environmentObject(GameSession())
}
