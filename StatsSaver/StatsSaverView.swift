import ScreenSaver
import SwiftUI

@objc(StatsSaverView)
final class StatsSaverView: ScreenSaverView {
    private static let defaults = ScreenSaverDefaults(forModuleWithName: "io.github.jasonlam510.StatsSaver")
    private static let reader = DispatchQueue(label: "StatsSaver.read", qos: .utility)
    private static var requestTime = -Double.infinity
    private static var subscribers: [(Snapshot?) -> Void] = []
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
        let editor = SaverOptions(settings: settings, disabled: history.frames.last?.disabled ?? []) { [weak self] changes in
            guard let self, let sheet = self.sheet else { return }
            if let changes {
                self.settings = changes
                changes.save(Self.defaults)
                self.clearSession()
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
        Self.subscribers.append { [weak self] data in
            guard let self, self.session == generation else { return }
            self.pending = false
            self.history.append(data, minutes: self.settings.minutes)
            self.needsDisplay = true
        }
        guard Self.subscribers.count == 1 else { return }
        // Multiple views may be hosted in one process. Give Stats time to replace the file.
        let request = time - Self.requestTime >= 1.5
        if request {
            Self.requestTime = time
            Feed.request()
        }
        let bookmark = settings.folderBookmark
        Self.reader.asyncAfter(deadline: .now() + (request ? 0.15 : 0)) {
            let data = Feed.read(bookmark: bookmark)
            DispatchQueue.main.async {
                let callbacks = Self.subscribers
                Self.subscribers.removeAll()
                callbacks.forEach { $0(data) }
            }
        }
    }
    
    override func draw(_ rect: NSRect) {
        Dashboard(settings: settings, history: history, now: Date()).draw(
            in: bounds, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        )
    }
}
