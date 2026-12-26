//
//  PhotoLibraryAccess.swift
//  touchtime
//

import Photos

extension PHPhotoLibrary {
    /// Whether a capture can be saved to the library, asking for access to
    /// add to it the first time.
    static func requestAddAccess() async -> Bool {
        switch await requestAuthorization(for: .addOnly) {
        case .authorized, .limited:
            true
        case .notDetermined, .denied, .restricted:
            false
        @unknown default:
            false
        }
    }
}
