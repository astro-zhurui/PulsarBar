// Copyright (c) 2026 Rui Zhu. Licensed under the MIT License.

import AppKit
import Foundation

@MainActor
enum CompactMenuBarRenderer {
    struct Palette {
        let fg: NSColor
        let secondary: NSColor
        let track: NSColor
        let divider: NSColor
        let green: NSColor
        let cyan: NSColor
        let blue: NSColor
        let purple: NSColor
        let orange: NSColor
        let red: NSColor

        static func forAppearance(_ appearance: NSAppearance?) -> Palette {
            let isDark = (appearance?.bestMatch(from: [.darkAqua, .aqua]) ?? .darkAqua) == .darkAqua
            if isDark {
                return Palette(
                    fg: NSColor(white: 1.0, alpha: 0.94),
                    secondary: NSColor(white: 1.0, alpha: 0.56),
                    track: NSColor(white: 1.0, alpha: 0.22),
                    divider: NSColor(white: 1.0, alpha: 0.24),
                    green: NSColor(srgbRed: 0.30, green: 0.87, blue: 0.53, alpha: 1.0),
                    cyan: NSColor(srgbRed: 0.22, green: 0.74, blue: 0.97, alpha: 1.0),
                    blue: NSColor(srgbRed: 0.38, green: 0.68, blue: 1.0, alpha: 1.0),
                    purple: NSColor(srgbRed: 0.75, green: 0.52, blue: 0.99, alpha: 1.0),
                    orange: NSColor(srgbRed: 0.99, green: 0.62, blue: 0.25, alpha: 1.0),
                    red: NSColor(srgbRed: 0.98, green: 0.38, blue: 0.38, alpha: 1.0)
                )
            } else {
                return Palette(
                    fg: NSColor(white: 0.0, alpha: 0.88),
                    secondary: NSColor(white: 0.0, alpha: 0.52),
                    track: NSColor(white: 0.0, alpha: 0.16),
                    divider: NSColor(white: 0.0, alpha: 0.20),
                    green: NSColor(srgbRed: 0.09, green: 0.64, blue: 0.29, alpha: 1.0),
                    cyan: NSColor(srgbRed: 0.01, green: 0.52, blue: 0.78, alpha: 1.0),
                    blue: NSColor(srgbRed: 0.15, green: 0.45, blue: 0.92, alpha: 1.0),
                    purple: NSColor(srgbRed: 0.58, green: 0.20, blue: 0.92, alpha: 1.0),
                    orange: NSColor(srgbRed: 0.88, green: 0.44, blue: 0.05, alpha: 1.0),
                    red: NSColor(srgbRed: 0.86, green: 0.16, blue: 0.16, alpha: 1.0)
                )
            }
        }

        func statusColor(remainingPercent: Double?, config: PulsarBarConfig, defaultColor: NSColor? = nil) -> NSColor {
            guard let rem = remainingPercent else { return secondary }
            let rounded = Int(rem.rounded())
            if rounded <= config.criticalQuotaThreshold { return red }
            if rounded <= config.lowQuotaThreshold { return orange }
            return defaultColor ?? green
        }
    }

    private struct ProviderMetrics {
        let item: ProviderItemConfig
        let primaryWindow: RateWindowSnapshot?
        let secondaryWindow: RateWindowSnapshot?
        let hasError: Bool

        var primaryDisplay: Double? { primaryWindow.map { $0.remainingPercent } }
        var secondaryDisplay: Double? { secondaryWindow.map { $0.remainingPercent } }
    }

    static func render(
        style: CompactStyle,
        config: PulsarBarConfig,
        providers: [String: ProviderUsageSnapshot],
        vpn: VPNStatusSnapshot?,
        servers: [String: ServerStatusSnapshot],
        appearance: NSAppearance?
    ) -> NSImage {
        let palette = Palette.forAppearance(appearance)
        let activeProviders = config.providers
            .filter { $0.enabled && $0.showInMenuBar }
            .map { extractMetrics(item: $0, snapshot: providers[$0.id]) }
        let showVPN = config.vpn.enabled && config.vpn.showInMenuBar
        let activeServers = config.usesSeparateSystemMenuBar
            ? []
            : config.servers.filter { $0.enabled && $0.showInMenuBar }

        switch style {
        case .meterBars:
            return renderMeterBars(
                providers: activeProviders,
                showVPN: showVPN,
                vpn: vpn,
                servers: activeServers,
                serverSnapshots: servers,
                config: config,
                palette: palette
            )
        case .stacked:
            return renderStacked(
                providers: activeProviders,
                showVPN: showVPN,
                vpn: vpn,
                servers: activeServers,
                serverSnapshots: servers,
                config: config,
                palette: palette
            )
        case .rings:
            return renderRings(
                providers: activeProviders,
                showVPN: showVPN,
                vpn: vpn,
                servers: activeServers,
                serverSnapshots: servers,
                config: config,
                palette: palette
            )
        case .inlineCompact, .customTemplate:
            return renderInlineCompact(
                providers: activeProviders,
                showVPN: showVPN,
                vpn: vpn,
                servers: activeServers,
                serverSnapshots: servers,
                config: config,
                palette: palette
            )
        }
    }

