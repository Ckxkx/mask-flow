import SwiftUI
import UIKit
import Combine
import Observation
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

// MARK: - 转屏守卫

/// 转屏时系统给整棵视图加一段旋转动画，尺寸被逐帧插值。
/// 投影矩阵跟着尺寸走，矩阵一变 Core Animation 就要在两个带透视的
/// CATransform3D 之间插值——透视矩阵插出来是垃圾，封面被扯成斜条、文字翻转。
///
/// 这里在转屏期间把「舞台尺寸」冻住：矩阵一动不动，插值无从发生；
/// 转屏结束再一次性切到新尺寸。
@Observable
final class RotationGate {
    /// 转屏中：舞台尺寸用冻住的那组。视图只观察这一个属性。
    private(set) var isRotating = false

    /// 各视图当前生效的尺寸（稳定态）
    @ObservationIgnored private var baseline: [String: CGSize] = [:]
    /// 各视图最近一次上报的尺寸
    @ObservationIgnored private var lastReported: [String: CGSize] = [:]
    /// 转屏期间锁定的尺寸
    @ObservationIgnored private var frozen: [String: CGSize] = [:]
    /// UIKit 已经接管了这次转屏
    @ObservationIgnored private var driven = false
    /// 兜底：尺寸不再变化了就放行
    @ObservationIgnored private var settle: DispatchWorkItem?

    /// GeometryReader 上报实时尺寸
    func report(_ key: String, _ size: CGSize) {
        lastReported[key] = size
        guard !driven else { return }
        guard let b = baseline[key] else {
            baseline[key] = size
            return
        }
        guard b != size else { return }
        // 尺寸开始变了：锁住变化前的那一组，等它稳住。
        // 只锁第一次：后面每帧的插值尺寸都不许把冻结值带着跑。
        if frozen[key] == nil { frozen[key] = b }
        if !isRotating { isRotating = true }
        scheduleSettle()
    }

    /// 转屏中返回冻住的那组，平时返回实时的那组
    func stage(_ key: String, _ size: CGSize) -> CGSize {
        guard isRotating else { return size }
        return frozen[key] ?? size
    }

    /// UIKit 说要转屏了：把所有尺寸冻住
    func begin() {
        driven = true
        isRotating = true
        for (k, v) in baseline { frozen[k] = v }
        settle?.cancel()
        settle = nil
    }

    /// 转屏结束：一次性切到新尺寸。
    /// 清掉上报记录，免得结束时那一下尺寸变化又被当成「又开始转了」。
    func end() {
        driven = false
        settle?.cancel()
        settle = nil
        isRotating = false
        frozen.removeAll()
        for (k, v) in lastReported { baseline[k] = v }
        lastReported.removeAll()
    }

    /// UIKit 没报转屏时的兜底：尺寸不再变化了就放行
    private func scheduleSettle() {
        settle?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.settle = nil
            self.isRotating = false
            self.frozen.removeAll()
            for (k, v) in self.lastReported { self.baseline[k] = v }
        }
        settle = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: w)
    }
}

/// 盯住转屏。UIKit 会把尺寸变化消息转发给子视图控制器，
/// 这里在转屏开始时把尺寸冻住，结束时再放行。
struct RotationAnimationGate: UIViewControllerRepresentable {
    let gate: RotationGate

    func makeUIViewController(context: Context) -> GateController {
        GateController(gate: gate)
    }
    func updateUIViewController(_ controller: GateController, context: Context) {}

    final class GateController: UIViewController {
        private let gate: RotationGate

        init(gate: RotationGate) {
            self.gate = gate
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
            gate.begin()
            super.viewWillTransition(to: size, with: coordinator)

            // 只冻结投影矩阵并不能阻止系统把整棵视图旋转、缩放。
            // 转屏开始时先截一张静止画面盖住舞台，让 UIKit 均匀地旋转它；
            // 转屏结束后再移除，直接显示按新方向排好的真实封面。
            // 这样不会出现旧横向盒子被压成细条、再突然跳成竖向排列。
            let host = view.window?.rootViewController?.view
            let snapshot = host?.snapshotView(afterScreenUpdates: false)
            if let snapshot {
                snapshot.frame = host?.bounds ?? view.bounds
                snapshot.isUserInteractionEnabled = true
                host?.addSubview(snapshot)
            }

            var restored = false
            let restore: () -> Void = { [weak self] in
                guard !restored else { return }
                restored = true
                self?.gate.end()
                snapshot?.removeFromSuperview()
            }
            coordinator.animate(alongsideTransition: nil) { _ in restore() }
            // 转场被打断时兜底，别把尺寸一直冻着
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: restore)
        }
    }
}

