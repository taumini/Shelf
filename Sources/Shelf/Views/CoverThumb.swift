import AppKit
import SwiftUI

/// 封面统一外框 + 等比缩放居中。原图不裁不压，多余空间留白。
/// 列表行首和封面墙只是传不同的外框尺寸。
struct CoverThumb: View {
    let image: NSImage?
    let width: CGFloat
    let height: CGFloat
    var cornerRadius: CGFloat = 3

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(Color.primary.opacity(0.055))

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: width, height: height)
            } else {
                Image(systemName: "book.closed")
                    .font(.system(size: min(width, height) * 0.3, weight: .light))
                    .foregroundStyle(Color.primary.opacity(0.22))
            }
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
        )
    }
}

/// 小标签胶囊，用于阅读状态、来源、逾期提示
struct TagPill: View {
    let text: String
    var color: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(color.opacity(0.12))
            )
    }
}
