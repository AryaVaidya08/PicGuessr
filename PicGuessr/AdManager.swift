//
//  AdManager.swift
//  PicGuessr
//
//  Placeholder for Google AdMob interstitial ads.
//
//  ── Integration checklist (when ready to add real ads) ─────────────────────
//  1. Add GoogleMobileAds SDK via Swift Package Manager:
//       https://github.com/googleads/swift-package-manager-google-mobile-ads
//  2. Add GADApplicationIdentifier to Info.plist with your real Ad Unit ID.
//  3. Replace the stub below with a real GADInterstitialAd load + present call.
//  4. Call GADMobileAds.sharedInstance().start(completionHandler: nil) in
//     PicGuessrApp.init() (or in the @main body).
//  ───────────────────────────────────────────────────────────────────────────

import Foundation

final class AdManager {
    static let shared = AdManager()
    private init() {}

    // MARK: - Interstitial

    /// Presents a full-screen interstitial ad, then calls `completion` when it is dismissed.
    /// Currently a no-op stub — swap the body with real AdMob code when integrating the SDK.
    ///
    /// - Parameter completion: Called after the ad is dismissed (or immediately if no ad is shown).
    func showInterstitialAd(completion: @escaping () -> Void) {
        // ── STUB ─────────────────────────────────────────────────────────────
        // TODO: Replace with GADInterstitialAd.load(withAdUnitID:request:completionHandler:)
        //       Present the loaded ad in the completionHandler, then call `completion`
        //       inside the GADFullScreenContentDelegate.adDidDismissFullScreenContent callback.
        // ─────────────────────────────────────────────────────────────────────
        completion()
    }
}
