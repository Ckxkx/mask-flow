import SwiftUI
import UIKit
import Observation

// MARK: - 目录（打包在 App 里的品牌与面膜）

struct Mask: Codable, Identifiable, Hashable {
    let slug: String
    let cn: String
    let en: String
    let effect: String
    let pieces: Int
    var brandID: String = ""

    var id: String { brandID + "/" + slug }

    enum CodingKeys: String, CodingKey { case slug, cn, en, effect, pieces }
}

struct Brand: Codable, Identifiable, Hashable {
    let id: String
    let cn: String
    let en: String
    let tagline: String
    let colors: [String]
    let hero: Int
    let side: [Int]
    var products: [Mask]

    var heroMask: Mask? { products.indices.contains(hero) ? products[hero] : products.first }
    var sideMasks: [Mask] { side.filter { products.indices.contains($0) && $0 != hero }.prefix(2).map { products[$0] } }
    /// 品牌盒色带用的主色
    var bandColor: Color { Color(hex: colors.first ?? "#3A3A3C") }
    var tint: Color { Color(hex: colors.last ?? "#3A3A3C") }
    var base: Color {
        let c = tint
        return c.luminance > 0.45 ? c.mixed(with: .black, 0.55) : c.mixed(with: .black, 0.2)
    }
}

enum Catalog {
    static let brands: [Brand] = {
        guard let url = Bundle.main.url(forResource: "catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              var list = try? JSONDecoder().decode([Brand].self, from: data) else { return [] }
        for i in list.indices {
            for j in list[i].products.indices { list[i].products[j].brandID = list[i].id }
        }
        return list
    }()
}

enum CoverImages {
    private static let cache = NSCache<NSString, UIImage>()
    private static var bodyColors: [String: Color] = [:]

    /// 产品图先缩到长边约 720 像素再缓存：原图上千像素，滑动时整张解码会卡
    static func image(for mask: Mask) -> UIImage? {
        let key = mask.id as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let url = Bundle.main.url(forResource: mask.slug, withExtension: "webp",
                                        subdirectory: "Covers/\(mask.brandID)"),
              let full = UIImage(contentsOfFile: url.path) else { return nil }
        let longest = max(full.size.width, full.size.height)
        let k = min(1, 720 / max(longest, 1))
        let target = CGSize(width: (full.size.width * k).rounded(), height: (full.size.height * k).rounded())
        let img = full.preparingThumbnail(of: target) ?? full
        cache.setObject(img, forKey: key)
        return img
    }

    /// 产品图四个角的平均色：卡包的包身就用这个颜色，和图片的底色接上，看不出图片边框
    static func bodyColor(for mask: Mask) -> Color {
        if let c = bodyColors[mask.id] { return c }
        var c = Color.white
        if let cg = image(for: mask)?.cgImage {
            let w = cg.width, h = cg.height
            var px = [UInt8](repeating: 0, count: w * h * 4)
            if let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                   space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
                ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
                var r = 0, g = 0, b = 0, n = 0
                for (x, y) in [(2, 2), (w - 3, 2), (2, h - 3), (w - 3, h - 3)] where x >= 0 && y >= 0 {
                    let i = (y * w + x) * 4
                    r += Int(px[i]); g += Int(px[i + 1]); b += Int(px[i + 2]); n += 1
                }
                if n > 0 {
                    c = Color(.sRGB, red: Double(r) / Double(n * 255), green: Double(g) / Double(n * 255),
                              blue: Double(b) / Double(n * 255), opacity: 1)
                }
            }
        }
        bodyColors[mask.id] = c
        return c
    }

    static func logo(for brandID: String) -> UIImage? {
        let key = ("logo/" + brandID) as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let url = Bundle.main.url(forResource: "logo", withExtension: "png",
                                        subdirectory: "Covers/\(brandID)"),
              let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }
}

/// 封面整张先画成一张图再放进封面流：滑动时每帧只是在挪图片，不再重画渐变、阴影和文字
@MainActor
enum RenderedCovers {
    private static let cache = NSCache<NSString, UIImage>()

    static func image<V: View>(key: String, size: CGSize, @ViewBuilder content: () -> V) -> UIImage? {
        let k = "\(key)@\(Int(size.width))x\(Int(size.height))" as NSString
        if let hit = cache.object(forKey: k) { return hit }
        let renderer = ImageRenderer(content: content().frame(width: size.width, height: size.height))
        renderer.scale = UITraitCollection.current.displayScale > 0 ? UITraitCollection.current.displayScale : 3
        renderer.isOpaque = false
        guard let img = renderer.uiImage else { return nil }
        cache.setObject(img, forKey: k)
        return img
    }
}

// MARK: - 我的记录（库存、敷过几次、上次敷）

struct MaskRecord: Codable, Equatable {
    var stock: Int = 0
    var uses: Int = 0
    var lastUsed: Date?
}

@Observable
final class MaskStore {
    private(set) var records: [String: MaskRecord] = [:]
    private let key = "mask-flow.records.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([String: MaskRecord].self, from: data) {
            records = saved
        }
    }

    func record(_ m: Mask) -> MaskRecord { records[m.id] ?? MaskRecord() }

    func useOne(_ m: Mask) {
        var r = record(m)
        r.stock = max(0, r.stock - 1)
        r.uses += 1
        r.lastUsed = Date()
        records[m.id] = r
        save()
    }

    func addBox(_ m: Mask) {
        var r = record(m)
        r.stock += max(1, m.pieces)
        records[m.id] = r
        save()
    }

    func adjust(_ m: Mask, by delta: Int) {
        var r = record(m)
        r.stock = max(0, r.stock + delta)
        records[m.id] = r
        save()
    }

    func stock(of brand: Brand) -> Int { brand.products.reduce(0) { $0 + record($1).stock } }

    private func save() {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

// MARK: - 颜色工具

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    private var rgba: (CGFloat, CGFloat, CGFloat, CGFloat) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (r, g, b, a)
    }

    var luminance: Double {
        let (r, g, b, _) = rgba
        return Double(0.2126 * r + 0.7152 * g + 0.0722 * b)
    }

    func mixed(with other: Color, _ t: Double) -> Color {
        let (r1, g1, b1, a1) = rgba
        let (r2, g2, b2, a2) = other.rgba
        let k = CGFloat(t)
        return Color(.sRGB,
                     red: Double(r1 + (r2 - r1) * k),
                     green: Double(g1 + (g2 - g1) * k),
                     blue: Double(b1 + (b2 - b1) * k),
                     opacity: Double(a1 + (a2 - a1) * k))
    }
}
