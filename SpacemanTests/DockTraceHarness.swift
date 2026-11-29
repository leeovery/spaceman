//
//  DockTraceHarness.swift
//  SpacemanTests
//
//  The Mission Control labels' tracker on fakes as on macOS 26, where the Dock draws the Spaces Bars, driven through
//  a script of what the user, the window server, the trackpad and the Dock do, a frame at a time, for a golden trace.
//

import AppKit
import XCTest
@testable import Spaceman

/// The tracker on fakes, turned on as on macOS 26, driven over fake time with display frames `frameRate` times a
/// second, each a frame ahead of the screen, and the poll run on its schedule. The Dock is read as `DockReader` reads
/// it, by `FakeDockReader`. Every moment driven, and all the tracker draws and asks then, is written to `log`. The
/// debug recording stays off, as it is but while debugging: with it on, the tracker has the Spaces Bars read by probes
/// no fake stands in for.
///
/// A step scripted at a frame's instant runs before that frame. While a frame waits on the Dock reader the main
/// thread is blocked, so no step may fall inside a read the wait landed ahead of the time; one that does fails its
/// test. A Dock change scripted on a frame's instant is dated, by the reading that shows it, from the answer of the
/// read before: the worst case of that dating window.
///
/// The inputs a script hands the fake Dock are checked against its geometry: a thumbnail magnified must be the one
/// under the pointer, a click on a thumbnail or its close button must land on it as the Dock shows it, and a look or
/// strip a capture hands back must take in the caption it covers.
final class TraceHarness {

    let system: FakeSystem
    let swipe: TracingSwipe
    let clock = FakeFrameClock()
    let log: TraceLog
    private(set) var dock: FakeDockReader!
    let frameDuration: TimeInterval
    private(set) var labels: MissionControlLabels!
    private var reader: TracingReader!
    private var overlay: TracingOverlay!
    private var environment: TrackerEnvironment!
    /// Each display's spaces as Mission Control shows them, left to right.
    private(set) var spaces: [CGDirectDisplayID: [String]]
    private let start: TimeInterval
    /// How many frames have come, and when each poll scheduled next runs, by its place among the polls.
    private var frames = 0
    private var nextPolls: [Int: TimeInterval] = [:]
    private var answeredLookCaptures: Set<Int> = []
    private var stripCapturesDone = 0

    /// Mail, Code and Music named and coloured on the primary, Notes, Photos and Chat on the built-in, the rest never
    /// named; Music and Notes the current spaces.
    static let storedNames = [
        "101": SpaceNameInfo(spaceNum: 1, spaceName: "Mail", spaceLabel: "1", colorHex: "E5484D"),
        "102": SpaceNameInfo(spaceNum: 2, spaceName: "Code", spaceLabel: "2", colorHex: "3E63DD"),
        "103": SpaceNameInfo(spaceNum: 3, spaceName: "Music", spaceLabel: "3", colorHex: "30A46C"),
        "201": SpaceNameInfo(spaceNum: 1, spaceName: "Notes", spaceLabel: "1", colorHex: "8E4EC6"),
        "203": SpaceNameInfo(spaceNum: 3, spaceName: "Photos", spaceLabel: "3", colorHex: "F76B15"),
        "206": SpaceNameInfo(spaceNum: 6, spaceName: "Chat", spaceLabel: "6", colorHex: "12A594"),
    ]

