import Foundation
import Photos

enum PhotoLibrarySaver {
    static func requestAddOnlyAuthorization() async -> PHAuthorizationStatus {
        await withCheckedContinuation { cont in
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                cont.resume(returning: status)
            }
        }
    }

    static func save(heifData: Data) async throws {
        let status = await requestAddOnlyAuthorization()
        guard status == .authorized || status == .limited else {
            throw ConvertError.saveDenied
        }

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest()
            let options = PHAssetResourceCreationOptions()
            options.uniformTypeIdentifier = "public.heic"
            request.addResource(with: .photo, data: heifData, options: options)
        }
    }

    static func save(heifURL: URL) async throws {
        let status = await requestAddOnlyAuthorization()
        guard status == .authorized || status == .limited else {
            throw ConvertError.saveDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            _ = PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: heifURL)
        }
    }

    /// 元アセットが分かる場合は、creationDate などを引き継いで保存する。
    /// 公開 API では「追加日時」自体は設定できないため、ライブラリの
    /// 並び・表示日時を決める creationDate を元に戻すことで置換に近づける。
    static func save(heifData: Data, originalLocalIdentifier: String?) async throws {
        guard let originalLocalIdentifier else {
            try await save(heifData: heifData)
            return
        }
        _ = try await PhotoLibraryReplacer.save(
            heifData: heifData,
            originalLocalIdentifier: originalLocalIdentifier,
            deleteOriginal: false
        )
    }

    static func save(heifURL: URL, originalLocalIdentifier: String?) async throws {
        guard let originalLocalIdentifier else {
            try await save(heifURL: heifURL)
            return
        }
        _ = try await PhotoLibraryReplacer.save(
            heifURL: heifURL,
            originalLocalIdentifier: originalLocalIdentifier,
            deleteOriginal: false
        )
    }
}
