import SwiftUI
import UIKit

struct HDRImageView: UIViewRepresentable {
    let heifData: Data?

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.backgroundColor = .black
        view.preferredImageDynamicRange = .high
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        if let data = heifData, let image = UIImage(data: data) {
            uiView.image = image
        } else {
            uiView.image = nil
        }
        uiView.preferredImageDynamicRange = .high
    }
}