    /// `desktops` desktops on the first of `screens`, spaces 101 on, and `otherDesktops` on each other, 201 on,
    /// drawn in `style`, `frameRate` frames a second; the window server telling of Mission Control or not, and the
    /// labels turned on when the trace starts unless not `on`.
    init(
        defaults: UserDefaults, desktops: Int, style: MissionControlLabelStyle,
        screens: [ScreenInfo] = [FakeSystem.screen], otherDesktops: Int = 4, frameRate: Double = 60,
        windowServerTells: Bool = true, on: Bool = true
    ) {
        system = FakeSystem(defaults: defaults, screens: screens)
        system.labelStyle = style
        system.storedNames = Self.storedNames
        system.takesWindowServerEvents = windowServerTells
        // As before Screen Recording is granted: the native look asks for it.
        system.needsScreenRecording = style == .nativeLook
        frameDuration = 1 / frameRate
        var spaces: [CGDirectDisplayID: [String]] = [:]
        for (index, screen) in screens.enumerated() {
            let count = index == 0 ? desktops : otherDesktops
            spaces[screen.displayID] = (1...count).map { "\(100 * (index + 1) + $0)" }
        }
        self.spaces = spaces
        system.currentSpaceIDs = Set(["103", "201"].filter { id in spaces.values.contains { $0.contains(id) } })
        system.backgrounds = Dictionary(uniqueKeysWithValues: screens.enumerated().map { index, screen in
            (CaptionLooks.screenKey(screen.frame), index == 0 ? "hills" : "sea")
        })
        start = system.now
        log = TraceLog(origin: start)
        swipe = TracingSwipe(log: log)
        let system = system
        dock = FakeDockReader(
            now: { system.now }, spaces: { [unowned self] in self.spaces[$0] ?? [] },
            storedNames: { system.storedNames })
        dock.onRead = { [log] in log.call($0) }
        dock.seconds = { [log] in log.seconds($0) }
        reader = TracingReader(dock, log: log)
        let format = TraceFormat(
            log: log, style: { [unowned self] in self.labels.labelStyle }, name: system.text.name(of:),
            strip: FakeCaptures.strip(of:))
        overlay = TracingOverlay(format: format) { [unowned self] in self.clock.targetTime ?? self.system.now }
        environment = system.environment().tracing(to: log, format: format)
        environment.spacesBarIsInDock = true
        environment.showsMissionControl = { [dock] _ in dock.answersMissionControl }
        for (display, shown) in spaces {
            if let current = shown.first(where: system.currentSpaceIDs.contains) { dock.select(current, on: display) }
        }
        labels = MissionControlLabels(
            environment: environment, overlay: overlay, swipe: swipe, reader: reader, clock: clock)
        if on { labelsOn(at: 0) }
    }

    // MARK: Time

    /// Runs the display's frames and the polls due until `ms` into the trace, in turn, and moves the time there.
    func wait(until ms: Double) {
        let target = start + ms / 1000
        guard target >= system.now - 1e-9 else {
            return XCTFail("A script runs forwards in time: \(ms)ms is before \(log.seconds(system.now))s")
        }
        while true {
            let frameAt = start + Double(frames + 1) * frameDuration
            let poll = nextPoll()
            // What a script does at a frame's or a poll's instant comes first, as an event handled before the
            // display link fires.
            if let poll, poll.time < frameAt - 1e-9, poll.time < target - 1e-9 {
                system.now = poll.time
                nextPolls[poll.index] = poll.time + system.polls[poll.index].interval
                step("poll", scripted: false) { system.polls[poll.index].poll() }
            } else if frameAt < target - 1e-9 {
                system.now = frameAt
                frames += 1
                frame()
            } else {
                break
            }
        }
        system.now = target
    }

    /// The poll due soonest, and when, of those scheduled and not stopped.
    private func nextPoll() -> (index: Int, time: TimeInterval)? {
        system.polls.indices.filter { !system.polls[$0].stopped }.map { index in
            (index, nextPolls[index] ?? system.polls[index].since + system.polls[index].interval + Self.pollLate)
        }.min { $0.time < $1.time }
    }

    /// How late each poll runs, within its timer's tolerance, so none falls on a display frame (invented).
    private static let pollLate: TimeInterval = 0.003

    /// One display frame, if the tracker's clock is running, reaching the screen a frame from now.
    private func frame() {
        guard clock.isRunning else { return }
        step("frame", scripted: false) { clock.frame(target: system.now + frameDuration, duration: frameDuration) }
    }

    /// A moment: written to the trace, acted, and the work it handed the queues run, and what that work hands on,
    /// until neither has any left, as the run loop would.
    private func step(_ what: String, scripted: Bool = true, _ action: () -> Void) {
        if system.now <= dock.answeredAhead + 1e-9 {
            let fix = scripted ? "move it off the wait" : "the harness runs it while the main thread is still blocked"
            XCTFail("\(what) at \(log.seconds(system.now)) falls inside a frame's wait, which landed a read answered "
                    + "at \(log.seconds(dock.answeredAhead)): " + fix)
        }
        log.moment(system.now, what)
        action()
        repeat {
            system.main.drain()
            system.background.drain()
        } while !system.main.pending.isEmpty || !system.background.pending.isEmpty
    }

    // MARK: The labels

    // The preference's own observer answers on the real main queue, which a script never runs: each turn of it is
    // done here as the observer would do it.

