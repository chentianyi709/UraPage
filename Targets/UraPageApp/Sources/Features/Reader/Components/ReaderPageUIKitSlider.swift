import SwiftUI
import UIKit

/// 使用 UIKit 滑块稳定取得拖动结束事件，
/// 避免滑块松手前连续提交 Canvas 跳页；支持点击轨道直接跳页。
struct ReaderPageUIKitSlider: UIViewRepresentable {
    @Binding var value: Double

    let pageTotal: Int
    let onEditingChanged: (Bool) -> Void
    let onEditingCancelled: () -> Void

    /// 创建并连接 UIKit 滑块的值与编辑状态回调。
    func makeUIView(context: Context) -> ReaderPageUIKitSliderView {
        let view = ReaderPageUIKitSliderView()
        view.onValueChange = { newValue in
            guard context.coordinator.value.wrappedValue != newValue else { return }

            context.coordinator.value.wrappedValue = newValue
        }
        view.onEditingChanged = onEditingChanged
        view.onEditingCancelled = onEditingCancelled
        return view
    }

    /// 同步当前页码和章节总页数；
    /// 拖动期间不会覆盖手指位置。
    func updateUIView(
        _ uiView: ReaderPageUIKitSliderView,
        context: Context,
    ) {
        // SwiftUI 可能保留 UIKit View、
        // 同时替换外层 State 存储，因此必须同步最新 Binding。
        context.coordinator.value = $value
        uiView.configure(
            value: value,
            pageTotal: pageTotal,
        )
        uiView.onEditingChanged = onEditingChanged
        uiView.onEditingCancelled = onEditingCancelled
    }

    /// 固定滑块高度，只让外层决定可用宽度。
    static func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiView _: ReaderPageUIKitSliderView,
        context _: Context,
    ) -> CGSize? {
        CGSize(
            width: proposal.width ?? UIView.noIntrinsicMetric,
            height: 31,
        )
    }

    /// 保存 SwiftUI Binding，供 UIKit 值变化时回写。
    func makeCoordinator() -> Coordinator {
        Coordinator(value: $value)
    }

    final class Coordinator {
        var value: Binding<Double>

        init(value: Binding<Double>) {
            self.value = value
        }
    }
}

// 把连续手势转换为整数页码，