// MARK: - 3D 唱片架（参考 lizhi.craigary.net / craigary/online-vinyl-player，MIT）
//
// 每张封面是一只有厚度的盒子：书脊对着你、封面朝中间斜过去；正中那只几乎只露书脊。
// 横屏左右排，竖屏上下排。所有面共用一个透视相机，用 projectionEffect 直接投影，
// 所以盒子的封面和书脊严丝合缝、近大远小是真的。

/// 4x4 矩阵，行向量约定（p' = p · M），和 Core Animation 一致
struct M4 {
    var m: [Double]   // 行优先 16 个数

    static let identity = M4(m: [1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1])

    static func t(_ x: Double, _ y: Double, _ z: Double) -> M4 {
        var r = identity; r.m[12] = x; r.m[13] = y; r.m[14] = z; return r
    }
    static func ry(_ deg: Double) -> M4 {
        let a = deg * .pi / 180, c = cos(a), s = sin(a)
        var r = identity; r.m[0] = c; r.m[2] = -s; r.m[8] = s; r.m[10] = c; return r
    }
    static func rx(_ deg: Double) -> M4 {
        let a = deg * .pi / 180, c = cos(a), s = sin(a)
        var r = identity; r.m[5] = c; r.m[6] = s; r.m[9] = -s; r.m[10] = c; return r
    }
    static func persp(_ d: Double) -> M4 {
        var r = identity; r.m[11] = -1 / d; return r
    }
    static func * (a: M4, b: M4) -> M4 {
        var r = [Double](repeating: 0, count: 16)
        for i in 0..<4 { for j in 0..<4 {
            var v = 0.0
            for k in 0..<4 { v += a.m[i * 4 + k] * b.m[k * 4 + j] }
            r[i * 4 + j] = v
        } }
        return M4(m: r)
    }
    func apply(_ x: Double, _ y: Double) -> CGPoint {
        let X = x * m[0] + y * m[4] + m[12]
        let Y = x * m[1] + y * m[5] + m[13]
        let W = x * m[3] + y * m[7] + m[15]
        return CGPoint(x: X / W, y: Y / W)
    }
    var projection: ProjectionTransform {
        var t = CATransform3DIdentity
        t.m11 = m[0];  t.m12 = m[1];  t.m13 = m[2];  t.m14 = m[3]
        t.m21 = m[4];  t.m22 = m[5];  t.m23 = m[6];  t.m24 = m[7]
        t.m31 = m[8];  t.m32 = m[9];  t.m33 = m[10]; t.m34 = m[11]
        t.m41 = m[12]; t.m42 = m[13]; t.m43 = m[14]; t.m44 = m[15]
        return ProjectionTransform(t)
    }
}

struct ShelfFlow<Item: Identifiable>: View where Item.ID: Hashable {
    let items: [Item]
    @Binding var selection: Item.ID?
    /// 封面尺寸（品牌盒方形，卡包竖长）和盒子厚度
    var faceSize: CGSize
    var depth: CGFloat
    var landscape: Bool
    var onOpen: (Item) -> Void
    /// 封面整张图
    var front: (Item) -> UIImage?
    /// 书脊图：横屏时是 depth × 高 的竖条，竖屏时是 宽 × depth 的横条
    var spine: (Item) -> UIImage?

    @StateObject private var wheel = Wheel()
    @Environment(RotationGate.self) private var gate
    /// 這個架子在轉屏守衛裡的識別碼
    @State private var stageKey = UUID().uuidString

    private var mainSize: CGFloat { landscape ? faceSize.height : faceSize.width }
    private var slot: CGFloat { (mainSize * (landscape ? 0.39 : 0.4)).rounded() }
    private var perspective: Double { Double(mainSize) * (landscape ? 2.75 : 3.1) }
    private var dragStep: CGFloat { landscape ? max(64, slot * 0.78) : max(54, slot * 0.68) }

