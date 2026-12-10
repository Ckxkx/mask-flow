import SwiftUI
import UIKit
import QuartzCore

/// 滚轮的手感：像闹钟背后的拨轮，一格一格有阻尼。
///
/// - 拖动时手指走多少，封面跟着走，但每张封面在正中附近会「吸」一下（棘轮感）；
/// - 拖过头尾时越拉越沉（橡皮筋）；
/// - 松手后按速度甩出去，摩擦减速，最后稳稳落在某一张上，不会来回晃；
/// - 每经过一张封面轻震一下。
@MainActor
final class Wheel: NSObject, ObservableObject {
    @Published private(set) var pos: CGFloat = 0
    @Published private(set) var index: Int = 0

    var count = 0
    var onIndexChange: ((Int) -> Void)?

    private var vel: CGFloat = 0
    private var target: CGFloat = 0
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    private var dragStart: CGFloat?
    private let haptic = UISelectionFeedbackGenerator()

    var isMoving: Bool { link != nil || dragStart != nil }

    func setup(count: Int, index: Int) {
        self.count = count
        let i = CGFloat(clamp(index))
        if dragStart == nil && link == nil {
            pos = i; target = i; vel = 0
            self.index = clamp(index)
        }
    }

    // MARK: 拖动

    func drag(translation: CGFloat, step: CGFloat) {
        if dragStart == nil {
            stop()
            dragStart = pos
            haptic.prepare()
        }
        var raw = (dragStart ?? pos) - translation / max(step, 1) * 0.92
        let last = CGFloat(max(count - 1, 0))
        if raw < 0 {
            raw = -rubber(-raw)
        } else if raw > last {
            raw = last + rubber(raw - last)
        } else {
            // 棘轮：每一格中间走得快，靠近封面正中时慢下来，像卡进齿里
            raw -= 0.17 / (2 * .pi) * sin(2 * .pi * raw)
        }
        pos = raw
        tick()
    }

    func release(velocity: CGFloat, step: CGFloat) {
        dragStart = nil
        // 每秒多少张封面；摩擦让它最多再甩出去 8 张
        vel = -velocity / max(step, 1)
        vel = max(-30, min(30, vel))
        let projected = pos + vel * 0.2
        let here = round(pos)
        target = CGFloat(clamp(Int(max(here - 8, min(here + 8, round(projected))))))
        start()
    }

    func scroll(to i: Int) {
        target = CGFloat(clamp(i))
        haptic.prepare()
        start()
    }

    // MARK: 物理

    private func start() {
        guard link == nil else { return }
        lastTime = CACurrentMediaTime()
        let l = CADisplayLink(target: self, selector: #selector(onFrame(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func onFrame(_ l: CADisplayLink) {
        let now = CACurrentMediaTime()
        var dt = CGFloat(now - lastTime)
        lastTime = now
        dt = min(max(dt, 1.0 / 240), 1.0 / 30)
        // 分几小步积分，弹簧更稳
        let steps = 4
        let h = dt / CGFloat(steps)
        for _ in 0..<steps {
            let k: CGFloat = 120                 // 往目标那张拉的力
            let c: CGFloat = 2 * sqrt(k) * 1.0   // 临界阻尼：落位不回弹
            let detent: CGFloat = 26             // 一格一格的顿挫
            var a = k * (target - pos) - c * vel
            a -= detent * sin(2 * .pi * pos)
            vel += a * h
            pos += vel * h
        }
        tick()
        if abs(target - pos) < 0.0008 && abs(vel) < 0.02 {
            pos = target
            vel = 0
            stop()
            tick()
        }
    }

    private func tick() {
        let i = clamp(Int(round(pos)))
        if i != index {
            index = i
            haptic.selectionChanged()
            haptic.prepare()
            onIndexChange?(i)
        }
    }

    private func rubber(_ x: CGFloat) -> CGFloat { x * 0.38 / (1 + x * 0.9) }
    private func clamp(_ i: Int) -> Int { max(0, min(max(count - 1, 0), i)) }
}

/// 横向封面流（Cover Flow）。
///
/// 黑底，正中一张正对你，两边的封面向中间侧转排开，底下一道镜面倒影。
/// 每张封面先画成一张图（`render`），滑动时只挪图片，不卡。
struct CoverFlow<Item: Identifiable>: View where Item.ID: Hashable {
    let items: [Item]
    @Binding var selection: Item.ID?
    /// 封面的宽和高（品牌盒是方的，卡包是竖的）
    var coverSize: CGSize
    var onOpen: (Item) -> Void
    var render: (Item) -> UIImage?

