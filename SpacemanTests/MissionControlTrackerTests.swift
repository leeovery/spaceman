//
//  MissionControlTrackerTests.swift
//  SpacemanTests
//

import AppKit
import XCTest
@testable import Spaceman

/// The tracker built on fakes, moved only by what the test drives.
final class MissionControlTrackerTests: XCTestCase {

    private var throwaway: ThrowawayDefaults!
    private var defaults: UserDefaults!
    private var system: FakeSystem!
    private let overlay = FakeLabelDrawing()
    private let swipe = FakeSwipeSource()
    private let reader = FakeBarReader()
    private let clock = FakeFrameClock()

    override func setUp() {
        super.setUp()
        throwaway = ThrowawayDefaults(prefix: "MissionControlTrackerTests")
        defaults = throwaway.defaults
        defaults.set(true, forKey: MissionControlLabelStyle.namesShownKey)
        system = FakeSystem(defaults: defaults)
    }

    override func tearDown() {
        throwaway.discard()
        super.tearDown()
    }

    /// A tracker on `host`, the Dock unless given, with `features` on, all of the host's unless given, in the fake
    /// system's world as `adjust` changes it.
    private func makeLabels(
        host: SpacesBarHost? = nil, features: BarFeatures? = nil,
        adjusting adjust: (inout TrackerEnvironment) -> Void = { _ in }
    ) -> MissionControlLabels {
        if let host { system.host = host }
        var environment = system.environment()
        if let features { environment.source.features = features }
        adjust(&environment)
        return MissionControlLabels(
            environment: environment, overlay: overlay, swipe: swipe, reader: reader, clock: clock)
    }

    func testATrackerOnFakesStartsNothingUntilDriven() {
        let labels = makeLabels()

        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(swipe.starts, 0)
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(system.trustAsked, 0)
        XCTAssertEqual(system.appsAsked, [])
        XCTAssertEqual(reader.begins.count, 0)
        XCTAssertEqual(overlay.prepared, [])
        XCTAssertEqual(system.main.pending.count, 0)
        XCTAssertEqual(system.background.pending.count, 0)
    }

    /// The labels' windows go on the screens as the labels are turned on, and again as a reset closes them, so none is
    /// ordered in as Mission Control opens: on macOS 27 such a window shows late and fades in. Turned off, they go.
    func testTheLabelsWindowsAreOnTheScreensBeforeMissionControlOpens() {
        let labels = makeLabels(host: .windowManager)

        labels.start()
        XCTAssertEqual(overlay.prepared, [[FakeSystem.screen.frame]])
        XCTAssertTrue(overlay.isShowing)
        labels.reset(reason: "screens changed")
        XCTAssertEqual(overlay.closes, 1)
        XCTAssertEqual(overlay.prepared.count, 2)
        XCTAssertTrue(overlay.isShowing)
        labels.stop()
        XCTAssertEqual(overlay.prepared.count, 2)
        XCTAssertFalse(overlay.isShowing)
    }

    /// Without per-frame tracking nothing is drawn, so no window is put up.
    func testWithoutPerFrameTrackingNoWindowGoesUp() {
        let labels = makeLabels(features: BarFeatures.all.subtracting(.perFrameTracking))

        labels.start()
        labels.reset(reason: "wake")
        XCTAssertEqual(overlay.prepared, [])
    }

    func testATrackerOnFakesTracksMissionControlAndTicksOnThemAlone() {
        let labels = makeLabels()

        labels.missionControlBegan(at: system.now)

        XCTAssertTrue(labels.isTracking)
        XCTAssertEqual(reader.begins.map(\.pid), [FakeSystem.dockPID])
        XCTAssertEqual(overlay.prepared, [[FakeSystem.screen.frame]])
        XCTAssertTrue(clock.isRunning)

        system.now += clock.frameDuration
        clock.frame(target: system.now + clock.frameDuration)

        // Beginning ticks once; the Dock has answered neither, so the labels wait hidden.
        XCTAssertEqual(reader.requests.count, 2)
        XCTAssertEqual(overlay.hides, 2)
        XCTAssertEqual(overlay.renders.count, 0)
        // With the recording off, nothing but the Dock is looked for and nothing is noted.
        XCTAssertEqual(system.appsAsked, ["com.apple.dock"])
        XCTAssertEqual(system.notes, [])
    }

    func testTheSwipeSourcesSwipesClicksAndDropsReachTheTracker() {
        system.isRecording = true
        let labels = makeLabels()

        swipe.onSwipe?()
        XCTAssertTrue(labels.isTracking)

        swipe.onClick?(CGPoint(x: 10, y: 20))
        XCTAssertTrue(system.notes.contains { $0.text == "click at 10,20" })

        swipe.onDrop?(CGPoint(x: 30, y: 40))
        XCTAssertTrue(system.notes.contains { $0.text == "drop at 30,40" })
        XCTAssertEqual(reader.remeasuresSoon, 1)
    }

    // MARK: - Readings

    private func namesRow(_ count: Int) throws -> BarLayout {
        try DockBar.names(count).layout(spaces: (1...count).map(String.init), labelsUnnamed: true, storedNames: [:])
    }

    func testTheFakeReaderStampsItsAnswersAsTheReaderDoes() throws {
        let bar = try namesRow(3)
        reader.begin(ReadingQueue.Subject(pid: FakeSystem.dockPID, screens: system.screens, labelsUnnamed: true))

        reader.answer(layouts: [bar], barFrame: bar.frame, selected: [0], at: 5, latency: 0.001, measured: true)
        XCTAssertEqual(reader.reading.session, 1)
        XCTAssertEqual(reader.reading.time, 5)
        XCTAssertEqual(reader.reading.requested, 5)
        XCTAssertEqual(reader.reading.answered, 5.001)
        XCTAssertEqual(reader.reading.layoutsVersion, 1)
        XCTAssertEqual(reader.reading.selected, [0])

        // Following the bar as measured is no new measurement.
        reader.answer(layouts: [bar], barFrame: bar.frame, selected: [0], at: 5.02, measured: false)
        XCTAssertEqual(reader.reading.layoutsVersion, 1)
        reader.answer(layouts: [bar], barFrame: bar.frame, selected: [0], at: 5.04, measured: true)
        XCTAssertEqual(reader.reading.layoutsVersion, 2)

        // A session counts its measurements afresh.
        reader.end()
        reader.begin(ReadingQueue.Subject(pid: FakeSystem.dockPID, screens: system.screens, labelsUnnamed: true))
        reader.answer(layouts: [bar], barFrame: bar.frame, selected: [0], at: 6, measured: true)
        XCTAssertEqual(reader.reading.session, 3)
        XCTAssertEqual(reader.reading.layoutsVersion, 1)
    }

    func testATrackerDrawsTheBarTheReaderAnswers() throws {
        let labels = makeLabels()
        let bar = try namesRow(3)
        labels.missionControlBegan(at: system.now)

        system.now += clock.frameDuration
        reader.answer(layouts: [bar], barFrame: bar.frame, selected: [nil], at: system.now, measured: true)
        clock.frame(target: system.now + clock.frameDuration)

        XCTAssertEqual(overlay.renders.last?.labels.map(\.key), ["1", "2", "3"])
        XCTAssertEqual(labels.restingLayouts.map(\.buttons.count), [3])
    }

    // MARK: - Closes turned back

    private func thumbnails(_ count: Int) throws -> BarLayout {
        try DockBar.thumbnails(count).layout(
            spaces: (1...count).map(String.init), labelsUnnamed: true, storedNames: [:])
    }

    /// A close timed from a click, off the bars or on the current desktop, carries on though the Dock still reports
    /// the bar at rest just after.
    func testAClosesTimedFromAClickAreNeverTurnedBack() throws {
        let bar = try thumbnails(3)
        for click in [CGPoint(x: 1259, y: 623), DockBar.thumbnails(3).point(at: 0)] {
            let labels = makeLabels()
            labels.missionControlBegan(at: system.now)
            frames(for: 0.4, showing: bar)

            labels.handleClick(at: click)
            XCTAssertEqual(labels.slide?.turnsBack, false, "clicked at \(click)")
            frames(for: 0.05, showing: bar)
            XCTAssertEqual(labels.slide?.to, 1, "clicked at \(click)")
            labels.endTracking()
        }
    }

