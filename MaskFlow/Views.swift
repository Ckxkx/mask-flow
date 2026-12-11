import SwiftUI
import UIKit

// MARK: - App

@main
struct MaskFlowApp: App {
    @State private var store = MaskStore()
    @State private var gate = RotationGate()

    var body: some Scene {
        WindowGroup {
            ShelfView()
                .environment(store)
                .environment(gate)
                .preferredColorScheme(.dark)
                .background(RotationAnimationGate(gate: gate))
        }
    }
}

enum Route: Hashable {
    case brand(String)
    case mask(String)
}

// MARK: - 第一层：品牌盒封面流

struct ShelfView: View {
    @Environment(MaskStore.self) private var store
    @State private var path: [Route] = []
    @State private var selected: String?

    private let brands = Catalog.brands

    private var current: Brand? {
        brands.first { $0.id == selected } ?? brands.first
    }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { geo in
                // 横屏左右排，竖屏上下排；转屏期间由静止快照覆盖，结束后直接切换。
                let landscape = geo.size.width > geo.size.height
                let size = ShelfMetrics.size
                let depth = (min(max(size * 0.036, 12), 16) / 2).rounded() * 2
                ShelfFlow(items: brands, selection: $selected,
                          faceSize: CGSize(width: size, height: size), depth: depth,
                          landscape: landscape) { brand in
                    path.append(.brand(brand.id))
                } front: { brand in
                    RenderedCovers.image(key: "brand/" + brand.id, size: CGSize(width: size, height: size)) {
                        BrandCover(brand: brand, size: size)
                    }
                } spine: { brand in
                    let sz = landscape ? CGSize(width: depth, height: size) : CGSize(width: size, height: depth)
                    return RenderedCovers.image(key: "brandspine/\(brand.id)/\(store.stock(of: brand))", size: sz) {
                        SpineLabel(title: brand.cn, note: "\(brand.products.count) 款",
                                   tail: store.stock(of: brand) > 0 ? "存 \(store.stock(of: brand)) 片" : "",
                                   color: brand.bandColor, length: size, thickness: depth, vertical: landscape)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) { header }
                .overlay(alignment: .bottom) { caption.padding(.bottom, 4) }
            }
            .background(Color.black.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .brand(let id):
                    if let b = brands.first(where: { $0.id == id }) {
                        BrandView(brand: b, path: $path)
                    }
                case .mask(let id):
                    if let m = brands.flatMap(\.products).first(where: { $0.id == id }) {
                        MaskDetailView(mask: m)
                    }
                }
            }
            .onAppear { if selected == nil { selected = brands.first?.id } }
        }
    }

    private var header: some View {
        let total = brands.reduce(0) { $0 + store.stock(of: $1) }
        let count = brands.reduce(0) { $0 + $1.products.count }
        return VStack(alignment: .leading, spacing: 4) {
            Text("Mask Flow")
                .font(.system(size: 26, weight: .bold, design: .serif))
            Text("\(brands.count) 个品牌 · \(count) 款 · 屯了 \(total) 片")
                .font(.system(size: 13, weight: .medium, design: .serif))
                .italic()
                .foregroundStyle(.white.opacity(0.55))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .padding(.top, 8)
    }

    @ViewBuilder private var caption: some View {
        if let b = current {
            let st = store.stock(of: b)
            CaptionPill(lead: "\(b.products.count) 款", title: b.cn,
                        trail: st > 0 ? "库存 \(st) 片" : "还没有库存")
        }
    }
}

/// 底部胶囊：参考站那种「日期 · 专辑名」的说明条
struct CaptionPill: View {
    var lead: String
    var title: String
    var trail: String

