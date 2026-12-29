import AppIntents
import Foundation
import ImageIO
import Photos

/// ショートカットから RAW を受け取り、変換・保存・元 RAW 削除まで
/// アプリ側で完結させる置換用 Intent。
///
/// 従来の「RAWをHDR HEIFに変換」はファイルだけを返すため、
/// ショートカット側で保存すると追加日時が現在時刻になってしまう。
/// この Intent を使う場合は、ショートカット側の「写真に保存」と
/// 「元の写真を削除」は不要 (二重保存・誤削除になるので外すこと)。
///
/// App Intent には PHAsset そのものを渡す公開パラメータ型がないため、
/// 元アセットは EXIF の撮影日時 (±2 秒) とファイル名で特定する。
/// 一意に特定できた場合だけ、creationDate・位置情報・お気に入り・
/// 通常アルバム所属を引き継ぎ、元 RAW を削除する。
/// 特定できない場合は削除せず、EXIF 日時を creationDate として保存する。
struct ReplaceRAWWithHDRIntent: AppIntent {
    static let title: LocalizedStringResource = "RAWをHDR HEIFに置換"
    static let description = IntentDescription(
        "RAWをHDR HEIFに変換して写真ライブラリへ保存し、元の日時のまま置換します。ショートカット側での保存・削除は不要です。"
    )
    static let openAppWhenRun = false

    @Parameter(title: "RAW写真")
    var photo: IntentFile

    @Parameter(title: "元のRAWを削除", default: true)
    var deleteOriginal: Bool; @Parameter(title: "露出補正 (EV)", default: 0.0) var exposure: Double; @Parameter(title: "HDRヘッドルーム (EV)", default: 1.0) var hdrHeadroom: Double

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let data = photo.data; let settings = ConversionSettings(exposure: Float(exposure), hdrHeadroom: Float(hdrHeadroom)); let heif = try await Task.detached(priority: .userInitiated) {
            try RAWConverter.shared.encodeHEIF(data: data, settings: settings)
        }.value

        let exifDate = Self.exifCreationDate(from: photo.data)
        _ = await PhotoLibraryReplacer.requestReadWriteAuthorization(); let candidates = Self.matchingOriginalAssets(
            filename: photo.filename,
            creationDate: exifDate
        )

        let message: String
        if candidates.count == 1, let original = candidates.first {
            let result = try await PhotoLibraryReplacer.save(
                heifData: heif,
                originalLocalIdentifier: original.localIdentifier,
                fallbackCreationDate: exifDate,
                deleteOriginal: deleteOriginal
            )
            message = result.deletedOriginal
                ? "HDR HEIFに置換しました。元の日時を引き継ぎ、元RAWを削除しました。"
                : "HDR HEIFを元の日時で保存しました。元RAWは削除していません。"
        } else {
            _ = try await PhotoLibraryReplacer.save(
                heifData: heif,
                originalLocalIdentifier: nil,
                fallbackCreationDate: exifDate,
                deleteOriginal: false
            )
            if candidates.isEmpty {
                message = "HDR HEIFを保存しました。元の写真を特定できなかったため、元RAWは削除していません。"
            } else {
                message = "HDR HEIFを保存しました。元の写真の候補が複数あったため、元RAWは削除していません。"
            }
        }
        return .result(value: message, dialog: IntentDialog(stringLiteral: message))
    }

    private static func matchingOriginalAssets(
        filename: String,
        creationDate: Date?
    ) -> [PHAsset] {
        guard let creationDate else { return [] }
        let options = PHFetchOptions()
        options.predicate = NSPredicate(
            format: "creationDate >= %@ AND creationDate <= %@",
            creationDate.addingTimeInterval(-2) as NSDate,
            creationDate.addingTimeInterval(2) as NSDate
        )
        let fetched = PHAsset.fetchAssets(with: .image, options: options)
        var all: [PHAsset] = []
        fetched.enumerateObjects { asset, _, _ in all.append(asset) }
        let base = (filename as NSString).deletingPathExtension.lowercased()
        guard !base.isEmpty else { return all }
        let named = all.filter { asset in
            PHAssetResource.assetResources(for: asset).contains { resource in
                (resource.originalFilename as NSString)
                    .deletingPathExtension.lowercased() == base
            }
        }
        if !named.isEmpty { return named }
        // ショートカット側でファイル名が変わっていても、
        // 同じ撮影秒のアセットが1件だけならそれを元写真とみなす。
        return all.count == 1 ? all : []
    }

    private static func exifCreationDate(from data: Data) -> Date? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
                as? [String: Any] else {
            return nil
        }
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any]
        let tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let text = (exif?[kCGImagePropertyExifDateTimeOriginal as String] as? String)
            ?? (tiff?[kCGImagePropertyTIFFDateTime as String] as? String)
        guard let text else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        if let offset = exif?["OffsetTimeOriginal"] as? String,
           let zone = timeZone(fromOffset: offset) {
            formatter.timeZone = zone
        } else {
            formatter.timeZone = .current
        }
        return formatter.date(from: text)
    }

    private static func timeZone(fromOffset offset: String) -> TimeZone? {
        let parts = offset.split(separator: ":")
        guard parts.count == 2,
              let hours = Int(parts[0]),
              let minutes = Int(parts[1]) else {
            return nil
        }
        let sign = hours < 0 ? -1 : 1
        return TimeZone(secondsFromGMT: sign * (abs(hours) * 3600 + minutes * 60))
    }
}