    func labelsOn(at ms: Double) {
        wait(until: ms)
        step("labels on") {
            system.defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
            labels.start()
        }
    }

    func labelsOff(at ms: Double) {
        wait(until: ms)
        step("labels off") {
            system.defaults.set(false, forKey: MissionControlLabelStyle.namesShownKey)
            labels.stop()
        }
    }

    func styleChanged(to style: MissionControlLabelStyle, at ms: Double) {
        wait(until: ms)
        step("labels' style now \(style)") { system.labelStyle = style }
    }

    /// The space `id` named `name` from now, in its colour as it was.
    func named(_ id: String, _ name: String, at ms: Double) {
        wait(until: ms)
        step("space \(id) named \(name)") {
            dock.changing()
            let was = system.storedNames[id]
            system.storedNames[id] = SpaceNameInfo(
                spaceNum: was?.spaceNum ?? 0, spaceName: name, spaceLabel: was?.spaceLabel ?? "",
                colorHex: was?.colorHex)
        }
    }

    /// The first screen showing another background behind its bar from now.
    func backgroundChanged(to background: String, at ms: Double) {
        wait(until: ms)
        step("background now \(background)") {
            system.backgrounds[CaptionLooks.screenKey(system.screens[0].frame)] = background
        }
    }

    // MARK: The window server, the pointer and the trackpad

    /// The window server posting Mission Control's start, or its end, `ms` in.
    func windowServer(_ type: Int32, at ms: Double) {
        wait(until: ms)
        let name = type == WindowServerEvents.missionControlBegan ? "began" : "ended"
        step("window server \(type), Mission Control \(name)") { system.post(type) }
    }

    /// The pointer, in Accessibility's coordinates: y down from the first screen's top.
    var pointer: CGPoint {
        environment.axMouseLocation()
    }

    func movePointer(to point: CGPoint, at ms: Double) {
        wait(until: ms)
        step("pointer to \(TraceLog.number(point.x, 0)),\(TraceLog.number(point.y, 0))") {
            system.mouseLocation = NSPoint(x: point.x, y: (system.screens.first?.frame.maxY ?? 0) - point.y)
        }
    }

    /// A press and release where the pointer is.
    func click(at ms: Double) {
        wait(until: ms)
        step("click") {
            swipe.fake.press(at: pointer)
            swipe.fake.release(at: pointer)
        }
    }

    /// A press where the pointer is `ms` in, let go `hold` milliseconds later.
    func click(at ms: Double, holding hold: Double) {
        press(at: ms)
        release(at: ms + hold)
    }

    /// The bar the Dock shows now on `screen`.
    func shownBar(on screen: ScreenInfo = FakeSystem.screen) -> DockBar? {
        dock.shown.bars.first { $0.screen.displayID == screen.displayID }
    }

    /// The bar of thumbnails the Dock shows at rest on `screen`, in Mission Control, if it shows one.
    private func restingThumbnails(on screen: ScreenInfo) -> DockBar? {
        guard dock.shown.missionControl, dock.shown.retraction == 0, let bar = shownBar(on: screen), bar.expanded
        else { return nil }
        return bar
    }

    /// Where to click the close button of the thumbnail at `place` on `screen`, as the Dock shows it now: 4pt into its
    /// top-left corner.
    func closeButton(of place: Int, on screen: ScreenInfo = FakeSystem.screen) -> CGPoint {
        guard let corner = shownBar(on: screen)?.frames[place].origin else { return .zero }
        return CGPoint(x: corner.x + 4, y: corner.y + 4)
    }

    /// A click on the close button of the thumbnail at `place` on `screen`: fails the test unless the pointer is
    /// within `closeCornerReach` of that thumbnail's corner, as the Dock shows it at rest.
    func clickCloseButton(of place: Int, on screen: ScreenInfo = FakeSystem.screen, at ms: Double) {
        wait(until: ms)
        let reach = MissionControlLabels.closeCornerReach
        guard let bar = restingThumbnails(on: screen), bar.frames.indices.contains(place),
              abs(pointer.x - bar.frames[place].minX) <= reach, abs(pointer.y - bar.frames[place].minY) <= reach
        else {
            return XCTFail("The pointer at \(TraceLog.point(pointer)) isn't on thumbnail \(place + 1)'s close button")
        }
        click(at: ms)
    }