    /// A close from the keyboard turns back as the Dock reports the bar coming back in.
    func testAKeyboardCloseTurnsBackAsTheDockReportsTheBarComingBackIn() throws {
        let labels = makeLabels()
        let bar = try thumbnails(3)
        labels.missionControlBegan(at: system.now)
        frames(for: 0.4, showing: bar)

        let up = try DockBar.thumbnails(3).layout(
            spaces: ["1", "2", "3"], retraction: 1, labelsUnnamed: true, storedNames: [:])
        system.now += clock.frameDuration
        reader.answer(layouts: [up], barFrame: up.frame, selected: [0], at: system.now, measured: false)
        clock.frame(target: system.now + clock.frameDuration)
        XCTAssertEqual(labels.slide?.turnsBack, true)
        XCTAssertEqual(labels.slide?.to, 1)

        frames(for: 0.02, showing: bar)
        XCTAssertEqual(labels.slide?.to, 0)
    }

    // MARK: - Captures

    private let screenKey = CaptionLooks.screenKey(FakeSystem.screen.frame)
    private let named = [
        "1": SpaceNameInfo(spaceNum: 1, spaceName: "Mail", spaceLabel: "1"),
        "2": SpaceNameInfo(spaceNum: 2, spaceName: "Code", spaceLabel: "2"),
        "6": SpaceNameInfo(spaceNum: 6, spaceName: "Music", spaceLabel: "6"),
    ]

    /// Frames for `seconds`, the Dock answering `bar` each one, as measured in the first.
    private func frames(for seconds: TimeInterval, showing bar: BarLayout) {
        let end = system.now + seconds
        var measured = reader.reading.layouts.isEmpty
        while system.now < end {
            system.now += clock.frameDuration
            reader.answer(layouts: [bar], barFrame: bar.frame, selected: [0], at: system.now, measured: measured)
            measured = false
            clock.frame(target: system.now + clock.frameDuration)
        }
    }

    /// A native-look session on a names row with Mail and Code, at rest long enough for its looks to be captured: the
    /// labels, which the capture holds only weakly, and the capture.
    private func captureTheNamesRow() throws -> (MissionControlLabels, FakeSystem.LookCapture) {
        system.grantedStyle = .nativeLook
        system.backgrounds = [screenKey: "hills"]
        system.storedNames = named
        let labels = makeLabels()
        labels.missionControlBegan(at: system.now)
        try frames(for: 0.4, showing: namesRow)
        return (labels, try XCTUnwrap(system.lookCaptures.first))
    }

    private var namesRow: BarLayout {
        get throws { try DockBar.names(2).layout(spaces: ["1", "2"], labelsUnnamed: false, storedNames: named) }
    }

    func testALookCapturesFindsAreKeptWithWhatItsScreenShowed() throws {
        let (labels, capture) = try captureTheNamesRow()
        XCTAssertEqual(capture.backgrounds, [screenKey: "hills"])
        let look = try XCTUnwrap(FakeCaptures.look())

        let found = Dictionary(uniqueKeysWithValues: capture.jobs.flatMap(\.captions).map { ($0.key, look) })
        capture.finish(with: [(looks: found, report: nil, taken: system.now)])

        XCTAssertEqual(system.savedLooks.map(\.file), ["FAKE-SCREEN-2560x1440"])
        XCTAssertEqual(system.savedLooks.first?.looks.background, "hills")
        XCTAssertEqual(system.savedLooks.first?.looks.entries.map(\.name), ["Mail|40", "Code|40"])
        XCTAssertNotNil(try labels.captionLooks.look(for: XCTUnwrap(namesRow.captions.first), on: namesRow))
    }

    func testALookCaptureThatFailsKeepsNothingAndIsTakenAgainAfterAnotherRest() throws {
        let (labels, capture) = try captureTheNamesRow()

        capture.finish(with: [nil])
        XCTAssertEqual(system.savedLooks.count, 0)
        try frames(for: 0.4, showing: namesRow)

        XCTAssertEqual(system.lookCaptures.count, 2)
        XCTAssertTrue(labels.isCapturing)
    }

    func testAStripCapturesShotReachesTheLabelsOnceTheBarIsReadAfterIt() throws {
        system.grantedStyle = .nativeLook
        system.backgrounds = [screenKey: "hills"]
        system.storedNames = named
        let labels = makeLabels()
        labels.magnification.adopt(["FAKE-SCREEN|2560|16": .magnifies])
        let hovered = DockBar.thumbnails(16, magnified: 5)
        system.mouseLocation = NSPoint(x: hovered.middle(of: 5), y: FakeSystem.screen.frame.maxY - 70)
        let bar = try hovered.layout(spaces: (1...16).map(String.init), labelsUnnamed: false, storedNames: named)
        labels.missionControlBegan(at: system.now)
        frames(for: 0.3, showing: bar)
        let capture = try XCTUnwrap(system.stripCaptures.first)
        XCTAssertEqual(capture.background, "hills")
        XCTAssertEqual(overlay.renders.last?.labels.count, 0)

        capture.done(MissionControlCaptionLook.StripShot(
            captured: .strip(try XCTUnwrap(FakeCaptures.strip(background: "hills"))), taken: system.now))
        frames(for: clock.frameDuration, showing: bar)

        XCTAssertFalse(labels.isCapturingStrip)
        XCTAssertEqual(overlay.renders.last?.labels.map(\.key), ["6"])
        XCTAssertNotNil(overlay.renders.last?.labels.first?.strip)
    }

    // MARK: - The native look on WindowManager

    private let desktops = (1...15).map(String.init)

    /// WindowManager's names row of 15, Mail, Code and Music named, as its reader measures it.
    private var windowManagersNames: BarLayout {
        get throws {
            try WindowManagerBar.names(15).layout(
                spaces: desktops, labelsUnnamed: false, storedNames: named, tunedBy: defaults)
        }
    }

    /// A session of WindowManager's labels in the native look, the screen showing the hills.
    private func windowManagersNativeSession() -> MissionControlLabels {
        system.runningApps[SpacesBarHost.windowManager.bundleID] = FakeWindowManagerAccessibility.pid
        system.grantedStyle = .nativeLook
        system.backgrounds = [screenKey: "hills"]
        system.storedNames = named
        let labels = makeLabels(host: .windowManager)
        labels.missionControlBegan(at: system.now)
        return labels
    }

    /// The labels last drawn, by space, each true where it wears a look and false where it is a box.
    private var lastDrawnWearingLooks: [String: Bool] {
        Dictionary(uniqueKeysWithValues: (overlay.renders.last?.labels ?? []).map { ($0.key, $0.look != nil) })
    }

    /// On 27 the native look is the chosen style, as on 26: offered, granted by Screen Recording, and asked for.
    func testOnWindowManagerASessionTakesTheNativeLookWhereChosen() {
        system.runningApps[SpacesBarHost.windowManager.bundleID] = FakeWindowManagerAccessibility.pid
        system.grantedStyle = .nativeLook
        system.lacksScreenRecording = true
        let labels = makeLabels(host: .windowManager)

        labels.missionControlBegan(at: system.now)

        XCTAssertEqual(labels.labelStyle, .nativeLook)
        XCTAssertTrue(system.environment().needsScreenRecording())
    }

    /// WindowManager's thumbnails, `count` of them, named as the names row is.
    private func windowManagersThumbnails(_ count: Int = 15) throws -> BarLayout {
        try WindowManagerBar.thumbnails(count).layout(
            spaces: (1...count).map(String.init), labelsUnnamed: false, storedNames: named, tunedBy: defaults)
    }

    /// Ends the session and begins another straight after, its first frame showing `bar`.
    private func reopen(_ labels: MissionControlLabels, showing bar: BarLayout) {
        labels.endTracking()
        labels.missionControlBegan(at: system.now)
        frames(for: clock.frameDuration, showing: bar)
    }

    private let allPlates = ["1": true, "2": true, "6": true]
    private let allBoxes = ["1": false, "2": false, "6": false]

    /// The level of the band behind the first label last drawn, read in its plate's corner clear of its fade.
    private func levelWorn() throws -> Double {
        let image = try XCTUnwrap(overlay.renders.last?.labels.first?.look?.image)
        return try XCTUnwrap(Pixels(image)).color(4, 4).x
    }

