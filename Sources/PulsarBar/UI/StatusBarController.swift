// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import AppKit
import SwiftUI

enum IconLoader {
    @MainActor private static var cache: [String: NSImage] = [:]

    /// Compensates for built-in viewBox margins and hollow stroke weight so icons match optically.
    static func opticalScale(for name: String) -> CGFloat {
        switch name.lowercased().replacingOccurrences(of: ".svg", with: "") {
        case "codex", "openai": return 1.08
        case "claude", "gemini": return 1.06
        default: return 1.0
        }
    }

    @MainActor
    static func menuBarIcon(named name: String, height: CGFloat = 15) -> NSImage {
        let scaledHeight = (height * opticalScale(for: name)).rounded(.toNearestOrAwayFromZero)
        let key = "\(name)@\(Int(scaledHeight))"
        if let cached = cache[key] {
            return cached
        }

        if let svgImage = loadSVG(named: name) {
            let aspect = svgImage.size.height > 0 ? svgImage.size.width / svgImage.size.height : 1.0
            let targetSize = NSSize(width: (scaledHeight * aspect).rounded(), height: scaledHeight)
            let resized = NSImage(size: targetSize, flipped: false) { rect in
                svgImage.draw(in: rect)
                return true
            }
            resized.isTemplate = true
            cache[key] = resized
            return resized
        }

        let symbolName: String
        switch name {
        case "vpn": symbolName = "network"
        case "server": symbolName = "server.rack"
        case "mac", "local": symbolName = "laptopcomputer"
        case "merged": symbolName = "gauge.with.dots.needle.67percent"
        default: symbolName = "sparkles"
        }

        let cfg = NSImage.SymbolConfiguration(pointSize: height - 1, weight: .medium)
        let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: name)?
            .withSymbolConfiguration(cfg) ?? NSImage(size: NSSize(width: height, height: height))
        img.isTemplate = true
        cache[key] = img
        return img
    }

    private static func loadSVG(named name: String) -> NSImage? {
        let clean = name.lowercased().replacingOccurrences(of: ".svg", with: "")
        var candidates: [URL] = []
        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("Icons/\(clean).svg"))
        }
        candidates.append(
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Resources/Icons/\(clean).svg")
        )
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            if let img = NSImage(contentsOf: url) {
                return img
            }
        }
        return nil
    }
}

