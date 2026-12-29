import AVFoundation
import CoreImage
import SwiftUI

/// A bare video picture. Several can show the same player at once.
struct VideoLayer: NSViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect
    var blur: CGFloat = 0

    func makeNSView(context: Context) -> NSView {
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = gravity
        let view = NSView()
        view.layer = layer
        view.wantsLayer = true
        if blur > 0, let filter = CIFilter(name: "CIGaussianBlur", parameters: [kCIInputRadiusKey: blur]) {
            view.layerUsesCoreImageFilters = true
            layer.filters = [filter]
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
