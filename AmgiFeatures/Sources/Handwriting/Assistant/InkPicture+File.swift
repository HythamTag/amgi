//
//  InkPicture+File.swift
//  Handwriting
//

import CoreGraphics
package import Foundation
import UIKit

package extension InkPicture {
    /// As a PNG file, for a reader on the network.
    var png: Data {
        let bytes = Data(pixels.map { UInt8(min(max($0, 0), 1) * 255) })
        guard let provider = CGDataProvider(data: bytes as CFData), let image = CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: [], provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        ) else { return Data() }
        return UIImage(cgImage: image).pngData() ?? Data()
    }
}