    // MARK: - Style ②: 5h Number + Bottom Weekly Meter Bar (Compact PulsarBar Proportions)

    private static func renderMeterBars(
        providers: [ProviderMetrics],
        showVPN: Bool,
        vpn: VPNStatusSnapshot?,
        servers: [ServerItemConfig],
        serverSnapshots: [String: ServerStatusSnapshot],
        config: PulsarBarConfig,
        palette: Palette
    ) -> NSImage {
        let height: CGFloat = 22
        let numFont = makeFont(size: CGFloat(max(9.5, min(11.5, config.fontSize - 1.8))), weight: .semibold, monospaced: config.monospacedDigits)
        let pctFont = makeFont(size: CGFloat(max(7.2, min(9.0, config.fontSize - 4.2))), weight: .semibold, monospaced: false)
        let iconSide: CGFloat = 14.0
        let iconTextGap: CGFloat = 2.5
        let dividerPad: CGFloat = 3.5

        struct Block {
            let iconName: String
            let iconWidth: CGFloat
            let text: NSAttributedString
            let barFraction: Double?
            let barColor: NSColor
            let width: CGFloat
            let colWidth: CGFloat
            let isDotVPN: Bool
            let dotColor: NSColor
        }

        var blocks: [Block] = []

        for p in providers {
            let numColor = textColorFor(remaining: p.primaryWindow?.remainingPercent, config: config, palette: palette)
            let attr = formatCompactPercentAttr(
                p.primaryWindow,
                showUsed: config.showUsedPercent,
                hasError: p.hasError,
                numFont: numFont,
                pctFont: pctFont,
                color: numColor
            )
            let colW = max(ceil(attr.size().width), 21)
            let barWin = p.secondaryWindow ?? p.primaryWindow
            let barFrac = barWin.map { $0.displayPercent(showUsed: config.showUsedPercent) / 100.0 }
            let barCol = palette.statusColor(remainingPercent: barWin?.remainingPercent, config: config)
            let iconW = IconLoader.menuBarIcon(named: p.item.icon, height: iconSide).size.width
            blocks.append(Block(
                iconName: p.item.icon,
                iconWidth: iconW,
                text: attr,
                barFraction: barFrac,
                barColor: barCol,
                width: iconW + iconTextGap + colW,
                colWidth: colW,
                isDotVPN: false,
                dotColor: .clear
            ))
        }

        if showVPN {
            let label = vpn?.isConnected == true ? (vpn?.region?.uppercased() ?? "VPN") : "OFF"
            let col = vpn?.isConnected == true ? (vpn?.isHealthy == true ? palette.green : palette.orange) : palette.secondary
            let attr = NSAttributedString(string: label, attributes: [.font: numFont, .foregroundColor: palette.fg])
            let colW = max(ceil(attr.size().width), 16)
            blocks.append(Block(
                iconName: "vpn",
                iconWidth: 7,
                text: attr,
                barFraction: vpn?.isConnected == true ? 1.0 : 0.0,
                barColor: col,
                width: 7 + 2.5 + colW,
                colWidth: colW,
                isDotVPN: true,
                dotColor: col
            ))
        }

        for srv in servers {
            let snap = serverSnapshots[srv.id]
            let attr: NSAttributedString
            if snap?.isOnline == true {
                attr = makeCompactPercentAttr(
                    number: "\(snap?.memPercent ?? 0)",
                    numFont: numFont,
                    pctFont: pctFont,
                    color: palette.fg
                )
            } else {
                attr = NSAttributedString(string: "OFF", attributes: [.font: numFont, .foregroundColor: palette.secondary])
            }
            let colW = max(ceil(attr.size().width), 21)
            let memFrac = snap?.memPercent.map { Double($0) / 100.0 }
            let barCol: NSColor = (snap?.memPercent ?? 0) >= 85 ? palette.orange : palette.blue
            let iconW = IconLoader.menuBarIcon(named: "server", height: iconSide).size.width
            blocks.append(Block(
                iconName: "server",
                iconWidth: iconW,
                text: attr,
                barFraction: snap?.isOnline == true ? memFrac : nil,
                barColor: barCol,
                width: iconW + iconTextGap + colW,
                colWidth: colW,
                isDotVPN: false,
                dotColor: .clear
            ))
        }

        if blocks.isEmpty {
            return fallbackImage(palette: palette)
        }

        let sidePad: CGFloat = 0
        let dividerSpan = dividerPad * 2 + 1
        let totalWidth = sidePad * 2
            + blocks.reduce(0) { $0 + $1.width }
            + CGFloat(max(0, blocks.count - 1)) * dividerSpan

        let image = NSImage(size: NSSize(width: ceil(totalWidth), height: height), flipped: false) { _ in
            var x = sidePad
            for (idx, b) in blocks.enumerated() {
                if idx > 0 {
                    drawDivider(atX: x + dividerPad, height: height, color: palette.divider)
                    x += dividerSpan
                }

                let textX: CGFloat
                if b.isDotVPN {
                    let dotRect = NSRect(x: x + 0.5, y: (height - 6.5) / 2, width: 6.5, height: 6.5)
                    b.dotColor.setFill()
                    NSBezierPath(ovalIn: dotRect).fill()
                    textX = x + 7 + 2.5
                } else {
                    let tinted = tintedIcon(named: b.iconName, height: iconSide, tint: palette.fg)
                    let iconY = (height - tinted.size.height) / 2
                    tinted.draw(in: NSRect(x: x, y: iconY, width: tinted.size.width, height: tinted.size.height))
                    textX = x + b.iconWidth + iconTextGap
                }

                // Draw primary percentage cleanly in upper band
                let textSize = b.text.size()
                let textOffsetX = textX + (b.colWidth - textSize.width) / 2
                b.text.draw(at: NSPoint(x: textOffsetX, y: 6.7))

                // Draw crisp 2.2pt weekly meter bar directly underneath
                let barRect = NSRect(x: textX, y: 2.8, width: b.colWidth, height: 2.2)
                let radius: CGFloat = 1.1
                palette.track.setFill()
                NSBezierPath(roundedRect: barRect, xRadius: radius, yRadius: radius).fill()

                if let frac = b.barFraction {
                    let clamped = max(0, min(1, frac))
                    if clamped > 0 {
                        let fillW = max(2.2, barRect.width * CGFloat(clamped))
                        let fillRect = NSRect(x: barRect.minX, y: barRect.minY, width: fillW, height: barRect.height)
                        b.barColor.setFill()
                        NSBezierPath(roundedRect: fillRect, xRadius: radius, yRadius: radius).fill()
                    }
                }

                x += b.width
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - Style ①: Two-Row Compact Stack (iStat Menus style)

    private static func renderStacked(
        providers: [ProviderMetrics],
        showVPN: Bool,
        vpn: VPNStatusSnapshot?,
        servers: [ServerItemConfig],
        serverSnapshots: [String: ServerStatusSnapshot],
        config: PulsarBarConfig,
        palette: Palette
    ) -> NSImage {
        let height: CGFloat = 22
        let font = makeFont(size: 9.5, weight: .semibold, monospaced: config.monospacedDigits)
        let iconSide: CGFloat = 9.0
        let gap: CGFloat = 3.5

        struct Row {
            let iconName: String
            let text: NSAttributedString
            let width: CGFloat
        }

        var rows: [Row] = []
        for p in providers.prefix(2) {
            let primaryStr = formatPercentText(p.primaryWindow, showUsed: config.showUsedPercent, hasError: p.hasError)
            let attr = NSMutableAttributedString(
                string: primaryStr,
                attributes: [
                    .font: font,
                    .foregroundColor: textColorFor(remaining: p.primaryWindow?.remainingPercent, config: config, palette: palette),
                ]
            )
            if p.item.id == "antigravity", let sec = p.secondaryWindow {
                let secStr = "\(sec.roundedInt(showUsed: config.showUsedPercent))%"
                attr.append(NSAttributedString(string: " · ", attributes: [.font: font, .foregroundColor: palette.secondary]))
                attr.append(NSAttributedString(
                    string: secStr,
                    attributes: [
                        .font: font,
                        .foregroundColor: textColorFor(remaining: sec.remainingPercent, config: config, palette: palette),
                    ]
                ))
            }
            rows.append(Row(iconName: p.item.icon, text: attr, width: iconSide + gap + ceil(attr.size().width)))
        }

        if rows.count < 2, showVPN {
            let label = vpn?.isConnected == true ? "\(vpn?.region?.uppercased() ?? "VPN") \(vpn?.effectiveLatencyMs.map { "\($0)ms" } ?? "")" : "VPN OFF"
            let attr = NSAttributedString(string: label.trimmingCharacters(in: .whitespaces), attributes: [.font: font, .foregroundColor: palette.fg])
            rows.append(Row(iconName: "vpn", text: attr, width: iconSide + gap + ceil(attr.size().width)))
        }
        if rows.count < 2, let srv = servers.first {
            let snap = serverSnapshots[srv.id]
            let label = snap?.isOnline == true ? "\(srv.name) \(snap?.memPercent ?? 0)%" : "\(srv.name) OFF"
            let attr = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: palette.fg])
            rows.append(Row(iconName: "server", text: attr, width: iconSide + gap + ceil(attr.size().width)))
        }

        if rows.isEmpty {
            return fallbackImage(palette: palette)
        }

        let sidePad: CGFloat = 2
        let maxIconW = max(iconSide, rows.map { IconLoader.menuBarIcon(named: $0.iconName, height: iconSide).size.width }.max() ?? iconSide)
        let maxW = rows.map { maxIconW + gap + ceil($0.text.size().width) }.max() ?? 40
        let totalWidth = sidePad * 2 + maxW

        let image = NSImage(size: NSSize(width: ceil(totalWidth), height: height), flipped: false) { _ in
            let rowYs: [CGFloat] = rows.count == 1 ? [5.5] : [11.2, 0.8]
            for (i, row) in rows.enumerated() {
                let y = rowYs[i]
                let icon = tintedIcon(named: row.iconName, height: iconSide, tint: palette.fg)
                let iconX = sidePad + (maxIconW - icon.size.width) / 2
                let iconY = y + (10.5 - icon.size.height) / 2 + 0.4
                icon.draw(in: NSRect(x: iconX, y: iconY, width: icon.size.width, height: icon.size.height))
                row.text.draw(at: NSPoint(x: sidePad + maxIconW + gap, y: y))
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - Style ③: Minimalist Dual Rings (Watch style)

    private static func renderRings(
        providers: [ProviderMetrics],
        showVPN: Bool,
        vpn: VPNStatusSnapshot?,
        servers: [ServerItemConfig],
        serverSnapshots: [String: ServerStatusSnapshot],
        config: PulsarBarConfig,
        palette: Palette
    ) -> NSImage {
        let height: CGFloat = 22
        let ringSize: CGFloat = 17
        let ringGap: CGFloat = 5
        let sidePad: CGFloat = 2

        let count = providers.count + (showVPN ? 1 : 0) + servers.count
        if count == 0 {
            return fallbackImage(palette: palette)
        }

        let totalWidth = sidePad * 2 + CGFloat(count) * ringSize + CGFloat(max(0, count - 1)) * ringGap

        let image = NSImage(size: NSSize(width: ceil(totalWidth), height: height), flipped: false) { _ in
            var x = sidePad
            let cy = height / 2

            for p in providers {
                let cx = x + ringSize / 2
                let outerR: CGFloat = 7.2
                let outerFrac = p.primaryWindow.map { $0.displayPercent(showUsed: config.showUsedPercent) / 100.0 } ?? 0
                let outerCol = palette.statusColor(remainingPercent: p.primaryWindow?.remainingPercent, config: config)
                drawRing(center: NSPoint(x: cx, y: cy), radius: outerR, lineWidth: 2.0, fraction: outerFrac, color: outerCol, track: palette.track)

                if let sec = p.secondaryWindow {
                    let innerR: CGFloat = 4.4
                    let innerFrac = sec.displayPercent(showUsed: config.showUsedPercent) / 100.0
                    let innerCol = palette.statusColor(remainingPercent: sec.remainingPercent, config: config, defaultColor: palette.blue)
                    drawRing(center: NSPoint(x: cx, y: cy), radius: innerR, lineWidth: 1.7, fraction: innerFrac, color: innerCol, track: palette.track.withAlphaComponent(0.14))
                } else {
                    let letter = String(p.item.name.prefix(1)).uppercased()
                    let attr = NSAttributedString(string: letter, attributes: [
                        .font: NSFont.systemFont(ofSize: 7.5, weight: .bold),
                        .foregroundColor: palette.fg,
                    ])
                    let sz = attr.size()
                    attr.draw(at: NSPoint(x: cx - sz.width / 2, y: cy - sz.height / 2))
                }
                x += ringSize + ringGap
            }

            if showVPN {
                let cx = x + ringSize / 2
                let col = vpn?.isConnected == true ? (vpn?.isHealthy == true ? palette.green : palette.orange) : palette.secondary
                drawRing(center: NSPoint(x: cx, y: cy), radius: 7.0, lineWidth: 2.0, fraction: vpn?.isConnected == true ? 1.0 : 0.0, color: col, track: palette.track)
                let label = (vpn?.region ?? "V").prefix(2).uppercased()
                let attr = NSAttributedString(string: String(label), attributes: [
                    .font: NSFont.systemFont(ofSize: 6.5, weight: .bold),
                    .foregroundColor: palette.fg,
                ])
                let sz = attr.size()
                attr.draw(at: NSPoint(x: cx - sz.width / 2, y: cy - sz.height / 2))
                x += ringSize + ringGap
            }

            for srv in servers {
                let cx = x + ringSize / 2
                let snap = serverSnapshots[srv.id]
                let frac = snap?.isOnline == true ? Double(snap?.memPercent ?? 0) / 100.0 : 0
                drawRing(center: NSPoint(x: cx, y: cy), radius: 7.0, lineWidth: 2.0, fraction: frac, color: snap?.isOnline == true ? palette.blue : palette.secondary, track: palette.track)
                let attr = NSAttributedString(string: String(srv.name.prefix(1)).uppercased(), attributes: [
                    .font: NSFont.systemFont(ofSize: 7.5, weight: .bold),
                    .foregroundColor: palette.fg,
                ])
                let sz = attr.size()
                attr.draw(at: NSPoint(x: cx - sz.width / 2, y: cy - sz.height / 2))
                x += ringSize + ringGap
            }

            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - Style ④: Single-Line Ultra-Compact

    private static func renderInlineCompact(
        providers: [ProviderMetrics],
        showVPN: Bool,
        vpn: VPNStatusSnapshot?,
        servers: [ServerItemConfig],
        serverSnapshots: [String: ServerStatusSnapshot],
        config: PulsarBarConfig,
        palette: Palette
    ) -> NSImage {
        let height: CGFloat = 22
        let font = makeFont(size: CGFloat(max(10.5, min(14, config.fontSize))), weight: .semibold, monospaced: config.monospacedDigits)
        let iconSide: CGFloat = 13
        let iconGap: CGFloat = 3.5
        let dividerPad: CGFloat = 6

        struct Segment {
            let iconName: String
            let iconWidth: CGFloat
            let text: NSAttributedString
            let width: CGFloat
        }

        var segments: [Segment] = []
        for p in providers {
            let pNum = p.primaryWindow.map { "\($0.roundedInt(showUsed: config.showUsedPercent))" } ?? (p.hasError ? "!" : "…")
            let attr = NSMutableAttributedString(
                string: pNum,
                attributes: [
                    .font: font,
                    .foregroundColor: textColorFor(remaining: p.primaryWindow?.remainingPercent, config: config, palette: palette),
                ]
            )
            if p.item.id == "antigravity", let sec = p.secondaryWindow {
                attr.append(NSAttributedString(string: "/", attributes: [.font: font, .foregroundColor: palette.secondary]))
                attr.append(NSAttributedString(
                    string: "\(sec.roundedInt(showUsed: config.showUsedPercent))",
                    attributes: [
                        .font: font,
                        .foregroundColor: textColorFor(remaining: sec.remainingPercent, config: config, palette: palette),
                    ]
                ))
            }
            let iconW = IconLoader.menuBarIcon(named: p.item.icon, height: iconSide).size.width
            segments.append(Segment(iconName: p.item.icon, iconWidth: iconW, text: attr, width: iconW + iconGap + ceil(attr.size().width)))
        }

        if showVPN {
            let txt = vpn?.isConnected == true ? (vpn?.region?.uppercased() ?? "VPN") : "OFF"
            let attr = NSAttributedString(string: txt, attributes: [.font: font, .foregroundColor: palette.fg])
            let iconW = IconLoader.menuBarIcon(named: "vpn", height: iconSide).size.width
            segments.append(Segment(iconName: "vpn", iconWidth: iconW, text: attr, width: iconW + iconGap + ceil(attr.size().width)))
        }

        for srv in servers {
            let snap = serverSnapshots[srv.id]
            let txt = snap?.isOnline == true ? "\(snap?.memPercent ?? 0)%" : "OFF"
            let attr = NSAttributedString(string: txt, attributes: [.font: font, .foregroundColor: snap?.isOnline == true ? palette.fg : palette.secondary])
            let iconW = IconLoader.menuBarIcon(named: "server", height: iconSide).size.width
            segments.append(Segment(iconName: "server", iconWidth: iconW, text: attr, width: iconW + iconGap + ceil(attr.size().width)))
        }

        if segments.isEmpty {
            return fallbackImage(palette: palette)
        }

        let sidePad: CGFloat = 2
        let dividerSpan = dividerPad * 2 + 1
        let totalWidth = sidePad * 2
            + segments.reduce(0) { $0 + $1.width }
            + CGFloat(max(0, segments.count - 1)) * dividerSpan

        let image = NSImage(size: NSSize(width: ceil(totalWidth), height: height), flipped: false) { _ in
            var x = sidePad
            for (idx, seg) in segments.enumerated() {
                if idx > 0 {
                    drawDivider(atX: x + dividerPad, height: height, color: palette.divider)
                    x += dividerSpan
                }
                let icon = tintedIcon(named: seg.iconName, height: iconSide, tint: palette.fg)
                icon.draw(in: NSRect(x: x, y: (height - icon.size.height) / 2, width: icon.size.width, height: icon.size.height))
                let sz = seg.text.size()
                seg.text.draw(at: NSPoint(x: x + seg.iconWidth + iconGap, y: (height - sz.height) / 2 + 0.5))
                x += seg.width
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    // MARK: - Dedicated System Monitor Menu Bar (Compact PulsarBar Proportions)

    static func renderLocalSystem(
        style: SystemMenuBarStyle,
        snapshot: LocalSystemSnapshot?,
        config: PulsarBarConfig,
        appearance: NSAppearance?
    ) -> NSImage {
        let palette = Palette.forAppearance(appearance)
        let height: CGFloat = 22
        let iconSide: CGFloat = 13.0
        let icon = tintedIcon(named: "mac", height: iconSide, tint: palette.fg)
        let sidePad: CGFloat = 0

        let cpuPct = snapshot?.cpuIntPercent ?? 0
        let memPct = snapshot?.memPercent ?? 0
        let hasData = snapshot != nil

        let cpuColor: NSColor = {
            guard hasData else { return palette.secondary }
            if cpuPct >= 88 { return palette.red }
            if cpuPct >= 70 { return palette.orange }
            return palette.fg
        }()

        let memColor: NSColor = {
            guard let snap = snapshot else { return palette.secondary }
            if snap.memoryPressure == .critical || memPct >= 88 { return palette.red }
            if snap.memoryPressure == .warning || memPct >= 70 { return palette.orange }
            return palette.cyan
        }()

        let downBps = snapshot?.netDownBytesPerSec ?? 0
        let upBps = snapshot?.netUpBytesPerSec ?? 0
        let readBps = snapshot?.diskReadBytesPerSec ?? 0
        let writeBps = snapshot?.diskWriteBytesPerSec ?? 0

        let downStr = hasData ? ByteRateFormatter.menuBarCompact(downBps) : "--"
        let upStr = hasData ? ByteRateFormatter.menuBarCompact(upBps) : "--"
        let readStr = hasData ? ByteRateFormatter.menuBarCompact(readBps) : "--"
        let writeStr = hasData ? ByteRateFormatter.menuBarCompact(writeBps) : "--"

        let tinyNumFont = makeFont(size: 8.0, weight: .semibold, monospaced: true)
        let tinyUnitFont = makeFont(size: 7.2, weight: .medium, monospaced: false)
        let sampleRateAttr = makeCompactRateAttr(raw: "999K/s", numFont: tinyNumFont, unitFont: tinyUnitFont, color: palette.fg)
        let arrowWidth = ceil(NSAttributedString(string: "↓", attributes: [.font: tinyNumFont]).size().width)
        let rateColWidth = arrowWidth + 1.0 + ceil(sampleRateAttr.size().width)

        func drawRateRow(
            symbol: String,
            value: String,
            active: Bool,
            warm: Bool,
            accentColor: NSColor,
            x: CGFloat,
            y: CGFloat,
            colWidth: CGFloat
        ) {
            let symColor = (active || warm) ? accentColor : palette.secondary
            let valColor: NSColor = active ? accentColor : (warm ? palette.fg : palette.secondary)
            let symAttr = NSAttributedString(string: symbol, attributes: [.font: tinyNumFont, .foregroundColor: symColor])
            let valAttr = makeCompactRateAttr(raw: value, numFont: tinyNumFont, unitFont: tinyUnitFont, color: valColor)
            symAttr.draw(at: NSPoint(x: x, y: y))
            let valW = valAttr.size().width
            valAttr.draw(at: NSPoint(x: x + colWidth - valW, y: y))
        }

        switch style {
        case .cpuMem, .cpuMemNet:
            let numFont = makeFont(size: CGFloat(max(9.5, min(11.5, config.fontSize - 1.8))), weight: .semibold, monospaced: true)
            let pctFont = makeFont(size: CGFloat(max(7.2, min(9.0, config.fontSize - 4.2))), weight: .semibold, monospaced: false)
            let cpuAttr: NSAttributedString = hasData
                ? makeCompactPercentAttr(number: "\(cpuPct)", numFont: numFont, pctFont: pctFont, color: cpuColor)
                : NSAttributedString(string: "--", attributes: [.font: numFont, .foregroundColor: cpuColor])
            let sampleCpuW = ceil(makeCompactPercentAttr(number: "100", numFont: numFont, pctFont: pctFont, color: cpuColor).size().width)
            let cpuColW = max(sampleCpuW, 23)
            let iconGap: CGFloat = 2.5
            let netGap: CGFloat = 3.5

            let totalW: CGFloat = style == .cpuMemNet
                ? sidePad * 2 + icon.size.width + iconGap + cpuColW + netGap + rateColWidth
                : sidePad * 2 + icon.size.width + iconGap + cpuColW

            let image = NSImage(size: NSSize(width: ceil(totalW), height: height), flipped: false) { _ in
                var x = sidePad
                let iconY = (height - icon.size.height) / 2
                icon.draw(in: NSRect(x: x, y: iconY, width: icon.size.width, height: icon.size.height))
                x += icon.size.width + iconGap

                // Upper band: CPU %
                let sz = cpuAttr.size()
                cpuAttr.draw(at: NSPoint(x: x + (cpuColW - sz.width) / 2, y: 6.7))

                // Lower band: 2.2pt memory bar (aligned on same baseline as AI quota bars)
                let barRect = NSRect(x: x, y: 2.8, width: cpuColW, height: 2.2)
                let radius: CGFloat = 1.1
                palette.track.setFill()
                NSBezierPath(roundedRect: barRect, xRadius: radius, yRadius: radius).fill()
                if hasData {
                    let frac = max(0.0, min(1.0, Double(memPct) / 100.0))
                    if frac > 0 {
                        let fillW = max(2.2, barRect.width * CGFloat(frac))
                        memColor.setFill()
                        NSBezierPath(
                            roundedRect: NSRect(x: barRect.minX, y: barRect.minY, width: fillW, height: barRect.height),
                            xRadius: radius,
                            yRadius: radius
                        ).fill()
                    }
                }

                if style == .cpuMemNet {
                    x += cpuColW + netGap
                    drawRateRow(
                        symbol: "↓",
                        value: downStr,
                        active: downBps >= 512_000,
                        warm: downBps >= 10_000,
                        accentColor: palette.cyan,
                        x: x,
                        y: 11.4,
                        colWidth: rateColWidth
                    )
                    drawRateRow(
                        symbol: "↑",
                        value: upStr,
                        active: upBps >= 512_000,
                        warm: upBps >= 10_000,
                        accentColor: palette.purple,
                        x: x,
                        y: 1.5,
                        colWidth: rateColWidth
                    )
                }
                return true
            }
            image.isTemplate = false
            return image

        case .allCompact:
            let iconGap: CGFloat = 2.5
            let colGap: CGFloat = 4.0
            let cmColW = ceil(NSAttributedString(string: "C100%", attributes: [.font: tinyNumFont]).size().width) + 1
            let totalW = sidePad * 2 + icon.size.width + iconGap + cmColW + colGap + rateColWidth + colGap + rateColWidth

            let image = NSImage(size: NSSize(width: ceil(totalW), height: height), flipped: false) { _ in
                var x = sidePad
                let iconY = (height - icon.size.height) / 2
                icon.draw(in: NSRect(x: x, y: iconY, width: icon.size.width, height: icon.size.height))
                x += icon.size.width + iconGap

                drawRateRow(
                    symbol: "C",
                    value: hasData ? "\(cpuPct)%" : "--",
                    active: cpuPct >= 70,
                    warm: hasData,
                    accentColor: cpuColor,
                    x: x,
                    y: 11.4,
                    colWidth: cmColW
                )
                drawRateRow(
                    symbol: "M",
                    value: hasData ? "\(memPct)%" : "--",
                    active: memPct >= 70 || snapshot?.memoryPressure != .normal,
                    warm: hasData,
                    accentColor: memColor,
                    x: x,
                    y: 1.5,
                    colWidth: cmColW
                )

                x += cmColW + colGap
                drawRateRow(
                    symbol: "↓",
                    value: downStr,
                    active: downBps >= 512_000,
                    warm: downBps >= 10_000,
                    accentColor: palette.cyan,
                    x: x,
                    y: 11.4,
                    colWidth: rateColWidth
                )
                drawRateRow(
                    symbol: "↑",
                    value: upStr,
                    active: upBps >= 512_000,
                    warm: upBps >= 10_000,
                    accentColor: palette.purple,
                    x: x,
                    y: 1.5,
                    colWidth: rateColWidth
                )

                x += rateColWidth + colGap
                drawRateRow(
                    symbol: "R",
                    value: readStr,
                    active: readBps >= 2_000_000,
                    warm: readBps >= 50_000,
                    accentColor: palette.blue,
                    x: x,
                    y: 11.4,
                    colWidth: rateColWidth
                )
                drawRateRow(
                    symbol: "W",
                    value: writeStr,
                    active: writeBps >= 2_000_000,
                    warm: writeBps >= 50_000,
                    accentColor: palette.orange,
                    x: x,
                    y: 1.5,
                    colWidth: rateColWidth
                )
                return true
            }
            image.isTemplate = false
            return image
        }
    }

    // MARK: - Helpers

    private static func makeCompactPercentAttr(
        number: String,
        numFont: NSFont,
        pctFont: NSFont,
        color: NSColor
    ) -> NSAttributedString {
        let attr = NSMutableAttributedString(
            string: number,
            attributes: [.font: numFont, .foregroundColor: color]
        )
        attr.append(
            NSAttributedString(
                string: "%",
                attributes: [
                    .font: pctFont,
                    .foregroundColor: color.withAlphaComponent(0.78),
                    .baselineOffset: 0.2,
                ]
            )
        )
        return attr
    }

    private static func formatCompactPercentAttr(
        _ window: RateWindowSnapshot?,
        showUsed: Bool,
        hasError: Bool,
        numFont: NSFont,
        pctFont: NSFont,
        color: NSColor
    ) -> NSAttributedString {
        guard let window else {
            return NSAttributedString(
                string: hasError ? "!" : "…",
                attributes: [.font: numFont, .foregroundColor: color]
            )
        }
        return makeCompactPercentAttr(
            number: "\(window.roundedInt(showUsed: showUsed))",
            numFont: numFont,
            pctFont: pctFont,
            color: color
        )
    }

    private static func makeCompactRateAttr(
        raw: String,
        numFont: NSFont,
        unitFont: NSFont,
        color: NSColor
    ) -> NSAttributedString {
        guard let slashIdx = raw.firstIndex(of: "/"), slashIdx > raw.startIndex else {
            return NSAttributedString(string: raw, attributes: [.font: numFont, .foregroundColor: color])
        }
        let unitStart = raw.index(before: slashIdx)
        let numPart = String(raw[..<unitStart])
        let unitPart = String(raw[unitStart...])
        let attr = NSMutableAttributedString(
            string: numPart,
            attributes: [.font: numFont, .foregroundColor: color]
        )
        attr.append(
            NSAttributedString(
                string: unitPart,
                attributes: [
                    .font: unitFont,
                    .foregroundColor: color.withAlphaComponent(0.84),
                ]
            )
        )
        return attr
    }

    private static func extractMetrics(item: ProviderItemConfig, snapshot: ProviderUsageSnapshot?) -> ProviderMetrics {
        guard let snapshot else {
            return ProviderMetrics(item: item, primaryWindow: nil, secondaryWindow: nil, hasError: false)
        }
        if item.id == "antigravity" {
            let g5h = snapshot.extraWindow(id: "antigravity-quota-summary-gemini-5h")?.window ?? snapshot.sessionWindow
            let gw = snapshot.extraWindow(id: "antigravity-quota-summary-gemini-weekly")?.window ?? snapshot.primary
            return ProviderMetrics(item: item, primaryWindow: g5h, secondaryWindow: gw, hasError: snapshot.error != nil && !snapshot.hasData)
        }
        return ProviderMetrics(
            item: item,
            primaryWindow: snapshot.sessionWindow ?? snapshot.primary,
            secondaryWindow: snapshot.weeklyWindow ?? snapshot.secondary,
            hasError: snapshot.error != nil && !snapshot.hasData
        )
    }

    private static func formatPercentText(_ window: RateWindowSnapshot?, showUsed: Bool, hasError: Bool) -> String {
        guard let window else { return hasError ? "!" : "…" }
        return "\(window.roundedInt(showUsed: showUsed))%"
    }

    private static func textColorFor(remaining: Double?, config: PulsarBarConfig, palette: Palette) -> NSColor {
        guard let rem = remaining else { return palette.secondary }
        let rounded = Int(rem.rounded())
        if rounded <= config.criticalQuotaThreshold { return palette.red }
        if rounded <= config.lowQuotaThreshold { return palette.orange }
        return palette.fg
    }

    private static func makeFont(size: CGFloat, weight: NSFont.Weight, monospaced: Bool) -> NSFont {
        monospaced
            ? NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
            : NSFont.systemFont(ofSize: size, weight: weight)
    }

    private static func drawDivider(atX x: CGFloat, height: CGFloat, color: NSColor) {
        let divHeight: CGFloat = 11
        let rect = NSRect(x: x, y: (height - divHeight) / 2, width: 1.0, height: divHeight)
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 0.5, yRadius: 0.5).fill()
    }

    private static func drawRing(
        center: NSPoint,
        radius: CGFloat,
        lineWidth: CGFloat,
        fraction: Double,
        color: NSColor,
        track: NSColor
    ) {
        let trackPath = NSBezierPath()
        trackPath.lineWidth = lineWidth
        trackPath.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.setStroke()
        trackPath.stroke()

        let clamped = max(0, min(1, fraction))
        guard clamped > 0.005 else { return }
        let startDeg: CGFloat = 90
        let endDeg: CGFloat = 90 - CGFloat(clamped) * 360
        let arc = NSBezierPath()
        arc.lineWidth = lineWidth
        arc.lineCapStyle = .round
        arc.appendArc(withCenter: center, radius: radius, startAngle: startDeg, endAngle: endDeg, clockwise: true)
        color.setStroke()
        arc.stroke()
    }

    private static func tintedIcon(named name: String, height: CGFloat, tint: NSColor) -> NSImage {
        let base = IconLoader.menuBarIcon(named: name, height: height)
        let tinted = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            tint.setFill()
            rect.fill(using: .sourceAtop)
            return true
        }
        tinted.isTemplate = false
        return tinted
    }

    private static func fallbackImage(palette: Palette) -> NSImage {
        tintedIcon(named: "merged", height: 15, tint: palette.fg)
    }
}