    /// A click on the thumbnail at `place` on `screen`, held `hold` milliseconds if given: fails the test unless the
    /// pointer is on it, as the Dock shows it at rest.
    func clickThumbnail(_ place: Int, on screen: ScreenInfo = FakeSystem.screen, holding hold: Double? = nil,
                        at ms: Double) {
        wait(until: ms)
        guard thumbnail(under: screen) == place else {
            return XCTFail("The pointer at \(TraceLog.point(pointer)) isn't on thumbnail \(place + 1)")
        }
        if let hold { click(at: ms, holding: hold) } else { click(at: ms) }
    }

    /// A click on the add button of `screen`'s bar: fails the test unless the pointer is on it, the bar at rest.
    func clickAddButton(on screen: ScreenInfo = FakeSystem.screen, at ms: Double) {
        wait(until: ms)
        guard let bar = restingThumbnails(on: screen), bar.addButton.contains(pointer) else {
            return XCTFail("The pointer at \(TraceLog.point(pointer)) isn't on the add button")
        }
        click(at: ms)
    }

    /// A press on a thumbnail, as a drag starts: fails the test unless the pointer is on one of `screen`'s, as the
    /// Dock shows them at rest.
    func press(at ms: Double, on screen: ScreenInfo = FakeSystem.screen) {
        wait(until: ms)
        if thumbnail(under: screen) == nil {
            XCTFail("The pointer at \(TraceLog.point(pointer)) is on no thumbnail to press")
        }
        step("press") { swipe.fake.press(at: pointer) }
    }

    /// The thumbnail under the pointer on `screen`'s bar at rest, if any.
    private func thumbnail(under screen: ScreenInfo) -> Int? {
        restingThumbnails(on: screen)?.frames.firstIndex { $0.contains(pointer) }
    }

    func release(at ms: Double) {
        wait(until: ms)
        step("release") { swipe.fake.release(at: pointer) }
    }

    func fingersDown(at ms: Double) {
        wait(until: ms)
        step("fingers down") {
            swipe.fake.gesture += 1
            swipe.fake.gestureStart = swipe.fake.currentRetraction()
            swipe.fake.isGestureActive = true
        }
    }

    /// The fingers having moved the bar to `retraction` of its height off the screen.
    func swipe(to retraction: CGFloat, at ms: Double) {
        wait(until: ms)
        step("swipe to r\(TraceLog.number(retraction, 2))") {
            swipe.fake.state = .swiping(retraction: retraction)
            swipe.fake.onSwipe?()
        }
    }

    /// The fingers lifting with the bar at `retraction`, last moving in `direction`: 1 off the screen, -1 onto it.
    func lift(at retraction: CGFloat, direction: CGFloat, velocity: Double, at ms: Double) {
        wait(until: ms)
        step("fingers lift at r\(TraceLog.number(retraction, 2))") {
            swipe.fake.isGestureActive = false
            swipe.fake.state = .released(
                time: system.now, retraction: retraction, direction: direction, velocity: velocity)
            swipe.fake.onSwipe?()
        }
    }

    // MARK: The Dock

    /// The Dock showing Mission Control's `bars`, `retraction` of their height off their screens. Fails the test if
    /// one magnifies a thumbnail other than the one under the pointer.
    func dockShows(_ bars: [DockBar], retraction: CGFloat = 0, at ms: Double) {
        wait(until: ms)
        for bar in bars where bar.magnified != nil && bar.magnified != magnifiedPlace(of: bar) {
            XCTFail("\(bar) at \(ms)ms, but the pointer at \(TraceLog.point(pointer)) is on "
                    + (magnifiedPlace(of: bar).map { "thumbnail \($0 + 1)" } ?? "none"))
        }
        let lifted = retraction == 0 ? "" : " at r\(TraceLog.number(retraction, 2))"
        step("dock shows " + bars.map(\.description).joined(separator: ", ") + lifted) {
            dock.show { shown in
                shown.bars = bars
                shown.retraction = retraction
                shown.missionControl = true
                for bar in bars { shown.lists[bar.screen.displayID] = spaces[bar.screen.displayID] }
            }
        }
    }

    /// `bar` with the thumbnail under the pointer magnified, as the Dock magnifies it.
    func magnifying(_ bar: DockBar) -> DockBar {
        var magnified = bar
        magnified.magnified = magnifiedPlace(of: bar)
        return magnified
    }

