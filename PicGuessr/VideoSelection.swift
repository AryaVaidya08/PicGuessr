//
//  VideoSelection.swift
//  PicGuessr
//
//  Shows up to 16 random videos from the camera roll in a 4×4 grid.
//  Player taps YES to contribute all shown videos to the game pool, or NO to see the next batch.
//  On YES: the local identifiers are stored in the session and the player is marked images_ready.
//  Actual video export/upload happens in PlayGame during the "uploading" phase.
//

import SwiftUI
import Photos

struct VideoSelection: View {

    @EnvironmentObject var session: GameSession
    @Environment(\.dismiss) private var dismiss

    // Photo library
    @State private var assets: [PHAsset] = []
    @State private var thumbnails: [String: UIImage] = [:]
    @State private var currentPage = 0

    // Upload state
    @State private var isUploading = false
    @State private var uploadProgress: Double = 0
    @State private var uploadError: String?

    // Auth
    @State private var authStatus: PHAuthorizationStatus = .notDetermined

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 4)

    // MARK: Derived

    private var pageAssets: [PHAsset] {
        let start = currentPage * 16
        let end   = min(start + 16, assets.count)
        guard start < assets.count else { return [] }
        return Array(assets[start..<end])
    }

    private var hasMorePages: Bool { (currentPage + 1) * 16 < assets.count }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ZStack {
                switch authStatus {
                case .authorized, .limited:
                    videoGrid
                case .denied, .restricted:
                    deniedView
                default:
                    requestingView
                }

                if isUploading { uploadOverlay }
            }
            .navigationTitle("Choose Your Videos")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundColor(.red)
                }
            }
            .alert("Failed", isPresented: Binding(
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

    private var videoGrid: some View {
        VStack(spacing: 0) {
            Text("Accept these videos for the game?")
                .font(.subheadline)
                .padding(.vertical, 10)

            if assets.isEmpty {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("No videos found in your library.")
                        .foregroundColor(.secondary)
                }
                Spacer()
            } else {
                LazyVGrid(columns: columns, spacing: 3) {
                    ForEach(pageAssets, id: \.localIdentifier) { asset in
                        thumbnailCell(asset)
                    }
                }
                .padding(.horizontal, 3)

                Spacer()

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
                .disabled(pageAssets.isEmpty)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
        }
    }

    @ViewBuilder
    private func thumbnailCell(_ asset: PHAsset) -> some View {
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
            // Play icon badge
            .overlay(
                Image(systemName: "play.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .padding(4)
                    .background(Color.black.opacity(0.55))
                    .cornerRadius(3)
                    .padding(3),
                alignment: .topLeading
            )
            // Duration badge
            .overlay(
                Text(durationText(for: asset))
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.60))
                    .cornerRadius(3)
                    .padding(3),
                alignment: .bottomTrailing
            )
            .onAppear { loadThumbnail(for: asset) }
    }

    private func durationText(for asset: PHAsset) -> String {
        let d = Int(asset.duration)
        return String(format: "%d:%02d", d / 60, d % 60)
    }

    private var requestingView: some View {
        VStack(spacing: 16) {
            Image(systemName: "video.fill")
                .font(.system(size: 60))
                .foregroundColor(.secondary)
            Text("Requesting photo library access…")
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
                    if status == .authorized || status == .limited { loadAssets() }
                }
            }
        }
    }

    // MARK: Load assets

    private func loadAssets() {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(with: opts)
        var fetched: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in fetched.append(asset) }
        assets = fetched.shuffled()
    }

    private func loadThumbnail(for asset: PHAsset) {
        guard thumbnails[asset.localIdentifier] == nil else { return }
        let opts = PHImageRequestOptions()
        opts.isSynchronous = false
        opts.deliveryMode  = .opportunistic
        opts.resizeMode    = .fast
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 200, height: 200),
            contentMode: .aspectFill,
            options: opts
        ) { image, _ in
            guard let image else { return }
            DispatchQueue.main.async { thumbnails[asset.localIdentifier] = image }
        }
    }

    // MARK: Button actions

    private func noTapped() {
        if hasMorePages {
            currentPage += 1
        } else {
            assets.shuffle()
            currentPage = 0
            thumbnails.removeAll()
        }
    }

    private func yesTapped() {
        isUploading = true
        uploadProgress = 0
        let localIds = pageAssets.map { $0.localIdentifier }
        Task {
            do {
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
    VideoSelection()
        .environmentObject(GameSession.preview)
}
