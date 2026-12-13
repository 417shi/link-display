import Foundation
import CoreImage
import CoreGraphics
import AppKit
import ImageIO
import SystemConfiguration

enum NetUtil {
    /// Bonjour 名（例: MacBook-Pro.local）。IP が変わっても同じ URL で開ける
    static func bonjourHostName() -> String? {
        guard let cf = SCDynamicStoreCopyLocalHostName(nil) else { return nil }
        let name = cf as String
        guard !name.isEmpty else { return nil }
        return "\(name).local"
    }

    /// Mac の LAN 側 IPv4 アドレス（Wi-Fi / 有線 / iPhone の USB テザリングなど）
    static func localIPv4Addresses() -> [String] {
        var result: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }

        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            guard let sa = ptr.pointee.ifa_addr,
                  sa.pointee.sa_family == UInt8(AF_INET),
                  (flags & (IFF_UP | IFF_RUNNING)) == (IFF_UP | IFF_RUNNING),
                  (flags & IFF_LOOPBACK) == 0
            else { continue }
            let name = String(cString: ptr.pointee.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: host)
                if !ip.hasPrefix("169.254.") && !result.contains(ip) { result.append(ip) }
            }
        }
        return result
    }
}

enum QRCode {
    private static func ciImage(_ text: String) -> CIImage? {
        guard let f = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        f.setValue(Data(text.utf8), forKey: "inputMessage")
        f.setValue("L", forKey: "inputCorrectionLevel")
        return f.outputImage
    }

    /// メニューに表示する QR 画像
    static func nsImage(_ text: String, scale: CGFloat = 5) -> NSImage? {
        guard let img = ciImage(text) else { return nil }
        let scaled = img.samplingNearest().transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: scaled.extent.width, height: scaled.extent.height))
    }

    /// ターミナルに QR を表示（iPhone のカメラで読むとすぐ開ける）
    static func printToTerminal(_ text: String) {
        guard let img = ciImage(text),
              let cg = CIContext().createCGImage(img, from: img.extent) else { return }
        let w = cg.width, h = cg.height
        var pixels = [UInt8](repeating: 255, count: w * h)
        let ok: Bool = pixels.withUnsafeMutableBytes { (buf: UnsafeMutableRawBufferPointer) -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return }

        let dark = "\u{1B}[40m  ", light = "\u{1B}[47m  ", reset = "\u{1B}[0m"
        let border = 2
        for y in -border..<(h + border) {
            var line = "  "
            for x in -border..<(w + border) {
                let isDark = x >= 0 && x < w && y >= 0 && y < h && pixels[y * w + x] < 128
                line += isDark ? dark : light
            }
            print(line + reset)
        }
    }
}

/// LinkDisplay のアイコン（2 枚の板ガラスが重なるデザイン）。
/// 本番の絵は Assets/ の PNG（デザインツールで書き出したもの）を使う。.app には make-app.sh が
/// Contents/Resources に入れる。見つからないとき（ターミナルから .build のまま動かしたときなど）は、
/// 同じ配置の簡易版をその場で描く。
enum AppIcon {
    enum Style {
        case mac   // macOS 用：角丸の正方形＋余白と影（Dock / Launchpad / Finder）
        case ios   // iPhone のホーム画面用：全面（角丸は iOS が付ける）
    }

    // デザインの配置（1 辺 144 のアイコン上の座標・y 下向き）。Assets の PNG と同じ位置
    private static let screenRect = CGRect(x: 24.75, y: 42.25, width: 76, height: 57)
    private static let screenRadius: CGFloat = 12
    private static let phoneRect = CGRect(x: 83.75, y: 52.25, width: 36.5, height: 60.5)
    private static let phoneRadius: CGFloat = 11

    // MARK: - 同梱の PNG

    private static func fileName(_ style: Style, _ size: Int) -> String {
        switch style {
        case .mac: return "AppIcon"
        case .ios: return size <= 180 ? "apple-touch-icon" : "icon-512"
        }
    }

