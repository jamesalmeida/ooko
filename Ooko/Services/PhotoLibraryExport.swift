import Foundation
import Photos

/// The one path out of the sandbox: copies a photo the child chose into the
/// device's Photos library. Add-only access — Ooko never reads the library.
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