    /// The thumbnail the Dock magnifies on `bar` under the pointer, none with the pointer below the bar: the one
    /// whose frame, as the Dock shows that bar now, holds it across, else the one whose middle is nearest it with
    /// none magnified.
    private func magnifiedPlace(of bar: DockBar) -> Int? {
        let x = pointer.x
        guard pointer.y >= bar.frame.minY, pointer.y < bar.frame.minY + bar.height else { return nil }
        let showing = shownBar(on: bar.screen).flatMap { $0.expanded && $0.count == bar.count ? $0 : nil }
        return (showing ?? bar.unmagnified).place(holding: x) ?? bar.unmagnified.hovered(at: x)
    }

    /// The Dock's bars moved to `retraction` of their height off their screens.
    func dockSlides(to retraction: CGFloat, at ms: Double) {
        wait(until: ms)
        step("dock has the bars at r\(TraceLog.number(retraction, 2))") {
            dock.show { $0.retraction = retraction }
        }
    }

    /// The Dock with Mission Control gone from it.
    func dockShowsNoMissionControl(at ms: Double) {
        wait(until: ms)
        step("dock shows no Mission Control") { dock.show { $0.missionControl = false } }
    }

    /// The Dock moving its selection, and the pill, to `id`'s thumbnail on `display`, before macOS announces it.
    func dockSelects(_ id: String, on display: CGDirectDisplayID = FakeSystem.screen.displayID, at ms: Double) {
        wait(until: ms)
        step("dock selects \(id)") { dock.select(id, on: display) }
    }

    /// The Dock hung until `until` ms in: a call made before then waits for it, or times out first, as
    /// `FakeDockReader` has the call's element.
    func dockHangs(until: Double, at ms: Double) {
        wait(until: ms)
        step("dock hangs until \(log.seconds(start + until / 1000))") { dock.hang(until: start + until / 1000) }
    }

    /// The Dock busy until `until` ms in: it answers no read before then, each call slow but within the timeout.
    func dockBusy(until: Double, at ms: Double) {
        wait(until: ms)
        step("dock busy until \(log.seconds(start + until / 1000))") { dock.busy(until: start + until / 1000) }
    }

    /// The Dock answering each read `latency` milliseconds after it is asked for, from now.
    func dockAnswers(after latency: Double, at ms: Double) {
        wait(until: ms)
        step("dock answers \(TraceLog.number(latency, 0))ms after asked") { dock.answer(after: latency / 1000) }
    }

    // MARK: The spaces and the screens

    func addSpace(_ id: String, on display: CGDirectDisplayID = FakeSystem.screen.displayID, at ms: Double) {
        wait(until: ms)
        step("space \(id) added") {
            dock.changing()
            spaces[display, default: []].append(id)
        }
    }

    func removeSpace(at place: Int, on display: CGDirectDisplayID = FakeSystem.screen.displayID, at ms: Double) {
        wait(until: ms)
        step("space \(spaces[display]?[place] ?? "?") removed") {
            dock.changing()
            spaces[display]?.remove(at: place)
        }
    }

    func moveSpace(
        from place: Int, to newPlace: Int, on display: CGDirectDisplayID = FakeSystem.screen.displayID, at ms: Double
    ) {
        wait(until: ms)
        step("space \(spaces[display]?[place] ?? "?") moved to place \(newPlace + 1)") {
            guard var shown = spaces[display] else { return }
            shown.insert(shown.remove(at: place), at: newPlace)
            // The Dock reorders its own thumbnails as it drops one.
            dock.show { $0.lists[display] = shown }
            spaces[display] = shown
        }
    }

    /// The first screen's current space now `id`, the others' as they were, as macOS announces it: the Dock has
    /// selected it by then, if it hadn't already.
    func switchSpace(to id: String, at ms: Double) {
        wait(until: ms)
        step("active space now \(id)") {
            let display = system.screens.first?.displayID ?? FakeSystem.screen.displayID
            let first = spaces[display] ?? []
            system.currentSpaceIDs = system.currentSpaceIDs.subtracting(first).union([id])
            dock.select(id, on: display)
            labels.activeSpaceChanged()
        }
    }

    /// The screens changing, to `screens` where given, as macOS announces it.
    func screensChanged(to screens: [ScreenInfo]? = nil, at ms: Double) {
        wait(until: ms)
        step("screens changed") {
            if let screens { system.screens = screens }
            labels.reset(reason: "screens changed")
        }
    }

