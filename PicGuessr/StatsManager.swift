//
//  StatsManager.swift
//  PicGuessr
//
//  Persists per-device game statistics in UserDefaults.
//

import Foundation

final class StatsManager {

    static let shared = StatsManager()
    private init() {}

    private let defaults = UserDefaults.standard

    private enum Key {
        static let totalGames          = "stats_totalGames"
        static let firstPlaces         = "stats_firstPlaces"
        static let secondPlaces        = "stats_secondPlaces"
        static let thirdPlaces         = "stats_thirdPlaces"
        static let totalRoundsPlayed   = "stats_totalRoundsPlayed"
        static let totalScoreEarned    = "stats_totalScoreEarned"
        static let totalCorrectAnswers = "stats_totalCorrectAnswers"
    }

    var totalGames: Int {
        get { defaults.integer(forKey: Key.totalGames) }
        set { defaults.set(newValue, forKey: Key.totalGames) }
    }
    var firstPlaces: Int {
        get { defaults.integer(forKey: Key.firstPlaces) }
        set { defaults.set(newValue, forKey: Key.firstPlaces) }
    }
    var secondPlaces: Int {
        get { defaults.integer(forKey: Key.secondPlaces) }
        set { defaults.set(newValue, forKey: Key.secondPlaces) }
    }
    var thirdPlaces: Int {
        get { defaults.integer(forKey: Key.thirdPlaces) }
        set { defaults.set(newValue, forKey: Key.thirdPlaces) }
    }
    var totalRoundsPlayed: Int {
        get { defaults.integer(forKey: Key.totalRoundsPlayed) }
        set { defaults.set(newValue, forKey: Key.totalRoundsPlayed) }
    }
    var totalScoreEarned: Int {
        get { defaults.integer(forKey: Key.totalScoreEarned) }
        set { defaults.set(newValue, forKey: Key.totalScoreEarned) }
    }
    var totalCorrectAnswers: Int {
        get { defaults.integer(forKey: Key.totalCorrectAnswers) }
        set { defaults.set(newValue, forKey: Key.totalCorrectAnswers) }
    }

    var otherFinishes: Int {
        max(0, totalGames - firstPlaces - secondPlaces - thirdPlaces)
    }

    /// Average time taken to answer correctly.
    /// Points = timeLeft * 100, so timeTaken = 10 − (points / 100).
    var averageResponseTime: Double? {
        guard totalCorrectAnswers > 0 else { return nil }
        let avgTimeLeft = Double(totalScoreEarned) / Double(totalCorrectAnswers) / 100.0
        return max(0, 10.0 - avgTimeLeft)
    }

    func resetAll() {
        totalGames          = 0
        firstPlaces         = 0
        secondPlaces        = 0
        thirdPlaces         = 0
        totalRoundsPlayed   = 0
        totalScoreEarned    = 0
        totalCorrectAnswers = 0
    }

    func recordGame(rank: Int, roundsPlayed: Int, scoreEarned: Int, correctAnswers: Int) {
        totalGames          += 1
        totalRoundsPlayed   += roundsPlayed
        totalScoreEarned    += scoreEarned
        totalCorrectAnswers += correctAnswers
        switch rank {
        case 1: firstPlaces  += 1
        case 2: secondPlaces += 1
        case 3: thirdPlaces  += 1
        default: break
        }
    }
}