    var body: some View {
        HStack(spacing: 8) {
            Text(lead).foregroundStyle(.white.opacity(0.6))
            Text("·").foregroundStyle(.white.opacity(0.35))
            Text(title).fontWeight(.semibold).lineLimit(1)
            if !trail.isEmpty {
                Text("·").foregroundStyle(.white.opacity(0.35))
                Text(trail).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
            }
        }
        .font(.system(size: 14, weight: .medium))
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
        .padding(.horizontal, 20)
    }
}

// MARK: - 第二层：品牌里的每一款

struct BrandView: View {
    let brand: Brand
    @Binding var path: [Route]
    @Environment(MaskStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String?

    private var current: Mask? {
        brand.products.first { $0.id == selected } ?? brand.products.first
    }

    var body: some View {
        GeometryReader { geo in
            // 单款也做成和品牌一样的方盒子，跟随方向排列。
            let landscape = geo.size.width > geo.size.height
            let size = ShelfMetrics.size
            let depth = (min(max(size * 0.036, 12), 16) / 2).rounded() * 2
            ShelfFlow(items: brand.products, selection: $selected,
                      faceSize: CGSize(width: size, height: size), depth: depth,
                      landscape: landscape) { m in
                path.append(.mask(m.id))
            } front: { m in
                RenderedCovers.image(key: "maskbox/" + m.id, size: CGSize(width: size, height: size)) {
                    MaskBoxCover(mask: m, brand: brand, size: size)
                }
            } spine: { m in
                RenderedCovers.image(key: "maskspine/\(m.id)/\(store.record(m).stock)", size: CGSize(width: depth, height: size)) {
                    SpineLabel(title: m.cn, note: m.effect,
                               tail: store.record(m).stock > 0 ? "存 \(store.record(m).stock) 片" : "",
                               color: brand.bandColor, length: size, thickness: depth, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if let m = current {
                    let r = store.record(m)
                    CaptionPill(lead: m.effect.isEmpty ? "\(m.pieces) 片/盒" : m.effect, title: m.cn,
                                trail: r.stock > 0 ? "库存 \(r.stock) 片" : "敷过 \(r.uses) 次")
                        .padding(.bottom, 6)
                    }
            }
        }
        .background(Color.black.ignoresSafeArea())
        // 系统导航栏会把这一层的可用高度压矮，封面中心就比外面那排低一截，
        // 推进来时还会再抖一下。标题和返回自己叠上去，架子和外面用同一块区域。
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .top) { brandTopBar }
        .onAppear { if selected == nil { selected = brand.heroMask?.id ?? brand.products.first?.id } }
    }

    private var brandTopBar: some View {
        ZStack {
            Text(brand.cn)
                .font(.system(size: 17, weight: .semibold))
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")
                Spacer()
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private func detailLine(_ m: Mask, _ r: MaskRecord) -> String {
        var parts: [String] = []
        if !m.effect.isEmpty { parts.append(m.effect) }
        parts.append("\(m.pieces) 片/盒")
        if r.stock > 0 { parts.append("库存 \(r.stock) 片") }
        parts.append("敷过 \(r.uses) 次")
        return parts.joined(separator: " · ")
    }
}

// MARK: - 第三层：单款详情

struct MaskDetailView: View {
    let mask: Mask
    @Environment(MaskStore.self) private var store
    @Environment(RotationGate.self) private var gate
    @Environment(\.dismiss) private var dismiss
    @State private var stageKey = UUID().uuidString

    private var brand: Brand? { Catalog.brands.first { $0.id == mask.brandID } }

    var body: some View {
        let r = store.record(mask)
        GeometryReader { geo in
            // 转屏时系统逐帧插值窗口尺寸，盒子的透视矩阵跟着尺寸走，
            // Core Animation 只能在两个带透视的矩阵之间分解插值，封面会被扯成斜条。
            // 转屏期间用冻住的那组尺寸，矩阵一动不动。
            let stage = gate.stage(stageKey, geo.size)
            let landscape = stage.width > stage.height
            let bs = min(ShelfMetrics.size * 1.1, landscape ? stage.height * 0.8 : stage.width * 0.7)
            let dep = (min(max(bs * 0.036, 12), 16) / 2).rounded() * 2
            // 不用 AnyLayout：横竖切换时它会把左右排插值成上下排，盒子被拉开
            Group {
                if landscape {
                            HStack(spacing: 8) { detailBox(r, bs: bs, dep: dep, landscape: true); infoPanel(r, landscape: true) }
                        } else {
                            VStack(spacing: 4) { detailBox(r, bs: bs, dep: dep, landscape: false); infoPanel(r, landscape: false) }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onAppear { gate.report(stageKey, geo.size) }
            .onChange(of: geo.size) { _, new in gate.report(stageKey, new) }
        }
        .background(Color.black.ignoresSafeArea())
        // 三层页面都不用系统导航栏：占位一变，推进来时整页会重排、抖一下。
        // 标题和返回自己叠上去，各层用的是同一块区域。
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .overlay(alignment: .top) { detailTopBar }
    }

    private var detailTopBar: some View {
        ZStack {
            Text(effectTitle)
                .font(.system(size: 17, weight: .semibold))
            HStack {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回")
                Spacer()
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 4)
    }

    private func detailBox(_ r: MaskRecord, bs: CGFloat, dep: CGFloat, landscape: Bool) -> some View {
        StillBox(
                    front: brand.map { b in
                        RenderedCovers.image(key: "maskbox/" + mask.id, size: CGSize(width: bs, height: bs)) {
                            MaskBoxCover(mask: mask, brand: b, size: bs)
                        }
                    } ?? nil,
                    spine: brand.map { b in
                        RenderedCovers.image(key: "maskspine/\(mask.id)/\(r.stock)", size: CGSize(width: dep, height: bs)) {
                            SpineLabel(title: mask.cn, note: mask.effect,
                                       tail: r.stock > 0 ? "存 \(r.stock) 片" : "",
                                       color: b.bandColor, length: bs, thickness: dep, vertical: true)
                        }
                    } ?? nil,
                    size: bs, depth: dep)
                    .shadow(color: (brand?.tint ?? .gray).opacity(0.35), radius: 28, y: 14)
            // 竖屏时盒子在最上面，要给自绘的顶栏让出位置；
            // 横屏时盒子在左边，返回键正好压在它上面，也得让开
            .padding(.top, 48)
            .padding(landscape ? .leading : .top, landscape ? 16 : 8)
            .frame(maxHeight: landscape ? .infinity : nil)
    }

    private func infoPanel(_ r: MaskRecord, landscape: Bool) -> some View {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 6) {
                        Text(mask.cn)
                            .font(.system(size: 22, weight: .bold, design: .serif))
                            .multilineTextAlignment(.center)
                        if !mask.en.isEmpty {
                            Text(mask.en)
                                .font(.system(size: 13, weight: .medium, design: .serif))
                                .italic()
                                .multilineTextAlignment(.center)
                                .foregroundStyle(.white.opacity(0.55))
                        }
                    }
                    .padding(.horizontal, 24)

                    HStack(spacing: 0) {
                        stat("\(r.stock)", "库存（片）")
                        stat("\(r.uses)", "敷过（次）")
                        stat(lastUsedText(r.lastUsed), "上次敷")
                    }
                    .padding(.vertical, 14)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.horizontal, 24)

                    HStack(spacing: 12) {
                        Button {
                            withAnimation(.snappy) { store.useOne(mask) }
                        } label: {
                            Label("敷一片", systemImage: "sparkles")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(brand?.tint ?? .accentColor)
                        .disabled(r.stock == 0)

                        Button {
                            withAnimation(.snappy) { store.addBox(mask) }
                        } label: {
                            Label("补一盒（\(mask.pieces) 片）", systemImage: "plus")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.white)
                    }
                    .controlSize(.large)
                    .padding(.horizontal, 24)

                    HStack(spacing: 28) {
                        Button { store.adjust(mask, by: -1) } label: { Image(systemName: "minus.circle") }
                        Text("手动调整库存").font(.footnote).foregroundStyle(.white.opacity(0.5))
                        Button { store.adjust(mask, by: 1) } label: { Image(systemName: "plus.circle") }
                    }
                    .font(.title3)
                    .tint(.white)
                    .sensoryFeedback(.increase, trigger: r.stock)

                    if let brand {
                        Text("\(brand.cn)\(brand.tagline.isEmpty ? "" : " · " + brand.tagline)")
                            .font(.footnote)
                            .foregroundStyle(.white.opacity(0.35))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                }
                .foregroundStyle(.white)
                // 横屏时信息面板在右边，自绘的顶栏正好压在上面，得让开
                .padding(.top, landscape ? 48 : 16)
                .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity)
    }

    private var effectTitle: String { mask.effect.isEmpty ? "面膜" : mask.effect }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.system(size: 20, weight: .bold, design: .serif))
            Text(label).font(.caption2).foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity)
    }

    private func lastUsedText(_ d: Date?) -> String {
        guard let d else { return "—" }
        let days = Calendar.current.dateComponents([.day],
                                                   from: Calendar.current.startOfDay(for: d),
                                                   to: Calendar.current.startOfDay(for: Date())).day ?? 0
        switch days {
        case 0: return "今天"
        case 1: return "昨天"
        default: return "\(days) 天前"
        }
    }
}

// MARK: - 封面

/// 品牌盒：沿用网页第一版（v9）——整张品牌色，主打款大大地浮在上面带投影，左上款数，左下中英文名
struct BrandCover: View {
    let brand: Brand
    var size: CGFloat

    var body: some View {
        let s = size
        let c0 = brand.bandColor
        let c1 = brand.tint.mixed(with: .white, 0.15)
        let ink: Color = c0.luminance > 0.45 ? Color(hex: "#111111") : .white
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [c0, c0.mixed(with: .black, 0.35)],
                           startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1))
            RadialGradient(colors: [c1, c1.opacity(0)],
                           center: UnitPoint(x: 0.7, y: 0.15), startRadius: 0, endRadius: s * 0.72)

            Text("\(brand.products.count) 款")
                .font(.system(size: s * 0.036, weight: .semibold))
                .tracking(s * 0.008)
                .foregroundStyle(ink.opacity(0.8))
                .padding(.leading, s * 0.08)
                .padding(.top, s * 0.06)

            if let hero = brand.heroMask, let img = CoverImages.image(for: hero) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: s * 0.86, height: s * 0.6)
                    .shadow(color: .black.opacity(0.35), radius: s * 0.045, y: s * 0.04)
                    .position(x: s * 0.5, y: s * 0.38)
            }

            VStack(alignment: .leading, spacing: s * 0.02) {
                Text(brand.cn)
                    .font(.system(size: s * 0.12, weight: .semibold, design: .serif))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if !brand.en.isEmpty {
                    Text(brand.en.uppercased())
                        .font(.system(size: s * 0.045, weight: .regular, design: .serif))
                        .italic()
                        .tracking(s * 0.008)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .opacity(0.85)
                }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, s * 0.08)
            .padding(.bottom, s * 0.07)
            .frame(width: s, height: s, alignment: .bottomLeading)

            Rectangle().strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
        }
        .frame(width: s, height: s)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(brand.cn)，\(brand.products.count) 款")
    }
}

