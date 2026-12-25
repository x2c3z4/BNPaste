import AppKit
import BNPasteCore
import Foundation

@MainActor
final class AboutWindowController: NSWindowController {
    private let aboutInfo: AppAboutInfo

    init(aboutInfo: AppAboutInfo) {
        self.aboutInfo = aboutInfo

        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 320, height: 248),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "关于 \(aboutInfo.appName)"
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        buildUI()
    }

    required init?(coder: NSCoder) {
        nil
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        if window?.isVisible != true {
            window?.center()
        }
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildUI() {
        guard let contentView = window?.contentView else { return }

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 24, bottom: 22, right: 24)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])

        let iconView = NSImageView()
        iconView.image = NSApp.applicationIconImage
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: 72),
            iconView.heightAnchor.constraint(equalToConstant: 72)
        ])
        stack.addArrangedSubview(iconView)
        stack.setCustomSpacing(12, after: iconView)

        let titleLabel = NSTextField(labelWithString: aboutInfo.appName)
        titleLabel.font = .systemFont(ofSize: 18, weight: .bold)
        titleLabel.alignment = .center
        stack.addArrangedSubview(titleLabel)
        stack.setCustomSpacing(4, after: titleLabel)

        let versionLabel = NSTextField(labelWithString: aboutInfo.versionDisplayText)
        versionLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        versionLabel.textColor = .secondaryLabelColor
        versionLabel.alignment = .center
        versionLabel.isSelectable = true
        stack.addArrangedSubview(versionLabel)
        stack.setCustomSpacing(14, after: versionLabel)

        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(divider)
        NSLayoutConstraint.activate([
            divider.widthAnchor.constraint(equalToConstant: 240)
        ])
        stack.setCustomSpacing(14, after: divider)

        let summaryLabel = NSTextField(labelWithString: aboutInfo.summary)
        summaryLabel.font = .systemFont(ofSize: 12, weight: .regular)
        summaryLabel.textColor = .secondaryLabelColor
        summaryLabel.alignment = .center
        stack.addArrangedSubview(summaryLabel)
        stack.setCustomSpacing(8, after: summaryLabel)

        let authorLabel = NSTextField(labelWithString: aboutInfo.authorDisplayText)
        authorLabel.font = .systemFont(ofSize: 13, weight: .medium)
        authorLabel.textColor = .labelColor
        authorLabel.alignment = .center
        authorLabel.isSelectable = true
        stack.addArrangedSubview(authorLabel)
    }
}