    var body: some View {
        GeometryReader { geo in
            // 轉屏時系統逐帧插值尺寸，投影矩陣跟着尺寸走，Core Animation
            // 就在兩個帶透視的矩陣之間插值，封面被扯成斜條。轉屏期間用凍住的那組尺寸，
            // 矩陣一動不動，插值無從發生。
            let stage = gate.stage(stageKey, geo.size)
            let W = stage.width, H = stage.height
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(order(), id: \.self) { i in
                    let d = Double(i) - Double(wheel.pos)
                    box(items[i], d: d, stageW: W, stageH: H)
                }
            }
            .frame(width: W, height: H)
            // 转屏时父级在做尺寸动画。不把这一层收成一组，投影矩阵会被线性插值，封面撕成一条
            .geometryGroup()
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { v in
                        wheel.drag(translation: landscape ? v.translation.width : v.translation.height, step: dragStep)
                    }
                    .onEnded { v in
                        wheel.release(velocity: landscape ? v.velocity.width : v.velocity.height, step: dragStep)
                    }
            )
            .simultaneousGesture(
                SpatialTapGesture().onEnded { v in
                    tap(at: v.location, W: W, H: H)
                }
            )
            .onAppear { gate.report(stageKey, geo.size) }
            .onChange(of: geo.size) { _, new in gate.report(stageKey, new) }
        }
        .onAppear {
            let i = items.firstIndex { $0.id == selection } ?? 0
            wheel.setup(count: items.count, index: i)
            wheel.onIndexChange = { i in
                if items.indices.contains(i) { selection = items[i].id }
            }
        }
        .onChange(of: items.count) { _, n in wheel.setup(count: n, index: wheel.index) }
        .task {
            for item in items {
                _ = front(item); _ = spine(item)
                await Task.yield()
            }
        }
    }

    /// 远的先画，近的后画
    private func order() -> [Int] {
        let p = Double(wheel.pos)
        return items.indices
            .filter { abs(Double($0) - p) < 7.5 }
            .sorted { abs(Double($0) - p) > abs(Double($1) - p) }
    }

    private func angle(_ d: Double) -> Double {
        let a = abs(d)
        if a < 0.0001 { return 89.2 }
        return 89.2 - 24 * (1 - exp(-a * 0.65))
    }

    /// 盒子的姿态：书脊落在 d × 间距 的位置，封面绕书脊向中间转开
    private func pose(_ d: Double) -> M4 {
        let half = Double(mainSize) / 2
        let A = angle(d), r = A * .pi / 180
        let c = cos(r), s = sin(r)
        let spineZ = -min(abs(d), 5) * 4
        let pos = d * Double(slot)
        let center = pos + (d <= 0 ? half * c : -half * c)
        let cz = spineZ - half * s
        if landscape {
            return M4.ry(d <= 0 ? A : -A) * M4.t(center, 0, cz)
        } else {
            return M4.rx(d <= 0 ? -A : A) * M4.t(0, center, cz)
        }
    }

    @ViewBuilder
    private func box(_ item: Item, d: Double, stageW: CGFloat, stageH: CGFloat) -> some View {
        let w = Double(faceSize.width), h = Double(faceSize.height), dep = Double(depth)
        let camera = pose(d) * M4.persp(perspective) * M4.t(Double(stageW) / 2, Double(stageH) / 2, 0)
        let a = abs(d)
        let fade = a > 4 ? max(0, 1 - (a - 4) / 2.5) : 1
        let shade = min(0.28, max(0.03, (1 - min(a, 4) / 4) * 0.22)) + min(a * 0.06, 0.3)

        // 封面
        let fM = M4.t(-w / 2, -h / 2, 0) * M4.t(0, 0, dep / 2) * camera
        // 书脊：横屏左右两条，竖屏上下两条；只画朝向镜头的那条
        let sw = landscape ? dep : w, sh = landscape ? h : dep
        let sideA = landscape ? M4.ry(-90) * M4.t(-w / 2, 0, 0) : M4.rx(90) * M4.t(0, -h / 2, 0)
        let sideB = landscape ? M4.ry(90) * M4.t(w / 2, 0, 0) : M4.rx(-90) * M4.t(0, h / 2, 0)
        let aM = M4.t(-sw / 2, -sh / 2, 0) * sideA * camera
        let bM = M4.t(-sw / 2, -sh / 2, 0) * sideB * camera

        ZStack(alignment: .topLeading) {
            if facing(fM, w, h), let img = front(item) {
                Image(uiImage: img)
                    .resizable()
                    .interpolation(.medium)
                    .frame(width: w, height: h)
                    .overlay(Color.black.opacity(shade))
                    .overlay(gloss(d))
                    .projectionEffect(fM.projection)
            }
            if let img = spine(item) {
                if facing(aM, sw, sh) {
                    spineFace(img, sw, sh, first: true).projectionEffect(aM.projection)
                }
                if facing(bM, sw, sh) {
                    spineFace(img, sw, sh, first: false).projectionEffect(bM.projection)
                }
            }
        }
        .frame(width: 1, height: 1, alignment: .topLeading)
        .geometryGroup()
        .transaction { $0.disablesAnimations = true }
        .opacity(fade)
        .allowsHitTesting(false)
    }

    private func spineFace(_ img: UIImage, _ w: Double, _ h: Double, first: Bool) -> some View {
        Image(uiImage: img)
            .resizable()
            .interpolation(.medium)
            .frame(width: w, height: h)
            .overlay(
                LinearGradient(stops: [
                    .init(color: .white.opacity(first ? 0.14 : 0), location: 0),
                    .init(color: .clear, location: 0.24),
                    .init(color: .clear, location: 0.78),
                    .init(color: .black.opacity(first ? 0.42 : 0.42), location: 1),
                ], startPoint: landscape ? .leading : .top, endPoint: landscape ? .trailing : .bottom)
            )
    }

    /// 封面上随位置移动的一道塑封反光
    private func gloss(_ d: Double) -> some View {
        let p = 0.48 + d * 0.05
        return LinearGradient(stops: [
            .init(color: .clear, location: max(0, p - 0.24)),
            .init(color: .white.opacity(0.22), location: min(1, max(0, p))),
            .init(color: .white.opacity(0.05), location: min(1, max(0, p + 0.12))),
            .init(color: .clear, location: min(1, max(0, p + 0.28))),
        ], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// 投影后四个角是顺时针（朝着镜头）才画，背面不画
    private func facing(_ M: M4, _ w: Double, _ h: Double) -> Bool {
        let q = [M.apply(0, 0), M.apply(w, 0), M.apply(w, h), M.apply(0, h)]
        var area = 0.0
        for k in 0..<4 {
            let p1 = q[k], p2 = q[(k + 1) % 4]
            area += Double(p1.x * p2.y - p2.x * p1.y)
        }
        return area > 0.5
    }

    private func tap(at p: CGPoint, W: CGFloat, H: CGFloat) {
        guard !wheel.isMoving else { return }
        let off = landscape ? p.x - W / 2 : p.y - H / 2
        let cross = landscape ? p.y - H / 2 : p.x - W / 2
        let crossHalf = (landscape ? faceSize.height : faceSize.width) / 2
        guard abs(cross) < crossHalf * 1.1 else { return }
        let here = wheel.index
        // 点哪只就直接打开哪只，不先摆正；返回时它已经在正中
        var target = here
        if abs(off) >= max(slot * 0.42, 26) {
            let k = off > 0 ? Int(ceil(off / slot)) : Int(floor(off / slot))
            target = min(max(here + k, 0), items.count - 1)
        }
        guard items.indices.contains(target) else { return }
        onOpen(items[target])
        if target != here {
            let n = items.count
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                wheel.setup(count: n, index: target)
                selection = items[target].id
            }
        }
    }
}

