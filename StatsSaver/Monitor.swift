import Foundation
import DiskArbitration
import IOKit.storage
import SystemConfiguration

// One baseline per source. An invalid interval, a counter reset or a source
// change needs two fresh samples. A genuine idle interval produces zero.
struct CounterRates {
    private var previous: (source: String, first: UInt64, second: UInt64, time: TimeInterval)?
    
    mutating func update(_ source: String, _ first: UInt64, _ second: UInt64, at time: TimeInterval) -> (Double, Double)? {
        defer { previous = (source, first, second, time) }
        guard let last = previous, source == last.source, first >= last.first, second >= last.second else { return nil }
        let elapsed = time - last.time
        guard elapsed > 0, elapsed <= 6 else { return nil }
        return (Double(first - last.first) / elapsed, Double(second - last.second) / elapsed)
    }
}

// Accessed only on the saver's utility queue, for the lifetime of the active views.
final class Monitor {
    private var previous: Snapshot?
    private let metrics: Set<SaverMetric>
    private let wantsUptime: Bool
    private var ticks: [UInt32]?
    private var network = CounterRates()
    private var disk = CounterRates()
    private var diskID: String?
    private var diskGeneration = 0
    private var sensors: Sensors?
    private var lastTime = -Double.infinity
    private var lastCapacity = -Double.infinity
    private var capacity: (used: Double, total: Double)?
    private lazy var diskSession = DASessionCreate(kCFAllocatorDefault)
    
    init(_ settings: Preferences) {
        metrics = settings.metrics
        wantsUptime = settings.uptime
    }
    
    func matches(_ settings: Preferences) -> Bool {
        metrics == settings.metrics && wantsUptime == settings.uptime
    }
    
    func sample() -> Snapshot {
        let now = Date()
        let time = ProcessInfo.processInfo.systemUptime
        if let previous, (0...6).contains(now.timeIntervalSince(previous.time)) {
            if time - lastTime < 1.5 { return previous }
        } else {
            ticks = nil
            disk = CounterRates()
            network = CounterRates()
            lastCapacity = -.infinity
            sensors = nil
        }
        lastTime = time
        var frame = Snapshot()
        frame.time = now
        if wantsUptime { frame.boot = Self.bootDate() }
        if metrics.contains(.cpu) || metrics.contains(.cores) { processor(&frame) }
        if metrics.contains(.memoryUsed) { Self.memory(&frame) }
        if metrics.contains(.gpu), let load = Self.gpu() { frame.record(.gpu, [load]) }
        if metrics.contains(.download) { bandwidth(&frame, time) }
        if metrics.contains(.read) { activity(&frame, time) }
        if metrics.contains(.diskTotal) { storage(&frame, time) }
        if !metrics.isDisjoint(with: [.fans, .cpuTemperature, .gpuTemperature, .watts]) {
            if sensors == nil { sensors = Sensors() }
            sensors?.read(metrics, into: &frame)
        }
        previous = frame
        return frame
    }
    
    private static func bootDate() -> Date? {
        var boot = timeval()
        var size = MemoryLayout.size(ofValue: boot)
        guard sysctlbyname("kern.boottime", &boot, &size, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: Double(boot.tv_sec))
    }
    
