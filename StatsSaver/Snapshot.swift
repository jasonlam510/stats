import Foundation

enum SaverMetric {
    case cpu, cores, cpuTemperature, gpu, gpuTemperature
    case memoryUsed, memoryTotal, pressure, diskUsed, diskTotal
    case read, write, download, upload, watts, fans
}

struct Snapshot {
    var time = Date()
    var boot: Date?
    var diskGeneration = 0
    private(set) var samples: [SaverMetric: [Double]] = [:]
    
    mutating func record(_ metric: SaverMetric, _ values: [Double]) {
        guard !values.isEmpty, values.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return }
        switch metric {
        case .cpu, .cores, .gpu: guard values.allSatisfy({ $0 <= 1 }) else { return }
        case .cpuTemperature, .gpuTemperature: guard values.allSatisfy({ (10...120).contains($0) }) else { return }
        default: break
        }
        samples[metric] = values
    }
    
    subscript(_ metric: SaverMetric) -> Double? { samples[metric]?.first }
}

extension Preferences {
    var metrics: Set<SaverMetric> {
        var result = Set<SaverMetric>()
        for row in rows where row.visible {
            if row.showsUsage { result.formUnion(row.id.metrics) }
            if row.showsCores { result.insert(.cores) }
            if row.id == .memory { result.formUnion([.memoryTotal, .pressure]) }
            if row.processor && row.temperature { result.insert(row.id == .cpu ? .cpuTemperature : .gpuTemperature) }
        }
        if capacity { result.formUnion([.diskUsed, .diskTotal]) }
        if power { result.insert(.watts) }
        if fans { result.insert(.fans) }
        return result
    }
}
