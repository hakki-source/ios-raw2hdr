import AppKit
import SwiftUI

final class FlexibleImageView: NSImageView {
    override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }
}

struct HDRImageView: NSViewRepresentable {
    let heifData: Data?

    func makeNSView(context: Context) -> FlexibleImageView {
        let view = FlexibleImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.imageAlignment = .alignCenter
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.layer?.wantsExtendedDynamicRangeContent = true
        view.preferredImageDynamicRange = .high
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateNSView(_ nsView: FlexibleImageView, context: Context) {
        if let data = heifData, let image = NSImage(data: data) {
            nsView.image = image
        } else {
            nsView.image = nil
        }
        nsView.layer?.wantsExtendedDynamicRangeContent = true
        nsView.preferredImageDynamicRange = .high
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: FlexibleImageView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 400, height: 300))
    }
}