    /// The screens changing in the same turn of the run loop as the window server says Mission Control is starting.
    func screensChangedAsMissionControlBegins(at ms: Double) {
        wait(until: ms)
        step("screens changed, Mission Control began") {
            labels.reset(reason: "screens changed")
            system.post(WindowServerEvents.missionControlBegan)
        }
    }

    // MARK: What was kept, and captures

    /// What earlier runs kept, read back as at launch: `looks` by name for the names row on `looksOn`, the first
    /// screen unless given, `strips` for bars of thumbnails, and what is known of `magnifying` bars, each keyed as the
    /// tracker keys them.
    func readKept(
        looks: [String: NativeCaptionLook] = [:], looksOn looksScreen: ScreenInfo? = nil,
        strips: [(bar: DockBar, strip: CaptionStrip)] = [],
        magnifying: [(bar: DockBar, learned: BarMagnification.Learned)] = [], at ms: Double
    ) {
        wait(until: ms)
        let screen = looksScreen ?? system.screens[0]
        let display = screen.uuid ?? ""
        let shown = spaces[screen.displayID] ?? []
        let names = DockBar.names(shown.count, on: screen)
            .layout(spaces: shown, labelsUnnamed: true, storedNames: system.storedNames)
        let entries = looks.sorted { $0.key < $1.key }.compactMap { name, look -> CaptionLooks.ScreenLooks.Entry? in
            guard let caption = names.captions.first(where: { $0.name == name }) else { return nil }
            FakeCaptures.checkLook(look, for: CaptionToMatch(
                key: caption.spaceID, centre: caption.centre, barTop: screen.frame.minY, barBottom: names.frame.maxY,
                maxWidth: caption.maxWidth, covers: caption.covers, name: caption.name))
            let keys = CaptionLooks.keys(bar: names, caption: caption)
            let prefix = keys.screen.count + 1
            return CaptionLooks.ScreenLooks.Entry(
                exact: String(keys.exact.dropFirst(prefix)), name: String(keys.name.dropFirst(prefix)), look: look)
        }
        let learned = Dictionary(uniqueKeysWithValues: magnifying.map { bar, learned in
            let shown = spaces[bar.screen.displayID] ?? []
            let layout = bar.layout(spaces: shown, labelsUnnamed: true, storedNames: system.storedNames)
            return (BarKey.magnification(of: layout, display: bar.screen.uuid), learned)
        })
        let background = system.backgrounds[CaptionLooks.screenKey(screen.frame)] ?? ""
        let keptStrips = Dictionary(uniqueKeysWithValues: strips.map { bar, strip in
            let screen = bar.screen.frame
            let centre = CGPoint(x: 0, y: screen.minY + DockBar.thumbnails(bar.count, on: bar.screen, magnified: 0)
                .captionY(at: 0))
            FakeCaptures.checkStrip(strip, for: CaptionToMatch(
                key: "", centre: centre, barTop: screen.minY, barBottom: screen.minY + bar.height, maxWidth: 0,
                covers: "", name: ""), on: screen)
            return (BarKey.strip(display: bar.screen.uuid ?? "", screen: screen.size, barHeight: bar.height), strip)
        })
        let kept = (entries.isEmpty ? [] : ["looks for " + looks.keys.sorted().joined(separator: ", ")])
            + keptStrips.keys.sorted().map { "strip \($0)" }
            + learned.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }
        step("kept from before: " + kept.joined(separator: ", ")) {
            labels.captionStrips.adopt(keptStrips)
            labels.magnification.adopt(learned)
            labels.adoptLooks([BarKey.looks(display: display, screen: screen.frame.size):
                CaptionLooks.ScreenLooks(background: background, entries: entries)])
        }
    }

    /// A look capture finding `looks`, by caption name, for the captions it was asked about, but on the screens
    /// `failing`, which it fails to capture, each screen shot `shotAfter` milliseconds after the capture was asked for
    /// (invented). The newest capture, unless `capture` names an earlier one by its place among those asked for, 0 the
    /// first, as one from an earlier session finishing late.
    func lookCaptureFinds(
        _ looks: [String: NativeCaptionLook], failingOn failing: [ScreenInfo] = [], shotAfter: Double = 50,
        capture ordinal: Int? = nil, at ms: Double
    ) {
        wait(until: ms)
        guard let (place, capture) = lookCapture(ordinal, at: ms) else { return }
        let taken = capture.asked + shotAfter / 1000
        let failed = failing.isEmpty ? "" : ", failing on " + failing.map { TraceLog.screen($0.frame) }
            .joined(separator: ", ")
        step("look capture \(place + 1) finds " + looks.keys.sorted().joined(separator: ", ") + failed) {
            capture.finish(with: capture.jobs.map { job in
                guard !failing.contains(where: { $0.frame == job.screen }) else { return nil }
                let found = job.captions.compactMap { caption in
                    looks[caption.name].map { look -> (String, NativeCaptionLook) in
                        FakeCaptures.checkLook(look, for: caption)
                        return (caption.key, look)
                    }
                }
                return (looks: Dictionary(found) { first, _ in first }, report: nil, taken: taken)
            })
        }
    }

    /// The newest look capture failing on every screen, as without Screen Recording.
    func lookCaptureFails(at ms: Double) {
        wait(until: ms)
        guard let (place, capture) = lookCapture(nil, at: ms) else { return }
        step("look capture \(place + 1) fails") { capture.finish(with: capture.jobs.map { _ in nil }) }
    }

    /// The newest strip capture bringing back `strip`, shot `shotAfter` milliseconds after it was asked
    /// for (invented).
    func stripCaptureBrings(_ strip: CaptionStrip, shotAfter: Double = 50, at ms: Double) {
        wait(until: ms)
        guard let capture = newestStripCapture(at: ms) else { return }
        FakeCaptures.checkStrip(strip, for: capture.hovered, on: capture.screen)
        let taken = capture.asked + shotAfter / 1000
        step("strip capture brings a strip over \(strip.background) \(TraceLog.number(strip.top, 2)) down") {
            capture.done(MissionControlCaptionLook.StripShot(captured: .strip(strip), taken: taken))
        }
    }

    /// The newest strip capture missing the hovered caption, as when it can't be erased, having seen it as `seen`
    /// gives, if at all, shot 50 milliseconds after it was asked for (invented).
    func stripCaptureMisses(seeing seen: CaptionSighting? = nil, at ms: Double) {
        wait(until: ms)
        guard let capture = newestStripCapture(at: ms) else { return }
        if let seen { FakeCaptures.checkSighting(seen, for: capture.hovered, on: capture.screen) }
        let sighting = seen.map { " seeing its baseline \(TraceLog.number($0.baseline, 2)) down" } ?? ""
        step("strip capture misses" + sighting) {
            capture.done(MissionControlCaptionLook.StripShot(
                captured: .missed("text beside it", seen: seen), taken: capture.asked + 0.05))
        }
    }

    /// The newest strip capture failing, as without Screen Recording.
    func stripCaptureFails(at ms: Double) {
        wait(until: ms)
        guard let capture = newestStripCapture(at: ms) else { return }
        step("strip capture fails") { capture.done(nil) }
    }

    /// The look capture at `ordinal` among those asked for, or the newest, if it hasn't been answered.
    private func lookCapture(_ ordinal: Int?, at ms: Double) -> (Int, FakeSystem.LookCapture)? {
        let place = ordinal ?? system.lookCaptures.count - 1
        guard system.lookCaptures.indices.contains(place), !answeredLookCaptures.contains(place) else {
            XCTFail("No look capture \(place + 1) is under way at \(ms)ms")
            return nil
        }
        answeredLookCaptures.insert(place)
        return (place, system.lookCaptures[place])
    }

    /// The strip capture last asked for, if it is still under way; those before it never will be.
    private func newestStripCapture(at ms: Double) -> FakeSystem.StripCapture? {
        guard stripCapturesDone < system.stripCaptures.count else {
            XCTFail("No strip capture is under way at \(ms)ms")
            return nil
        }
        stripCapturesDone = system.stripCaptures.count
        return system.stripCaptures.last
    }

    /// Mission Control's own captions on screen at `middles`, as the newest caption watcher sees them.
    func captionsShow(_ middles: [CGFloat], at ms: Double) {
        wait(until: ms)
        step("captions at " + middles.map { TraceLog.number($0, 0) }.joined(separator: " ")) {
            system.watchers.last?.deliver(middles)
        }
    }
}

extension GoldenTraces {
    /// The macOS 26 harness's goldens, apart from any other harness's.
    static let dock = GoldenTraces(folder: "Dock")
}
