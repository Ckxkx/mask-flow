import SwiftUI

/// 横向封面流（Cover Flow）。
///
/// 黑底，正中一张正对你，两边的封面向中间侧转、一张挨一张排开，底下一道镜面倒影。
/// 左右滑动按封面吸附；轻点正中那张打开，轻点旁边那张先把它转到正中。
/// 两边的封面不和中间那张重叠（只靠旋转 + 位移排开），所以不需要按滚动位置改层级。
struct CoverFlow<Item: Identifiable, Cover: View>: View where Item.ID: Hashable {
    let items: [Item]
    @Binding var selection: Item.ID?
    var coverSize: CGFloat
    var onOpen: (Item) -> Void
    @ViewBuilder var cover: (Item) -> Cover

    /// 布局步距：一张封面中心到下一张中心（滚动吸附按这个算）
    private var step: CGFloat { coverSize * 0.6 }
    private var reflection: CGFloat { coverSize * 0.42 }

    var body: some View {
        GeometryReader { geo in
            let side = max(0, (geo.size.width - coverSize) / 2)
            ScrollView(.horizontal) {
                LazyHStack(spacing: step - coverSize) {
                    ForEach(items) { item in
                        tile(item)
                            .id(item.id)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, side, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $selection, anchor: .center)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .frame(height: coverSize + reflection + 8)
        .sensoryFeedback(.selection, trigger: selection)
    }

    private func tile(_ item: Item) -> some View {
        let s = coverSize
        let st = step
        return VStack(spacing: 2) {
            Button {
                if selection == item.id {
                    onOpen(item)
                } else {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { selection = item.id }
                }
            } label: {
                cover(item)
                    .frame(width: s, height: s)
                    .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            }
            .buttonStyle(CoverPressStyle())

            // 镜面倒影：同一张封面上下翻转，渐隐
            cover(item)
                .frame(width: s, height: s)
                .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                .scaleEffect(x: 1, y: -1, anchor: .center)
                .frame(width: s, height: reflection, alignment: .top)
                .clipped()
                .mask(LinearGradient(colors: [.black.opacity(0.32), .clear],
                                     startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: s)
        .visualEffect { content, proxy in
            let frame = proxy.frame(in: .scrollView(axis: .horizontal))
            let viewport = proxy.bounds(of: .scrollView(axis: .horizontal))?.width ?? frame.width
            // d：离正中几张（带小数，滑动时连续变化）
            let d = (frame.midX - viewport / 2) / st
            let a = abs(d)
            let sign: CGFloat = d < 0 ? -1 : 1
            let n = min(a, 1)
            // 想要的位置：第一张侧转封面离中心 0.78s，之后每张 0.34s
            let want = sign * (n * s * 0.78 + max(a - 1, 0) * s * 0.34)
            let shift = want - d * st
            return content
                .offset(x: shift)
                .rotation3DEffect(.degrees(Double(-sign * n * 62)),
                                  axis: (x: 0, y: 1, z: 0),
                                  anchor: .center,
                                  perspective: 0.55)
                .scaleEffect(1 - n * 0.06, anchor: .center)
                .brightness(-Double(min(a * 0.12, 0.4)))
        }
    }
}

private struct CoverPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy, value: configuration.isPressed)
    }
}

