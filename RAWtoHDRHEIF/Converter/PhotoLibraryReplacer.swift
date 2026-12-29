import Foundation
import Photos

/// 変換後 HEIF を、元 RAW アセットのメタデータを引き継いで保存する疑似置換。
///
/// 公開 API (Photos) では写真の「追加日時」そのものは設定できない。
/// そのため、ライブラリの並び順・表示日時を決める `creationDate` を
/// 元アセットの値に戻し、あわせて位置情報・お気に入り・非表示・
/// 通常アルバム所属・ファイル名 (拡張子は .HEIC) をコピーする。
/// `deleteOriginal` が true の場合は、同じ変更トランザクションで
/// 元アセットも削除する (削除は「最近削除した項目」へ入る)。
enum PhotoLibraryReplacer {
    struct Result {
        let localIdentifier: String?
        let preservedMetadata: Bool
        let deletedOriginal: Bool
    }

    private enum Source {
        case data(Data)
        case file(URL)
    }

    static func requestReadWriteAuthorization() async -> PHAuthorizationStatus {
        await withCheckedContinuation { cont in
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
                cont.resume(returning: status)
            }
        }
    }

    static func save(
        heifData: Data,
        originalLocalIdentifier: String?,
        fallbackCreationDate: Date? = nil,
        deleteOriginal: Bool = false
    ) async throws -> Result {
        try await save(
            source: .data(heifData),
            originalLocalIdentifier: originalLocalIdentifier,
            fallbackCreationDate: fallbackCreationDate,
            deleteOriginal: deleteOriginal
        )
    }

    static func save(
        heifURL: URL,
        originalLocalIdentifier: String?,
        fallbackCreationDate: Date? = nil,
        deleteOriginal: Bool = false
    ) async throws -> Result {
        try await save(
            source: .file(heifURL),
            originalLocalIdentifier: originalLocalIdentifier,
            fallbackCreationDate: fallbackCreationDate,
            deleteOriginal: deleteOriginal
        )
    }

    private static func save(
        source: Source,
        originalLocalIdentifier: String?,
        fallbackCreationDate: Date?,
        deleteOriginal: Bool
    ) async throws -> Result {
        let status = await requestReadWriteAuthorization()
        guard status == .authorized || status == .limited else {
            throw ConvertError.saveDenied
        }

        var original: PHAsset?
        if let originalLocalIdentifier {
            original = PHAsset.fetchAssets(
                withLocalIdentifiers: [originalLocalIdentifier],
                options: nil
            ).firstObject
            if original == nil && deleteOriginal {
                throw ConvertError.saveDenied
            }
        }

        let creationDate = original?.creationDate ?? fallbackCreationDate
        let location = original?.location
        let isFavorite = original?.isFavorite ?? false
        let isHidden = original?.isHidden ?? false
        let originalFilename = original.flatMap { asset in
            PHAssetResource.assetResources(for: asset).first?.originalFilename
        }
        let heicFilename = originalFilename.map {
            ($0 as NSString).deletingPathExtension + ".HEIC"
        }
        var albums: [PHAssetCollection] = []
        if let original {
            let collections = PHAssetCollection.fetchAssetCollectionsContaining(
                original,
                with: .album,
                options: nil
            )
            collections.enumerateObjects { collection, _, _ in
                if collection.assetCollectionSubtype == .albumRegular {
                    albums.append(collection)
                }
            }
        }

        var placeholder: PHObjectPlaceholder?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest()
            request.creationDate = creationDate
            request.location = location
            request.isFavorite = isFavorite
            request.isHidden = isHidden
            let options = PHAssetResourceCreationOptions()
            options.uniformTypeIdentifier = "public.heic"
            if let heicFilename {
                options.originalFilename = heicFilename
            }
            switch source {
            case .data(let data):
                request.addResource(with: .photo, data: data, options: options)
            case .file(let url):
                request.addResource(with: .photo, fileURL: url, options: options)
            }
            placeholder = request.placeholderForCreatedAsset
            if let placeholder {
                for album in albums {
                    PHAssetCollectionChangeRequest(for: album)?
                        .addAssets([placeholder] as NSArray)
                }
            }
            if deleteOriginal, let original {
                PHAssetChangeRequest.deleteAssets([original] as NSArray)
            }
        }

        return Result(
            localIdentifier: placeholder?.localIdentifier,
            preservedMetadata: original != nil,
            deletedOriginal: deleteOriginal && original != nil
        )
    }
}
