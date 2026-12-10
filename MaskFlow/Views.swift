import SwiftUI
import UIKit

// MARK: - App

@main
struct MaskFlowApp: App {
    @State private var store = MaskStore()

    var body: some Scene {
        WindowGroup {
            ShelfView()
                .environment(store)
                .preferredColorScheme(.dark)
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
                // 横屏：封面按高度定尺寸，标题压在左上，说明压在底部倒影上
                let size = min(geo.size.width * 0.42, geo.size.height * 0.56, 320)
                ZStack {
                    CoverFlow(items: brands, selection: $selected, coverSize: size) { brand in
                        path.append(.brand(brand.id))
                    } cover: { brand in
                        BrandCover(brand: brand, size: size)
                    }
                    .offset(y: size * 0.12)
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
            VStack(spacing: 3) {
                Text(b.cn)
                    .font(.system(size: 19, weight: .bold, design: .serif))
                Text(b.en.isEmpty ? "\(b.products.count) 款" : "\(b.en) · \(b.products.count) 款")
                    .font(.system(size: 12, weight: .medium, design: .serif))
                    .italic()
                    .tracking(1)
                    .foregroundStyle(.white.opacity(0.55))
                let s = store.stock(of: b)
                Text(s > 0 ? "库存 \(s) 片" : "还没有库存")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.4))
            }
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 24)
            .animation(.snappy, value: selected)
        }
    }
}

// MARK: - 第二层：品牌里的每一款

struct BrandView: View {
    let brand: Brand
    @Binding var path: [Route]
    @Environment(MaskStore.self) private var store
    @State private var selected: String?

    private var current: Mask? {
        brand.products.first { $0.id == selected } ?? brand.products.first
    }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width * 0.42, geo.size.height * 0.6, 320)
            ZStack {
                CoverFlow(items: brand.products, selection: $selected, coverSize: size) { m in
                    path.append(.mask(m.id))
                } cover: { m in
                    MaskCover(mask: m, base: brand.base, size: size)
                }
                .offset(y: size * 0.08)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if let m = current {
                    let r = store.record(m)
                    VStack(spacing: 3) {
                        Text(m.cn)
                            .font(.system(size: 17, weight: .bold, design: .serif))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Text(detailLine(m, r))
                            .font(.system(size: 12, weight: .medium, design: .serif))
                            .italic()
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                    .padding(.bottom, 4)
                    .animation(.snappy, value: selected)
                }
            }
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(brand.cn)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.black, for: .navigationBar)
        .onAppear { if selected == nil { selected = brand.heroMask?.id ?? brand.products.first?.id } }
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

    private var brand: Brand? { Catalog.brands.first { $0.id == mask.brandID } }

    var body: some View {
        let r = store.record(mask)
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white)
                if let img = CoverImages.image(for: mask) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .padding(28)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .shadow(color: (brand?.tint ?? .gray).opacity(0.35), radius: 30, y: 12)
            
            .padding(.vertical, 12)
            .padding(.leading, 24)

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
                .padding(.vertical, 16)
            }
            .frame(maxWidth: .infinity)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(effectTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.black, for: .navigationBar)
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

/// 品牌盒：米白纸盒，主打款居中、两款侧放，底部一条品牌色带写名字（沿用网页 v8 的品牌盒）
struct BrandCover: View {
    let brand: Brand
    var size: CGFloat

    private static let paper = Color(hex: "#F1ECE3")
    private static let paperInk = Color(hex: "#1C1A17")

    var body: some View {
        let s = size
        let bandInk: Color = brand.bandColor.luminance > 0.45 ? Self.paperInk : .white
        let index = (Catalog.brands.firstIndex { $0.id == brand.id } ?? 0) + 1
        ZStack(alignment: .top) {
            Self.paper

            // 盒面：左上一点高光
            RadialGradient(colors: [.white, .white.opacity(0)],
                           center: .init(x: 0.3, y: 0.2), startRadius: 0, endRadius: s * 0.6)
                .frame(height: s * 0.78)

            // 三款面膜：两边侧放，主打居中
            ZStack {
                ForEach(Array(brand.sideMasks.enumerated()), id: \.element.id) { i, m in
                    if let img = CoverImages.image(for: m) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .blendMode(.multiply)
                            .frame(width: s * 0.44, height: s * 0.44)
                            .rotationEffect(.degrees(i == 0 ? -9 : 9))
                            .offset(x: (i == 0 ? -1 : 1) * s * 0.26, y: s * 0.025)
                            .opacity(0.92)
                    }
                }
                if let hero = brand.heroMask, let img = CoverImages.image(for: hero) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .blendMode(.multiply)
                        .frame(width: s * 0.66, height: s * 0.56)
                        .shadow(color: .black.opacity(0.22), radius: s * 0.025, y: s * 0.02)
                }
            }
            .frame(width: s, height: s * 0.78)
            .offset(y: s * 0.04)
            .clipped()

