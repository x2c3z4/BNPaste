<p align="center">
  <img src="assets/AppIcon.png" width="128" height="128" alt="BNPaste 图标" />
</p>

<h1 align="center">BNPaste</h1>

<p align="center">
  原生 macOS 截图、无痕覆盖与桌面贴图工具（Swift + AppKit + ScreenCaptureKit）
</p>

<p align="center">
  <img src="https://img.shields.io/badge/platform-macOS%2014%2B-0A84FF?style=flat-square" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square" alt="Swift 6" />
  <img src="https://img.shields.io/badge/license-MIT-2EA44F?style=flat-square" alt="MIT License" />
</p>

---

## 简介

BNPaste 是一款轻量级、原生开发的 macOS 截图与贴图工具，操作习惯贴近 Snipaste（`F1` 截图、`F3` 贴图、双击自动复制到剪贴板）。

相比传统截图工具只提供马赛克或模糊打码，BNPaste 重点内置了**无痕空白抹除**与**精准吸色替换块**能力——在隐藏隐私文字、账号、价格或局部元素时，直接按原图色彩空间（Display P3 / sRGB）无缝融合覆盖，避免留下显眼的马赛克修图痕迹。

## 核心特性

- **快捷键截图（`F1`）**：基于 `ScreenCaptureKit` 的多屏全 Retina 分辨率冻结截图，悬停自动吸附窗口，拖拽自由框选，附带实时像素放大镜与 `HEX / RGB` 色值显示（按 `C` 复制色值）。
- **无痕空白抹除（工具栏「空白」，快捷键 `B`）**：
  - **智能背景**（默认）：自动提取选区周围主色簇中位数（抗文字边缘噪点干扰），零色差覆盖敏感区域。
  - **智能渐变**：自动重建选区边缘过渡渐变，适用于标题栏、工具栏等渐变背景。
  - **纯白 / 纯黑 / 透明**：支持纯白 `#FFFFFF`、纯黑 `#000000` 或抠空为透明 PNG。
- **精准吸色替换块（工具栏「吸色块」，快捷键 `I`）**：
  - 实时像素放大镜吸管精准取色，支持 `1×1` / `3×3` / `5×5` 采样半径与最近吸色历史。
  - 取色后自动切回覆盖绘制，支持**矩形块**、**圆角块**与**涂抹刷**，保持原图色彩空间零色差替换。
  - 绘制过程中随时按住 `⌥ Option` 点击，或按 `I` 即可重新取色。
- **双击即复制**：选区与标注完成后，直接**双击选区内部**（或按 `Enter` / `⌘C`），自动将 Retina 144 DPI PNG 与 TIFF 写入系统剪贴板，在聊天软件、文档或编辑器里直接 `⌘V` 粘贴。
- **桌面贴图（`F3`）**：
  - 截图界面按 `F3` 直接将选区固定在屏幕原位；任意场景按 `F3` 可将剪贴板中的图片、文本或 `#HEX` 颜色贴为置顶悬浮窗。
  - 采用原生 WindowServer 拖拽与 GPU `CALayer` 渲染，在高刷屏上拖动大图依然流畅跟手。
  - 支持滚轮缩放、`⇧`/`⌘`+滚轮调透明度、`1`/`2` 旋转、`3`/`4` 翻转、`0` 重置、右键穿透模式与「二次标注 / 空白抹除」。
- **常用标注工具**：马赛克 / 高斯模糊（`M`）、矩形（`R`）、椭圆（`O`）、箭头（`A`）、画笔 / 荧光笔（`P`）、文字（`T`）、撤销 / 重做（`⌘Z` / `⌘⇧Z`）、保存 PNG（`⌘S`）。
- **开机自动启动**：菜单栏下拉菜单或「偏好设置」中一键开关，基于 macOS 原生 `SMAppService`。
- **低内存占用**：最近截图采用有界磁盘 PNG 缓存（`~/Library/Caches/com.fengli.bnpaste/history/`，最多 8 条且不超过 15 MB，退出时自动清理），不在内存中常驻历史位图；关闭截图浮层或贴图窗口后立即释放图像内存。

## 下载与安装

### 方式一：直接下载 DMG（推荐）

