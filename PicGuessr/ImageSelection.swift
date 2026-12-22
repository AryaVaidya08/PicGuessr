//
//  ImageSelection.swift
//  PicGuessr
//
//  Shows 16 random photos from the camera roll in a 4×4 grid.
//  Player taps YES to contribute all 16 to the game pool, or NO to see the next 16.
//  On YES: images are compressed, uploaded to Supabase Storage, and the player is
//  marked images_ready = true so the host can see the checkmark in the lobby.
//

import SwiftUI
import Photos
import UIKit

struct ImageSelection: View {

    @EnvironmentObject var session: GameSession
    @Environment(\.dismiss) private var dismiss

    // Photo library
    @State private var assets: [PHAsset] = []
    @State private var thumbnails: [String: UIImage] = [:]  // assetLocalIdentifier → UIImage
    @State private var currentPage = 0

    // Upload state
    @State private var isUploading = false
    @State private var uploadProgress: Double = 0
    @State private var uploadError: String?

    // Auth
    @State private var authStatus: PHAuthorizationStatus = .notDetermined
    @State private var showDeniedMessage = false

    // Press-and-hold full-screen preview
    @State private var pressedAssetId: String? = nil
    @State private var previewImage: UIImage? = nil

    // Swap feature
    @State private var isSwapMode     = false
    @State private var swapUsed       = false
    @State private var swapOverrideIndex: Int?    = nil
    @State private var swapOverrideAsset: PHAsset? = nil

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 4)

    // MARK: Derived

    private var pageAssets: [PHAsset] {
        let start = currentPage * 16
        let end   = min(start + 16, assets.count)
        guard start < assets.count else { return [] }
        return Array(assets[start..<end])
    }

    private var hasMorePages: Bool { (currentPage + 1) * 16 < assets.count }

    /// pageAssets with any pending swap applied.
    private var effectivePageAssets: [PHAsset] {
        var result = pageAssets
        if let idx = swapOverrideIndex, let asset = swapOverrideAsset, idx < result.count {
            result[idx] = asset
        }
        return result
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ZStack {
                switch authStatus {
                case .authorized, .limited:
                    photoGrid
                case .denied, .restricted:
                    deniedView
                default:
                    requestingView
                }

                if isUploading {
                    uploadOverlay
                }

                // Full-screen press-and-hold preview
                if pressedAssetId != nil {
                    ZStack {
                        Color.black.opacity(0.92).ignoresSafeArea()
                        if let img = previewImage {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFit()
                                .padding(8)
                                .transition(.opacity.animation(.easeIn(duration: 0.1)))
                        } else {
                            ProgressView().tint(.white).scaleEffect(1.5)
                        }
                    }
                    .allowsHitTesting(false)
                    .zIndex(100)
                    .transition(.opacity)
                }
            }
            .navigationTitle("Choose Your Photos")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.red)
                }
            }
            .alert("Upload Failed", isPresented: Binding(
                get: { uploadError != nil },
                set: { if !$0 { uploadError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(uploadError ?? "")
            }
        }
        .onAppear { checkAuthorization() }
    }

    // MARK: Subviews

    private var photoGrid: some View {
        VStack(spacing: 0) {
            // Instruction banner
            VStack(spacing: 4) {
                Text(isSwapMode ? "Tap a photo to swap it out" : "Accept these 16 photos for the game?")
                    .font(.subheadline)
                    .foregroundColor(isSwapMode ? .blue : .primary)
                    .animation(.easeInOut(duration: 0.2), value: isSwapMode)
            }
            .padding(.vertical, 10)

            // 4×4 thumbnail grid
            LazyVGrid(columns: columns, spacing: 3) {
                ForEach(effectivePageAssets, id: \.localIdentifier) { asset in
                    thumbnailCell(asset)
                }
            }
            .padding(.horizontal, 3)

            Spacer()

            let buttonsDisabled = effectivePageAssets.count < 16 && assets.count > 0

            VStack(spacing: 10) {
                // Swap button — hidden once the swap has been used
                if !swapUsed {
                    Button {
                        isSwapMode.toggle()
                    } label: {
                        Label(
                            isSwapMode ? "Cancel Swap" : "Swap Available!",
                            systemImage: isSwapMode ? "xmark.circle" : "shuffle"
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(isSwapMode ? Color.orange : Color.green)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                        .font(.headline.weight(.semibold))
                        .animation(.easeInOut(duration: 0.2), value: isSwapMode)
                    }
                    .disabled(buttonsDisabled)
                }

                // YES / NO buttons
                HStack(spacing: 16) {
                    Button(action: noTapped) {
                        Label(hasMorePages ? "No" : "NO — Shuffle", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color(.systemGray5))
                            .foregroundColor(.primary)
                            .cornerRadius(14)
                            .font(.headline)
                    }

                    Button(action: yesTapped) {
                        Label("Yes", systemImage: "checkmark")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.blue)
                            .foregroundColor(.white)
                            .cornerRadius(14)
                            .font(.headline.weight(.semibold))
                    }
                }
                .disabled(buttonsDisabled)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }

    @ViewBuilder
    private func thumbnailCell(_ asset: PHAsset) -> some View {
        // Color.clear with aspectRatio gives the cell a concrete square size
        // from the grid column width, so the overlay image can clip correctly.
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay(
                Group {
                    if let img = thumbnails[asset.localIdentifier] {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color(.systemGray4)
                            .overlay(ProgressView().scaleEffect(0.6))
                    }
                }
            )
            .clipped()
            // Swap-mode selection ring
            .overlay(
                Group {
                    if isSwapMode {
                        ZStack {
                            Color.black.opacity(0.20)
                            RoundedRectangle(cornerRadius: 3)
                                .stroke(Color.blue, lineWidth: 2)
                        }
                    }
                }
            )
            .onAppear { loadThumbnail(for: asset) }
            // Press-and-hold preview (normal mode) / tap-to-swap (swap mode)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        guard !isSwapMode else { return }
                        if pressedAssetId != asset.localIdentifier {
                            pressedAssetId = asset.localIdentifier
                            previewImage   = nil
                            loadPreviewImage(for: asset)
                        }
                    }
                    .onEnded { _ in
                        if isSwapMode {
                            performSwap(for: asset)
                            return
                        }
                        pressedAssetId = nil
                        previewImage   = nil
                    }
            )
    }

    private func loadPreviewImage(for asset: PHAsset) {
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode  = .highQualityFormat
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            contentMode: .aspectFit,
            options: options
        ) { image, _ in
            guard let image else { return }
            DispatchQueue.main.async {
                // Only show if the user is still pressing this same asset
                if pressedAssetId == asset.localIdentifier {
                    previewImage = image
                }
            }
        }
    }

    private var requestingView: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            Text("Requesting photo access…")
                .foregroundColor(.secondary)
        }
    }

    private var deniedView: some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.lock.fill")
                .font(.system(size: 60))
                .foregroundColor(.orange)
            Text("Photo Access Denied")
                .font(.title3.weight(.semibold))
            Text("Go to Settings → PicGuessr → Photos and allow access.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)
                .padding(.horizontal, 32)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var uploadOverlay: some View {
        ZStack {
            Color.black.opacity(0.7).ignoresSafeArea()
            VStack(spacing: 20) {
                ProgressView(value: uploadProgress)
                    .progressViewStyle(.linear)
                    .frame(width: 220)
                    .tint(.blue)
                Text("Saving \(Int(uploadProgress * 100))%…")
                    .foregroundColor(.white)
                    .font(.subheadline)
            }
            .padding(32)
            .background(Color(.systemGray6).cornerRadius(16))
        }
    }

    // MARK: Authorization

    private func checkAuthorization() {
        let current = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        authStatus = current
        if current == .authorized || current == .limited {
            loadAssets()
        } else if current == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                DispatchQueue.main.async {
                    authStatus = status
                    if status == .authorized || status == .limited {
                        loadAssets()
                    }
                }
            }
        }
    }

    // MARK: Load assets

    private func loadAssets() {
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let result = PHAsset.fetchAssets(with: fetchOptions)
        var fetched: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in fetched.append(asset) }
        assets = fetched.shuffled()    // random order so each session feels fresh
    }

    private func loadThumbnail(for asset: PHAsset) {
        guard thumbnails[asset.localIdentifier] == nil else { return }
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode  = .opportunistic
        options.resizeMode    = .fast
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 200, height: 200),
            contentMode: .aspectFill,
            options: options
        ) { image, _ in
            guard let image else { return }
            DispatchQueue.main.async { thumbnails[asset.localIdentifier] = image }
        }
    }

    // MARK: Button actions

    private func noTapped() {
        // Reset swap state for the incoming batch
        isSwapMode        = false
        swapUsed          = false
        swapOverrideIndex = nil
        swapOverrideAsset = nil

        if hasMorePages {
            currentPage += 1
        } else {
            // Wrap around and re-shuffle
            assets.shuffle()
            currentPage = 0
            thumbnails.removeAll()
        }
    }

    private func performSwap(for asset: PHAsset) {
        guard let idx = effectivePageAssets.firstIndex(where: { $0.localIdentifier == asset.localIdentifier }) else { return }

        // Pool: any asset not already visible in the effective batch
        let visibleIds = Set(effectivePageAssets.map { $0.localIdentifier })
        let pool = assets.filter { !visibleIds.contains($0.localIdentifier) }
        guard let replacement = pool.randomElement() else { return }

        swapOverrideIndex = idx
        swapOverrideAsset = replacement
        isSwapMode        = false
        swapUsed          = true

        loadThumbnail(for: replacement)
    }

    private func yesTapped() {
        isUploading = true
        uploadProgress = 0
        let localIds = effectivePageAssets.map { $0.localIdentifier }
        Task {
            do {
                // Images are stored locally only — no DB inserts here.
                // Actual uploads happen in PlayGame, only for the specific rounds assigned to this player.
                await MainActor.run { uploadProgress = 0.5 }

                try await SupabaseManager.markImagesReady(
                    playerUUID: session.playerUUID,
                    gameCode:   session.gameCode
                )
                await MainActor.run {
                    session.acceptedLocalIdentifiers = localIds
                    uploadProgress = 1.0
                    isUploading    = false
                    dismiss()
                }
            } catch {
                await MainActor.run {
                    isUploading = false
                    uploadError = error.localizedDescription
                }
            }
        }
    }
}

#Preview {
    ImageSelection()
        .environmentObject(GameSession.preview)
}
