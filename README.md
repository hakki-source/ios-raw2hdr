# ios-raw2hdr

把 RAW 照片转换成带 HDR gain map（Apple HDR gain map + ISO 21496-1，双写）的 HEIF，保存到 iPhone 系统相册。

iOS 18+。支持 iPhone ProRAW、DNG、以及 iOS 能识别的任意第三方 RAW（CR3 / ARW / NEF / RAF 等）。

## 功能

- 从相册多选 RAW 照片
- 单张模式：实时 HDR 预览 + 两个滑杆（曝光 ±2 EV、HDR 强度 0–2×）
- 批量模式：串行转换 + 进度条 + 错误汇总
- 写入相册时 Apple Photos 自动识别为 HDR 照片

## 仓库结构

```
RAWtoHDRHEIF/                       iOS app 源码（主体）
├── RAWtoHDRHEIFApp.swift           @main 入口
├── ContentView.swift               首屏 + PhotosPicker + 路由
├── EditorView.swift                单张：HDR 预览 + 滑杆 + 保存
├── BatchConvertView.swift          批量：进度 + 错误汇总
├── Info.plist                      NSPhotoLibraryAddUsageDescription
├── Converter/
│   ├── ConversionSettings.swift    滑杆参数 + 错误枚举
│   ├── RAWConverter.swift          CIRAWFilter → SDR + HDR → HEIF gain map
│   └── PhotoLibrarySaver.swift     PHPhotoLibrary add-only 写入
└── Views/
    └── HDRImageView.swift          UIImageView 包装（EDR 预览）

Mac/                                macOS 对照实现（用来在没 Xcode 时验证管道）
├── build.sh                        swiftc 直接编译 .app
├── Info.plist
└── Sources/                        和 iOS 同套 RAWConverter，UI 改成 NSOpenPanel

project.yml                         xcodegen 配置（一行命令生成 .xcodeproj）
```

## 构建 iOS app

需要 Xcode 16+ 和 iOS 18+ 真机（iPhone XS 或更新，EDR 显示）。

### 方式 A：xcodegen（一行命令）

```bash
brew install xcodegen
xcodegen generate
open RAWtoHDRHEIF.xcodeproj
```

### 方式 B：Xcode 手动新建

详见 [docs/manual-setup.md](docs/manual-setup.md) 或：

1. Xcode → New Project → iOS App，最低 iOS 18.0
2. 删掉 Xcode 模板的 `ContentView.swift`、`*App.swift`、`Info.plist`
3. 把本仓库 `RAWtoHDRHEIF/` 全拖进项目
4. Build Settings → `INFOPLIST_FILE` = `RAWtoHDRHEIF/Info.plist`、`GENERATE_INFOPLIST_FILE` = NO
5. Signing → 选 Team

### 装机

接 iPhone → Xcode 选你的设备 → Cmd+R。免费 Apple ID 签名即可，app 每 7 天过期需重装。

## 没装 Xcode 也想试试？跑 Mac 版

Mac/ 目录是用 Command Line Tools 就能编译的对照实现，验证的是**和 iOS 完全同一套** `CIRAWFilter` + `heifRepresentation(.hdrImage)` 核心管道：

```bash
cd Mac
./build.sh
open build/RAWtoHDRHEIFMac.app
```

需要 macOS 15+。要看 HDR 预览，需要 EDR 显示器（MBP 14"/16" mini-LED、Pro Display XDR 等），系统设置里也要开 HDR 预设。

## 核心管道

```swift
let filter = CIRAWFilter(imageData: rawData, identifierHint: nil)!
filter.exposure = userExposure
filter.extendedDynamicRangeAmount = userHeadroom  // 0..2
let hdr = filter.outputImage!

let toneMap = CIFilter(name: "CIToneMapHeadroom")!
toneMap.setValue(hdr, forKey: kCIInputImageKey)
toneMap.setValue(1.0, forKey: "inputTargetHeadroom")
let sdr = toneMap.outputImage!

let heif = CIContext().heifRepresentation(
    of: sdr,
    format: .RGBA8,
    colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!,
    options: [.hdrImage: hdr]    // iOS 自动同时写 Apple + ISO 21496-1
)!
```

## 验证 gain map 双写

转出的 .heic 拷到 Mac：

```bash
brew install exiftool
exiftool -a -G1 输出.heic | grep -iE 'gain|iso|hdr|maker'
```

应该看到：
- `{MakerApple}` keys 33/48 → Apple HDR gain map
- ISO 21496-1 相关字段

## 已知限制

- 模拟器没 EDR，看不到 HDR 预览。
- 批量模式所有图共用一套滑杆设置。
- 不支持的 RAW 相机型号 → 抛 "无法解码 RAW"。[Apple 支持列表](https://support.apple.com/en-us/120534)。
- 预览是 debounced 静帧（150ms），不是 60fps Metal 实时预览。

## License

MIT
