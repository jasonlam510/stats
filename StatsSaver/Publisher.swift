import Foundation

public final class SaverPublisher {
    public static let shared = SaverPublisher()
    
    private let queue = DispatchQueue(label: "Stats.SaverPublisher", qos: .utility)
    private let directory: URL
    private let request: Notification.Name
    private var snapshot = Snapshot()
    private var disk: String?
    private var previousNetworkTime: TimeInterval?
    private var lastWrite = -Double.infinity
    private var observer: NSObjectProtocol?
    public private(set) var enabled = false
    
    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(Snapshot.folder),
         request: Notification.Name = Snapshot.request) {
        self.directory = directory
        self.request = request
    }
    
    // Called once on app startup, before readers mount. No periodic writer.
    public func start(boot: Date?, disabled: @escaping () -> [String] = { [] }) {
        guard UserDefaults.standard.bool(forKey: "StatsSaverEnabled"), observer == nil else { return }
        snapshot.boot = boot
        enabled = true
        observer = DistributedNotificationCenter.default().addObserver(forName: request, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let inactive = disabled()
            self.queue.async {
                self.snapshot.disabled = inactive
                self.publish()
            }
        }
    }
    
    public func record(_ metrics: [SaverMetric: [Double]], interval: Double?, diskID: String? = nil) {
        guard enabled else { return }
        let now = Date()
        queue.async {
            if let diskID, self.disk != diskID {
                self.disk = diskID
                self.snapshot.diskGeneration += 1
                for key in [SaverMetric.read, .write, .diskUsed, .diskTotal] { self.snapshot.samples[key] = nil }
            }
            for (metric, values) in metrics {
                self.snapshot.record(metric, values, interval: interval ?? 1, at: now)
            }
        }
    }
    
    public func network(download: Int64, upload: Int64, interval: Double?, valid: Bool) {
        guard enabled else { return }
        let now = Date()
        let time = ProcessInfo.processInfo.systemUptime
        queue.async {
            defer { self.previousNetworkTime = time }
            let elapsed = time - (self.previousNetworkTime ?? time)
            guard valid, elapsed > 0, elapsed < max(6, (interval ?? 1) * 3) else {
                self.snapshot.samples[.download] = nil
                self.snapshot.samples[.upload] = nil
                return
            }
            self.snapshot.record(.download, [Double(download) / elapsed], interval: interval ?? 1, at: now)
            self.snapshot.record(.upload, [Double(upload) / elapsed], interval: interval ?? 1, at: now)
        }
    }
    
    private func publish() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastWrite >= 1 else { return }
        lastWrite = now
        snapshot.time = Date()
        do {
            try Self.write(snapshot, to: directory)
        } catch {
            NSLog("StatsSaver snapshot unavailable: %@", error.localizedDescription)
        }
    }
    
    static func write(_ snapshot: Snapshot, to directory: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let path = directory.appendingPathComponent(Snapshot.filename)
        let data = try JSONEncoder().encode(snapshot)
        let temp = directory.appendingPathComponent(UUID().uuidString)
        guard manager.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        if rename(temp.path, path.path) != 0 {
            let error = NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            try? manager.removeItem(at: temp)
            throw error
        }
    }
}
