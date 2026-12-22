//
//  NetworkMonitor.swift
//  PicGuessr
//
//  Monitors internet connectivity and exposes isConnected for the UI banner.
//

import Combine
import Network
import SwiftUI

@MainActor
final class NetworkMonitor: ObservableObject {
    @Published var isConnected = true

    private let monitor = NWPathMonitor()
    private let queue   = DispatchQueue(label: "com.picguessr.network", qos: .background)

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor [weak self] in
                self?.isConnected = path.status == .satisfied
            }
        }
        monitor.start(queue: queue)
    }

    deinit { monitor.cancel() }
}

// MARK: - Offline Banner

struct OfflineBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.subheadline.weight(.semibold))
            Text("No internet connection")
                .font(.subheadline.weight(.semibold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.red.opacity(0.92))
        .cornerRadius(10)
        .shadow(color: .black.opacity(0.3), radius: 6, y: 3)
        .padding(.top, 8)
    }
}