/// 单款：做成抽卡用的卡包——上下压齿封口、铝箔反光、中间鼓起来的包身。
/// 包身颜色取产品图的底色，图直接印在包上，不再另套白框。
struct PackCover: View {
    let mask: Mask
    var width: CGFloat
    var height: CGFloat

    var body: some View {
        let w = width, h = height
        let crimp = h * 0.075
        let fill = CoverImages.bodyColor(for: mask)
        let dark = fill.luminance < 0.5
        ZStack {
            fill

            if let img = CoverImages.image(for: mask) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .padding(.horizontal, w * 0.06)
                    .padding(.vertical, crimp + h * 0.04)
            }

            // 包身鼓起：左右两边压暗，中间一道竖向高光
            LinearGradient(stops: [
                .init(color: .black.opacity(0.28), location: 0),
                .init(color: .black.opacity(0.0), location: 0.14),
                .init(color: .white.opacity(0.0), location: 0.30),
                .init(color: .white.opacity(0.22), location: 0.40),
                .init(color: .white.opacity(0.0), location: 0.52),
                .init(color: .black.opacity(0.0), location: 0.84),
                .init(color: .black.opacity(0.32), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
            .blendMode(.overlay)

            // 铝箔的斜向反光，带一点点镭射色
            LinearGradient(stops: [
                .init(color: .clear, location: 0.18),
                .init(color: Color(red: 1, green: 0.85, blue: 0.95).opacity(0.18), location: 0.30),
                .init(color: .white.opacity(0.35), location: 0.36),
                .init(color: Color(red: 0.8, green: 0.95, blue: 1).opacity(0.18), location: 0.42),
                .init(color: .clear, location: 0.54),
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
            .blendMode(.screen)

            // 上下封口：一条条压纹
            VStack(spacing: 0) {
                CrimpBand(dark: dark).frame(height: crimp)
                Spacer(minLength: 0)
                CrimpBand(dark: dark).frame(height: crimp)
            }

            // 撕口小缺口提示
            Path { p in
                p.move(to: CGPoint(x: w, y: crimp + h * 0.012))
                p.addLine(to: CGPoint(x: w - w * 0.03, y: crimp + h * 0.022))
                p.addLine(to: CGPoint(x: w, y: crimp + h * 0.032))
            }
            .fill(Color.black.opacity(0.55))
        }
        .frame(width: w, height: h)
        .clipShape(PackShape(teeth: Int(w / 7), depth: h * 0.012))
        .overlay(
            PackShape(teeth: Int(w / 7), depth: h * 0.012)
                .stroke(.white.opacity(0.25), lineWidth: 0.6)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mask.cn)
    }
}

/// 封口压纹：竖条纹 + 上下各一道折痕
private struct CrimpBand: View {
    var dark: Bool

    var body: some View {
        Canvas { ctx, size in
            let base: Color = dark ? .white : .black
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base.opacity(0.06)))
            var x: CGFloat = 0
            let gap: CGFloat = 2.2
            while x < size.width {
                ctx.fill(Path(CGRect(x: x, y: 0, width: 0.9, height: size.height)),
                         with: .color(base.opacity(0.14)))
                ctx.fill(Path(CGRect(x: x + 0.9, y: 0, width: 0.7, height: size.height)),
                         with: .color(.white.opacity(dark ? 0.06 : 0.22)))
                x += gap
            }
            ctx.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: 0.8)),
                     with: .color(.white.opacity(0.35)))
            ctx.fill(Path(CGRect(x: 0, y: size.height - 1, width: size.width, height: 1)),
                     with: .color(.black.opacity(0.25)))
        }
    }
}

