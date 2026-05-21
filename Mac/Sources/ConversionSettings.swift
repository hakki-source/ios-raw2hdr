import Foundation

struct ConversionSettings: Equatable {
    var exposure: Float = 0.0
    var hdrHeadroom: Float = 1.0

    static let exposureRange: ClosedRange<Float> = -2.0 ... 2.0
    static let hdrHeadroomRange: ClosedRange<Float> = 0.0 ... 2.0

    static let `default` = ConversionSettings()
}

enum ConvertError: LocalizedError {
    case decodeFailed
    case toneMapFailed
    case encodeFailed
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .decodeFailed:        return "无法解码 RAW（可能是不支持的相机型号）"
        case .toneMapFailed:       return "Tone mapping 失败"
        case .encodeFailed:        return "HEIF 编码失败"
        case .writeFailed(let m):  return "写文件失败：\(m)"
        }
    }
}
