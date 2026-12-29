import AppIntents
import Foundation
import UniformTypeIdentifiers

/// ショートカット用: RAWファイルをHDR gain map付きHEIFに変換して返す。
/// 保存・元削除はショートカット側で行う想定。
struct ConvertRAWToHDRIntent: AppIntent {
    static var title: LocalizedStringResource = "RAWをHDR HEIFに変換"
    static var description = IntentDescription("RAW写真をHDR gain map付きHEIFに変換します。")

    @Parameter(title: "RAWファイル")
    var file: IntentFile

    @Parameter(title: "露出補正 (EV)", default: 0)
    var exposure: Double

    @Parameter(title: "HDR強度", default: 1)
    var hdrHeadroom: Double

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        var settings = ConversionSettings.default
        settings.exposure = Float(min(max(exposure, -2), 2))
        settings.hdrHeadroom = Float(min(max(hdrHeadroom, 0), 2))

        let data = file.data
        let heif = try await Task.detached(priority: .userInitiated) {
            try RAWConverter.shared.encodeHEIF(data: data, settings: settings)
        }.value

        let base = (file.filename as NSString).deletingPathExtension
        let out = IntentFile(
            data: heif,
            filename: base.isEmpty ? "converted.heic" : base + ".heic",
            type: .heic
        )
        return .result(value: out)
    }
}

struct RAWtoHDRShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ConvertRAWToHDRIntent(),
            phrases: ["\(.applicationName)でRAWをHDR HEIFに変換"],
            shortTitle: "RAW→HDR HEIF",
            systemImageName: "camera.aperture"
        )
    }
}