    /// With no band ever kept of the row, every named desktop is a box until this opening's own capture lands, and a
    /// plate from the next frame, not a box until Mission Control closes. The next opening wears plates from its first
    /// frame, and captures the row once more.
    func testTheFirstOpeningEverTurnsToPlatesAsSoonAsItsRowIsCaptured() throws {
        let labels = windowManagersNativeSession()
        let names = try windowManagersNames
        frames(for: 1, showing: names)
        XCTAssertEqual(lastDrawnWearingLooks, allBoxes)
        XCTAssertEqual(system.bandCaptures.count, 1, "one capture of the row, however long it rests")
        let capture = try XCTUnwrap(system.bandCaptures.first)
        XCTAssertEqual(capture.jobs.map(\.background), ["hills"])
        XCTAssertEqual(capture.jobs.first?.captions.places.count, 15, "named or not, for the room between them")

        capture.finish(taken: system.now)
        frames(for: clock.frameDuration, showing: names)
        XCTAssertEqual(lastDrawnWearingLooks, allPlates)
        XCTAssertEqual(system.savedBands.map(\.file), ["FAKE-SCREEN-2560x1440"])

        reopen(labels, showing: names)
        XCTAssertEqual(lastDrawnWearingLooks, allPlates)
        frames(for: 1, showing: names)
        XCTAssertEqual(system.bandCaptures.count, 2)
    }

    /// A desktop added moves every caption along, and a desktop renamed changes one: both wear plates from the first
    /// frame, cut from the band kept, with no capture between.
    func testADesktopAddedOrRenamedKeepsItsPlates() throws {
        let labels = windowManagersNativeSession()
        frames(for: 1, showing: try windowManagersNames)
        try XCTUnwrap(system.bandCaptures.first).finish(taken: system.now)

        let more = try WindowManagerBar.names(16).layout(
            spaces: (1...16).map(String.init), labelsUnnamed: false, storedNames: named, tunedBy: defaults)
        reopen(labels, showing: more)
        XCTAssertEqual(lastDrawnWearingLooks, allPlates)
        let before = try XCTUnwrap(overlay.renders.last?.labels.first?.look?.image)

        var renamed = more
        renamed.captions = more.captions.map { caption in
            guard caption.spaceID == "1" else { return caption }
            return Caption(centre: caption.centre, maxWidth: caption.maxWidth, index: caption.index,
                           covers: caption.covers, name: "Post", colorHex: caption.colorHex, spaceID: "1")
        }
        frames(for: clock.frameDuration, showing: renamed)
        XCTAssertEqual(lastDrawnWearingLooks, allPlates)
        XCTAssertFalse(overlay.renders.last?.labels.first?.look?.image === before, "a plate with the new name")
        XCTAssertEqual(system.bandCaptures.count, 1)
    }

    /// Plates are cut once for a row, not each frame.
    func testPlatesAreCutOnceForARow() throws {
        let labels = windowManagersNativeSession()
        defer { labels.endTracking() }
        let names = try windowManagersNames
        frames(for: 1, showing: names)
        try XCTUnwrap(system.bandCaptures.first).finish(taken: system.now)
        frames(for: clock.frameDuration, showing: names)
        let first = try XCTUnwrap(overlay.renders.last?.labels.first?.look?.image)
        frames(for: 0.1, showing: names)
        XCTAssertTrue(overlay.renders.last?.labels.first?.look?.image === first)
    }

    /// Over a wallpaper never captured, the labels wear the last band's plates, never boxes, until this opening's
    /// capture lands; back over the first, its own band's again, from the first frame.
    func testAChangeOfBackgroundWearsTheLastBandUntilItsOwnIsCaptured() throws {
        let labels = windowManagersNativeSession()
        let names = try windowManagersNames
        frames(for: 1, showing: names)
        try XCTUnwrap(system.bandCaptures.first).finish(level: 80, taken: system.now)

        func show(_ background: String) {
            labels.endTracking()
            system.backgrounds = [screenKey: background]
            system.now += 2
            labels.readBackgroundsIfDue()
            labels.missionControlBegan(at: system.now)
            frames(for: clock.frameDuration, showing: names)
        }
        show("dunes")
        XCTAssertEqual(lastDrawnWearingLooks, allPlates)
        XCTAssertEqual(try levelWorn(), 80)
        frames(for: 1, showing: names)
        try XCTUnwrap(system.bandCaptures.last).finish(level: 160, taken: system.now)
        frames(for: clock.frameDuration, showing: names)
        XCTAssertEqual(try levelWorn(), 160)
        XCTAssertEqual(system.savedBands.last?.bands[40]?.map(\.background), ["dunes", "hills"])

        show("hills")
        XCTAssertEqual(try levelWorn(), 80)
    }

    /// A capture that looks like the band kept changes nothing: no plate, and no file.
    func testACaptureLikeTheBandKeptChangesNothing() throws {
        let labels = windowManagersNativeSession()
        let names = try windowManagersNames
        frames(for: 1, showing: names)
        try XCTUnwrap(system.bandCaptures.first).finish(level: 80, taken: system.now)
        reopen(labels, showing: names)
        frames(for: 1, showing: names)

        try XCTUnwrap(system.bandCaptures.last).finish(level: 82, taken: system.now)
        frames(for: clock.frameDuration, showing: names)

        XCTAssertEqual(try levelWorn(), 80)
        XCTAssertEqual(system.savedBands.count, 1)
    }

    /// The row is captured once it has rested 0.35s, past the time the keyboard's open takes to rest after
    /// Accessibility reports it there.
    func testOnWindowManagerTheRowIsCapturedOnceTheOpenHasRested() throws {
        let labels = windowManagersNativeSession()
        let names = try windowManagersNames

        for after in [0, clock.frameDuration, 0.34] {
            labels.captureIfSettled([names], now: system.now + after)
        }
        XCTAssertEqual(system.bandCaptures.count, 0)
        labels.captureIfSettled([names], now: system.now + 0.35)
        XCTAssertEqual(system.bandCaptures.count, 1)
    }

    /// A row that can't be read is captured again after another rest, 4 times in a session at most.
    func testARowThatCantBeReadIsCapturedAgainFourTimesAtMost() throws {
        let labels = windowManagersNativeSession()
        defer { labels.endTracking() }
        let names = try windowManagersNames
        for tries in 1...6 {
            frames(for: 1, showing: names)
            XCTAssertEqual(system.bandCaptures.count, min(tries, PlateLooks.attemptLimit))
            if tries <= PlateLooks.attemptLimit { system.bandCaptures.last?.fail(at: system.now) }
        }
        XCTAssertEqual(system.savedBands.count, 0)
        XCTAssertEqual(lastDrawnWearingLooks, allBoxes)
    }

    /// A capture landing after its session has closed is kept, shot before the bars began to move, and the session it
    /// lands in wears it at once; shot after, it is dropped, whichever session it lands in.
    func testACaptureLandingLateIsKeptOnlyWhereItWasShotAtRest() throws {
        for (shotAtRest, drawn) in [(true, allPlates), (false, allBoxes)] {
            let labels = windowManagersNativeSession()
            let names = try windowManagersNames, before = system.bandCaptures.count
            let saved = system.savedBands.count
            frames(for: 1, showing: names)
            let late = try XCTUnwrap(system.bandCaptures.last)
            let closing = system.now
            labels.noteMotion()
            reopen(labels, showing: names)
            XCTAssertEqual(system.bandCaptures.count, before + 1)

            late.finish(taken: shotAtRest ? late.asked : closing + 0.01)
            frames(for: clock.frameDuration, showing: names)

            XCTAssertEqual(lastDrawnWearingLooks, drawn)
            XCTAssertEqual(system.savedBands.count, saved + (shotAtRest ? 1 : 0))
            labels.endTracking()
        }
    }

