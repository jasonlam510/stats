import Foundation

// Same controller and decoders as Stats, without the app's fan-control code.
final class Sensors {
    private let smc = SMC()
    private let keys = temperatureKeys()
    private var retryAfter: [String: TimeInterval] = [:]
    
    func read(_ requested: Set<SaverMetric>, into frame: inout Snapshot) {
        guard smc.isConnected else { return }
        if requested.contains(.watts), let value = reading("PSTR"), value > 0 {
            frame.record(.watts, [value])
        }
        if requested.contains(.fans), let count = reading("FNum"), (1...16).contains(count) {
            frame.record(.fans, (0..<Int(count)).compactMap { reading("F\($0)Ac") })
        }
        if requested.contains(.cpuTemperature), let value = temperature(keys.cpu) {
            frame.record(.cpuTemperature, [value])
        }
        if requested.contains(.gpuTemperature), let value = temperature(keys.gpu) {
            frame.record(.gpuTemperature, [value])
        }
    }
    
    private func reading(_ key: String) -> Double? {
        let now = ProcessInfo.processInfo.systemUptime
        if let retry = retryAfter[key], now < retry { return nil }
        guard let value = smc.getValue(key), value.isFinite else {
            retryAfter[key] = now + 30
            return nil
        }
        retryAfter[key] = nil
        return value
    }
    
    private func temperature(_ keys: [String]) -> Double? {
        #if arch(x86_64)
        return keys.lazy.compactMap(self.reading).first { (10...120).contains($0) }
        #else
        let values = keys.compactMap(reading).filter { (10...120).contains($0) }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        #endif
    }
    
    // Keys from Modules/CPU/readers.swift and Modules/Sensors/values.swift.
    private static func temperatureKeys() -> (cpu: [String], gpu: [String]) {
        #if arch(x86_64)
        return (["TC0D", "TC0E", "TC0F", "TCAD", "TC0P", "TC0H"], ["TCGC", "TG0D", "TGDD", "TG0P", "TG0H"])
        #else
        var buffer = [CChar](repeating: 0, count: 128)
        var size = buffer.count
        guard sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0) == 0 else { return ([], []) }
        let brand = String(cString: buffer)
        switch brand.split(separator: " ").dropFirst().first {
        case "M1":
            return (["Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b"],
                    ["Tg05", "Tg0D", "Tg0L", "Tg0T"])
        case "M2":
            return (["Tp1h", "Tp1t", "Tp1p", "Tp1l", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0X", "Tp0b", "Tp0f", "Tp0j"],
                    ["Tg0f", "Tg0j"])
        case "M3":
            return (["Te05", "Te0L", "Te0P", "Te0S", "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E", "Tf44", "Tf49", "Tf4A", "Tf4B", "Tf4D", "Tf4E"],
                    ["Tf14", "Tf18", "Tf19", "Tf1A", "Tf24", "Tf28", "Tf29", "Tf2A"])
        case "M4":
            let extra = brand == "Apple M4" ? ["Tg0G", "Tg0H"] : ["Tg1U", "Tg1k"]
            return (["Te05", "Te09", "Te0H", "Te0S", "Tp01", "Tp05", "Tp09", "Tp0D", "Tp0V", "Tp0Y", "Tp0b", "Tp0e"],
                    ["Tg0K", "Tg0L", "Tg0d", "Tg0e", "Tg0j", "Tg0k"] + extra)
        case "M5":
            return (["Tp00", "Tp04", "Tp08", "Tp0C", "Tp0G", "Tp0K", "Tp0O", "Tp0R", "Tp0U", "Tp0X", "Tp0a", "Tp0d", "Tp0g", "Tp0j", "Tp0m", "Tp0p", "Tp0u", "Tp0y"],
                    ["Tg0U", "Tg0X", "Tg0d", "Tg0g", "Tg0j", "Tg1Y", "Tg1c", "Tg1g"])
        case "M6":
            return (["Tp0j", "Tp0g", "Tp09", "Tp07", "Tp0m", "Tp0L", "Tp0I", "Tp0d", "Tp0E", "Tp0G", "Tp0b", "Tp05", "Te07", "Te08", "Te09", "Te0c", "Te0h", "Te0i"],
                    ["Tg1e", "Tg0d", "Tg0c", "Tg0b", "Tg1c", "Tg1d", "Tg07", "Tg1f", "Tg09", "Tg0a", "Tg1g", "Tg1h"])
        default: return ([], [])
        }
        #endif
    }
}
