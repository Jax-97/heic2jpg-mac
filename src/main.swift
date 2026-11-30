import Cocoa
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// ============ 转换核心 ============
struct ConvResult {
    let name: String
    let ok: Bool
    let msg: String
    let outURL: URL?
}

let IMAGE_TYPES: Set<String> = ["heic", "heif", "hif", "png", "jpg", "jpeg", "tif", "tiff", "webp", "gif", "bmp"]

func convert(_ url: URL, toJPEG: Bool = true) -> ConvResult {
    let name = url.lastPathComponent
    let ext = url.pathExtension.lowercased()
    guard IMAGE_TYPES.contains(ext) else {
        return ConvResult(name: name, ok: false, msg: "不是图片，已跳过", outURL: nil)
    }
    // 已经是目标格式就跳过
    if toJPEG && (ext == "jpg" || ext == "jpeg") {
        return ConvResult(name: name, ok: false, msg: "本来就是 JPG，跳过", outURL: nil)
    }
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          CGImageSourceGetType(src) != nil,
          CGImageSourceGetCount(src) > 0 else {
        return ConvResult(name: name, ok: false, msg: "打不开这个文件", outURL: nil)
    }

    let base = url.deletingPathExtension().lastPathComponent
    let targetExt = toJPEG ? "jpg" : "png"
    // 优先存原目录；原目录不可写（系统目录、只读盘）就退到桌面
    var dir = url.deletingLastPathComponent()
    if !FileManager.default.isWritableFile(atPath: dir.path) {
        dir = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? dir
    }
    var out = dir.appendingPathComponent("\(base).\(targetExt)")
    var n = 1
    while FileManager.default.fileExists(atPath: out.path) {
        out = dir.appendingPathComponent("\(base)_\(n).\(targetExt)")
        n += 1
    }

    let uti = toJPEG ? "public.jpeg" : "public.png"
    guard let dest = CGImageDestinationCreateWithURL(out as CFURL, uti as CFString, 1, nil) else {
        return ConvResult(name: name, ok: false, msg: "无法创建输出文件", outURL: nil)
    }
    // 从 source 直接写，保留 EXIF / 方向
    var props: [CFString: Any] = [:]
    if toJPEG { props[kCGImageDestinationLossyCompressionQuality] = 0.92 }
    CGImageDestinationAddImageFromSource(dest, src, 0, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
        return ConvResult(name: name, ok: false, msg: "写入失败", outURL: nil)
    }
    let sizeMB = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? Int ?? 0) ?? 0
    let mb = String(format: "%.1f", Double(sizeMB) / 1024.0 / 1024.0)
    return ConvResult(name: name, ok: true, msg: "→ \(out.lastPathComponent)  (\(mb) MB)", outURL: out)
}

// ============ 拖放区 ============
final class DropView: NSView {
    var onDrop: (([URL]) -> Void)?
    var highlighted = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        highlighted = true
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        highlighted = false
    }
    override func draggingEnded(_ sender: NSDraggingInfo) {
        highlighted = false
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlighted = false
        guard let items = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
              options: [.urlReadingFileURLsOnly: true]) as? [URL] else { return false }
        onDrop?(items)
        return true
    }
    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 3, dy: 3)
        let path = NSBezierPath(roundedRect: r, xRadius: 14, yRadius: 14)
        (highlighted ? NSColor.controlAccentColor.withAlphaComponent(0.13)
                     : NSColor.quaternaryLabelColor.withAlphaComponent(0.06)).setFill()
        path.fill()
        path.lineWidth = 2
        let dash: [CGFloat] = [8, 6]
        path.setLineDash(dash, count: 2, phase: 0)
        (highlighted ? NSColor.controlAccentColor : NSColor.tertiaryLabelColor).setStroke()
        path.stroke()

        let text = highlighted ? "松手就开始转换" : "把 HEIC 图片拖到这里（或整个文件夹）"
        let sub = "支持 HEIC / HEIF / PNG / TIFF 等格式"
        let para = NSMutableParagraphStyle(); para.alignment = .center
        let attrs1: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 17, weight: .medium),
            .foregroundColor: NSColor.labelColor, .paragraphStyle: para]
        let attrs2: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: para]
        (text as NSString).draw(in: NSRect(x: 0, y: r.midY + 4, width: r.width, height: 24), withAttributes: attrs1)
        (sub as NSString).draw(in: NSRect(x: 0, y: r.midY - 20, width: r.width, height: 20), withAttributes: attrs2)
    }
}

