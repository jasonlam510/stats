import ScreenSaver
import SwiftUI

@objc(StatsSaverView)
final class StatsSaverView: ScreenSaverView {
    private static let defaults = ScreenSaverDefaults(forModuleWithName: "io.github.jasonlam510.StatsSaver")
    private static let reader = DispatchQueue(label: "StatsSaver.read", qos: .utility)
    private static let monitors = NSHashTable<Monitor>.weakObjects()
    private var monitor: Monitor?
    private var settings = Preferences.load(StatsSaverView.defaults)
    private var history = History()
    private var lastRequest = -Double.infinity
    private var session = 0
    private var pending = false
    private var sheet: NSWindow?
    
    override var isFlipped: Bool { true }
    override var hasConfigureSheet: Bool { true }
    
    override var configureSheet: NSWindow? {
        if let sheet { return sheet }
        let editor = SaverOptions(settings: settings) { [weak self] changes in
            guard let self, let sheet = self.sheet else { return }
            if let changes {
                self.settings = changes
                changes.save(Self.defaults)
                self.clearSession()
                if self.isAnimating { self.refresh() }
                self.needsDisplay = true
            }
            sheet.sheetParent?.endSheet(sheet)
            self.sheet = nil
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: editor))
        window.isReleasedWhenClosed = false
        window.styleMask = [.titled]
        sheet = window
        return window
    }
    
    override func startAnimation() {
        super.startAnimation()
        animationTimeInterval = 1
        settings = Preferences.load(Self.defaults)
        refresh()
    }
    
    override func stopAnimation() {
        clearSession()
        super.stopAnimation()
    }
    
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil && isAnimating { stopAnimation() }
    }
    
    private func clearSession() {
        monitor = nil
        session += 1
        pending = false
        lastRequest = -.infinity
        history = History()
    }
    
    override func animateOneFrame() {
        if isAnimating { refresh() }
    }
    
    private func refresh() {
        needsDisplay = true
        let time = ProcessInfo.processInfo.systemUptime
        guard !pending, time - lastRequest >= 1.9 else { return }
        pending = true
        lastRequest = time
        let generation = session
        // Only animating views retain the shared monitor and its IOKit handles.
        let sampler = monitor ?? Self.monitors.allObjects.first { $0.matches(settings) } ?? Monitor(settings)
        if monitor == nil {
            monitor = sampler
            Self.monitors.add(sampler)
        }
        Self.reader.async { [weak sampler, weak self] in
            guard let sampler else { return }
            let data = sampler.sample()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.session == generation else { return }
                self.pending = false
                self.history.append(data, minutes: self.settings.minutes)
                self.needsDisplay = true
            }
        }
    }
    
    override func draw(_ rect: NSRect) {
        Dashboard(settings: settings, history: history, now: Date()).draw(
            in: bounds, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
    }
}