/// 卡包外形：左右直边，上下锯齿
struct PackShape: Shape {
    var teeth: Int
    var depth: CGFloat

    func path(in r: CGRect) -> Path {
        let n = max(teeth, 8)
        let tw = r.width / CGFloat(n)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY + depth))
        for i in 0..<n {
            let x0 = r.minX + CGFloat(i) * tw
            p.addLine(to: CGPoint(x: x0 + tw / 2, y: r.minY))
            p.addLine(to: CGPoint(x: x0 + tw, y: r.minY + depth))
        }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - depth))
        for i in 0..<n {
            let x0 = r.maxX - CGFloat(i) * tw
            p.addLine(to: CGPoint(x: x0 - tw / 2, y: r.maxY))
            p.addLine(to: CGPoint(x: x0 - tw, y: r.maxY - depth))
        }
        p.closeSubpath()
        return p
    }
}

/// 书脊上的字：名字、小注、尾号。横屏盒子的书脊是竖条，字转 90° 竖着排
struct SpineLabel: View {
    var title: String
    var note: String
    var tail: String
    var color: Color
    var length: CGFloat
    var thickness: CGFloat
    var vertical: Bool

    var body: some View {
        let ink: Color = color.luminance > 0.55 ? Color(hex: "#1C1A17") : .white
        let fs = max(5, thickness * 0.62)
        let row = HStack(spacing: fs * 0.6) {
            Text(title)
                .font(.system(size: fs, weight: .semibold, design: .serif))
                .lineLimit(1)
            if !note.isEmpty {
                Text(note)
                    .font(.system(size: fs * 0.82, weight: .medium))
                    .opacity(0.6)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if !tail.isEmpty {
                Text(tail)
                    .font(.system(size: fs * 0.8, weight: .medium, design: .monospaced))
                    .opacity(0.6)
            }
        }
        .foregroundStyle(ink)
        .padding(.horizontal, fs * 1.2)
        .frame(width: length, height: thickness)
        .background(color)

        if vertical {
            row
                .rotationEffect(.degrees(-90))
                .frame(width: thickness, height: length)
        } else {
            row
        }
    }
}

/// 单款的盒子封面：和品牌盒同一套——品牌色渐变、产品图居中浮起、左下名字
struct MaskBoxCover: View {
    let mask: Mask
    let brand: Brand
    var size: CGFloat

