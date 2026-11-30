import SwiftUI

/// 次要操作按钮：浅色底、圆角、48pt 高，避免小字纯文字按钮难点。
struct SecondaryActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Body(configuration: configuration)
    }

    private struct Body: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.body.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 48)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color(.secondarySystemBackground))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(.separator).opacity(0.5), lineWidth: 0.5)
                )
                .foregroundColor(.accentColor)
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
        }
    }
}

extension View {
    /// 行内小按钮也保证至少 44pt 的点击高度。
    func tapTarget(minHeight: CGFloat = 44) -> some View {
        frame(minHeight: minHeight)
            .contentShape(Rectangle())
    }
}
