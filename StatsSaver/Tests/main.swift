import AppKit
import ScreenSaver

func check(_ condition: Bool, _ message: String) {
    if !condition { fatalError(message) }
}

let now = Date()
var sample = Snapshot()
sample.time = now
sample.boot = now.addingTimeInterval(-290000)
sample.record(.cpu, [0.42])
sample.record(.gpu, [1.3])
sample.record(.fans, [0, 1622])
sample.record(.cpuTemperature, [160])
sample.record(.watts, [.nan])
check(sample[.cpu] == 0.42 && sample[.fans] == 0, "Valid samples or a stopped fan were lost")
check(sample[.gpu] == nil && sample[.watts] == nil && sample[.cpuTemperature] == nil, "Invalid reading")
var rates = CounterRates()
check(rates.update("en0", 0, 100, at: 2) == nil, "First counter must be a baseline")
let next = rates.update("en0", 2000, 100, at: 4)
check(next?.0 == 1000 && next?.1 == 0, "Rates must use elapsed seconds, including idle counters")
check(rates.update("en1", 10000, 200, at: 5) == nil, "Mixed interface counters")
check(rates.update("en1", 200, 150, at: 6) == nil, "Regressed counter")
check(rates.update("en1", 300, 170, at: 20) == nil, "Missed wake baseline")

var history = History()
for index in 0..<170 {
    sample.time = now.addingTimeInterval(Double(index - 169) * 2)
    let base = 0.32 + 0.18 * sin(Double(index) * 0.8) + 0.09 * sin(Double(index) * 1.3)
    let fields: [SaverMetric: Double] = [
        .gpu: base, .gpuTemperature: 49, .cpuTemperature: 55, .memoryUsed: 9.1e9, .memoryTotal: 17179869184,
        .pressure: 1, .diskUsed: 328e9, .diskTotal: 512e9, .watts: 24.6, .read: base * 1e8,
        .write: (0.7 - base) * 1e7, .download: base * 1e7, .upload: (0.8 - base) * 1e6
    ]
    for (field, value) in fields { sample.record(field, [value]) }
    sample.record(.cores, [0.1, 0.3, 0.4, 0.8, 0.1, 0.22])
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

check(saved.metrics.contains(.cpuTemperature) && !saved.metrics.contains(.cpu) && !saved.metrics.contains(.cores), "Hidden CPU metrics sampled")
var liveSettings = Preferences()
liveSettings.rows[4].enabled = true
liveSettings.fans = true
let monitor = Monitor(liveSettings)
let baseline = monitor.sample()
check(baseline[.cpu] == nil && baseline[.read] == nil && baseline[.upload] == nil, "Missing first-sample baseline")
check(monitor.sample().time == baseline.time, "Duplicate collection across displays")
Thread.sleep(forTimeInterval: 2)
let live = monitor.sample()
check(live[.cpu] != nil && live[.memoryUsed] != nil && live[.diskTotal] != nil, "Missing local CPU, memory or capacity")
print("Live channels:", live.samples.keys.map { String(describing: $0) }.sorted().joined(separator: ", "))
for index in liveSettings.rows.indices { liveSettings.rows[index].enabled = false }
liveSettings.power = false
liveSettings.fans = false
liveSettings.capacity = false
liveSettings.uptime = false
check(!monitor.matches(liveSettings), "Incompatible monitor reused across displays")
let clockOnly = Monitor(liveSettings).sample()
check(clockOnly.samples.isEmpty && clockOnly.boot == nil, "Unrequested metrics were sampled")

if CommandLine.arguments.contains("--deny-smc") {
    check(live[.watts] == nil && live[.fans] == nil && live[.cpuTemperature] == nil && live[.gpuTemperature] == nil, "Denied SMC data still displayed")
    print("SMC access denied. Other monitoring still works.")
    exit(0)
}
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
check(history.frames.isEmpty, "Stopped session still displayed")

let bundle = Bundle(path: CommandLine.arguments[1])!
let type = bundle.principalClass as! ScreenSaverView.Type
for preview in [true, false] {
    let size = preview ? CGSize(width: 320, height: 200) : CGSize(width: 1920, height: 1080)
    let view = type.init(frame: CGRect(origin: .zero, size: size), isPreview: preview)!
    check(view.hasConfigureSheet && view.configureSheet != nil, "Missing saver options")
    view.startAnimation()
    view.animateOneFrame()
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    view.stopAnimation()
}
print("Passed standalone sampling, counter, history, preferences, drawing and bundle lifecycle checks.")