@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let store: AppStore
    private let onOpenSettings: () -> Void
    private var statusItems: [String: NSStatusItem] = [:]
    private var itemOrder: [String] = []
    private let usagePopover = NSPopover()
    private let systemPopover = NSPopover()
    private var eventMonitor: Any?
    private var appearanceObservation: NSKeyValueObservation?

    init(store: AppStore, onOpenSettings: @escaping () -> Void) {
        self.store = store
        self.onOpenSettings = onOpenSettings
        super.init()
        configurePopovers()
        observeAppearanceChanges()
        store.onRenderNeeded = { [weak self] in
            self?.render()
        }
        store.onSystemRenderNeeded = { [weak self] in
            self?.renderSystemItemOnly()
        }
        render()
    }

    private func observeAppearanceChanges() {
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.render()
            }
        }
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleThemeChanged),
            name: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil
        )
    }

    @objc private func handleThemeChanged() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.render()
        }
    }

    private func configurePopovers() {
        usagePopover.behavior = .transient
        usagePopover.animates = true
        usagePopover.delegate = self
        let usageHosting = NSHostingController(
            rootView: PopoverView(store: store, onOpenSettings: { [weak self] in
                self?.closeAllPopovers()
                self?.onOpenSettings()
            })
        )
        usageHosting.sizingOptions = [.preferredContentSize]
        usagePopover.contentViewController = usageHosting

        systemPopover.behavior = .transient
        systemPopover.animates = true
        systemPopover.delegate = self
        let systemHosting = NSHostingController(
            rootView: SystemPopoverView(store: store, onOpenSettings: { [weak self] in
                self?.closeAllPopovers()
                self?.onOpenSettings()
            })
        )
        systemHosting.sizingOptions = [.preferredContentSize]
        systemPopover.contentViewController = systemHosting
    }

    /// Fast path for 1-2s local telemetry ticks: only repaints the system status item image & tooltip.
    func renderSystemItemOnly() {
        guard let item = statusItems["system"], let button = item.button else {
            return
        }
        let cfg = store.config
        let image = CompactMenuBarRenderer.renderLocalSystem(
            style: cfg.localSystem.menuBarStyle,
            snapshot: store.localSystemSnapshot,
            config: cfg,
            appearance: button.effectiveAppearance
        )
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleNone
        button.attributedTitle = NSAttributedString(string: "")
        button.image = image
        let targetLength = ceil(image.size.width)
        if abs(item.length - targetLength) > 0.5 {
            item.length = targetLength
        }
        button.toolTip = buildSystemTooltip()
    }

    func render() {
        let cfg = store.config
        let desiredSpecs = buildDesiredSpecs(config: cfg)
        let desiredKeys = desiredSpecs.map(\.key)

        // Remove status items no longer needed
        let desiredSet = Set(desiredKeys)
        for key in Array(statusItems.keys) where !desiredSet.contains(key) {
            if let item = statusItems.removeValue(forKey: key) {
                NSStatusBar.system.removeStatusItem(item)
            }
        }

        // Create missing items (reverse order when creating simultaneously so visual left-to-right matches config)
        let needsRebuild = desiredKeys != itemOrder && Set(desiredKeys) != Set(itemOrder)
        if needsRebuild {
            for key in itemOrder {
                if let item = statusItems.removeValue(forKey: key) {
                    NSStatusBar.system.removeStatusItem(item)
                }
            }
        }

        for spec in desiredSpecs.reversed() {
            let item: NSStatusItem
            if let existing = statusItems[spec.key] {
                item = existing
            } else {
                item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.autosaveName = "dev.pulsarbar.\(spec.key)"
                if let button = item.button {
                    button.target = self
                    button.action = #selector(handleStatusButtonClick(_:))
                    button.sendAction(on: [.leftMouseUp, .rightMouseUp])
                    button.imagePosition = .imageLeading
                }
                statusItems[spec.key] = item
            }

            if let button = item.button {
                if spec.isSystemItem {
                    let image = CompactMenuBarRenderer.renderLocalSystem(
                        style: cfg.localSystem.menuBarStyle,
                        snapshot: store.localSystemSnapshot,
                        config: cfg,
                        appearance: button.effectiveAppearance
                    )
                    button.imagePosition = .imageOnly
                    button.imageScaling = .scaleNone
                    button.attributedTitle = NSAttributedString(string: "")
                    button.image = image
                    item.length = ceil(image.size.width)
                    button.toolTip = spec.tooltip
                } else if spec.useCompactRenderer {
                    let image = CompactMenuBarRenderer.render(
                        style: cfg.compactStyle,
                        config: cfg,
                        providers: store.providerSnapshots,
                        vpn: store.vpnStatus,
                        servers: store.serverSnapshots,
                        appearance: button.effectiveAppearance
                    )
                    button.imagePosition = .imageOnly
                    button.imageScaling = .scaleNone
                    button.attributedTitle = NSAttributedString(string: "")
                    button.image = image
                    item.length = ceil(image.size.width)
                    button.toolTip = spec.tooltip
                } else {
                    item.length = NSStatusItem.variableLength
                    button.imagePosition = .imageLeading
                    let iconHeight = CGFloat(max(13, min(17, cfg.fontSize + 3)))
                    button.image = IconLoader.menuBarIcon(named: spec.iconName, height: iconHeight)
                    button.attributedTitle = makeAttributedTitle(text: spec.title, config: cfg, accentColor: spec.tintColor)
                    button.toolTip = spec.tooltip
                }
            }
        }

        itemOrder = desiredKeys
    }

    private struct ItemSpec {
        let key: String
        let iconName: String
        let title: String
        let tooltip: String
        let tintColor: NSColor?
        let useCompactRenderer: Bool
        let isSystemItem: Bool
    }

    private func buildDesiredSpecs(config: PulsarBarConfig) -> [ItemSpec] {
        var specs: [ItemSpec] = []

        if config.displayMode == .merged {
            let useGraphic = config.compactStyle != .customTemplate
            let text = useGraphic ? "" : TemplateEngine.renderMerged(
                config: config,
                providers: store.providerSnapshots,
                vpn: store.vpnStatus,
                servers: store.serverSnapshots,
                now: store.now
            )
            let tooltipLines = config.providers
                .filter { $0.enabled && $0.showInMenuBar }
                .map { p in
                    let rendered = TemplateEngine.renderProvider(
                        template: p.format,
                        snapshot: store.providerSnapshots[p.id],
                        showUsed: config.showUsedPercent,
                        now: store.now
                    )
                    return "\(p.name): \(rendered)"
                }
            let tooltip = tooltipLines.isEmpty
                ? L10n.text("PulsarBar 用量总览（点击展开）", "PulsarBar Usage Overview (Click to open)")
                : tooltipLines.joined(separator: "\n")
            specs.append(
                ItemSpec(
                    key: "merged",
                    iconName: "merged",
                    title: text,
                    tooltip: tooltip,
                    tintColor: nil,
                    useCompactRenderer: useGraphic,
                    isSystemItem: false
                )
            )
        } else {
            for provider in config.providers where provider.enabled && provider.showInMenuBar {
                let snap = store.providerSnapshots[provider.id]
                let title = TemplateEngine.renderProvider(
                    template: provider.format,
                    snapshot: snap,
                    showUsed: config.showUsedPercent,
                    now: store.now
                )
                let tint = severityColor(for: snap, config: config)
                let tooltip = L10n.text("\(provider.name)：\(title)", "\(provider.name): \(title)")
                specs.append(
                    ItemSpec(
                        key: "provider.\(provider.id)",
                        iconName: provider.icon,
                        title: title,
                        tooltip: tooltip,
                        tintColor: tint,
                        useCompactRenderer: false,
                        isSystemItem: false
                    )
                )
            }

            if config.vpn.enabled && config.vpn.showInMenuBar {
                let vpn = store.vpnStatus
                let title = TemplateEngine.renderVPN(template: config.vpn.format, status: vpn)
                let tint: NSColor? = (vpn?.isConnected == true && vpn?.isHealthy == false) ? .systemOrange : nil
                let tooltip = vpn?.isConnected == true
                    ? L10n.text("Mihomo VPN：\(vpn?.selectedNode ?? "--")", "Mihomo VPN: \(vpn?.selectedNode ?? "--")")
                    : L10n.text("Mihomo VPN：未连接", "Mihomo VPN: Disconnected")
                specs.append(
                    ItemSpec(
                        key: "vpn",
                        iconName: "vpn",
                        title: title,
                        tooltip: tooltip,
                        tintColor: tint,
                        useCompactRenderer: false,
                        isSystemItem: false
                    )
                )
            }

            if !config.usesSeparateSystemMenuBar {
                for server in config.servers where server.enabled && server.showInMenuBar {
                    let snap = store.serverSnapshots[server.id]
                    let title = TemplateEngine.renderServer(template: server.format, status: snap, name: server.name)
                    let tint: NSColor? = (snap?.isOnline == false) ? .secondaryLabelColor : nil
                    specs.append(
                        ItemSpec(
                            key: "server.\(server.id)",
                            iconName: "server",
                            title: title,
                            tooltip: L10n.text("\(server.name)：\(title)", "\(server.name): \(title)"),
                            tintColor: tint,
                            useCompactRenderer: false,
                            isSystemItem: false
                        )
                    )
                }
            }
        }

        if config.usesSeparateSystemMenuBar && config.localSystem.showInMenuBar {
            specs.append(
                ItemSpec(
                    key: "system",
                    iconName: "mac",
                    title: "",
                    tooltip: buildSystemTooltip(),
                    tintColor: nil,
                    useCompactRenderer: false,
                    isSystemItem: true
                )
            )
        }

        if specs.isEmpty {
            specs.append(
                ItemSpec(
                    key: "fallback",
                    iconName: "merged",
                    title: "",
                    tooltip: L10n.text("PulsarBar（点击打开面板）", "PulsarBar (Click to open)"),
                    tintColor: nil,
                    useCompactRenderer: false,
                    isSystemItem: false
                )
            )
        }

        return specs
    }

    private func buildSystemTooltip() -> String {
        var lines: [String] = []
        if let snap = store.localSystemSnapshot {
            lines.append(L10n.text(
                "Mac (\(snap.chipName) · \(snap.cores) 核)",
                "Mac (\(snap.chipName) · \(snap.cores) Cores)"
            ))
            lines.append(L10n.text(
                "CPU \(snap.cpuIntPercent)% · 内存 \(snap.memUsedGBText)/\(snap.memTotalGBText)G (\(snap.memPercent)%) · Swap \(snap.swapUsedGBText)",
                "CPU \(snap.cpuIntPercent)% · Mem \(snap.memUsedGBText)/\(snap.memTotalGBText)G (\(snap.memPercent)%) · Swap \(snap.swapUsedGBText)"
            ))
            lines.append(L10n.text(
                "网速 ↓ \(ByteRateFormatter.popoverFull(snap.netDownBytesPerSec))  ↑ \(ByteRateFormatter.popoverFull(snap.netUpBytesPerSec))",
                "Net ↓ \(ByteRateFormatter.popoverFull(snap.netDownBytesPerSec))  ↑ \(ByteRateFormatter.popoverFull(snap.netUpBytesPerSec))"
            ))
            let diskExtra = snap.diskAvail.map { L10n.text("（余 \($0)）", " (\($0) free)") } ?? ""
            lines.append(L10n.text(
                "磁盘 R \(ByteRateFormatter.popoverFull(snap.diskReadBytesPerSec))  W \(ByteRateFormatter.popoverFull(snap.diskWriteBytesPerSec))\(diskExtra)",
                "Disk R \(ByteRateFormatter.popoverFull(snap.diskReadBytesPerSec))  W \(ByteRateFormatter.popoverFull(snap.diskWriteBytesPerSec))\(diskExtra)"
            ))
        } else {
            lines.append(L10n.text("本机与服务器监控（点击展开）", "Local Mac & Server Monitor (Click to open)"))
        }
        for srv in store.config.servers where srv.enabled {
            if let snap = store.serverSnapshots[srv.id], snap.isOnline {
                let cpu = snap.cpuLoadPercent.map { "\($0)%" } ?? "--"
                let mem = snap.memPercent.map { "\($0)%" } ?? "--"
                lines.append(L10n.text(
                    "\(srv.name)：CPU \(cpu) · 内存 \(mem)",
                    "\(srv.name): CPU \(cpu) · Mem \(mem)"
                ))
            } else {
                lines.append(L10n.text(
                    "\(srv.name)：离线或连接中",
                    "\(srv.name): Offline or connecting"
                ))
            }
        }
        return lines.joined(separator: "\n")
    }

    private func severityColor(for snapshot: ProviderUsageSnapshot?, config: PulsarBarConfig) -> NSColor? {
        guard let rem = snapshot?.minimumRemainingPercent() else { return nil }
        if Int(rem.rounded()) <= config.criticalQuotaThreshold {
            return .systemRed
        }
        if Int(rem.rounded()) <= config.lowQuotaThreshold {
            return .systemOrange
        }
        return nil
    }

    private func makeAttributedTitle(text: String, config: PulsarBarConfig, accentColor: NSColor?) -> NSAttributedString {
        guard !text.isEmpty else { return NSAttributedString(string: "") }
        let size = CGFloat(config.fontSize)
        let font: NSFont = config.monospacedDigits
            ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
            : NSFont.systemFont(ofSize: size, weight: .medium)
        var attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .baselineOffset: 0,
        ]
        if let accentColor {
            attrs[.foregroundColor] = accentColor
        }
        // Thin leading space between monochrome icon and text
        return NSAttributedString(string: " \(text)", attributes: attrs)
    }

    // MARK: - Actions

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        let isSystem = (statusItems["system"]?.button === sender)
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            if isSystem {
                showSystemContextMenu(from: sender)
            } else {
                showContextMenu(from: sender)
            }
            return
        }

        if isSystem {
            if systemPopover.isShown {
                closeSystemPopover()
            } else {
                showSystemPopover(relativeTo: sender)
            }
        } else {
            if usagePopover.isShown {
                closeUsagePopover()
            } else {
                showUsagePopover(relativeTo: sender)
            }
        }
    }

    private func showUsagePopover(relativeTo button: NSStatusBarButton) {
        if systemPopover.isShown {
            closeSystemPopover()
        }
        store.now = Date()
        usagePopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        startOutsideClickMonitor()
        store.setUsagePopoverVisible(true)
    }

    private func showSystemPopover(relativeTo button: NSStatusBarButton) {
        if usagePopover.isShown {
            closeUsagePopover()
        }
        store.now = Date()
        systemPopover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        startOutsideClickMonitor()
        store.setSystemPopoverVisible(true)
    }

    func closeUsagePopover() {
        usagePopover.performClose(nil)
        if !systemPopover.isShown {
            stopOutsideClickMonitor()
        }
    }

    func closeSystemPopover() {
        systemPopover.performClose(nil)
        if !usagePopover.isShown {
            stopOutsideClickMonitor()
        }
    }

    func closeAllPopovers() {
        if usagePopover.isShown { usagePopover.performClose(nil) }
        if systemPopover.isShown { systemPopover.performClose(nil) }
        stopOutsideClickMonitor()
    }

    func popoverDidClose(_ notification: Notification) {
        if let closed = notification.object as? NSPopover {
            if closed === usagePopover {
                store.setUsagePopoverVisible(false)
            } else if closed === systemPopover {
                store.setSystemPopoverVisible(false)
            }
        } else {
            store.setUsagePopoverVisible(false)
            store.setSystemPopoverVisible(false)
        }
        if !usagePopover.isShown && !systemPopover.isShown {
            stopOutsideClickMonitor()
        }
    }

    private func startOutsideClickMonitor() {
        stopOutsideClickMonitor()
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.usagePopover.isShown || self.systemPopover.isShown {
                    self.closeAllPopovers()
                }
            }
        }
    }

    private func stopOutsideClickMonitor() {
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
            eventMonitor = nil
        }
    }

    private func showSystemContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        let refreshItem = NSMenuItem(title: L10n.text("刷新本机与服务器", "Refresh Mac & Servers"), action: #selector(menuRefreshSystem), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let styleMenu = NSMenu()
        for style in SystemMenuBarStyle.allCases {
            let item = NSMenuItem(title: style.displayName, action: #selector(menuSelectSystemStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            item.state = (store.config.localSystem.menuBarStyle == style) ? .on : .off
            styleMenu.addItem(item)
        }
        let styleRoot = NSMenuItem(title: L10n.text("系统栏显示形态", "System Bar Style"), action: nil, keyEquivalent: "")
        styleRoot.submenu = styleMenu
        menu.addItem(styleRoot)

        menu.addItem(.separator())

        let actItem = NSMenuItem(title: L10n.text("打开活动监视器", "Open Activity Monitor"), action: #selector(menuOpenActivityMonitor), keyEquivalent: "")
        actItem.target = self
        menu.addItem(actItem)

        let settingsItem = NSMenuItem(title: L10n.text("偏好设置…", "Preferences…"), action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let configItem = NSMenuItem(title: L10n.text("打开 config.json", "Open config.json"), action: #selector(menuOpenConfig), keyEquivalent: "")
        configItem.target = self
        menu.addItem(configItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: L10n.text("退出 PulsarBar", "Quit PulsarBar"), action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        let refreshItem = NSMenuItem(title: L10n.text("立即刷新全部", "Refresh All"), action: #selector(menuRefreshAll), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let styleMenu = NSMenu()
        for style in CompactStyle.allCases {
            let item = NSMenuItem(title: style.displayName, action: #selector(menuSelectCompactStyle(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = style.rawValue
            item.state = (store.config.displayMode == .merged && store.config.compactStyle == style) ? .on : .off
            styleMenu.addItem(item)
        }
        styleMenu.addItem(.separator())
        let sepItem = NSMenuItem(title: L10n.text("独立图标模式", "Separate Items Mode"), action: #selector(menuSelectSeparateMode), keyEquivalent: "")
        sepItem.target = self
        sepItem.state = store.config.displayMode == .separate ? .on : .off
        styleMenu.addItem(sepItem)

        let styleRoot = NSMenuItem(title: L10n.text("菜单栏样式", "Menu Bar Style"), action: nil, keyEquivalent: "")
        styleRoot.submenu = styleMenu
        menu.addItem(styleRoot)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: L10n.text("偏好设置…", "Preferences…"), action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let configItem = NSMenuItem(title: L10n.text("打开 config.json", "Open config.json"), action: #selector(menuOpenConfig), keyEquivalent: "")
        configItem.target = self
        menu.addItem(configItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: L10n.text("退出 PulsarBar", "Quit PulsarBar"), action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
    }

    @objc private func menuRefreshAll() {
        store.refreshAll()
    }

    @objc private func menuRefreshSystem() {
        store.refreshSystemAll()
    }

    @objc private func menuSelectSystemStyle(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let style = SystemMenuBarStyle(rawValue: raw) {
            store.setSystemMenuBarStyle(style)
        }
    }

    @objc private func menuOpenActivityMonitor() {
        store.openActivityMonitor()
    }

    @objc private func menuSelectCompactStyle(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let style = CompactStyle(rawValue: raw) {
            store.setCompactStyle(style)
        }
    }

    @objc private func menuSelectSeparateMode() {
        store.setSeparateMode()
    }

    @objc private func menuOpenSettings() {
        closeAllPopovers()
        onOpenSettings()
    }

    @objc private func menuOpenConfig() {
        store.openConfigInEditor()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}