    // Stats CPU LoadReader tick deltas, keeping a slot for each logical processor.
    private func processor(_ frame: inout Snapshot) {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var count: natural_t = 0
        var length: mach_msg_type_number_t = 0
        var pointer: processor_info_array_t?
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &count, &pointer, &length) == KERN_SUCCESS, let pointer else {
            ticks = nil
            return
        }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: pointer), vm_size_t(Int(length) * MemoryLayout<integer_t>.stride)) }
        let current = UnsafeBufferPointer(start: pointer, count: Int(length)).map { UInt32(bitPattern: $0) }
        defer { ticks = current }
        guard let ticks, ticks.count == current.count, current.count == Int(count) * Int(CPU_STATE_MAX) else { return }
        var cores: [Double] = []
        var busy: UInt64 = 0
        var total: UInt64 = 0
        for offset in stride(from: 0, to: current.count, by: Int(CPU_STATE_MAX)) {
            func delta(_ state: Int32) -> UInt64 {
                let index = offset + Int(state)
                return UInt64(current[index] &- ticks[index])
            }
            let active = delta(CPU_STATE_USER) + delta(CPU_STATE_SYSTEM) + delta(CPU_STATE_NICE)
            let all = active + delta(CPU_STATE_IDLE)
            busy += active
            total += all
            cores.append(all > 0 ? Double(active) / Double(all) : 0)
        }
        guard total > 0 else { return }
        frame.record(.cpu, [Double(busy) / Double(total)])
        frame.record(.cores, cores)
    }
    
    // Match Stats' RAM reader, including file-backed and purgeable pages.
    private static func memory(_ frame: inout Snapshot) {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: stats) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        if result == KERN_SUCCESS {
            let pages = Double(stats.active_count) + Double(stats.speculative_count) + Double(stats.inactive_count)
                + Double(stats.wire_count) + Double(stats.compressor_page_count) - Double(stats.purgeable_count) - Double(stats.external_page_count)
            let total = Double(ProcessInfo.processInfo.physicalMemory)
            let used = pages * Double(vm_page_size)
            if used <= total { frame.record(.memoryUsed, [used]) }
            frame.record(.memoryTotal, [total])
        }
        var level: Int32 = 0
        var size = MemoryLayout.size(ofValue: level)
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            frame.record(.pressure, [Double(level)])
        }
    }
    
    private static func gpu() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var highest: Double?
        while true {
            let entry = IOIteratorNext(iterator)
            if entry == 0 { break }
            defer { IOObjectRelease(entry) }
            guard let stats = IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
                  let usage = (stats["Device Utilization %"] ?? stats["GPU Activity(%)"]) as? NSNumber else { continue }
            highest = max(highest ?? 0, min(1, usage.doubleValue / 100))
        }
        return highest
    }
    
    private func bandwidth(_ frame: inout Snapshot, _ time: TimeInterval) {
        for family in ["IPv4", "IPv6"] {
            let key = "State:/Network/Global/" + family
            guard let global = SCDynamicStoreCopyValue(nil, key as CFString) as? [String: Any],
                  let name = global["PrimaryInterface"] as? String, let counters = interfaceCounters(name) else { continue }
            if let rates = network.update(name, UInt64(counters.download), UInt64(counters.upload), at: time) {
                frame.record(.download, [rates.0])
                frame.record(.upload, [rates.1])
            }
            return
        }
        network = CounterRates()
    }
    
    private func storage(_ frame: inout Snapshot, _ time: TimeInterval) {
        if time - lastCapacity >= 30 {
            lastCapacity = time
            capacity = nil
            var info = statfs()
            if statfs("/", &info) == 0, info.f_blocks > 0, info.f_bavail <= info.f_blocks {
                let block = Double(info.f_bsize)
                capacity = (Double(info.f_blocks - info.f_bavail) * block, Double(info.f_blocks) * block)
            }
        }
        if let capacity {
            frame.record(.diskUsed, [capacity.used])
            frame.record(.diskTotal, [capacity.total])
        }
    }
    
    private func activity(_ frame: inout Snapshot, _ time: TimeInterval) {
        guard let counters = startupCounters() else {
            disk = CounterRates()
            return
        }
        if diskID != counters.id {
            diskID = counters.id
            diskGeneration += 1
            lastCapacity = -.infinity
        }
        frame.diskGeneration = diskGeneration
        if let rates = disk.update(counters.id, counters.read, counters.write, at: time) {
            frame.record(.read, [rates.0])
            frame.record(.write, [rates.1])
        }
    }
    
    private func startupCounters() -> (id: String, read: UInt64, write: UInt64)? {
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        guard let diskSession, let volume = DADiskCreateFromVolumePath(kCFAllocatorDefault, diskSession, root as CFURL) else { return nil }
        let media = DADiskCopyIOMedia(volume)
        guard media != 0 else { return nil }
        defer { IOObjectRelease(media) }
        guard let drivers = getDeviceIODrivers(media), !drivers.isEmpty else { return nil }
        defer { drivers.values.forEach { IOObjectRelease($0) } }
        var read: UInt64 = 0
        var written: UInt64 = 0
        for driver in drivers.values {
            guard let data = IORegistryEntryCreateCFProperty(driver, kIOBlockStorageDriverStatisticsKey as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
                  let input = data[kIOBlockStorageDriverStatisticsBytesReadKey] as? NSNumber,
                  let output = data[kIOBlockStorageDriverStatisticsBytesWrittenKey] as? NSNumber else { return nil }
            read &+= input.uint64Value
            written &+= output.uint64Value
        }
        return (drivers.keys.sorted().description, read, written)
    }
}