    @StateObject private var wheel = Wheel()

    private var s: CGFloat { coverSize.width }
    private var step: CGFloat { s * 0.6 }
    private var reflection: CGFloat { coverSize.height * 0.38 }

    var body: some View {
        GeometryReader { geo in
            let mid = geo.size.width / 2
            ZStack(alignment: .topLeading) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    let d = CGFloat(i) - wheel.pos
                    if abs(d) < 7 {
                        tile(item, index: i, d: d)
                            .position(x: mid + offsetX(d), y: (coverSize.height + reflection) / 2)
                            .zIndex(-Double(abs(d)))
                    }
                }
            }
            .frame(width: geo.size.width, height: coverSize.height + reflection)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { v in wheel.drag(translation: v.translation.width, step: step) }
                    .onEnded { v in wheel.release(velocity: v.velocity.width, step: step) }
            )
        }
        .frame(height: coverSize.height + reflection)
        .onAppear {
            let i = items.firstIndex { $0.id == selection } ?? 0
            wheel.setup(count: items.count, index: i)
            wheel.onIndexChange = { i in
                if items.indices.contains(i) { selection = items[i].id }
            }
        }
        .onChange(of: items.count) { _, n in wheel.setup(count: n, index: wheel.index) }
        .task {
            // 先把附近几张画好，后面的空闲时慢慢画
            for item in items {
                _ = render(item)
                await Task.yield()
            }
        }
    }

    /// 第一张侧转封面离中心 0.78 张宽，之后每张再挪 0.34 张宽
    private func offsetX(_ d: CGFloat) -> CGFloat {
        let a = abs(d)
        let n = min(a, 1)
        let sign: CGFloat = d < 0 ? -1 : 1
        return sign * (n * s * 0.78 + max(a - 1, 0) * s * 0.34)
    }

    @ViewBuilder
    private func tile(_ item: Item, index i: Int, d: CGFloat) -> some View {
        let a = abs(d)
        let n = min(a, 1)
        let sign: CGFloat = d < 0 ? -1 : 1
        let w = coverSize.width, h = coverSize.height
        if let img = render(item) {
            VStack(spacing: 2) {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.medium)
                    .frame(width: w, height: h)

                // 镜面倒影
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.low)
                    .frame(width: w, height: h)
                    .scaleEffect(x: 1, y: -1, anchor: .center)
                    .frame(width: w, height: reflection, alignment: .top)
                    .clipped()
                    .mask(LinearGradient(colors: [.black.opacity(0.3), .clear],
                                         startPoint: .top, endPoint: .bottom))
                    .accessibilityHidden(true)
            }
            .frame(width: w)
            .rotation3DEffect(.degrees(Double(-sign * n * 62)),
                              axis: (x: 0, y: 1, z: 0),
                              anchor: .center,
                              perspective: 0.55)
            .scaleEffect(1 - n * 0.06)
            .brightness(-Double(min(a * 0.12, 0.4)))
            .contentShape(Rectangle())
            .onTapGesture {
                if i == wheel.index && !wheel.isMoving {
                    onOpen(item)
                } else {
                    wheel.scroll(to: i)
                }
            }
        } else {
            Color.clear.frame(width: w, height: h + reflection)
        }
    }
}
