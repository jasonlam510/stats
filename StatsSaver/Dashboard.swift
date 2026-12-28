import AppKit

// Coordinates are in a flipped 1440 x 900 canvas.
struct Dashboard {
    let settings: Preferences
    let history: History
    let now: Date
    private var frame: Snapshot? { history.frames.last }
    private let coral = NSColor(srgbRed: 1, green: 0.54, blue: 0.4, alpha: 1)
    private let white = NSColor(white: 0.95, alpha: 1)
    private let muted = NSColor(white: 0.68, alpha: 1)
    private let track = NSColor(white: 0.18, alpha: 1)
    private let missing = "\u{2014}"
    
    func draw(in bounds: CGRect, reduceMotion: Bool) {
        NSColor(white: 0.033, alpha: 1).setFill()
        bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext, bounds.width > 0, bounds.height > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let scale = min(bounds.width / 1440, bounds.height / 900)
        let phase = now.timeIntervalSinceReferenceDate / 80
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -720 + (reduceMotion ? 0 : 16 * sin(phase)), y: -450 + (reduceMotion ? 0 : 12 * cos(phase * 1.4)))
        
        let rows = frame == nil ? [] : settings.rows.filter(\.visible)
        let capacity = frame != nil && settings.capacity
        let details = summary()
        let centered = rows.isEmpty
        let offset: CGFloat = centered ? 396 : 0
        let clockOnly = centered && !capacity && details.isEmpty
        drawClock(offset, clockOnly ? 170 : 0)
        if capacity { drawCapacity(offset) }
        let top: CGFloat = capacity ? 617 : 468
        let spacing = min(100, (840 - top) / CGFloat(max(details.count, 1)))
        for (index, pair) in details.enumerated() {
            let y = top + CGFloat(index) * spacing
            fill(offset + 94, y, 460, 2, track)
            label(pair.0, offset + 94, y + spacing * 0.38)
            text(pair.1, offset + 554, y + spacing * 0.27, 32, white, right: true, limit: 310)
        }
        let height = min(268, 740 / CGFloat(max(rows.count, 1)))
        for (index, row) in rows.enumerated() {
            let y = 450 - CGFloat(rows.count) * height / 2 + CGFloat(index) * height
            drawRow(row, y, height)
        }
    }
    
    private func drawClock(_ x: CGFloat, _ y: CGFloat) {
        let calendar = Calendar.autoupdatingCurrent
        text(now.formatted(.dateTime.weekday(.wide)), x + 90, y + 91, 46, coral, limit: 465)
        text(now.formatted(.dateTime.day().month(.wide).year()), x + 92, y + 161, 32, muted, limit: 465)
        let time = String(format: "%02d:%02d", calendar.component(.hour, from: now), calendar.component(.minute, from: now))
        text(time, x + 78, y + 217, 174, white, limit: settings.seconds ? 414 : 480)
        if settings.seconds {
            text(String(format: "%02d", calendar.component(.second, from: now)), x + 560, y + 319, 48, coral, right: true)
        }
    }
    
    private func drawCapacity(_ x: CGFloat) {
        label("Storage", x + 94, 475)
        fill(x + 94, 528, 460, 14, track)
        guard let total = frame?[.diskTotal], let used = frame?[.diskUsed], total > 0, used <= total else {
            text(missing, x + 554, 470, 28, muted, right: true)
            return
        }
        text(percent(used / total) + " used", x + 554, 470, 29, white, right: true)
        fill(x + 94, 528, 460 * used / total, 14, coral)
        text(storage(used) + " / " + storage(total), x + 94, 558, 26, white, limit: 246)
        text(storage(total - used) + " free", x + 554, 558, 26, muted, right: true, limit: 205)
    }
    
    private func summary() -> [(String, String)] {
        guard let frame else { return [] }
        var result: [(String, String)] = []
        if settings.power {
            result.append(("Power", frame[.watts].map { String(format: "%.1f W", $0) } ?? missing))
        }
        if settings.uptime {
            let value = frame.boot.flatMap { boot -> String? in
                let elapsed = now.timeIntervalSince(boot)
                guard (0...1e10).contains(elapsed) else { return nil }
                let mins = Int(elapsed) / 60
                return String(format: "%dd %02dh %02dm", mins / 1440, mins / 60 % 24, mins % 60)
            }
            result.append(("Uptime", value ?? missing))
        }
        if settings.fans {
            let values = frame.samples[.fans]?.values.map { String(format: "%.0f", $0) }
            result.append(("Fans", values.map { $0.joined(separator: " / ") + " RPM" } ?? missing))
        }
        return result
    }
    
    private func drawRow(_ row: Row, _ y: CGFloat, _ height: CGFloat) {
        let showGraph = row.graph && row.showsUsage
        let top = showGraph || row.showsCores ? y : y + height * 0.32
        label(row.id.rawValue, 664, top + 12)
        let metrics = row.id.metrics
        if metrics.count == 2 {
            let disk = row.id == .disk
            text((disk ? "Read " : "\u{2193} ") + rate(frame?[metrics[0]]), 1106, top + 6, 27, coral, right: true, limit: 215)
            text((disk ? "Write " : "\u{2191} ") + rate(frame?[metrics[1]]), 1340, top + 6, 27, white, right: true, limit: 216)
        } else {
            text(value(row), 1340, top + 2, 32, white, right: true, limit: 490)
        }
        let bottom = y + height - 24
        if row.showsCores { drawCores(bottom - 14) }
        let baseline = bottom - (row.showsCores ? 30 : 0)
        fill(665, baseline, 674, 2, track)
        guard showGraph else { return }
        let series = metrics.map { history.series($0) }
        let maximum: Double
        switch row.id {
        case .network, .disk: maximum = max(1, series.flatMap { $0.compactMap { $0 } }.max() ?? 0)
        case .memory: maximum = max(1, frame?[.memoryTotal] ?? 1)
        default: maximum = 1
        }
        for (index, points) in series.enumerated() {
            let rect = CGRect(x: 665, y: y + 50, width: 674, height: baseline - y - 50)
            if row.bars && row.id == .memory {
                if let used = frame?[.memoryUsed] {
                    fill(rect.minX, rect.midY, rect.width, 14, track)
                    fill(rect.minX, rect.midY, rect.width * min(1, used / maximum), 14, coral)
                }
            } else {
                plot(points, maximum, rect, index == 0 ? coral : white, bars: row.bars && row.id == .gpu)
            }
        }
    }
    
    private func value(_ row: Row) -> String {
        if row.id == .memory {
            guard let used = frame?[.memoryUsed], let total = frame?[.memoryTotal], total > 0 else { return missing }
            let pressure: String
            switch frame?[.pressure] {
            case 1: pressure = "Normal"
            case 2: pressure = "Warning"
            case 4: pressure = "Critical"
            default: pressure = missing
            }
            return String(format: "%.1f / %.0f GB  \u{00b7}  %@", used / 1073741824, total / 1073741824, pressure)
        }
        var fields: [String] = []
        if row.showsUsage { fields.append(frame?[row.id.metrics[0]].map(percent) ?? missing) }
        if row.temperature {
            let temp = frame?[row.id == .cpu ? .cpuTemperature : .gpuTemperature]
            fields.append(temp.map { String(format: "%.0f \u{00b0}C", $0) } ?? missing)
        }
        return fields.joined(separator: "  \u{00b7}  ")
    }
    
    private func drawCores(_ y: CGFloat) {
        guard let cores = frame?.samples[.cores]?.values, !cores.isEmpty else {
            text(missing, 665, y - 8, 22, muted)
            return
        }
        let step = 674 / CGFloat(cores.count)
        let width = step - min(10, step * 0.25)
        for (index, value) in cores.enumerated() {
            let x = 665 + CGFloat(index) * step
            fill(x, y, width, 13, track)
            fill(x, y, width * value, 13, coral)
        }
    }
    
    private func plot(_ values: [Double?], _ maximum: Double, _ rect: CGRect, _ color: NSColor, bars: Bool) {
        guard let latest = frame?.time else { return }
        let path = NSBezierPath()
        path.lineWidth = 3
        path.lineJoinStyle = .round
        var connected = false
        let duration = Double(settings.minutes) * 60
        var previous = Date.distantPast
        for (sample, reading) in zip(history.frames, values) {
            let age = latest.timeIntervalSince(sample.time)
            guard let value = reading, age <= duration else { connected = false; continue }
            if sample.time.timeIntervalSince(previous) > 3.5 { connected = false }
            previous = sample.time
            let x = rect.maxX - age * rect.width / duration
            let point = CGPoint(x: x, y: rect.maxY - min(1, value / maximum) * rect.height)
            if bars {
                fill(x - 2, point.y, 4, rect.maxY - point.y, color)
                continue
            }
            if connected { path.line(to: point) } else { path.move(to: point) }
            connected = true
        }
        color.setStroke()
        path.stroke()
    }
    
    private func percent(_ value: Double) -> String { String(format: "%.0f%%", value * 100) }
    
    private func storage(_ value: Double) -> String {
        value >= 1e12 ? String(format: "%.2f TB", value / 1e12) : String(format: "%.0f GB", value / 1e9)
    }
    
    private func rate(_ value: Double?) -> String {
        guard let value else { return missing }
        let index = value >= 1e9 ? 3 : value >= 1e6 ? 2 : value >= 1e3 ? 1 : 0
        return String(format: "%.1f %@", value / pow(1000, Double(index)), ["B/s", "KB/s", "MB/s", "GB/s"][index])
    }
    
    private func label(_ name: String, _ x: CGFloat, _ y: CGFloat) {
        text(name.uppercased(), x, y, 21, muted, spacing: 3)
    }
    
    private func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: NSColor,
                      right: Bool = false, limit: CGFloat = 800, spacing: CGFloat = 0) {
        let string = value as NSString
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium), .foregroundColor: color, .kern: spacing
        ]
        let width = string.size(withAttributes: attributes).width
        if width > limit { attributes[.font] = NSFont.systemFont(ofSize: size * limit / width, weight: .medium) }
        string.draw(at: NSPoint(x: right ? x - string.size(withAttributes: attributes).width : x, y: y), withAttributes: attributes)
    }
    
    private func fill(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: NSColor) {
        color.setFill()
        let radius = min(width, height) / 2
        NSBezierPath(roundedRect: CGRect(x: x, y: y, width: width, height: height), xRadius: radius, yRadius: radius).fill()
    }
}
