import AppKit
import BNPasteCore
import Foundation

struct CaptureToolState {
    var activeTool: AnnotationTool = .select
    var blankMode: BlankCoverMode = .smartMedian
    var isPickingColor: Bool = false
    var hasPickedColorOnce: Bool = false
    var sampledColor: RGBAColor = .pureWhite
    var sampleRadius: SampleRadius = .exact1x1
    var colorReplaceShape: ColorReplaceShape = .rectangle
    var colorReplaceBrushWidth: CGFloat = 18
    var recentSampledColors = RecentColorHistory(maxCount: 6)
    var mosaicStyle: MosaicStyle = .pixelate
    var mosaicBlockSize: CGFloat = 10
    var annotationColor: RGBAColor = .annotationRed
    var strokeWidth: CGFloat = 3.0
    var shapeFilled: Bool = false
    var brushHighlighter: Bool = false
    var textFontSize: CGFloat = 18
    var canUndo: Bool = false
    var canRedo: Bool = false
}

@MainActor
protocol CaptureToolbarDelegate: AnyObject {
    func toolbarDidSelectTool(_ tool: AnnotationTool)
    func toolbarDidSelectBlankMode(_ mode: BlankCoverMode)
    func toolbarDidToggleColorPicker(_ active: Bool)
    func toolbarDidSelectSampleRadius(_ radius: SampleRadius)
    func toolbarDidSelectColorReplaceShape(_ shape: ColorReplaceShape)
    func toolbarDidSelectColorReplaceBrushWidth(_ width: CGFloat)
    func toolbarDidSelectSampledColor(_ color: RGBAColor)
    func toolbarDidSelectMosaicStyle(_ style: MosaicStyle)
    func toolbarDidSelectMosaicBlockSize(_ size: CGFloat)
    func toolbarDidSelectAnnotationColor(_ color: RGBAColor)
    func toolbarDidSelectStrokeWidth(_ width: CGFloat)
    func toolbarDidSelectTextFontSize(_ fontSize: CGFloat)
    func toolbarDidToggleShapeFilled(_ filled: Bool)
    func toolbarDidToggleBrushHighlighter(_ enabled: Bool)
    func toolbarDidClickUndo()
    func toolbarDidClickRedo()
    func toolbarDidClickSave()
    func toolbarDidClickPin()
    func toolbarDidClickCancel()
    func toolbarDidClickCopyDone()
}

@MainActor
private final class SwatchButton: NSButton {
    let swatchColor: RGBAColor
    var isSelectedSwatch: Bool = false {
        didSet { needsDisplay = true }
    }

    init(color: RGBAColor, size: CGFloat = 18, target: AnyObject?, action: Selector?) {
        self.swatchColor = color
        super.init(frame: CGRect(x: 0, y: 0, width: size, height: size))
        self.target = target
        self.action = action
        isBordered = false
        title = ""
        toolTip = color.hexString
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: size),
            heightAnchor.constraint(equalToConstant: size)
        ])
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let insetRect = bounds.insetBy(dx: 2, dy: 2)
        context.saveGState()
        context.setFillColor(swatchColor.cgColor(in: colorSpace))
        context.fillEllipse(in: insetRect)
        if isSelectedSwatch {
            context.setStrokeColor(NSColor.controlAccentColor.cgColor)
            context.setLineWidth(2.0)
            context.strokeEllipse(in: bounds.insetBy(dx: 1, dy: 1))
        } else {
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.45).cgColor)
            context.setLineWidth(1.0)
            context.strokeEllipse(in: insetRect)
        }
        context.restoreGState()
    }
}

@MainActor
final class CaptureToolbarView: NSView {
    weak var delegate: CaptureToolbarDelegate?
    private(set) var state = CaptureToolState()

    private let containerStack = NSStackView()
    private let primaryBackground = NSVisualEffectView()
    private let primaryStack = NSStackView()
    private let secondaryBackground = NSVisualEffectView()
    private let secondaryStack = NSStackView()

    private var toolButtons: [AnnotationTool: NSButton] = [:]
    private var undoButton: NSButton?
    private var redoButton: NSButton?

    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        appearance = NSAppearance(named: .darkAqua)
        wantsLayer = true
        setupLayout()
        buildPrimaryToolbar()
        rebuildSecondaryToolbar()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func update(state newState: CaptureToolState) {
        self.state = newState
        refreshPrimaryButtonStates()
        rebuildSecondaryToolbar()
        layoutSubtreeIfNeeded()
    }

