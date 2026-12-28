import Foundation

enum Widget: String, Codable, CaseIterable {
    case gpu = "GPU"
    case memory = "Memory"
    case disk = "Disk activity"
    case network = "Network"
    case cpu = "CPU"
    
    var metrics: [SaverMetric] {
        switch self {
        case .gpu: return [.gpu]
        case .memory: return [.memoryUsed]
        case .disk: return [.read, .write]
        case .network: return [.download, .upload]
        case .cpu: return [.cpu]
        }
    }
}

struct Row: Codable, Identifiable {
    var id: Widget
    var enabled = true
    var graph = true
    var bars = false
    var usage = true
    var temperature = true
    var cores = false
    
    var processor: Bool { id == .cpu || id == .gpu }
    var showsUsage: Bool { !processor || usage }
    var showsCores: Bool { id == .cpu && cores }
    var visible: Bool { enabled && (showsUsage || showsCores || temperature) }
}

struct Preferences: Codable {
    var rows = Widget.allCases.map { Row(id: $0, enabled: $0 != .cpu, cores: $0 == .cpu) }
    var capacity = true
    var power = true
    var uptime = true
    var fans = false
    var seconds = true
    var minutes = 2
    var folderBookmark: Data?
    
    static func load(_ defaults: UserDefaults?) -> Self {
        guard let data = defaults?.data(forKey: "dashboard.v1"),
              let value = try? JSONDecoder().decode(Self.self, from: data),
              [1, 2, 5].contains(value.minutes), value.rows.count == Widget.allCases.count,
              Set(value.rows.map(\.id)) == Set(Widget.allCases) else { return Self() }
        return value
    }
    
    func save(_ defaults: UserDefaults?) {
        defaults?.set(try? JSONEncoder().encode(self), forKey: "dashboard.v1")
        defaults?.synchronize()
    }
}

struct History {
    private(set) var frames: [Snapshot] = []
    
    mutating func append(_ frame: Snapshot?, minutes: Int) {
        guard let frame else { frames.removeAll(); return }
        if let last = frames.last {
            if frame.time == last.time { return }
            if !(0...6).contains(frame.time.timeIntervalSince(last.time)) || frame.boot != last.boot {
                frames.removeAll()
            }
        }
        frames.removeAll { frame.time.timeIntervalSince($0.time) >= Double(minutes) * 60 }
        frames.append(frame)
        let count = min(150, max(1, minutes * 30))
        if frames.count > count { frames.removeFirst(frames.count - count) }
    }
    
    func series(_ metric: SaverMetric) -> [Double?] {
        let generation = frames.last?.diskGeneration
        return frames.map { frame in
            if metric == .read || metric == .write {
                guard frame.diskGeneration == generation else { return nil }
            }
            return frame[metric]
        }
    }
}

enum Feed {
    static func request() {
        let center = DistributedNotificationCenter.default()
        center.postNotificationName(Snapshot.request, object: nil, userInfo: nil, deliverImmediately: true)
    }
    
    static func read(bookmark: Data?) -> Snapshot? {
        // The host's NSHomeDirectory can refer to its sandbox container.
        var stale = false
        let scoped = bookmark.flatMap {
            try? URL(resolvingBookmarkData: $0, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
        }
        let access = scoped?.startAccessingSecurityScopedResource() ?? false
        defer { if access { scoped?.stopAccessingSecurityScopedResource() } }
        guard let home = NSHomeDirectoryForUser(NSUserName()) else { return nil }
        let folder = scoped ?? URL(fileURLWithPath: home).appendingPathComponent(Snapshot.folder)
        return readFile(folder.appendingPathComponent(Snapshot.filename))
    }
    
    static func readFile(_ file: URL) -> Snapshot? {
        let fd = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_uid == getuid(),
              info.st_size <= Snapshot.maxSize, let data = try? handle.read(upToCount: Snapshot.maxSize + 1) else { return nil }
        return Snapshot.decode(data, now: Date())
    }
}