    var body: some View {
        let s = size
        let c0 = brand.bandColor
        let c1 = brand.tint.mixed(with: .white, 0.15)
        let ink: Color = c0.luminance > 0.45 ? Color(hex: "#111111") : .white
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [c0, c0.mixed(with: .black, 0.35)],
                           startPoint: UnitPoint(x: 0.33, y: 0), endPoint: UnitPoint(x: 0.67, y: 1))
            RadialGradient(colors: [c1, c1.opacity(0)],
                           center: UnitPoint(x: 0.7, y: 0.15), startRadius: 0, endRadius: s * 0.72)

            Text(brand.en.isEmpty ? brand.cn : brand.en.uppercased())
                .font(.system(size: s * 0.034, weight: .semibold))
                .tracking(s * 0.008)
                .lineLimit(1)
                .foregroundStyle(ink.opacity(0.75))
                .padding(.leading, s * 0.08)
                .padding(.top, s * 0.06)

            if let img = CoverImages.image(for: mask) {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
                    .frame(width: s * 0.8, height: s * 0.58)
                    .shadow(color: .black.opacity(0.35), radius: s * 0.045, y: s * 0.04)
                    .position(x: s * 0.5, y: s * 0.4)
            }

            VStack(alignment: .leading, spacing: s * 0.02) {
                Text(mask.cn)
                    .font(.system(size: s * 0.075, weight: .semibold, design: .serif))
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                if !mask.effect.isEmpty {
                    Text(mask.effect)
                        .font(.system(size: s * 0.04, weight: .regular, design: .serif))
                        .italic()
                        .lineLimit(1)
                        .opacity(0.85)
                }
            }
            .foregroundStyle(ink)
            .padding(.horizontal, s * 0.08)
            .padding(.bottom, s * 0.07)
            .frame(width: s, height: s, alignment: .bottomLeading)

            Rectangle().strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
        }
        .frame(width: s, height: s)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mask.cn)
    }
}

/// 唱片架上盒子的尺寸：占屏幕短边约 3/4，竖屏时封面宽度接近参考图。
enum ShelfMetrics {
    static var size: CGFloat {
        let b = UIScreen.main.bounds
        return min(max((min(b.width, b.height) * 0.75).rounded(), 240), 420)
    }
}