    /// .app の Resources → リポジトリの Assets（.build/release から見て ../../Assets）→ 今のフォルダの Assets の順に探す
    private static func bundledURL(_ name: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: "png") { return url }
        var candidates: [URL] = []
        if let exe = Bundle.main.executableURL?.resolvingSymlinksInPath() {
            candidates.append(exe.deletingLastPathComponent()
                .appendingPathComponent("../../Assets/\(name).png").standardizedFileURL)
        }
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Assets/\(name).png"))
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    private static func scaled(_ data: Data, to size: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: size,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    static func png(size: Int, style: Style) -> Data? {
        if let url = bundledURL(fileName(style, size)), let data = try? Data(contentsOf: url) {
            if let rep = NSBitmapImageRep(data: data), rep.pixelsWide == size { return data }
            if let cg = scaled(data, to: size) {
                return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
            }
        }
        guard let cg = drawFallback(size: size, style: style) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }

    static func nsImage(size: Int, style: Style) -> NSImage? {
        guard let data = png(size: size, style: style), let img = NSImage(data: data) else { return nil }
        img.size = NSSize(width: size, height: size)
        return img
    }

    // MARK: - 簡易版（PNG が見つからないとき）

    private static func drawFallback(size: Int, style: Style) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let s = CGFloat(size)
        let tile: CGRect
        let corner: CGFloat
        switch style {
        case .mac:
            // Apple のアイコングリッド：1024 のうち 824 の角丸正方形
            tile = CGRect(x: s * 100 / 1024, y: s * 100 / 1024, width: s * 824 / 1024, height: s * 824 / 1024)
            corner = tile.width * 32 / 144
        case .ios:
            tile = CGRect(x: 0, y: 0, width: s, height: s)
            corner = 0
        }
        let k = tile.width / 144

        ctx.saveGState()
        if style == .mac {
            ctx.setShadow(offset: CGSize(width: 0, height: -s * 10 / 1024), blur: s * 12 / 1024,
                          color: CGColor(gray: 0, alpha: 0.3))
        }
        ctx.addPath(CGPath(roundedRect: tile, cornerWidth: corner, cornerHeight: corner, transform: nil))
        ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.08, blue: 0.09, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()

        // ここから 144 の座標（y 下向き）で描く
        ctx.translateBy(x: tile.minX, y: tile.maxY)
        ctx.scaleBy(x: k, y: -k)
        func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
            CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        // 奥のガラス（Mac の画面）
        ctx.addPath(rounded(screenRect, screenRadius))
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.2))
        ctx.fillPath()
        // 手前のガラス（iPhone）と、その影
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -3 * k), blur: 6 * k, color: CGColor(gray: 0, alpha: 0.45))
        ctx.addPath(rounded(phoneRect, phoneRadius))
        ctx.setFillColor(CGColor(gray: 0.1, alpha: 0.9))
        ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(rounded(phoneRect, phoneRadius))
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.08))
        ctx.fillPath()
        ctx.addPath(rounded(phoneRect.insetBy(dx: 0.5, dy: 0.5), phoneRadius - 0.5))
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.45))
        ctx.setLineWidth(1)
        ctx.strokePath()
        return ctx.makeImage()
    }

    // MARK: - メニューバー

    /// メニューバー用の線画（テンプレート画像：ライト / ダークで自動的に黒・白になる）。
    /// アイコンと同じ配置で、iPhone の後ろに隠れる画面の線は消してある。
    static func menuBarImage() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            // 2 枚を合わせた外形（95.5 x 70.5）を幅 16pt に収める
            let k: CGFloat = 16 / 95.5
            let ox: CGFloat = 1
            let oy: CGFloat = (18 - 70.5 * k) / 2
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: ox + x * k, y: oy + y * k, width: w * k, height: h * k)
            }
            func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
                let rr = max(0.1, min(radius, r.width / 2, r.height / 2))
                return CGPath(roundedRect: r, cornerWidth: rr, cornerHeight: rr, transform: nil)
            }
            let lw: CGFloat = 1.4
            let screen = rect(0, 0, 76, 57)
            let phone = rect(59, 10, 36.5, 60.5)
            ctx.setStrokeColor(CGColor(gray: 0, alpha: 1))
            ctx.setLineWidth(lw)
            ctx.addPath(rounded(screen.insetBy(dx: lw / 2, dy: lw / 2), 12 * k - lw / 2))
            ctx.strokePath()
            // iPhone の後ろになる部分の線を消す
            ctx.setBlendMode(.clear)
            ctx.addPath(rounded(phone.insetBy(dx: -1, dy: -1), 11 * k + 1))
            ctx.fillPath()
            ctx.setBlendMode(.normal)
            ctx.addPath(rounded(phone.insetBy(dx: lw / 2, dy: lw / 2), 11 * k - lw / 2))
            ctx.strokePath()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "LinkDisplay"
        return img
    }
}