// ============ App ============
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var drop: DropView!
    var resultLabel: NSTextField!
    var hintLabel: NSTextField!
    var lastFolder: URL?
    var openBtn: NSButton!

    func applicationDidFinishLaunching(_ n: Notification) {
        let W: CGFloat = 560, H: CGFloat = 520
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                          styleMask: [.titled, .closable, .miniaturizable],
                          backing: .buffered, defer: false)
        window.title = "HEIC 转 JPG"
        window.delegate = self
        window.isReleasedWhenClosed = false
        if let s = NSScreen.main {
            let f = s.visibleFrame
            window.setFrameOrigin(NSPoint(x: f.midX - W / 2, y: f.midY - H / 2 + 40))
        }

        let v = NSView(frame: NSRect(x: 0, y: 0, width: W, height: H))
        window.contentView = v

        let title = NSTextField(labelWithString: "HEIC → JPG")
        title.font = NSFont.systemFont(ofSize: 26, weight: .bold)
        title.frame = NSRect(x: 30, y: 458, width: 300, height: 32)
        v.addSubview(title)

        let sub = NSTextField(labelWithString: "在原文件旁边生成同名 .jpg，原图不动")
        sub.font = NSFont.systemFont(ofSize: 13)
        sub.textColor = .secondaryLabelColor
        sub.frame = NSRect(x: 30, y: 432, width: 480, height: 18)
        v.addSubview(sub)

        drop = DropView(frame: NSRect(x: 30, y: 232, width: W - 60, height: 184))
        drop.onDrop = { [weak self] urls in self?.handle(urls) }
        v.addSubview(drop)

        let pickBtn = NSButton(title: "或者点这里选文件…", target: self, action: #selector(pickFiles))
        pickBtn.isBordered = false
        pickBtn.font = NSFont.systemFont(ofSize: 12)
        pickBtn.contentTintColor = .controlAccentColor
        pickBtn.frame = NSRect(x: W / 2 - 90, y: 202, width: 180, height: 22)
        v.addSubview(pickBtn)

        resultLabel = NSTextField(labelWithString: "转换后的文件名会显示在这里")
        resultLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .regular)
        resultLabel.textColor = .tertiaryLabelColor
        resultLabel.maximumNumberOfLines = 5
        resultLabel.lineBreakMode = .byTruncatingMiddle
        resultLabel.frame = NSRect(x: 30, y: 104, width: W - 60, height: 88)
        v.addSubview(resultLabel)

        let openBtn = NSButton(title: "打开所在文件夹", target: self, action: #selector(openFolder))
        openBtn.bezelStyle = .rounded
        openBtn.frame = NSRect(x: 30, y: 52, width: 150, height: 30)
        openBtn.isEnabled = false
        self.openBtn = openBtn
        v.addSubview(openBtn)

        hintLabel = NSTextField(labelWithString: "全部在本机完成 · 不联网 · 不上传")
        hintLabel.font = NSFont.systemFont(ofSize: 11)
        hintLabel.textColor = .tertiaryLabelColor
        hintLabel.alignment = .right
        hintLabel.frame = NSRect(x: W - 320, y: 58, width: 290, height: 18)
        v.addSubview(hintLabel)

        buildMenu()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let sp = SNAPSHOT_PATH {
            DispatchQueue.main.async {
                guard let cv = self.window.contentView,
                      let rep = cv.bitmapImageRepForCachingDisplay(in: cv.bounds) else { NSApp.terminate(nil); return }
                // 先铺底色，否则深色模式下白字渲染在透明底上
                cv.wantsLayer = true
                cv.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
                cv.cacheDisplay(in: cv.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: sp))
                NSApp.terminate(nil)
            }
        }
    }

    func buildMenu() {
        let m = NSMenu()
        let appItem = NSMenuItem()
        m.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 HEIC 转 JPG", action: nil, keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "退出", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        NSApp.mainMenu = m
    }

    func handle(_ urls: [URL]) {
        var files: [URL] = []
        for u in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir), isDir.boolValue {
                if let en = FileManager.default.enumerator(at: u, includingPropertiesForKeys: nil) {
                    for case let f as URL in en { files.append(f) }
                }
            } else { files.append(u) }
        }
        guard !files.isEmpty else { return }

        var lines: [String] = []
        var okCount = 0
        for f in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let r = convert(f)
            if r.ok { okCount += 1; lastFolder = r.outURL?.deletingLastPathComponent() }
            lines.append("\(r.ok ? "✅" : "•") \(r.name)  \(r.msg)")
        }
        resultLabel.textColor = .secondaryLabelColor
        let head = okCount > 0 ? "转换完成：\(okCount) 张" : "没有可转换的文件"
        resultLabel.stringValue = ([head] + lines.prefix(5)).joined(separator: "\n")
        if okCount > 0 { openBtn.isEnabled = true }
        NSSound(named: "Glass")?.play()
    }

    @objc func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.message = "选择 HEIC 图片（可多选，也可以选整个文件夹）"
        if panel.runModal() == .OK { handle(panel.urls) }
    }

    @objc func openFolder() {
        if let f = lastFolder { NSWorkspace.shared.open(f) }
    }

    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        handle(filenames.map { URL(fileURLWithPath: $0) })
    }

    func windowWillClose(_ n: Notification) { NSApp.terminate(nil) }
}