            // 左上 logo，右上款数
            HStack(alignment: .top) {
                if let logo = CoverImages.logo(for: brand.id) {
                    Image(uiImage: logo)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: s * 0.42, maxHeight: s * 0.07, alignment: .leading)
                        .blendMode(.multiply)
                        .opacity(0.9)
                }
                Spacer(minLength: 0)
                Text("\(brand.products.count) 款")
                    .font(.system(size: s * 0.045, weight: .regular, design: .serif))
                    .tracking(s * 0.004)
                    .foregroundStyle(Self.paperInk.opacity(0.55))
            }
            .padding(.horizontal, s * 0.07)
            .padding(.top, s * 0.06)

            // 底部品牌色带
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: s * 0.012) {
                    Text(brand.cn)
                        .font(.system(size: s * 0.075, weight: .bold, design: .serif))
                        .tracking(s * 0.005)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    if !brand.en.isEmpty {
                        Text(brand.en.uppercased())
                            .font(.system(size: s * 0.03, weight: .medium))
                            .tracking(s * 0.006)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .opacity(0.75)
                    }
                }
                Spacer(minLength: s * 0.03)
                Text("MF-\(String(format: "%03d", index))\nSIDE A/B")
                    .font(.system(size: s * 0.032, weight: .semibold))
                    .tracking(s * 0.003)
                    .multilineTextAlignment(.trailing)
                    .opacity(0.85)
            }
            .foregroundStyle(bandInk)
            .padding(.horizontal, s * 0.07)
            .frame(width: s, height: s * 0.22)
            .background(brand.bandColor)
            .frame(maxHeight: .infinity, alignment: .bottom)

            // 纸盒的磨损光泽 + 外面那层透明封套的反光
            LinearGradient(stops: [
                .init(color: .white.opacity(0.22), location: 0),
                .init(color: .white.opacity(0), location: 0.28),
                .init(color: .white.opacity(0), location: 0.62),
                .init(color: .white.opacity(0.10), location: 0.74),
                .init(color: .white.opacity(0), location: 0.86),
            ], startPoint: .topLeading, endPoint: .bottomTrailing)
                .allowsHitTesting(false)
            LinearGradient(stops: [
                .init(color: .clear, location: 0.30),
                .init(color: .white.opacity(0.16), location: 0.42),
                .init(color: .clear, location: 0.50),
            ], startPoint: .leading, endPoint: .trailing)
                .allowsHitTesting(false)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .frame(width: s, height: s)
        .shadow(color: .black.opacity(0.6), radius: s * 0.08, y: s * 0.06)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(brand.cn)，\(brand.products.count) 款")
    }
}

/// 单款：同一品牌的底色，产品放在统一尺寸的白色圆角卡片里，名字在卡片下面
struct MaskCover: View {
    let mask: Mask
    let base: Color
    var size: CGFloat

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [base.mixed(with: .white, 0.1), base.mixed(with: .black, 0.35)],
                           startPoint: .topTrailing, endPoint: .bottomLeading)

            WhiteCard(mask: mask, size: size)

            VStack(alignment: .leading, spacing: size * 0.01) {
                Text(mask.cn)
                    .font(.system(size: size * 0.062, weight: .bold, design: .serif))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                if !mask.effect.isEmpty {
                    Text(mask.effect)
                        .font(.system(size: size * 0.04, weight: .medium, design: .serif))
                        .italic()
                        .opacity(0.8)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, size * 0.08)
            .padding(.bottom, size * 0.06)
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mask.cn)
    }
}

private struct WhiteCard: View {
    let mask: Mask
    var size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.03, style: .continuous)
            .fill(Color.white)
            .overlay {
                if let img = CoverImages.image(for: mask) {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.05)
                }
            }
            .frame(width: size * 0.8, height: size * 0.62)
            .shadow(color: .black.opacity(0.28), radius: size * 0.04, y: size * 0.025)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, size * 0.09)
    }
}
