import Foundation

// Shared by Kit and the saver. Only numeric readings cross the process boundary.
public enum SaverMetric: String, Codable {
    case cpu, cores, cpuTemperature, gpu, gpuTemperature
    case memoryUsed, memoryTotal, pressure, diskUsed, diskTotal
    case read, write, download, upload, watts, fans
    
    var source: String {
        switch self {
        case .cpu, .cores: return "CPU"
        case .gpu: return "GPU"
        case .memoryUsed, .memoryTotal, .pressure: return "RAM"
        case .diskUsed, .diskTotal, .read, .write: return "Disk"
        case .download, .upload: return "Network"
        case .cpuTemperature, .gpuTemperature, .watts, .fans: return "Sensors"
        }
    }
}

struct Snapshot: Codable {
    struct Sample: Codable {
        let time: Date
        let lifetime: TimeInterval
        let values: [Double]
    }
    
    static let request = Notification.Name("io.github.jasonlam510.StatsSaver.request.v1")
    static let folder = "Library/Caches/io.github.jasonlam510.StatsSaver"
    static let filename = "snapshot.json"
    static let maxSize = 64 * 1024
    var version = 1
    var time = Date()
    var boot: Date?
    var diskGeneration = 0
    var disabled: [String] = []
    var samples: [SaverMetric: Sample] = [:]
    
    mutating func record(_ metric: SaverMetric, _ values: [Double], interval: Double, at date: Date) {
        guard !values.isEmpty, values.count <= 512, values.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            samples[metric] = nil
            return
        }
        samples[metric] = Sample(time: date, lifetime: max(6, min(300, interval) * 2.5), values: values)
    }
    
    subscript(_ metric: SaverMetric) -> Double? { samples[metric]?.values.first }
    
    static func decode(_ data: Data, now: Date) -> Snapshot? {
        guard data.count <= maxSize, var result = try? JSONDecoder().decode(Self.self, from: data),
              result.version == 1, (0...6).contains(now.timeIntervalSince(result.time)) else { return nil }
        result.samples = result.samples.filter { metric, sample in
            guard !result.disabled.contains(metric.source),
                  (0...750).contains(sample.lifetime), (0...sample.lifetime).contains(now.timeIntervalSince(sample.time)),
                  !sample.values.isEmpty, sample.values.count <= 512 else { return false }
            return sample.values.allSatisfy { value in
                guard value.isFinite && value >= 0 else { return false }
                switch metric {
                case .cpu, .cores, .gpu: return value <= 1
                case .cpuTemperature, .gpuTemperature: return (1...130).contains(value)
                default: return value < 1e18
                }
            }
        }
        return result
    }
}
