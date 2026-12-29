//
//  ChatPicture.swift
//  SubjectsFeature
//

import UIKit

/// One picture with the question printed above the piece, so that a chat gets
/// all of it with one paste.
enum ChatPicture {
    private static let width: CGFloat = 1100
    private static let edge: CGFloat = 40

    static func data(_ words: String, pictures: [UIImage]) -> Data {
        let room = width - 2 * edge
        // Read by a program, and always black on white.
        let text = NSAttributedString(string: words, attributes: [.font: UIFont.systemFont(ofSize: 28), .foregroundColor: UIColor.black])
        let lines = text.boundingRect(with: CGSize(width: room, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        let sizes = pictures.map { picture in
            let scale = min(room / max(picture.size.width, 1), 3)
            return CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
        }
        let height = edge + ceil(lines.height) + sizes.reduce(0) { $0 + edge + $1.height } + edge
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            text.draw(with: CGRect(x: edge, y: edge, width: room, height: ceil(lines.height)), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
            var top = edge + ceil(lines.height) + edge
            for (picture, size) in zip(pictures, sizes) {
                picture.draw(in: CGRect(origin: CGPoint(x: edge, y: top), size: size))
                top += size.height + edge
            }
        }
    }
}
