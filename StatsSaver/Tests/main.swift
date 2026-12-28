import AppKit
import ScreenSaver

func check(_ condition: Bool, _ message: String) {
    if !condition { fatalError(message) }
}

let manager = FileManager.default
let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? manager.removeItem(at: root) }
let now = Date()
if CommandLine.arguments[1] == "request" {
    DistributedNotificationCenter.default().postNotificationName(Notification.Name(CommandLine.arguments[2]), object: nil,
                                                                  userInfo: nil, deliverImmediately: true)
    exit(0)
}

var sample = Snapshot()
sample.time = now
sample.boot = now.addingTimeInterval(-290000)
sample.record(.cpu, [0.42], interval: 2, at: now)
sample.record(.gpu, [1.3], interval: 2, at: now)
sample.record(.fans, [0, 1622], interval: 1, at: now)
sample.record(.cpuTemperature, [56], interval: 1, at: now.addingTimeInterval(-30))
sample.record(.watts, [.nan], interval: 1, at: now)
let encoded = try JSONEncoder().encode(sample)
let validated = Snapshot.decode(encoded, now: now)
check(validated?[.cpu] == 0.42 && validated?[.fans] == 0, "Valid samples or a stopped fan were lost")
check(validated?[.gpu] == nil && validated?[.watts] == nil && validated?[.cpuTemperature] == nil, "Invalid or stale reading")
check(Snapshot.decode(encoded, now: now.addingTimeInterval(7)) == nil, "Expired frame accepted")
check(Snapshot.decode(encoded, now: now.addingTimeInterval(-7)) == nil, "Future frame accepted")
check(Snapshot.decode(Data(repeating: 1, count: 65537), now: now) == nil, "Oversized frame accepted")
sample.version = 2
check(Snapshot.decode(try JSONEncoder().encode(sample), now: now) == nil, "Unknown schema accepted")
sample.version = 1
sample.disabled = ["CPU"]
let disabled = Snapshot.decode(try JSONEncoder().encode(sample), now: now)
check(disabled?[.cpu] == nil && disabled?[.fans] == 0, "A disabled module kept publishing")
sample.disabled = []

var history = History()
for index in 0..<170 {
    sample.time = now.addingTimeInterval(Double(index - 169) * 2)
    let base = 0.32 + 0.18 * sin(Double(index) * 0.8) + 0.09 * sin(Double(index) * 1.3)
    let fields: [SaverMetric: Double] = [
        .gpu: base, .gpuTemperature: 49, .cpuTemperature: 55, .memoryUsed: 9.1e9, .memoryTotal: 17179869184,
        .pressure: 1, .diskUsed: 328e9, .diskTotal: 512e9, .watts: 24.6, .read: base * 1e8,
        .write: (0.7 - base) * 1e7, .download: base * 1e7, .upload: (0.8 - base) * 1e6
    ]
    for (field, value) in fields { sample.record(field, [value], interval: 2, at: sample.time) }
    sample.record(.cores, [0.1, 0.3, 0.4, 0.8, 0.1, 0.22], interval: 2, at: sample.time)
    history.append(sample, minutes: 5)
}
check(history.frames.count == 150, "History grew beyond five minutes")
var delayed = History()
for index in 0..<40 {
    var frame = sample
    frame.time = now.addingTimeInterval(Double(index) * 4)
    delayed.append(frame, minutes: 1)
}
check(delayed.frames.count == 15, "Delayed frames stretched the selected time window")
var settings = Preferences()
check(settings.rows.last?.enabled == false && !settings.fans, "Expected CPU and fans off")
let suite = "StatsSaverTests." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
settings.rows[4].enabled = true
settings.rows[4].usage = false
settings.rows[4].cores = false
settings.rows.swapAt(0, 4)
settings.save(defaults)
let saved = Preferences.load(defaults)
check(saved.rows[0].id == .cpu && saved.rows[0].visible && !saved.rows[0].showsUsage, "Temperature-only setting failed")
check(saved.rows[4].temperature, "GPU temperature was coupled to CPU")
var bars = Preferences()
bars.rows[0].bars = true
bars.rows[1].bars = true

let request = Notification.Name(suite)
let publisher = SaverPublisher(directory: root, request: request)
UserDefaults.standard.register(defaults: ["StatsSaverEnabled": true])
publisher.start(boot: sample.boot)
publisher.record([.gpu: [0.56], .cpuTemperature: [52]], interval: 1)
let file = root.appendingPathComponent(Snapshot.filename)
check(!manager.fileExists(atPath: file.path), "Unexpected writes while idle")
let process = Process()
process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
process.arguments = ["request", suite]
try process.run()
let deadline = Date().addingTimeInterval(4)
while !manager.fileExists(atPath: file.path) && Date() < deadline {
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
}
process.waitUntilExit()
check(Feed.readFile(file)?[.gpu] == 0.56, "Cross-process snapshot request failed")
let attributes = try manager.attributesOfItem(atPath: file.path)
check((attributes[.posixPermissions] as? Int) == 0o600, "Snapshot permissions")
let link = root.appendingPathComponent("link")
try manager.createSymbolicLink(at: link, withDestinationURL: file)
check(Feed.readFile(link) == nil, "Followed symlink")

_ = NSApplication.shared
for (name, config) in [("dashboard", Preferences()), ("temperature", settings), ("bars", bars)] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1440, pixelsHigh: 900, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
    context.translateBy(x: 0, y: 900)
    context.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    Dashboard(settings: config, history: history, now: now).draw(in: CGRect(x: 0, y: 0, width: 1440, height: 900), reduceMotion: true)
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/StatsSaver/" + name + ".png"))
}
sample.diskGeneration += 1
sample.time = now.addingTimeInterval(2)
history.append(sample, minutes: 1)
check(history.frames.count == 30 && history.series(.read).first! == nil, "Mixed volume histories")
sample.time = now.addingTimeInterval(22)
history.append(sample, minutes: 1)
check(history.frames.count == 1, "History did not reset after wake")
history.append(nil, minutes: 1)
check(history.frames.isEmpty, "Missing feed still displayed")

let bundle = Bundle(path: CommandLine.arguments[1])!
let type = bundle.principalClass as! ScreenSaverView.Type
for preview in [true, false] {
    let size = preview ? CGSize(width: 320, height: 200) : CGSize(width: 1920, height: 1080)
    let view = type.init(frame: CGRect(origin: .zero, size: size), isPreview: preview)!
    check(view.hasConfigureSheet && view.configureSheet != nil, "Missing saver options")
    view.startAnimation()
    view.animateOneFrame()
    view.stopAnimation()
}
print("Passed snapshot, IPC, history, preferences, drawing and bundle lifecycle checks.")
