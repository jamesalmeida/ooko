import Foundation
import Photos

/// The one path out of the sandbox: copies a photo or drawing someone chose into
/// the device's Photos library (photo viewer, or long-press in My Drawings). Add-only access — Ooko never reads the library.
enum PhotoLibraryExport {
    enum Outcome {
        case saved
        case denied
        case failed
    }

    static func save(fileURL: URL) async -> Outcome {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { return .denied }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset()
                    .addResource(with: .photo, fileURL: fileURL, options: nil)
            }
            return .saved
        } catch {
            return .failed
        }
    }
}