/// 详情页里的一只静止的盒子：同一套透视，微微侧过来露出书脊
struct StillBox: View {
    var front: UIImage?
    var spine: UIImage?
    var size: CGFloat
    var depth: CGFloat
    var angle: Double = 24

    var body: some View {
        let w = Double(size), dep = Double(depth)
        let box = w * 1.12
        let camera = M4.ry(angle) * M4.t(dep * 0.8, 0, -w * 0.08) * M4.persp(w * 2.75) * M4.t(box / 2, box / 2, 0)
        let fM = M4.t(-w / 2, -w / 2, 0) * M4.t(0, 0, dep / 2) * camera
        let sM = M4.t(-dep / 2, -w / 2, 0) * M4.ry(-90) * M4.t(-w / 2, 0, 0) * camera
        ZStack(alignment: .topLeading) {
            if let front {
                Image(uiImage: front).resizable().frame(width: w, height: w)
                    .overlay(
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0.2),
                            .init(color: .white.opacity(0.2), location: 0.45),
                            .init(color: .white.opacity(0.04), location: 0.57),
                            .init(color: .clear, location: 0.75),
                        ], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .projectionEffect(fM.projection)
            }
            if let spine {
                Image(uiImage: spine).resizable().frame(width: dep, height: w)
                    .overlay(LinearGradient(colors: [.white.opacity(0.14), .clear, .black.opacity(0.42)],
                                            startPoint: .leading, endPoint: .trailing))
                    .projectionEffect(sM.projection)
            }
        }
        .frame(width: box, height: box, alignment: .topLeading)
        .geometryGroup()
        .transaction { $0.disablesAnimations = true }
    }
}
