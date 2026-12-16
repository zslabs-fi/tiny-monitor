import Cocoa
import Darwin

// MARK: - System Metrics Reader
final class SystemMonitor {
    private var prevCPUInfo: processor_info_array_t?
    private var prevCPUCount: mach_msg_type_number_t = 0

    func getCPUUsage() -> Double {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let result = host_processor_info(
            mach_host_self(),
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard result == KERN_SUCCESS, let info = cpuInfo else { return 0 }

        var totalUsage: Double = 0
        for i in 0..<Int(numCPUs) {
            let offset = Int(CPU_STATE_MAX) * i
            let user = Double(info[offset + Int(CPU_STATE_USER)])
            let sys  = Double(info[offset + Int(CPU_STATE_SYSTEM)])
            let nice = Double(info[offset + Int(CPU_STATE_NICE)])
            let idle = Double(info[offset + Int(CPU_STATE_IDLE)])

            if let prev = prevCPUInfo {
                let dUser = user - Double(prev[offset + Int(CPU_STATE_USER)])
                let dSys  = sys  - Double(prev[offset + Int(CPU_STATE_SYSTEM)])
                let dNice = nice - Double(prev[offset + Int(CPU_STATE_NICE)])
                let dIdle = idle - Double(prev[offset + Int(CPU_STATE_IDLE)])
                let total = dUser + dSys + dNice + dIdle
                if total > 0 {
                    totalUsage += (dUser + dSys + dNice) / total
                }
            }
        }

        if let prev = prevCPUInfo {
            let prevSize = Int(prevCPUCount) * MemoryLayout<integer_t>.stride
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: prev), vm_size_t(prevSize))
        }
        prevCPUInfo = info
        prevCPUCount = numCPUInfo

        return numCPUs > 0 ? (totalUsage / Double(numCPUs)) : 0
    }

    func getMemoryUsage() -> (ratio: Double, usedGB: Double) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)

        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (0, 0) }

        let pageSize   = Double(vm_kernel_page_size)
        let active     = Double(stats.active_count) * pageSize
        let wired      = Double(stats.wire_count) * pageSize
        let compressed = Double(stats.compressor_page_count) * pageSize
        let usedBytes  = active + wired + compressed
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)

        let ratio = totalBytes > 0 ? (usedBytes / totalBytes) : 0
        let usedGB = usedBytes / 1_073_741_824.0
        return (ratio, usedGB)
    }
}

// MARK: - Menu Bar Graph Controller
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let monitor = SystemMonitor()
    private var cpuHistory: [Double] = Array(repeating: 0, count: 28)
    private var memHistory: [Double] = Array(repeating: 0, count: 28)
    private var latestMemGB: Double = 0
    private var timer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Quit Monitor", action: #selector(quit), keyEquivalent: "q"))
        statusItem.menu = menu

        _ = monitor.getCPUUsage()

        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.updateGraphs()
        }
        updateGraphs()
    }

    private func updateGraphs() {
        let cpu = monitor.getCPUUsage()
        let mem = monitor.getMemoryUsage()

        cpuHistory.removeFirst()
        cpuHistory.append(cpu)

        memHistory.removeFirst()
        memHistory.append(mem.ratio)
        latestMemGB = mem.usedGB

        statusItem.button?.image = renderMenuBarImage()
    }

    private func colorForLoad(_ load: Double) -> NSColor {
        switch load {
        case 0.85...:
            return NSColor.systemRed
        case 0.60..<0.85:
            return NSColor.systemOrange
        default:
            return NSColor.systemGreen
        }
    }

    private func renderMenuBarImage() -> NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 9.5, weight: .semibold),
            .foregroundColor: NSColor.labelColor.withAlphaComponent(0.9)
        ]

        let cpuPercent = Int((cpuHistory.last ?? 0) * 100)
        let cpuAttrStr = NSAttributedString(string: "\(cpuPercent)%", attributes: attributes)
        let memAttrStr = NSAttributedString(string: String(format: "%.1fG", latestMemGB), attributes: attributes)

        let cpuTextWidth = ceil(cpuAttrStr.size().width)
        let memTextWidth = ceil(memAttrStr.size().width)

        let labelGraphGap: CGFloat = 2
        let graphWidth: CGFloat = 46
        let sectionGap: CGFloat = 6
        let height: CGFloat = 18

        let totalWidth = cpuTextWidth + labelGraphGap + graphWidth + sectionGap + memTextWidth + labelGraphGap + graphWidth

        let image = NSImage(size: NSSize(width: totalWidth, height: height), flipped: false) { _ in
            var x: CGFloat = 0

            let cpuTextY = (height - cpuAttrStr.size().height) / 2
            cpuAttrStr.draw(at: NSPoint(x: x, y: cpuTextY))
            x += cpuTextWidth + labelGraphGap

            self.drawSparkline(
                values: self.cpuHistory,
                rect: NSRect(x: x, y: 1, width: graphWidth, height: height - 2)
            )
            x += graphWidth + sectionGap

            let memTextY = (height - memAttrStr.size().height) / 2
            memAttrStr.draw(at: NSPoint(x: x, y: memTextY))
            x += memTextWidth + labelGraphGap

            self.drawSparkline(
                values: self.memHistory,
                rect: NSRect(x: x, y: 1, width: graphWidth, height: height - 2)
            )
            return true
        }
        image.isTemplate = false
        return image
    }

    private func drawSparkline(values: [Double], rect: NSRect) {
        let currentLoad = values.last ?? 0
        let accentColor = colorForLoad(currentLoad)

        NSColor.labelColor.withAlphaComponent(0.35).setStroke()
        let border = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 2.5, yRadius: 2.5)
        border.lineWidth = 1
        border.stroke()

        if values.count > 1 {
            let path = NSBezierPath()
            let stepX = (rect.width - 2) / CGFloat(values.count - 1)
            let baseY = rect.minY + 1
            let maxH  = rect.height - 2

            path.move(to: NSPoint(x: rect.minX + 1, y: baseY))
            for (i, val) in values.enumerated() {
                let clamped = min(max(val, 0), 1)
                let x = rect.minX + 1 + CGFloat(i) * stepX
                let y = baseY + CGFloat(clamped) * maxH
                path.line(to: NSPoint(x: x, y: y))
            }
            path.line(to: NSPoint(x: rect.maxX - 1, y: baseY))
            path.close()

            accentColor.withAlphaComponent(0.35).setFill()
            path.fill()

            accentColor.setStroke()
            path.lineWidth = 1.2
            path.stroke()
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

// MARK: - Entry Point
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()