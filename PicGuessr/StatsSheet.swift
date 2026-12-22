//
//  StatsSheet.swift
//  PicGuessr
//
//  Popup showing the player's all-time statistics.
//

import SwiftUI

struct StatsSheet: View {

    @Environment(\.dismiss) private var dismiss
    private let stats = StatsManager.shared
    @State private var showResetAlert = false
    @State private var refreshToken   = 0

    // Gold / Silver / Bronze / Other colours
    private let gold   = Color(red: 1.00, green: 0.84, blue: 0.00)
    private let silver = Color(red: 0.75, green: 0.75, blue: 0.75)
    private let bronze = Color(red: 0.80, green: 0.50, blue: 0.20)
    private let other  = Color.white.opacity(0.25)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 28) {
                    totalGamesCard
                    placementsCard
                    avgTimeCard
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 24)
            }
            .id(refreshToken)
            .navigationTitle("Your Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(role: .destructive) {
                        showResetAlert = true
                    } label: {
                        Text("Reset")
                            .foregroundColor(.red)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Reset Stats", isPresented: $showResetAlert) {
                Button("Reset", role: .destructive) {
                    stats.resetAll()
                    refreshToken += 1
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will permanently delete all your stats. This cannot be undone.")
            }
        }
    }

    // MARK: - Total games

    private var totalGamesCard: some View {
        cardContainer {
            VStack(spacing: 4) {
                Text("\(stats.totalGames)")
                    .font(.system(size: 52, weight: .black, design: .rounded))
                    .foregroundColor(.primary)
                Text("Total Games Played")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
    }

    // MARK: - Placements

    private var placementsCard: some View {
        cardContainer {
            VStack(alignment: .leading, spacing: 16) {
                Text("Placements")
                    .font(.headline)

                // Segmented placement bar
                if stats.totalGames > 0 {
                    placementBar
                        .frame(height: 20)
                        .clipShape(Capsule())
                }

                // Legend rows
                placementRow(icon: "🥇", label: "1st Place", count: stats.firstPlaces,   color: gold)
                Divider()
                placementRow(icon: "🥈", label: "2nd Place", count: stats.secondPlaces, color: silver)
                Divider()
                placementRow(icon: "🥉", label: "3rd Place", count: stats.thirdPlaces,  color: bronze)
                Divider()
                placementRow(icon: "  ", label: "Other",     count: stats.otherFinishes, color: .secondary)
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private var placementBar: some View {
        let total = Double(stats.totalGames)
        GeometryReader { geo in
            HStack(spacing: 0) {
                barSegment(color: gold,   fraction: Double(stats.firstPlaces)  / total, width: geo.size.width)
                barSegment(color: silver, fraction: Double(stats.secondPlaces) / total, width: geo.size.width)
                barSegment(color: bronze, fraction: Double(stats.thirdPlaces)  / total, width: geo.size.width)
                barSegment(color: other,  fraction: Double(stats.otherFinishes) / total, width: geo.size.width)
            }
        }
    }

    private func barSegment(color: Color, fraction: Double, width: CGFloat) -> some View {
        color.frame(width: max(0, CGFloat(fraction) * width))
    }

    private func placementRow(icon: String, label: String, count: Int, color: Color) -> some View {
        HStack(spacing: 10) {
            Text(icon).font(.body)
            Text(label)
                .font(.body)
                .foregroundColor(.primary)
            Spacer()
            Text("\(count)")
                .font(.headline.weight(.bold))
                .foregroundColor(color == .secondary ? .secondary : color)
        }
    }

    // MARK: - Average time

    @ViewBuilder
    private var avgTimeCard: some View {
        if let avg = stats.averageResponseTime {
            cardContainer {
                VStack(spacing: 4) {
                    Text(String(format: "%.1fs", avg))
                        .font(.system(size: 44, weight: .black, design: .rounded))
                        .foregroundColor(.primary)
                    Text("Avg. Response Time")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
        }
    }

    // MARK: - Helper

    private func cardContainer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(16)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(16)
    }
}

#Preview {
    StatsSheet()
}