1. 前往 [Releases](https://github.com/x2c3z4/BNPaste/releases/latest) 页面下载最新的 `BNPaste.dmg`。
2. 双击打开 DMG，将 `BNPaste.app` 拖入 `Applications`（应用程序）目录。
3. 启动 `BNPaste`，首次使用请按提示前往 **系统设置 -> 隐私与安全性 -> 录屏与系统录音** 允许 `BNPaste`。

### 首次打开提示说明

由于本项目为个人开源软件，暂未购买 Apple 商业公证（Notarization），从网络下载的 DMG 首次打开时 macOS 可能会拦截并提示「无法验证开发者」或「已损坏」。可通过以下任一方式放行：

- **终端一键清除隔离属性（推荐）**：
  ```bash
  xattr -cr /Applications/BNPaste.app
  ```
- **系统设置放行**：在 **系统设置 -> 隐私与安全性** 底部找到 `BNPaste` 拦截提示，点击「仍要打开」。

### 使用小贴士

- **快捷键冲突**：如果同时运行 Snipaste 等截图软件，可能会占用 `F1` / `F3`，可在菜单栏 `BNPaste -> 偏好设置` 中自定义快捷键。
- **MacBook 功能键**：若默认 `F1` / `F3` 为亮度或调度中心，可按 `Fn + F1` / `Fn + F3`，或在 **系统设置 -> 键盘 -> 键盘快捷键 -> 功能键** 中开启「将 F1、F2 等键用作标准功能键」。
- **权限升级异常**：若覆盖安装新版本后系统仍提示需要录屏权限，请在 **录屏与系统录音** 列表中选中旧的 `BNPaste` 点击 `-` 移除，再重新添加并重启应用。

## 快捷键速查

### 全局快捷键

| 快捷键 | 功能 |
| --- | --- |
| `F1` | 开始截图 |
| `F3` | 将剪贴板内容贴图到桌面（截图界面中直接贴图当前选区） |
| `⇧F3` | 隐藏 / 显示全部桌面贴图 |

### 截图与标注界面

| 快捷键 | 功能 |
| --- | --- |
| `双击选区` / `Enter` / `⌘C` | 完成并复制到剪贴板 |
| `⌘S` | 保存为 PNG |
| `F3` | 将当前选区贴图到桌面 |
| `Esc` | 取消截图 |
| `C` | 复制光标当前像素 `HEX` 色值 |
| `B` | 空白抹除块（智能背景 / 智能渐变 / 纯白 / 纯黑 / 透明） |
| `I` | 吸色替换块（绘制中按住 `⌥` 可随时重新吸色） |
| `V` | 选择 / 移动已有标注 |
| `M` / `R` / `O` / `A` / `P` / `T` | 马赛克 / 矩形 / 椭圆 / 箭头 / 画笔 / 文字 |
| `方向键` / `⇧ + 方向键` | 微调选区位置（`1 px` / `10 px`） |
| `⌘Z` / `⌘⇧Z` | 撤销 / 重做 |
| `Delete` | 删除选中的标注 |

### 桌面贴图窗口

| 操作 / 快捷键 | 功能 |
| --- | --- |
| 左键拖拽 | 移动贴图 |
| 双击贴图 | 复制到剪贴板（可在偏好设置中更改行为） |
| 滚轮 | 缩放贴图大小 |
| `⇧` 或 `⌘` + 滚轮 | 调节贴图透明度 |
| `1` / `2` | 逆时针 / 顺时针旋转 90° |
| `3` / `4` | 水平 / 垂直翻转 |
| `0` | 重置缩放、旋转与透明度 |
| `E` | 二次标注 / 无痕抹除 |
| `⌘C` / `⌘S` | 复制图片 / 保存为 PNG |
| `Esc` / `⌘W` | 关闭当前贴图 |

## 从源码构建与打包

环境要求：macOS 14.0+、Xcode / Swift 6.0+。

```bash
# 运行核心单元测试
swift test --scratch-path /tmp/bnpaste-build

# 编译 Release 版本并打包签名生成 dist/BNPaste.dmg
./scripts/build_dmg.sh
```

> 注：若仓库位于 iCloud 同步目录（例如开启了桌面与文稿同步的 `~/Documents`），建议按上述命令通过 `--scratch-path /tmp/bnpaste-build` 指定构建目录，避免文件扩展属性影响严格签名校验。如需强制使用无证书的本地临时签名打包，可运行 `SIGN_IDENTITY="-" ./scripts/build_dmg.sh`。

## 项目结构

```text
BNPaste/
├── Package.swift                 # SwiftPM 包定义
├── Sources/
│   ├── BNPasteCore/              # 核心算法（像素采样、智能背景/渐变融合、图像合成、历史缓存、几何与元数据）
│   └── BNPaste/                  # AppKit UI（菜单栏、截图浮层、标注工具栏、桌面贴图、偏好设置、开机启动）
├── Tests/
│   └── BNPasteCoreTests/         # 单元测试
├── scripts/
│   ├── generate_icon.swift       # 原生 CoreGraphics 图标生成器
│   └── build_dmg.sh              # Release 构建、图标生成、代码签名与 DMG 打包脚本
└── assets/
    └── AppIcon.png               # 应用图标预览
```

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
