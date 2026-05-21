import CoreImage
import Foundation

final class RAWConverter {
    static let shared = RAWConverter()

    private let context: CIContext

    private init() {
        let opts: [CIContextOption: Any] = [
            .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3) as Any,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: false,
        ]
        self.context = CIContext(options: opts)
    }

    func makeRAWFilter(data: Data) throws -> CIRAWFilter {
        guard let filter = CIRAWFilter(imageData: data, identifierHint: nil) else {
            throw ConvertError.decodeFailed
        }
        filter.isGamutMappingEnabled = true
        return filter
    }

    func render(filter: CIRAWFilter, settings: ConversionSettings) throws -> (sdr: CIImage, hdr: CIImage) {
        filter.exposure = settings.exposure
        filter.extendedDynamicRangeAmount = settings.hdrHeadroom

        guard let hdr = filter.outputImage else { throw ConvertError.decodeFailed }

        guard let toneMap = CIFilter(name: "CIToneMapHeadroom") else {
            throw ConvertError.toneMapFailed
        }
        toneMap.setValue(hdr, forKey: kCIInputImageKey)
        toneMap.setValue(1.0, forKey: "inputTargetHeadroom")
        guard let sdr = toneMap.outputImage else { throw ConvertError.toneMapFailed }

        return (sdr, hdr)
    }

    func renderPreviewHEIF(filter: CIRAWFilter, settings: ConversionSettings, maxDimension: CGFloat) async throws -> Data {
        let (sdrFull, hdrFull) = try render(filter: filter, settings: settings)
        let extent = hdrFull.extent
        let scale = min(1.0, maxDimension / max(extent.width, extent.height))
        let xform = CGAffineTransform(scaleX: scale, y: scale)
        let sdr = sdrFull.transformed(by: xform)
        let hdr = hdrFull.transformed(by: xform)

        return try await Task.detached(priority: .userInitiated) { [context] in
            let outputColorSpace = CGColorSpace(name: CGColorSpace.displayP3)!
            let options: [CIImageRepresentationOption: Any] = [.hdrImage: hdr]
            guard let heif = context.heifRepresentation(
                of: sdr,
                format: .RGBA8,
                colorSpace: outputColorSpace,
                options: options
            ) else { throw ConvertError.encodeFailed }
            return heif
        }.value
    }

    func encodeHEIF(data: Data, settings: ConversionSettings) throws -> Data {
        let filter = try makeRAWFilter(data: data)
        let (sdr, hdr) = try render(filter: filter, settings: settings)

        let outputColorSpace = CGColorSpace(name: CGColorSpace.displayP3)!
        let options: [CIImageRepresentationOption: Any] = [
            .hdrImage: hdr
        ]

        guard let heif = context.heifRepresentation(
            of: sdr,
            format: .RGBA8,
            colorSpace: outputColorSpace,
            options: options
        ) else { throw ConvertError.encodeFailed }
        return heif
    }
}