    /// The thumbnails' captions sit over another stretch of the bar: their row has a band and plates of its own, for
    /// every one at 15. At 16, where only the hovered one has a caption, which follows its picture, the labels are
    /// boxes, and nothing is captured.
    func testThumbnailsWearPlatesOfTheirOwnUntilTheyMagnify() throws {
        let labels = windowManagersNativeSession()
        frames(for: 1, showing: try windowManagersNames)
        try XCTUnwrap(system.bandCaptures.last).finish(taken: system.now)

        let fifteen = try windowManagersThumbnails()
        reopen(labels, showing: fifteen)
        frames(for: 2, showing: fifteen)
        XCTAssertEqual(lastDrawnWearingLooks, allBoxes, "none of the names row's")
        XCTAssertEqual(system.bandCaptures.last?.jobs.first?.captions.shape, .thumbnails)
        try XCTUnwrap(system.bandCaptures.last).finish(taken: system.now)
        frames(for: clock.frameDuration, showing: fifteen)
        XCTAssertEqual(lastDrawnWearingLooks, allPlates)
        XCTAssertEqual(system.savedBands.last?.bands.keys.sorted(), [40, 146])

        labels.magnification.adopt(["FAKE-SCREEN|2560|16": .magnifies])
        system.mouseLocation = NSPoint(x: WindowManagerBar.probePointer.x,
                                       y: FakeSystem.screen.frame.maxY - WindowManagerBar.probePointer.y)
        let captures = system.bandCaptures.count
        frames(for: 1, showing: try windowManagersThumbnails(16))
        XCTAssertEqual(system.bandCaptures.count, captures)
        XCTAssertEqual(system.stripCaptures.count, 0)
        XCTAssertTrue(overlay.renders.last?.labels.allSatisfy { $0.look == nil && $0.strip == nil } ?? false)
    }

    /// Bands kept by an earlier run dress the first opening after a launch from its first frame.
    func testBandsKeptOnDiskDressTheFirstOpeningAfterALaunch() throws {
        let names = try windowManagersNames
        let row = try XCTUnwrap(CaptionRow(names, shape: .names, baselineBelowCentre: 5.5))
        system.keptBands = ["FAKE-SCREEN-2560x1440": [
            40: [PlateLooks.Kept(background: "hills", band: FakeCaptures.band(of: row))],
        ]]
        let labels = windowManagersNativeSession()
        labels.readKept()
        frames(for: clock.frameDuration, showing: names)
        XCTAssertEqual(lastDrawnWearingLooks, allPlates)
    }

    /// A band read back from its file is the band written, pixel for pixel, over its background, each row's in order;
    /// a file of any other version reads as none.
    func testBandsReadBackAsTheyWereWritten() throws {
        let row = try XCTUnwrap(CaptionRow(windowManagersNames, shape: .names, baselineBelowCentre: 5.5))
        let hills = FakeCaptures.band(of: row, level: 80), dunes = FakeCaptures.band(of: row, level: 160)
        let written: PlateLooks.ScreenBands = [
            40: [PlateLooks.Kept(background: "dunes", band: dunes), PlateLooks.Kept(background: "hills", band: hills)],
            146: [PlateLooks.Kept(background: "hills", band: hills)],
        ]
        let file = try XCTUnwrap(CaptionBandStore.encode(written))
        let read = try XCTUnwrap(CaptionBandStore.decode(file))

        XCTAssertEqual(read.keys.sorted(), [40, 146])
        XCTAssertEqual(read[40]?.map(\.background), ["dunes", "hills"])
        let band = try XCTUnwrap(read[40]?.first?.band)
        XCTAssertEqual([band.top, band.scale, CGFloat(band.baselineRow)], [4, 1, 22])
        XCTAssertEqual(band.lift, dunes.lift)
        XCTAssertEqual(band.pixels.color(1000, 20), SIMD3(160, 160, 160))
        XCTAssertNil(CaptionBandStore.decode(Data("none".utf8)))
    }

    /// A row keeps its latest 4 bands, each over a background of its own.
    func testARowKeepsItsLatestFourBands() throws {
        let row = try XCTUnwrap(CaptionRow(windowManagersNames, shape: .names, baselineBelowCentre: 5.5))
        let band = FakeCaptures.band(of: row), key = PlateLooks.Row(display: "UUID-2560x1440", height: 40)
        var plates = PlateLooks()
        for background in ["a", "b", "c", "d", "b", "e"] {
            XCTAssertTrue(plates.take(band, of: key, over: background, holds: false))
        }
        func order() -> [String]? { plates.bands(of: key.display)[40]?.map(\.background) }
        XCTAssertEqual(order(), ["e", "b", "d", "c"])
        XCTAssertTrue(plates.take(band, of: key, over: "c", holds: true), "the one in use is the last to go")
        XCTAssertEqual(order(), ["c", "e", "b", "d"])
        XCTAssertFalse(plates.take(band, of: key, over: "c", holds: true))
    }

    /// The wallpaper changed too late for the session to have read it as it began: this opening's capture, over the
    /// new one, is worn as it lands all the same.
    func testThisOpeningsCaptureIsWornWhateverTheSessionBeganOver() throws {
        let labels = windowManagersNativeSession()
        let names = try windowManagersNames
        frames(for: 1, showing: names)
        try XCTUnwrap(system.bandCaptures.first).finish(level: 80, taken: system.now)
        labels.endTracking()
        labels.readBackgroundsIfDue()
        labels.missionControlBegan(at: system.now)
        system.backgrounds = [screenKey: "dunes"]
        frames(for: 1, showing: names)
        XCTAssertEqual(system.bandCaptures.last?.jobs.map(\.background), ["dunes"])

        try XCTUnwrap(system.bandCaptures.last).finish(level: 160, taken: system.now)
        frames(for: clock.frameDuration, showing: names)

        XCTAssertEqual(try levelWorn(), 160)
    }

    /// A switch, with Mission Control open, to a space with another wallpaper has the row captured again; to one with
    /// the same, not.
    func testASwitchOfSpaceWhileOpenCapturesTheRowAgainOnlyOverAnotherWallpaper() throws {
        let labels = windowManagersNativeSession()
        let names = try windowManagersNames
        frames(for: 1, showing: names)
        try XCTUnwrap(system.bandCaptures.first).finish(taken: system.now)
        labels.activeSpaceChanged()
        system.main.drain()
        frames(for: 1, showing: names)
        XCTAssertEqual(system.bandCaptures.count, 1)

        system.backgrounds = [screenKey: "dunes"]
        labels.activeSpaceChanged()
        system.main.drain()
        frames(for: 1, showing: names)
        XCTAssertEqual(system.bandCaptures.map { $0.jobs.first?.background }, ["hills", "dunes"])
    }

    /// Bands belong to their display, wherever it is: one that takes another's place as the main screen wears its own,
    /// read from disk at launch before it was connected, never the other's.
    func testADisplayWearsItsOwnBandsWhereverItIs() throws {
        let row = try XCTUnwrap(CaptionRow(windowManagersNames, shape: .names, baselineBelowCentre: 5.5))
        var plates = PlateLooks()
        XCTAssertEqual(plates.adopt([
            "FAKE-SCREEN-2560x1440": [40: [PlateLooks.Kept(background: "hills", band: FakeCaptures.band(of: row))]],
        ]), 1)
        let names = try windowManagersNames, main = FakeSystem.screen
        let other = ScreenInfo(frame: main.frame, displayID: main.displayID + 1, uuid: "OTHER", scale: 2)
        plates.beginSession(on: [other], showing: [screenKey: "hills"])
        XCTAssertTrue(plates.plates(on: names, laidOut: row).isEmpty, "the other display has the main's place")
        plates.beginSession(on: [main], showing: [screenKey: "hills"])
        XCTAssertEqual(plates.plates(on: names, laidOut: row).count, 3)
    }

    // MARK: - Pointer, trackpad and display

    func testAPressLetGoWhereItWentDownIsAClickAndOneThatMovedADropThePressHeldMeanwhile() {
        var seen: [String] = []
        swipe.onClick = { [unowned self] in seen.append("click \($0.x), pressed \(self.swipe.pressedAt != nil)") }
        swipe.onDrop = { [unowned self] in seen.append("drop \($0.x), pressed \(self.swipe.pressedAt != nil)") }

        swipe.press(at: CGPoint(x: 10, y: 10))
        swipe.release(at: CGPoint(x: 10 + MissionControlSwipeTracker.clickSlop, y: 10))
        swipe.press(at: CGPoint(x: 10, y: 10))
        swipe.release(at: CGPoint(x: 15, y: 10))
        swipe.release(at: CGPoint(x: 20, y: 10))

        XCTAssertEqual(seen, ["click 14.0, pressed true", "drop 15.0, pressed true"])
        XCTAssertNil(swipe.pressedAt)
    }

