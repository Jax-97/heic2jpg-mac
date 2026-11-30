# HEIC → JPG for macOS

A 1.4 MB native macOS app that converts HEIC photos to JPG **entirely offline**.
Drag files onto it, get `.jpg` next to the original. Nothing is uploaded, nothing is sent anywhere.

<p align="center">
  <img src="assets/screenshot.png" width="560" alt="HEIC to JPG window">
</p>

There is no network code in this app. That is the whole point: ID cards, passports,
contracts and medical scans are exactly the files people should not be dragging into
a free online converter.

---

## Why

macOS still can't convert HEIC from the Finder context menu on every version, and every
"free online HEIC converter" is a server that receives your photo.

This app uses Apple's own ImageIO framework locally. It is a single Swift file, ~370 KB
compiled, no Electron, no Python, no Homebrew dependencies.

## Features

- **Offline** — no networking code at all
- **Drag anywhere** — drop onto the window, or onto the app icon in the Finder
- **Batch** — drop dozens of files or a whole folder
- **Non-destructive** — writes `name.jpg` next to the original, never touches the source
- **No overwrite** — name collisions become `name_1.jpg`, `name_2.jpg`
- **Lossless geometry** — resolution and EXIF orientation are preserved
- **Read-only-safe** — if the source folder isn't writable, output goes to `~/Desktop`
- Accepts HEIC / HEIF / PNG / TIFF / WebP / GIF / BMP → JPG
- 1.4 MB, ad-hoc signed, builds in ~3 seconds

## Install

### From source (recommended)

```bash
git clone https://github.com/<you>/heic2jpg-mac.git
cd heic2jpg-mac
./build.sh
cp -R "HEIC转JPG.app" /Applications/
```

Requires Xcode Command Line Tools (`xcode-select --install`) and macOS 11+.

### First launch

The app is ad-hoc signed, not notarized, so Gatekeeper will warn once:

- Right-click the app → **Open** → **Open**, or
- `xattr -cr "/Applications/HEIC转JPG.app"`

## Usage

| Method | How |
|---|---|
| Window | Drag files into the dashed area |
| Picker | Click "或者点这里选文件…" |
| App icon | Drag files onto the app icon in the Finder |

Output appears next to each source file. The app shows a per-file result list and can
reveal the destination folder.

### Command line

The binary is also a usable CLI:

```bash
# convert one or more files
"/Applications/HEIC转JPG.app/Contents/MacOS/heic2jpg" --convert a.heic b.heic

# self-test: converts a system HEIC and validates the output
"/Applications/HEIC转JPG.app/Contents/MacOS/heic2jpg" --selftest
```

If you only need a one-off conversion and don't want the app, `sips` already does it:

```bash
sips -s format jpeg -s formatOptions 92 input.heic --out output.jpg
```

## How it works

```swift
let src  = CGImageSourceCreateWithURL(url as CFURL, nil)!
let dest = CGImageDestinationCreateWithURL(out as CFURL, "public.jpeg" as CFString, 1, nil)!
CGImageDestinationAddImageFromSource(dest, src, 0,
    [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
CGImageDestinationFinalize(dest)
```

`AddImageFromSource` (rather than decoding to `NSImage` and re-encoding) is what keeps
EXIF orientation and metadata intact.

## Non-goals

- Not notarized — no Apple Developer account behind it. Sign and notarize it yourself if you need to distribute it.
- No HEIC *encoding* (JPG → HEIC). `sips -s format heic` can do that if you want it.
- No resizing, cropping, or watermarking.

## 中文说明

一个 1.4 MB 的原生 macOS 小程序，把 HEIC 照片**完全离线**转成 JPG。

**为什么不用在线转换网站**：身份证、护照、合同、体检报告这类东西，最不该拖进一个免费在线转换器。这个 App 里没有任何联网代码。

三种用法：

1. 把文件拖进窗口
2. 点「或者点这里选文件…」
3. 把文件直接拖到 Finder 里的 App 图标上

规则：在原文件旁边生成同名 `.jpg`，**原图不动**；重名自动加 `_1`；一次可以拖多张，也可以拖整个文件夹；分辨率和 EXIF 方向都保留。

只支持 macOS 11 以上，需要 Xcode 命令行工具（`xcode-select --install`）才能从源码编译。

## License

MIT — see [LICENSE](LICENSE).
