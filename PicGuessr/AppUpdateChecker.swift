//
//  AppUpdateChecker.swift
//  PicGuessr
//
//  Queries the App Store on launch and forces an update if a newer version exists.
//

import Combine
import SwiftUI

@MainActor
final class AppUpdateChecker: ObservableObject {
    @Published var updateRequired = false
    @Published var storeURL: URL?

    func checkForUpdate() async {
        guard
            let bundleID      = Bundle.main.bundleIdentifier,
            let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
            let lookupURL     = URL(string: "https://itunes.apple.com/lookup?bundleId=\(bundleID)")
        else { return }

        do {
            let (data, _) = try await URLSession.shared.data(from: lookupURL)
            guard
                let json        = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let results     = json["results"] as? [[String: Any]],
                let first       = results.first,
                let storeVersion = first["version"] as? String,
                let trackViewURLString = first["trackViewUrl"] as? String
            else { return }

            if isNewer(storeVersion, than: currentVersion) {
                storeURL      = URL(string: trackViewURLString)
                updateRequired = true
            }
        } catch {
            // Non-critical — silently ignore network/parse failures
        }
    }

    private func isNewer(_ store: String, than current: String) -> Bool {
        store.compare(current, options: .numeric) == .orderedDescending
    }
}