    func testAFrameWithNoDurationLastsAsLongAsTheLast() {
        clock.start()
        clock.frame(target: 1, duration: 1.0 / 120)
        clock.frame(target: 2)

        XCTAssertEqual(clock.frameDuration, 1.0 / 120)
    }

    func testThePointerIsPutInAccessibilitysCoordinatesFromTheFirstScreensTop() {
        system.screens = [ScreenInfo(
            frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), displayID: 2, uuid: "BUILT-IN", scale: 2)]
        system.mouseLocation = NSPoint(x: 100, y: 1000)

        XCTAssertEqual(system.environment().axMouseLocation(), CGPoint(x: 100, y: 117))
    }

    // MARK: - Caption watcher

    func testTheCaptionWatcherHandsOnlyChangesToTheMainThreadAndOnlyWhileStreaming() {
        let watcher = FakeCaptionWatcher(now: { [unowned self] in self.system.now }, main: system.main)
        var changes = 0
        watcher.onChange = { changes += 1 }
        let start = { watcher.start(displayID: 1, screen: FakeSystem.screen.frame, band: .zero) }

        watcher.deliver([100])
        XCTAssertFalse(watcher.isLive)
        start()
        start()
        XCTAssertEqual(watcher.starts.count, 1)

        watcher.deliver([100, 200])
        XCTAssertEqual(changes, 0)
        system.main.drain()
        XCTAssertEqual(changes, 1)

        // The same captions again, and a frame with nothing new, are delivered with no change.
        system.now += 0.01
        watcher.deliver([100, 200])
        system.now += 0.01
        watcher.deliverIdle()
        system.main.drain()
        XCTAssertEqual(changes, 1)
        XCTAssertEqual(watcher.frame(after: 0, expecting: 0, waitingUpTo: 0)?.shown, system.now)
        XCTAssertEqual(watcher.frame(after: 0, expecting: 0, waitingUpTo: 0)?.middles, [100, 200])

        watcher.deliver([110, 200])
        system.main.drain()
        XCTAssertEqual(changes, 2)

        // A stream started afresh has seen nothing yet.
        watcher.stop()
        XCTAssertFalse(watcher.isLive)
        start()
        watcher.deliver([110, 200])
        system.main.drain()
        XCTAssertEqual(changes, 3)
    }

    // MARK: - Running

    func testTurningTheLabelsOnListensPollsAndRecordsAndTurningThemOffUndoesIt() {
        let labels = makeLabels()

        labels.start()
        labels.start()

        XCTAssertTrue(labels.isRunning)
        XCTAssertNotNil(system.windowServerHandler)
        // The window server's events catch every open: the poll is only a safety net.
        XCTAssertEqual(system.polls.map(\.interval), [1])
        XCTAssertEqual(swipe.starts, 1)
        XCTAssertEqual(system.recorderStarts, 1)

        labels.stop()

        XCTAssertFalse(labels.isRunning)
        XCTAssertEqual(system.polls.map(\.stopped), [true])
        XCTAssertEqual(swipe.stops, 1)
        XCTAssertEqual(swipe.starts, 1)
        XCTAssertEqual(system.recorderStops, 1)
        XCTAssertEqual(overlay.closes, 1)
    }

    func testWithoutTheWindowServersEventsTheLabelsPollEvery50ms() {
        system.takesWindowServerEvents = false
        let labels = makeLabels()

        labels.start()

        XCTAssertEqual(system.polls.map(\.interval), [0.05])
    }

    func testTheWindowServersEventsReachRunningLabels() {
        let labels = makeLabels()
        labels.start()

        system.post(WindowServerEvents.missionControlBegan)

        XCTAssertTrue(labels.isTracking)
    }

    func testRunningLabelsAskForScreenRecordingOnceWhenTheNativeLookNeedsIt() {
        system.lacksScreenRecording = true
        let labels = makeLabels()

        labels.start()
        labels.stop()
        labels.start()

        XCTAssertEqual(system.screenRecordingRequests, 1)
    }

    func testASwitchOfSpaceHasRunningLabelsReadWhatTheScreensShowOnceTheRunLoopTurns() {
        system.grantedStyle = .nativeLook
        let labels = makeLabels()
        labels.start()
        XCTAssertEqual(system.backgroundReads, 1)

        system.currentSpaceIDs = ["7"]
        labels.activeSpaceChanged()

        XCTAssertEqual(labels.currentSpaceIDs, ["7"])
        XCTAssertEqual(system.backgroundReads, 1)
        system.main.drain()
        XCTAssertEqual(system.backgroundReads, 2)
    }

    func testASwitchOfSpaceHasLabelsThatAreOffReadNothing() {
        system.grantedStyle = .nativeLook
        let labels = makeLabels()

        labels.activeSpaceChanged()
        system.main.drain()

        XCTAssertEqual(system.backgroundReads, 0)
    }

    // MARK: - Host and features

    func testWithSwipesAndClicksOffTheTrackpadIsntListenedToAsTheLabelsStartPollOrReset() {
        let labels = makeLabels(features: BarFeatures.all.subtracting([.swipes, .clicks]))

        labels.start()
        system.polls.first?.poll()
        labels.reset(reason: "wake")

        XCTAssertEqual(swipe.starts, 0)
        XCTAssertEqual(swipe.stops, 0)
    }

    func testWithTheWindowServersEventsOffNoneAreListenedForAndTheLabelsPollEvery50ms() {
        let labels = makeLabels(features: BarFeatures.all.subtracting(.windowServerEvents))

        labels.start()

        XCTAssertNil(system.windowServerHandler)
        XCTAssertEqual(system.polls.map(\.interval), [0.05])
    }

    func testWithTheWindowServersEventsOffMissionControlStartingTracksNothing() {
        let labels = makeLabels(features: BarFeatures.all.subtracting(.windowServerEvents))

        labels.missionControlBegan(at: system.now)

        XCTAssertFalse(labels.isTracking)
    }

    func testWithPerFrameTrackingOffNeitherASwipeNorTheWindowServerStartsTracking() {
        let labels = makeLabels(features: BarFeatures.all.subtracting(.perFrameTracking))

        swipe.onSwipe?()
        labels.missionControlBegan(at: system.now)

        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(reader.begins.count, 0)
        XCTAssertFalse(clock.isRunning)
    }

    func testWithPerFrameTrackingOffTheWindowServersEventsLeaveThePollAt50ms() {
        let labels = makeLabels(features: .windowServerEvents)

        labels.start()

        XCTAssertNotNil(system.windowServerHandler)
        XCTAssertEqual(system.polls.map(\.interval), [0.05])
    }

    // MARK: - The window server's events

    func testEachHostListensForItsOwnMissionControlEvents() {
        makeLabels().start()
        XCTAssertEqual(system.windowServerTypes, [1327, 1328])

        system = FakeSystem(defaults: defaults)
        makeLabels(host: .windowManager).start()
        XCTAssertEqual(system.windowServerTypes, [1508])
    }

    /// WindowManager's event is filmed only for `open -a` and Ctrl+Up: a swipe's open may come unannounced, so the
    /// poll keeps its pace.
    func testWithEventsThatMayMissAnOpenThePollKeepsItsPace() {
        let labels = makeLabels(host: .windowManager)

        labels.start()

        XCTAssertNotNil(system.windowServerHandler)
        XCTAssertEqual(system.polls.map(\.interval), [0.05])
    }

    /// WindowManager's labels, running, tracked every frame and listening for its event, its open hidden for 0.2s.
    private func windowManagersLabels() -> MissionControlLabels {
        system.runningApps[SpacesBarHost.windowManager.bundleID] = FakeWindowManagerAccessibility.pid
        let labels = makeLabels(host: .windowManager) { $0.source.motion.open = .hide(for: 0.2, "the test hides it") }
        labels.start()
        return labels
    }

    private let openedOrClosed = WindowServerEvents.missionControlOpenedOrClosed

    /// Mission Control not showing, WindowManager's event is its open: tracking begins, the open hidden from the
    /// event, which the window server stamped before it reached the main thread, not from tracking's start.
    func testWindowManagersEventWithMissionControlClosedOpensItHiddenFromTheEvent() throws {
        let labels = windowManagersLabels()
        let announced = system.now - 0.01

        labels.windowServerEvent(openedOrClosed, at: announced, payload: [])

        XCTAssertTrue(labels.isTracking)
        XCTAssertEqual(labels.trackingStarted, system.now)
        XCTAssertEqual(labels.hides.all.map(\.until), [announced + 0.2])
    }

    /// While Mission Control is tracked, the event is its close's: tracking goes on until the reader has the bar gone.
    func testWindowManagersEventWhileTrackedIsTheClose() {
        let labels = windowManagersLabels()
        system.post(openedOrClosed)
        system.now += 1

        system.post(openedOrClosed)

        XCTAssertTrue(labels.isTracking)
        XCTAssertEqual(labels.missionControlEndedAt, system.now)
    }

    /// The close's own event can come once the reader has had the bar gone, 434ms after in B0's probe and up to 0.8s
    /// after a keyboard close: for a second from the close's start, tracking's end where none was replayed, it opens
    /// nothing, and only after it does an event open Mission Control.
    func testWindowManagersEventWithinASecondOfTheClosesStartIsTheClosesOwn() {
        let labels = windowManagersLabels()
        system.post(openedOrClosed)
        system.now += 1
        labels.endTracking()

        system.now += 0.95
        system.post(openedOrClosed)
        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(labels.missionControlEndedAt, system.now)

        system.now += 0.1
        system.post(openedOrClosed)
        XCTAssertTrue(labels.isTracking)
    }

    /// A replayed close starts that second at its own start, not as tracking ends once it has run.
    func testWindowManagersEventIsTheClosesOwnForASecondFromItsReplaysStart() {
        let labels = windowManagersLabels()
        system.post(openedOrClosed)
        let closing = system.now + 1
        labels.slide = TimedSlide(timing: WindowManagerMotion.close, reference: closing, from: 0, to: 1)
        system.now = closing + 0.3
        labels.endTracking()

        system.now = closing + 0.95
        system.post(openedOrClosed)
        XCTAssertFalse(labels.isTracking)
        system.now = closing + 1.05
        system.post(openedOrClosed)
        XCTAssertTrue(labels.isTracking)
    }

    /// While a swipe moves Mission Control or has just been let go, WindowManager's event is the swipe's own, as the
    /// window server sends it as a swipe begins and again as a closing one lifts: it opens nothing.
    func testWindowManagersEventDuringASwipeOpensNothing() {
        let labels = windowManagersLabels()
        swipe.isGestureActive = true
        system.post(openedOrClosed)
        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(labels.missionControlEndedAt, system.now)

        system.now += 1
        swipe.isGestureActive = false
        swipe.state = .released(time: system.now, retraction: 0.6, direction: 1, velocity: 2)
        system.post(openedOrClosed)
        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(labels.missionControlEndedAt, system.now)
    }

    /// An open whose event came within the close's second was taken for the close's: the poll finding Mission Control
    /// open under 0.1s after it tracks it from that event, replaying the open from there.
    func testThePollTracksAnOpenTakenForACloseFromItsEvent() throws {
        system.runningApps[SpacesBarHost.windowManager.bundleID] = FakeWindowManagerAccessibility.pid
        let labels = makeLabels(host: .windowManager) { environment in
            environment.source.finding.showsMissionControl = { _, _ in true }
        }
        labels.start()
        labels.missionControlBegan(at: system.now)
        system.now += 1
        labels.endTracking()

        system.now += 0.4
        let announced = system.now
        system.post(openedOrClosed)
        XCTAssertFalse(labels.isTracking)
        system.now += 0.05
        try XCTUnwrap(system.polls.first).poll()
        XCTAssertTrue(labels.isTracking)
        XCTAssertEqual(labels.slide?.reference, announced)
        XCTAssertEqual(labels.slide?.timing, WindowManagerMotion.open)
    }

    /// Found later than that, the open is tracked from the poll, as any the window server doesn't announce.
    func testThePollTracksAnOpenTooLongAfterAnEventFromItself() throws {
        system.runningApps[SpacesBarHost.windowManager.bundleID] = FakeWindowManagerAccessibility.pid
        let labels = makeLabels(host: .windowManager) { environment in
            environment.source.finding.showsMissionControl = { _, _ in true }
        }
        labels.start()
        labels.missionControlBegan(at: system.now)
        system.now += 1
        labels.endTracking()

        system.now += 0.4
        system.post(openedOrClosed)
        system.now += 0.15
        try XCTUnwrap(system.polls.first).poll()
        XCTAssertTrue(labels.isTracking)
        XCTAssertNil(labels.slide)
    }

    /// The poll finding Mission Control with no event, as WindowManager's Accessibility can report the bar just
    /// before 1508: an event within 0.1s of it is the open's, replayed from it, not a close's.
    func testAnEventSoonAfterThePollFoundMissionControlIsItsOpens() throws {
        let labels = try polledWindowManagersLabels()
        XCTAssertNil(labels.slide)

        system.now += 0.002
        system.post(openedOrClosed)
        XCTAssertEqual(labels.slide?.reference, system.now)
        XCTAssertEqual(labels.slide?.timing, WindowManagerMotion.open)
        XCTAssertNil(labels.missionControlEndedAt)
    }

    /// One later than that is a close's, as any other while Mission Control shows.
    func testAnEventLongAfterThePollFoundMissionControlIsAClosesOwn() throws {
        let labels = try polledWindowManagersLabels()

        system.now += 0.15
        system.post(openedOrClosed)
        XCTAssertNil(labels.slide)
        XCTAssertEqual(labels.missionControlEndedAt, system.now)
    }

    /// WindowManager's tracker, Mission Control found open by its poll with no event.
    private func polledWindowManagersLabels() throws -> MissionControlLabels {
        system.runningApps[SpacesBarHost.windowManager.bundleID] = FakeWindowManagerAccessibility.pid
        let labels = makeLabels(host: .windowManager) { environment in
            environment.source.finding.showsMissionControl = { _, _ in true }
        }
        labels.start()
        try XCTUnwrap(system.polls.first).poll()
        XCTAssertTrue(labels.isTracking)
        XCTAssertTrue(labels.openAwaitsEvent)
        return labels
    }

    /// A close turned back and then ended unreplayed, its second starts as tracking ends, not at the close turned
    /// back: the event of the close that ended may yet come.
    func testACloseEndingUnreplayedStartsItsSecondAsTrackingEnds() {
        let labels = windowManagersLabels()
        system.post(openedOrClosed)
        labels.slide = TimedSlide(timing: WindowManagerMotion.close, reference: system.now + 0.5, from: 0, to: 1)
        labels.slide = TimedSlide(timing: WindowManagerMotion.open, reference: system.now + 0.6, from: 0.5, to: 0)
        system.now += 1
        labels.endTracking()
        XCTAssertEqual(labels.closeBegan, system.now)
    }

    /// With clicks off, the trackpad's clicks and drops reach the tracker and do nothing, though its swipes are
    /// followed: a click in Mission Control is only noted, with what it hit, for its timing to be measured.
    func testWithClicksOffAClickIsOnlyNotedAndADropDoesNothing() {
        system.isRecording = true
        let labels = makeLabels(features: BarFeatures.all.subtracting(.clicks))

        swipe.onSwipe?()
        XCTAssertTrue(labels.isTracking)
        let slide = labels.slide
        swipe.onClick?(CGPoint(x: 10, y: 20))
        swipe.onDrop?(CGPoint(x: 30, y: 40))
        XCTAssertEqual(system.notes.filter { $0.text.hasPrefix("click at") }.map(\.text),
                       ["click at 10,20 on a window or the desktop"])
        XCTAssertFalse(system.notes.contains { $0.text.hasPrefix("drop at") })
        XCTAssertEqual(labels.slide, slide)
        XCTAssertEqual(reader.remeasuresSoon, 0)
    }

    /// A click is told by what it hit among the bars: a desktop's thumbnail, or its name in a row of names; a bar
    /// between its desktops; or off every bar.
    func testAClickIsToldByWhatItHit() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let frames = (0..<3).map { CGRect(x: 600 + CGFloat($0) * 90, y: 4, width: 80, height: 32) }
        let names = BarLayout(
            bar: nil, firstButton: nil, frame: CGRect(x: 0, y: 0, width: 2560, height: 40), firstButtonX: nil,
            screen: screen, displayID: 1, captions: [],
            buttons: frames.enumerated().map { (AXUIElementCreateApplication(getpid()), "Desktop \($0.offset + 1)",
                                                $0.element) })
        let geometry = SpacesBarHost.windowManager.fakeSource().geometry
        XCTAssertFalse(geometry.showsThumbnails(names))
        XCTAssertEqual(MissionControlLabels.hit(at: CGPoint(x: 640, y: 20), bars: [names], geometry: geometry),
                       "names row \"Desktop 1\"")
        XCTAssertEqual(MissionControlLabels.hit(at: CGPoint(x: names.frame.maxX - 1, y: names.frame.midY),
                                                bars: [names], geometry: geometry),
                       "the bar, off its desktops")
        XCTAssertEqual(MissionControlLabels.hit(at: CGPoint(x: names.frame.midX, y: names.frame.maxY + 100),
                                                bars: [names], geometry: geometry),
                       "a window or the desktop")
    }

    func testWithTheNativeLookOffItsChosenStyleReadsNoBackgroundsAndASessionIsInTheSpacesColours() {
        system.grantedStyle = .nativeLook
        let labels = makeLabels(features: BarFeatures.all.subtracting(.nativeLook))

        labels.start()
        labels.activeSpaceChanged()
        system.main.drain()
        XCTAssertEqual(system.backgroundReads, 0)

        labels.missionControlBegan(at: system.now)
        XCTAssertTrue(labels.isTracking)
        XCTAssertEqual(labels.labelStyle, .spaceColors)
        XCTAssertEqual(system.backgroundReads, 0)
    }

    /// The environment's features alone decide whether the native look is allowed, for the labels' style and the
    /// Screen Recording they ask for together.
    func testTheEnvironmentsFeaturesDecideWhetherTheNativeLookIsAllowed() {
        system.grantedStyle = .nativeLook
        system.lacksScreenRecording = true
        var environment = system.environment()
        XCTAssertTrue(environment.allowsNativeLook)
        XCTAssertEqual(environment.labelStyle(), .nativeLook)
        XCTAssertTrue(environment.needsScreenRecording())

        environment.source.features.remove(.nativeLook)

        XCTAssertFalse(environment.allowsNativeLook)
        XCTAssertEqual(environment.labelStyle(), .spaceColors)
        XCTAssertFalse(environment.needsScreenRecording())
    }

    func testWithTheNativeLookOffRunningLabelsNeverAskForScreenRecording() {
        system.lacksScreenRecording = true
        let labels = makeLabels(features: BarFeatures.all.subtracting(.nativeLook))

        labels.start()

        XCTAssertEqual(system.screenRecordingRequests, 0)
    }

    func testWithTheNativeLookOnASessionIsInTheChosenStyle() {
        system.grantedStyle = .nativeLook
        let labels = makeLabels()

        labels.missionControlBegan(at: system.now)

        XCTAssertEqual(labels.labelStyle, .nativeLook)
    }

    func testWhatWasKeptIsReadBackForTheFeaturesOnInItsOrder() {
        XCTAssertEqual(MissionControlLabels.kept(toReadWith: BarSource.dock().features),
                       [.strips, .magnification, .looks])
        XCTAssertEqual(MissionControlLabels.kept(toReadWith: SpacesBarHost.windowManager.fakeSource().features),
                       [.magnification, .looks])
        XCTAssertEqual(MissionControlLabels.kept(toReadWith: .perFrameTracking), [.magnification])
        XCTAssertEqual(MissionControlLabels.kept(toReadWith: [.perFrameTracking, .nativeLook]),
                       [.magnification, .looks])
        XCTAssertEqual(MissionControlLabels.kept(toReadWith: [.perFrameTracking, .nativeLook, .thumbnailLooks]),
                       [.strips, .magnification, .looks])
        XCTAssertEqual(MissionControlLabels.kept(toReadWith: [.perFrameTracking, .thumbnailLooks]), [.magnification])
        XCTAssertEqual(MissionControlLabels.kept(toReadWith: [.swipes, .windowServerEvents]), [])
    }

    /// What earlier runs kept is read back through the environment's store, in its order, and taken in: here, which
    /// bars magnify.
    func testWhatWasKeptIsReadBackThroughTheEnvironmentsStore() throws {
        system.keptMagnification = ["FAKE-SCREEN|2560|16": .magnifies]
        let labels = makeLabels()

        labels.readKept()

        XCTAssertEqual(system.loads, [.strips, .magnification, .looks])
        labels.magnification.know(system.screens)
        let bar = try DockBar.thumbnails(16, magnified: 5)
            .layout(spaces: (1...16).map(String.init), labelsUnnamed: true, storedNames: [:])
        XCTAssertTrue(labels.magnification.magnifies(bar))
    }

    func testWithTheNativeLookOffOnlyWhichBarsMagnifyIsReadBack() {
        let labels = makeLabels(features: BarFeatures.all.subtracting(.nativeLook))

        labels.readKept()

        XCTAssertEqual(system.loads, [.magnification])
    }

    func testTheLiveWorldFollowsItsHost() {
        for host in [SpacesBarHost.dock, .windowManager] {
            XCTAssertEqual(TrackerEnvironment.live(on: host).source.bundleID, host.bundleID)
        }
        XCTAssertEqual(TrackerEnvironment.live(on: .dock).source.features, .all)
        XCTAssertEqual(TrackerEnvironment.live(on: .windowManager).source.features,
                       [.perFrameTracking, .swipes, .windowServerEvents, .nativeLook])
        XCTAssertEqual(TrackerEnvironment.live.source.bundleID, SpacesBarHost.current.bundleID)
        XCTAssertTrue(TrackerEnvironment.live(on: .dock).source.geometry is DockGeometry)
        XCTAssertTrue(TrackerEnvironment.live(on: .windowManager).source.geometry is WindowManagerGeometry)
        // The native look, which alone asks for Screen Recording, and none on bars that magnify.
        let windowManager = TrackerEnvironment.live(on: .windowManager)
        XCTAssertTrue(windowManager.allowsNativeLook)
        XCTAssertFalse(windowManager.allowsThumbnailLooks)
        XCTAssertTrue(TrackerEnvironment.live(on: .dock).allowsThumbnailLooks)
        for chosen in [MissionControlLabelStyle.nativeLook, .spaceColors] {
            let needs = { (shown: Bool, granted: Bool) in
                windowManager.needsScreenRecording(namesShown: shown, chosen: chosen, screenRecordingGranted: granted)
            }
            XCTAssertEqual(needs(true, false), chosen == .nativeLook)
            XCTAssertFalse(needs(true, true))
            XCTAssertFalse(needs(false, false))
        }
    }

    /// Tracking reads the bars every frame, so never begins without a reader, as on a host with none yet.
    func testTrackingNeverBeginsWithoutAReader() {
        let labels = MissionControlLabels(
            environment: system.environment(), overlay: overlay, swipe: swipe, reader: nil, clock: clock)

        swipe.onSwipe?()
        labels.missionControlBegan(at: system.now)

        XCTAssertFalse(labels.isTracking)
        XCTAssertFalse(clock.isRunning)
        XCTAssertEqual(overlay.prepared, [])
    }

    func testTrackingLooksForTheHostsApp() {
        let labels = makeLabels(host: .windowManager, features: .all)

        labels.missionControlBegan(at: system.now)

        XCTAssertEqual(system.appsAsked, ["com.apple.WindowManager"])
        XCTAssertFalse(labels.isTracking)
    }

    /// The poll asks the host, through the environment's Accessibility, whether it shows Mission Control, and starts
    /// tracking once it does: WindowManager once it shows a bar.
    func testAPollStartsTrackingOnceTheHostShowsMissionControl() {
        system.runningApps[SpacesBarHost.windowManager.bundleID] = FakeWindowManagerAccessibility.pid
        let accessibility = FakeWindowManagerAccessibility()
        let labels = makeLabels(host: .windowManager) { $0.source.ax = accessibility }
        labels.start()

        system.polls.first?.poll()
        XCTAssertFalse(labels.isTracking)
        accessibility.shown.bars = [.names(2)]
        system.polls.first?.poll()
        XCTAssertTrue(labels.isTracking)
        XCTAssertEqual(system.appsAsked, [SpacesBarHost.windowManager.bundleID])
    }

    /// Without per-frame tracking no label is drawn: a poll finding the host's bar neither tracks it nor draws it.
    func testWithPerFrameTrackingOffAPollDrawsNothing() {
        system.runningApps[SpacesBarHost.windowManager.bundleID] = FakeWindowManagerAccessibility.pid
        let accessibility = FakeWindowManagerAccessibility()
        accessibility.shown.bars = [.names(2)]
        let labels = makeLabels(host: .windowManager, features: .windowServerEvents) { $0.source.ax = accessibility }
        labels.start()

        system.polls.first?.poll()

        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(overlay.renders.count, 0)
    }

    /// Which bars magnify is learned of bars of thumbnails as the environment's geometry tells them: the very one
    /// the environment hands the tracker, not its host's.
    func testTheTrackersMagnificationTellsBarsByTheEnvironmentsGeometry() {
        let geometry = SpyGeometry()
        let labels = makeLabels { $0.source.geometry = geometry }
        XCTAssertIdentical((labels.magnification as? BarMagnification)?.geometry as? SpyGeometry, geometry)
    }

    /// A request hands the reader the policy as it was when asked: a bar the tracker learns afterwards not to magnify
    /// is still followed by the reading under way, whose queue asks it later.
    func testARequestFollowsThePolicyAsItWasWhenAsked() throws {
        let labels = makeLabels()
        let bar = try DockBar.thumbnails(16, magnified: 5)
            .layout(spaces: (1...16).map(String.init), labelsUnnamed: true, storedNames: [:])
        labels.missionControlBegan(at: system.now)
        let asked = try XCTUnwrap(reader.requests.last)
        XCTAssertTrue(asked.follows(bar))

        labels.magnification.adopt(["FAKE-SCREEN|2560|16": .doesNotMagnify])

        XCTAssertFalse(labels.magnification.follows(bar))
        XCTAssertTrue(asked.follows(bar))
    }

    /// A fake WindowManager asked an answer not yet measured fails the test that asked, not the whole run.
    func testAnUnmeasuredAnswerAskedOfTheFakesFailsOnlyItsTest() {
        system.host = .windowManager
        let geometry = system.environment().source.geometry
        XCTExpectFailure("WindowManager's grab is not yet measured") {
            XCTAssertEqual(geometry.grabOffset(pointerX: 200, thumbnailMidX: 144), 0)
        }
    }

    func testAnEndedDockIsLookedForAfresh() {
        let labels = makeLabels()
        labels.start()
        labels.missionControlBegan(at: system.now)
        labels.endTracking()
        labels.missionControlBegan(at: system.now + 1)
        labels.endTracking()
        XCTAssertEqual(system.appsAsked, ["com.apple.dock"])

        labels.appTerminated(FakeSystem.dockPID)
        labels.missionControlBegan(at: system.now + 2)

        XCTAssertEqual(system.appsAsked, ["com.apple.dock", "com.apple.dock"])
    }

    // MARK: - Labels taken off at the close's end

    /// A session whose labels were drawn at rest, kept to the desktop Mission Control opened on, its frame clock then
    /// stopped by Mission Control closing.
    private func closedSession() throws -> MissionControlLabels {
        let labels = makeLabels()
        labels.missionControlBegan(at: system.now)
        frames(for: 0.4, showing: try namesRow(3))
        XCTAssertEqual(overlay.everyDesktop, [false], "kept to this desktop")
        labels.endTracking()
        return labels
    }

    /// As Mission Control closes, the labels are taken off the screen before their windows rejoin every desktop: a
    /// window rejoining while it still shows labels may show them on the desktop.
    func testAClosesEndTakesTheLabelsOffBeforeTheyRejoinEveryDesktop() throws {
        _ = try closedSession()
        XCTAssertEqual(overlay.calls.suffix(2), [.hide, .everyDesktop(true)])
    }

    /// While recording, a hide that took labels off has every label window read from the window server 1, 2, 4, 8, 16
    /// and 30 frames after it, each noted, and then no more.
    func testAHideThatTookLabelsOffIsProbedAtTheWindowServerUntilItsLastSample() throws {
        system.isRecording = true
        system.windowStates = [7001: WindowServerState(isOnScreen: true, alpha: 0)]
        let labels = try closedSession()
        let hidden = system.now
        let frame = clock.frameDuration

        XCTAssertEqual(system.runOnceTimers(until: hidden + 1), 6)
        XCTAssertTrue(system.onceTimers.isEmpty, "no sample after the last")
        let probes = system.notes.filter { $0.text.hasPrefix("hide probe") }
        XCTAssertEqual(probes.map(\.time), [1, 2, 4, 8, 16, 30].map { hidden + Double($0) * frame })
        XCTAssertEqual(probes.first?.text, "hide probe +17ms: window 7001 onscreen a0.00; window 7002 not listed")
        XCTAssertEqual(probes.last?.text, "hide probe +500ms: window 7001 onscreen a0.00; window 7002 not listed")
        withExtendedLifetime(labels) {}
    }

    /// The probe reads nothing with the recording off, nor after a hide that took no label off.
    func testAHideIsProbedOnlyWhileRecordingAndOnlyWhereItTookLabelsOff() throws {
        _ = try closedSession()
        XCTAssertTrue(system.onceTimers.isEmpty, "recording off")

        system.isRecording = true
        let hides = overlay.hides
        let unanswered = makeLabels()
        unanswered.missionControlBegan(at: system.now)
        system.now += clock.frameDuration
        clock.frame(target: system.now + clock.frameDuration)
        unanswered.endTracking()
        XCTAssertGreaterThan(overlay.hides, hides + 1, "hidden while unanswered, and at the end")
        XCTAssertTrue(system.onceTimers.isEmpty, "no label taken off")
    }

    /// A later hide's probe takes over from one still running: only its samples are taken.
    func testALaterHidesProbeTakesOverFromOneStillRunning() throws {
        system.isRecording = true
        let labels = try closedSession()
        system.runOnceTimers(until: system.now + 0.1)
        labels.missionControlBegan(at: system.now)
        frames(for: 0.4, showing: try namesRow(3))
        labels.endTracking()
        let second = system.now
        system.runOnceTimers(until: second + 1)

        let probes = system.notes.filter { $0.text.hasPrefix("hide probe") }.map(\.time)
        XCTAssertEqual(probes.filter { $0 > second }.count, 6)
        XCTAssertEqual(probes.filter { $0 <= second }.count, 3, "the first probe's samples within 0.1s, then none")
    }

    func testResettingRunningLabelsEndsTrackingClosesTheWindowsAndListensForSwipesAfresh() {
        system.grantedStyle = .nativeLook
        system.backgrounds = [CaptionLooks.screenKey(FakeSystem.screen.frame): "hills"]
        let labels = makeLabels()
        labels.start()
        labels.missionControlBegan(at: system.now)
        let reads = system.backgroundReads

        labels.reset(reason: "screens changed")

        XCTAssertFalse(labels.isTracking)
        XCTAssertEqual(reader.ends, 1)
        XCTAssertEqual(overlay.closes, 1)
        XCTAssertEqual(swipe.stops, 1)
        XCTAssertEqual(swipe.starts, 2)
        XCTAssertEqual(system.backgroundReads, reads)
        system.main.drain()
        XCTAssertEqual(system.backgroundReads, reads + 1)
    }

    func testTheWindowsOverTheBarsAreListedOffTheMainThreadAndNotedOnIt() {
        system.isRecording = true
        system.windows = [ListedWindow(
            layer: 20, owner: "Dock", pid: FakeSystem.dockPID, bounds: CGRect(x: 0, y: 0, width: 2560, height: 146),
            name: nil)]
        let labels = makeLabels()
        let noted = { (prefix: String) in self.system.notes.contains { $0.text.hasPrefix(prefix) } }

        labels.missionControlBegan(at: system.now)
        XCTAssertFalse(noted("windows over the bar"))
        system.background.drain()
        XCTAssertFalse(noted("windows over the bar"))
        system.main.drain()

        XCTAssertTrue(noted("windows over the bar (tracking began): 20 Dock 0,0,2560,146; +0 at layer 0"))
        XCTAssertTrue(noted("overlay level 21 would be: above the Dock's layer 20, below the menu bar's 24"))
    }
}