    var preferredSize: CGSize {
        layoutSubtreeIfNeeded()
        let primaryFit = primaryStack.fittingSize
        let primaryWidth = primaryFit.width + 18
        let primaryHeight: CGFloat = 40

        if secondaryBackground.isHidden {
            return CGSize(width: primaryWidth, height: primaryHeight)
        }
        let secondaryFit = secondaryStack.fittingSize
        let secondaryWidth = secondaryFit.width + 18
        let secondaryHeight: CGFloat = 36
        return CGSize(
            width: max(primaryWidth, secondaryWidth),
            height: primaryHeight + 6 + secondaryHeight
        )
    }

    private func setupLayout() {
        containerStack.orientation = .vertical
        containerStack.alignment = .trailing
        containerStack.spacing = 6
        containerStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(containerStack)

        configureHUDCard(primaryBackground, cornerRadius: 10)
        primaryStack.orientation = .horizontal
        primaryStack.alignment = .centerY
        primaryStack.spacing = 3
        primaryStack.translatesAutoresizingMaskIntoConstraints = false
        primaryBackground.addSubview(primaryStack)

        configureHUDCard(secondaryBackground, cornerRadius: 9)
        secondaryStack.orientation = .horizontal
        secondaryStack.alignment = .centerY
        secondaryStack.spacing = 6
        secondaryStack.translatesAutoresizingMaskIntoConstraints = false
        secondaryBackground.addSubview(secondaryStack)

        containerStack.addArrangedSubview(primaryBackground)
        containerStack.addArrangedSubview(secondaryBackground)

        NSLayoutConstraint.activate([
            containerStack.topAnchor.constraint(equalTo: topAnchor),
            containerStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            containerStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),

            primaryBackground.heightAnchor.constraint(equalToConstant: 40),
            primaryStack.leadingAnchor.constraint(equalTo: primaryBackground.leadingAnchor, constant: 9),
            primaryStack.trailingAnchor.constraint(equalTo: primaryBackground.trailingAnchor, constant: -9),
            primaryStack.centerYAnchor.constraint(equalTo: primaryBackground.centerYAnchor),

            secondaryBackground.heightAnchor.constraint(equalToConstant: 36),
            secondaryStack.leadingAnchor.constraint(equalTo: secondaryBackground.leadingAnchor, constant: 9),
            secondaryStack.trailingAnchor.constraint(equalTo: secondaryBackground.trailingAnchor, constant: -9),
            secondaryStack.centerYAnchor.constraint(equalTo: secondaryBackground.centerYAnchor)
        ])
    }

    private func configureHUDCard(_ effectView: NSVisualEffectView, cornerRadius: CGFloat) {
        effectView.material = .hudWindow
        effectView.blendingMode = .withinWindow
        effectView.state = .active
        effectView.wantsLayer = true
        effectView.layer?.cornerRadius = cornerRadius
        effectView.layer?.masksToBounds = true
        effectView.layer?.backgroundColor = NSColor(white: 0.12, alpha: 0.88).cgColor
        effectView.layer?.borderWidth = 0.75
        effectView.layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        effectView.translatesAutoresizingMaskIntoConstraints = false
    }

    private func buildPrimaryToolbar() {
        addToolButton(tool: .select, symbol: "cursorarrow", title: nil, tooltip: "选择 / 移动 (V)")
        addToolButton(tool: .blankCover, symbol: "eraser.fill", title: "空白", tooltip: "空白抹除 / 自动融合背景 (B)")
        addToolButton(tool: .colorReplace, symbol: "eyedropper.halffull", title: "吸色块", tooltip: "吸取颜色替换区域块 (I)，操作时按住 ⌥ 可随时吸色")
        addToolButton(tool: .mosaic, symbol: "checkerboard.rectangle", title: nil, tooltip: "马赛克 / 模糊 (M)")

        primaryStack.addArrangedSubview(makeDivider())

        addToolButton(tool: .rectangle, symbol: "rectangle", title: nil, tooltip: "矩形 (R)")
        addToolButton(tool: .ellipse, symbol: "circle", title: nil, tooltip: "椭圆 (O)")
        addToolButton(tool: .arrow, symbol: "arrow.up.right", title: nil, tooltip: "箭头 (A)")
        addToolButton(tool: .freehand, symbol: "pencil.tip", title: nil, tooltip: "画笔 / 荧光笔 (P)")
        addToolButton(tool: .text, symbol: "textformat", title: nil, tooltip: "文字 (T)")

        primaryStack.addArrangedSubview(makeDivider())

        let undoBtn = makeActionButton(
            symbol: "arrow.uturn.backward",
            title: nil,
            tooltip: "撤销 (⌘Z)",
            accentColor: nil,
            action: #selector(handleUndo)
        )
        undoButton = undoBtn
        primaryStack.addArrangedSubview(undoBtn)

        let redoBtn = makeActionButton(
            symbol: "arrow.uturn.forward",
            title: nil,
            tooltip: "重做 (⌘⇧Z)",
            accentColor: nil,
            action: #selector(handleRedo)
        )
        redoButton = redoBtn
        primaryStack.addArrangedSubview(redoBtn)

        primaryStack.addArrangedSubview(makeDivider())

        primaryStack.addArrangedSubview(
            makeActionButton(
                symbol: "square.and.arrow.down",
                title: nil,
                tooltip: "保存为 PNG (⌘S)",
                accentColor: nil,
                action: #selector(handleSave)
            )
        )
        primaryStack.addArrangedSubview(
            makeActionButton(
                symbol: "pin.fill",
                title: "贴图",
                tooltip: "贴图到屏幕 (F3)",
                accentColor: NSColor.systemBlue.withAlphaComponent(0.75),
                action: #selector(handlePin)
            )
        )
        primaryStack.addArrangedSubview(
            makeActionButton(
                symbol: "xmark",
                title: nil,
                tooltip: "取消 (Esc)",
                accentColor: nil,
                action: #selector(handleCancel)
            )
        )
        primaryStack.addArrangedSubview(
            makeActionButton(
                symbol: "checkmark",
                title: "复制",
                tooltip: "完成并复制到剪贴板 (Enter 或双击选区)",
                accentColor: NSColor.systemGreen.withAlphaComponent(0.82),
                action: #selector(handleCopyDone)
            )
        )

        refreshPrimaryButtonStates()
    }

    private func addToolButton(tool: AnnotationTool, symbol: String, title: String?, tooltip: String) {
        let button = makeActionButton(
            symbol: symbol,
            title: title,
            tooltip: tooltip,
            accentColor: nil,
            action: #selector(handleToolClick(_:))
        )
        button.tag = AnnotationTool.allCases.firstIndex(of: tool) ?? 0
        toolButtons[tool] = button
        primaryStack.addArrangedSubview(button)
    }

    private func makeActionButton(
        symbol: String,
        title: String?,
        tooltip: String,
        accentColor: NSColor?,
        action: Selector
    ) -> NSButton {
        let button = NSButton(frame: .zero)
        button.target = self
        button.action = action
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.toolTip = tooltip
        button.contentTintColor = NSColor.white.withAlphaComponent(0.92)
        button.translatesAutoresizingMaskIntoConstraints = false

        if let symbolImage = NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip) {
            let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            button.image = symbolImage.withSymbolConfiguration(symbolConfig)
        }

        if let labelText = title {
            button.imagePosition = .imageLeading
            let font = NSFont.systemFont(ofSize: 12, weight: .medium)
            let attributed = NSAttributedString(
                string: " " + labelText,
                attributes: [
                    .font: font,
                    .foregroundColor: NSColor.white.withAlphaComponent(0.95)
                ]
            )
            button.attributedTitle = attributed
            let measuredWidth = ceil(attributed.size().width) + 32
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: max(54, measuredWidth)),
                button.heightAnchor.constraint(equalToConstant: 28)
            ])
        } else {
            button.title = ""
            button.imagePosition = .imageOnly
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 28),
                button.heightAnchor.constraint(equalToConstant: 28)
            ])
        }

        if let accent = accentColor {
            button.layer?.backgroundColor = accent.cgColor
        }
        return button
    }

    private func makePillButton(
        title: String,
        symbol: String? = nil,
        selected: Bool,
        accent: NSColor = NSColor.controlAccentColor,
        tag: Int = 0,
        action: Selector
    ) -> NSButton {
        let button = NSButton(frame: .zero)
        button.target = self
        button.action = action
        button.tag = tag
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.layer?.backgroundColor = selected
            ? accent.cgColor
            : NSColor.white.withAlphaComponent(0.1).cgColor
        button.translatesAutoresizingMaskIntoConstraints = false

        let displayText = symbol != nil ? " " + title : title
        let attributed = NSAttributedString(
            string: displayText,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: selected ? .semibold : .regular),
                .foregroundColor: NSColor.white.withAlphaComponent(selected ? 1.0 : 0.88)
            ]
        )
        button.attributedTitle = attributed
        if let symbolName = symbol,
           let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title) {
            button.image = image.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
            button.imagePosition = .imageLeading
            button.contentTintColor = .white
        }

        let measuredWidth = ceil(attributed.size().width) + (symbol != nil ? 30 : 16)
        NSLayoutConstraint.activate([
            button.heightAnchor.constraint(equalToConstant: 24),
            button.widthAnchor.constraint(equalToConstant: max(30, measuredWidth))
        ])
        return button
    }

    private func makeDivider() -> NSView {
        let divider = NSView()
        divider.wantsLayer = true
        divider.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.18).cgColor
        divider.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 18)
        ])
        return divider
    }

    private func makeHintLabel(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        field.textColor = NSColor.white.withAlphaComponent(0.68)
        return field
    }

    private func refreshPrimaryButtonStates() {
        for (tool, button) in toolButtons {
            let active = tool == state.activeTool
            if active {
                button.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
                button.contentTintColor = .white
            } else if tool == .blankCover || tool == .colorReplace {
                button.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
                button.contentTintColor = NSColor.white.withAlphaComponent(0.95)
            } else {
                button.layer?.backgroundColor = NSColor.clear.cgColor
                button.contentTintColor = NSColor.white.withAlphaComponent(0.85)
            }
        }
        undoButton?.isEnabled = state.canUndo
        undoButton?.alphaValue = state.canUndo ? 1.0 : 0.38
        redoButton?.isEnabled = state.canRedo
        redoButton?.alphaValue = state.canRedo ? 1.0 : 0.38
    }

    private func rebuildSecondaryToolbar() {
        for subview in secondaryStack.arrangedSubviews {
            secondaryStack.removeArrangedSubview(subview)
            subview.removeFromSuperview()
        }

        switch state.activeTool {
        case .select:
            secondaryBackground.isHidden = true
            return

        case .blankCover:
            secondaryBackground.isHidden = false
            for (index, mode) in BlankCoverMode.allCases.enumerated() {
                let button = makePillButton(
                    title: mode.displayTitle,
                    selected: state.blankMode == mode,
                    tag: index,
                    action: #selector(handleBlankModeClick(_:))
                )
                secondaryStack.addArrangedSubview(button)
            }
            secondaryStack.addArrangedSubview(makeDivider())
            let hint: String
            switch state.blankMode {
            case .smartMedian:
                hint = "自动取四周主色无缝覆盖"
            case .smartGradient:
                hint = "自动融合边缘渐变背景"
            case .pureWhite:
                hint = "填充纯白 #FFFFFF"
            case .pureBlack:
                hint = "填充纯黑 #000000"
            case .transparent:
                hint = "抠空为透明 PNG 区域"
            }
            secondaryStack.addArrangedSubview(makeHintLabel(hint))

        case .colorReplace:
            secondaryBackground.isHidden = false
            let pickerBtn = makePillButton(
                title: state.isPickingColor ? "点击画面吸色..." : "吸管取色",
                symbol: "eyedropper",
                selected: state.isPickingColor,
                accent: NSColor.systemOrange,
                action: #selector(handleTogglePicker)
            )
            secondaryStack.addArrangedSubview(pickerBtn)

            let currentSwatch = SwatchButton(color: state.sampledColor, size: 20, target: nil, action: nil)
            currentSwatch.isSelectedSwatch = true
            secondaryStack.addArrangedSubview(currentSwatch)

            let hexLabel = NSTextField(labelWithString: state.sampledColor.hexString)
            hexLabel.font = NSFont.monospacedSystemFont(ofSize: 11.5, weight: .semibold)
            hexLabel.textColor = NSColor.white.withAlphaComponent(0.92)
            secondaryStack.addArrangedSubview(hexLabel)

            secondaryStack.addArrangedSubview(makeDivider())

            for (index, radius) in SampleRadius.allCases.enumerated() {
                let radiusBtn = makePillButton(
                    title: radius.displayTitle,
                    selected: state.sampleRadius == radius,
                    tag: index,
                    action: #selector(handleSampleRadiusClick(_:))
                )
                secondaryStack.addArrangedSubview(radiusBtn)
            }

            secondaryStack.addArrangedSubview(makeDivider())

            for (index, shape) in ColorReplaceShape.allCases.enumerated() {
                let shapeBtn = makePillButton(
                    title: shape.displayTitle,
                    selected: state.colorReplaceShape == shape,
                    tag: index,
                    action: #selector(handleColorReplaceShapeClick(_:))
                )
                secondaryStack.addArrangedSubview(shapeBtn)
            }

            if state.colorReplaceShape == .brush {
                let widths: [(String, Int)] = [("细", 10), ("中", 18), ("粗", 30)]
                for (label, widthInt) in widths {
                    let widthBtn = makePillButton(
                        title: label,
                        selected: Int(state.colorReplaceBrushWidth.rounded()) == widthInt,
                        tag: widthInt,
                        action: #selector(handleColorReplaceBrushWidthClick(_:))
                    )
                    secondaryStack.addArrangedSubview(widthBtn)
                }
            }

            if !state.recentSampledColors.colors.isEmpty {
                secondaryStack.addArrangedSubview(makeDivider())
                for (index, recentColor) in state.recentSampledColors.colors.enumerated() {
                    let chip = SwatchButton(
                        color: recentColor,
                        size: 18,
                        target: self,
                        action: #selector(handleRecentSampledColorClick(_:))
                    )
                    chip.tag = index
                    chip.isSelectedSwatch = recentColor == state.sampledColor
                    secondaryStack.addArrangedSubview(chip)
                }
            }

        case .mosaic:
            secondaryBackground.isHidden = false
            for (index, style) in MosaicStyle.allCases.enumerated() {
                secondaryStack.addArrangedSubview(
                    makePillButton(
                        title: style.displayTitle,
                        selected: state.mosaicStyle == style,
                        tag: index,
                        action: #selector(handleMosaicStyleClick(_:))
                    )
                )
            }
            secondaryStack.addArrangedSubview(makeDivider())
            for (label, sizeValue) in [("细", 6), ("中", 10), ("粗", 16)] {
                secondaryStack.addArrangedSubview(
                    makePillButton(
                        title: label,
                        selected: Int(state.mosaicBlockSize.rounded()) == sizeValue,
                        tag: sizeValue,
                        action: #selector(handleMosaicBlockSizeClick(_:))
                    )
                )
            }

        case .rectangle, .ellipse, .arrow, .freehand:
            secondaryBackground.isHidden = false
            let strokeOptions: [(String, Int)] = [("细", 2), ("中", 4), ("粗", 7)]
            for (label, widthValue) in strokeOptions {
                secondaryStack.addArrangedSubview(
                    makePillButton(
                        title: label,
                        selected: Int(state.strokeWidth.rounded()) == widthValue
                            || (widthValue == 4 && state.strokeWidth >= 3 && state.strokeWidth <= 4),
                        tag: widthValue,
                        action: #selector(handleStrokeWidthClick(_:))
                    )
                )
            }
            if state.activeTool == .rectangle || state.activeTool == .ellipse {
                secondaryStack.addArrangedSubview(
                    makePillButton(
                        title: "实心填充",
                        selected: state.shapeFilled,
                        action: #selector(handleToggleShapeFilled)
                    )
                )
            }
            if state.activeTool == .freehand {
                secondaryStack.addArrangedSubview(
                    makePillButton(
                        title: "荧光笔",
                        selected: state.brushHighlighter,
                        action: #selector(handleToggleHighlighter)
                    )
                )
            }
            secondaryStack.addArrangedSubview(makeDivider())
            addAnnotationColorSwatches()

        case .text:
            secondaryBackground.isHidden = false
            for (label, fontSizeValue) in [("小", 14), ("中", 18), ("大", 24), ("特大", 32)] {
                secondaryStack.addArrangedSubview(
                    makePillButton(
                        title: label,
                        selected: Int(state.textFontSize.rounded()) == fontSizeValue,
                        tag: fontSizeValue,
                        action: #selector(handleTextFontSizeClick(_:))
                    )
                )
            }
            secondaryStack.addArrangedSubview(makeDivider())
            addAnnotationColorSwatches()
        }
    }

    private func addAnnotationColorSwatches() {
        for (index, paletteColor) in RGBAColor.defaultAnnotationPalette.enumerated() {
            let swatch = SwatchButton(
                color: paletteColor,
                size: 18,
                target: self,
                action: #selector(handleAnnotationColorClick(_:))
            )
            swatch.tag = index
            swatch.isSelectedSwatch = paletteColor == state.annotationColor
            secondaryStack.addArrangedSubview(swatch)
        }
    }

    @objc private func handleToolClick(_ sender: NSButton) {
        let tools = AnnotationTool.allCases
        guard sender.tag >= 0 && sender.tag < tools.count else { return }
        delegate?.toolbarDidSelectTool(tools[sender.tag])
    }

    @objc private func handleBlankModeClick(_ sender: NSButton) {
        let modes = BlankCoverMode.allCases
        guard sender.tag >= 0 && sender.tag < modes.count else { return }
        delegate?.toolbarDidSelectBlankMode(modes[sender.tag])
    }

    @objc private func handleTogglePicker() {
        delegate?.toolbarDidToggleColorPicker(!state.isPickingColor)
    }

    @objc private func handleSampleRadiusClick(_ sender: NSButton) {
        let radii = SampleRadius.allCases
        guard sender.tag >= 0 && sender.tag < radii.count else { return }
        delegate?.toolbarDidSelectSampleRadius(radii[sender.tag])
    }

    @objc private func handleColorReplaceShapeClick(_ sender: NSButton) {
        let shapes = ColorReplaceShape.allCases
        guard sender.tag >= 0 && sender.tag < shapes.count else { return }
        delegate?.toolbarDidSelectColorReplaceShape(shapes[sender.tag])
    }

    @objc private func handleColorReplaceBrushWidthClick(_ sender: NSButton) {
        delegate?.toolbarDidSelectColorReplaceBrushWidth(CGFloat(sender.tag))
    }

    @objc private func handleRecentSampledColorClick(_ sender: NSButton) {
        let colors = state.recentSampledColors.colors
        guard sender.tag >= 0 && sender.tag < colors.count else { return }
        delegate?.toolbarDidSelectSampledColor(colors[sender.tag])
    }

    @objc private func handleMosaicStyleClick(_ sender: NSButton) {
        let styles = MosaicStyle.allCases
        guard sender.tag >= 0 && sender.tag < styles.count else { return }
        delegate?.toolbarDidSelectMosaicStyle(styles[sender.tag])
    }

    @objc private func handleMosaicBlockSizeClick(_ sender: NSButton) {
        delegate?.toolbarDidSelectMosaicBlockSize(CGFloat(sender.tag))
    }

    @objc private func handleStrokeWidthClick(_ sender: NSButton) {
        delegate?.toolbarDidSelectStrokeWidth(CGFloat(sender.tag))
    }

    @objc private func handleTextFontSizeClick(_ sender: NSButton) {
        delegate?.toolbarDidSelectTextFontSize(CGFloat(sender.tag))
    }

    @objc private func handleToggleShapeFilled() {
        delegate?.toolbarDidToggleShapeFilled(!state.shapeFilled)
    }

    @objc private func handleToggleHighlighter() {
        delegate?.toolbarDidToggleBrushHighlighter(!state.brushHighlighter)
    }

    @objc private func handleAnnotationColorClick(_ sender: NSButton) {
        let palette = RGBAColor.defaultAnnotationPalette
        guard sender.tag >= 0 && sender.tag < palette.count else { return }
        delegate?.toolbarDidSelectAnnotationColor(palette[sender.tag])
    }

    @objc private func handleUndo() {
        delegate?.toolbarDidClickUndo()
    }

    @objc private func handleRedo() {
        delegate?.toolbarDidClickRedo()
    }

    @objc private func handleSave() {
        delegate?.toolbarDidClickSave()
    }

    @objc private func handlePin() {
        delegate?.toolbarDidClickPin()
    }

    @objc private func handleCancel() {
        delegate?.toolbarDidClickCancel()
    }

    @objc private func handleCopyDone() {
        delegate?.toolbarDidClickCopyDone()
    }
}