// ============ 图标生成 ============
func makeIcon(_ path: String) {
    let S: CGFloat = 1024
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let full = NSRect(x: 0, y: 0, width: S, height: S)
    let rounded = NSBezierPath(roundedRect: full.insetBy(dx: 40, dy: 40), xRadius: 200, yRadius: 200)
    rounded.addClip()
    let g = NSGradient(colors: [NSColor(srgbRed: 0.35, green: 0.24, blue: 0.16, alpha: 1),
                                NSColor(srgbRed: 0.09, green: 0.07, blue: 0.05, alpha: 1)])!
    g.draw(in: full, angle: -70)

    let glow = NSGradient(colors: [NSColor(srgbRed: 1, green: 0.90, blue: 0.70, alpha: 0.5),
                                   NSColor(srgbRed: 1, green: 0.90, blue: 0.70, alpha: 0)])!
    glow.draw(in: NSRect(x: -200, y: S * 0.55, width: S * 1.4, height: S * 0.8), relativeCenterPosition: NSPoint(x: 0.7, y: 0.3))

    let para = NSMutableParagraphStyle(); para.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 360, weight: .bold),
        .foregroundColor: NSColor(srgbRed: 0.98, green: 0.95, blue: 0.90, alpha: 1),
        .paragraphStyle: para]
    ("JPG" as NSString).draw(in: NSRect(x: 0, y: S / 2 - 250, width: S, height: 440), withAttributes: attrs)
    NSGraphicsContext.restoreGraphicsState()
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

// ============ 自检 ============
func selftest() {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("heicselftest")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    // 用系统自带的 heic 做真测试
    let systemHeic = URL(fileURLWithPath: "/System/Library/Desktop Pictures/Mac Blue.heic")
    print("1) 系统样例存在: \(FileManager.default.fileExists(atPath: systemHeic.path))")
    let copy = dir.appendingPathComponent("sample.heic")
    try? FileManager.default.removeItem(at: copy)
    try? FileManager.default.copyItem(at: systemHeic, to: copy)
    let r1 = convert(copy)
    print("2) HEIC→JPG: ok=\(r1.ok) \(r1.msg)")
    if let o = r1.outURL {
        let sz = (try? FileManager.default.attributesOfItem(atPath: o.path)[.size] as? Int ?? 0) ?? 0
        print("3) 输出存在: \(FileManager.default.fileExists(atPath: o.path)) 大小 \(sz/1024) KB")
        let src = CGImageSourceCreateWithURL(o as CFURL, nil)
        print("4) 输出可被读取为图片: \(src != nil)")
        try? FileManager.default.removeItem(at: o)
    }
    let notImage = dir.appendingPathComponent("a.txt")
    try? "x".write(to: notImage, atomically: true, encoding: .utf8)
    print("5) 非图片被拒绝: \(convert(notImage).ok == false)")
    try? FileManager.default.removeItem(at: dir)
    print("SELFTEST DONE")
}

// ============ 启动 ============
if let i = CommandLine.arguments.firstIndex(of: "--convert") {
    let paths = Array(CommandLine.arguments[(i + 1)...])
    var ok = 0
    for p in paths { let r = convert(URL(fileURLWithPath: p)); if r.ok { ok += 1 }; print(r.ok ? "OK" : "SKIP", r.name, r.msg) }
    print("完成 \(ok)/\(paths.count)")
    exit(ok > 0 ? 0 : 1)
}
if CommandLine.arguments.contains("--selftest") { selftest(); exit(0) }
if let i = CommandLine.arguments.firstIndex(of: "--makeicon"), i + 1 < CommandLine.arguments.count {
    makeIcon(CommandLine.arguments[i + 1]); exit(0)
}
var SNAPSHOT_PATH: String? = nil
if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    SNAPSHOT_PATH = CommandLine.arguments[i + 1]
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let del = AppDelegate()
app.delegate = del
app.run()
