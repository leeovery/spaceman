//
//  CaptionLooks.swift
//  Spaceman
//
//  The looks captured for Mission Control's captions, and what each session's captures have learned.
//

import AppKit

/// The looks captured for the captions, kept across sessions, and on disk across launches, while the screens show
/// what they were captured over, and the captions this session's captures could find no look for.
struct CaptionLooks {

    /// A look for a caption with the bar at its height: captured for it exactly, or borrowed from its name.
    /// A look from the bar at another height is never borrowed: it would draw a names-row caption's
    /// larger text and darker plate over a thumbnail's, or the other way round.
    typealias Found = (look: NativeCaptionLook, exact: Bool)

    /// Where a caption's look is kept. It belongs to its screen, the text it covers and the name over
    /// it, and to the bar's height: hover-expanded thumbnails put the captions over a different part of
    /// the bar. Every key starts with `screen` and a `|`.
    struct Keys {
        let screen: String
        let exact: String
        /// By name alone, whatever caption it covers, for a caption that has moved to another thumbnail.
        let name: String
    }

    /// A capture under way: the session it belongs to, which attempt at the bars it is, and the captions
    /// it asks about.
    struct Capture {
        let session: Int
        let attempt: Int
        let asked: [Keys]
    }

    /// What a capture brought back: looks by `Keys.exact`, the screens it failed to capture, and each
    /// captured screen's background and when its shot came back (system uptime), by `Keys.screen`; and, by
    /// `Keys.exact`, the plain image of each look in use as the capture was asked for that outlasts what it found.
    struct Result {
        var found: [String: NativeCaptionLook] = [:]
        var failed: Set<String> = []
        var backgrounds: [String: String] = [:]
        var taken: [String: TimeInterval] = [:]
        var outlasting: [String: CGImage] = [:]
    }

    enum Outcome: Equatable {
        /// From an earlier session: nothing taken, for `finishLate` to take.
        case stale
        /// The bars moved before any of its screens was shot: nothing taken, and the bars are captured again once
        /// at rest.
        case moved
        case kept
        /// Kept in part: a screen failed or was shot after the bars moved, or a look moved a caption and waits for
        /// another capture to agree.
        case retry
    }

    /// A screen's looks as kept on disk: what it showed behind them, and each look by its keys less the screen's.
    struct ScreenLooks {
        struct Entry {
            let exact: String
            let name: String
            let look: NativeCaptionLook
        }

        let background: String
        let entries: [Entry]
    }

    static let attemptLimit = 4
    /// How long, of the bars at rest, a caption waits for its look before its label is drawn in the
    /// fallback style, so names show though no capture ever runs, as when a bar is never reported fully
    /// in. Counted only at rest, so the fallback never switches in over captions on the move.
    static let lookWait: TimeInterval = 1.5

    private var exact: [String: NativeCaptionLook] = [:]
    private var byName: [String: NativeCaptionLook] = [:]
    /// Each look in `exact`'s `Keys.name`, by its `Keys.exact`.
    private var nameKeys: [String: String] = [:]
    /// Captures that placed a caption away from its look in use, each waiting for another to agree.
    private var waiting: [String: NativeCaptionLook] = [:]
    /// This session's captions no look can arrive for, by `Keys.exact`: a capture with the bar at one height
    /// says nothing of its captions at another.
    private var spent: Set<String> = []
    /// This session's captions drawn as boxes for want of a look, by `Keys.exact`, where the host never awaits one.
    private var boxed: Set<String> = []
    /// This session's captions its own captures have given a look, by `Keys.exact`: newer than any an earlier
    /// session's capture, landing late, brings.
    private var takenThisSession: Set<String> = []
    /// How long the bars have rested this session, and since when they have been resting, if they are.
    private var restTime: TimeInterval = 0
    private var restingAt: TimeInterval?
    /// `restTime` when this session first drew each caption without a look, by `Keys.exact`.
    private var lookless: [String: TimeInterval] = [:]
    /// What each screen showed behind its captions when its looks were captured, by `Keys.screen`.
    private(set) var backgrounds: [String: String] = [:]
    private(set) var session = 0

    static func screenKey(_ screen: CGRect) -> String {
        "\(screen.minX),\(screen.minY)"
    }

    static func keys(bar: BarLayout, caption: Caption) -> Keys {
        let screen = screenKey(bar.screen)
        let height = BarKey.points(bar.frame.height)
        return Keys(
            screen: screen, exact: "\(screen)|\(caption.covers)|\(caption.name)|\(height)",
            name: "\(screen)|\(caption.name)|\(height)")
    }

    /// The look `caption` wears on `bar`, if one fits it there.
    func look(for caption: Caption, on bar: BarLayout) -> Found? {
        let keys = Self.keys(bar: bar, caption: caption)
        if let look = exact[keys.exact], look.fits(caption) { return (look, true) }
        // Moved to another thumbnail, as when a desktop comes, goes or is dragged: until a capture
        // of it there, the look it had elsewhere.
        return byName[keys.name].flatMap { $0.fits(caption) ? ($0, false) : nil }
    }

    /// The look `caption` wears on `bar` for a host that never waits for one: the one held, unless this session has
    /// drawn the caption without one, which keeps it a box until the session ends.
    mutating func lookHeldThroughout(for caption: Caption, on bar: BarLayout) -> Found? {
        let key = Self.keys(bar: bar, caption: caption).exact
        guard !boxed.contains(key), let found = look(for: caption, on: bar) else {
            boxed.insert(key)
            return nil
        }
        return found
    }

    /// A caption's text colour and the bar's colour, each nil where none was measured.
    struct Colors {
        var text: CGColor?
        var bar: CGColor?
    }

    /// The colours captured on `screen` (a `Keys.screen`), each from looks with the bar `height` tall where any has
    /// one, else from looks at any height, as the names row's.
    func measuredColors(onScreen screen: String, height: CGFloat) -> Colors {
        let onScreen = exact.filter { Self.screen(ofKey: $0.key) == screen }.sorted { $0.key < $1.key }
        let atHeight = onScreen.filter { Self.height(ofKey: $0.key) == CGFloat(BarKey.points(height)) }.map(\.value)
        let anyHeight = onScreen.map(\.value)
        func first(_ color: (NativeCaptionLook) -> CGColor?) -> CGColor? {
            atHeight.lazy.compactMap(color).first ?? anyHeight.lazy.compactMap(color).first
        }
        return Colors(text: first { $0.textColor }, bar: first { $0.barColor })
    }

    /// Whether a look may yet be captured for a caption that has none: not once a capture has found
    /// none for it or given up, nor once it has waited `lookWait` of the bars at rest.
    mutating func lookMayArrive(for caption: Caption, on bar: BarLayout) -> Bool {
        let key = Self.keys(bar: bar, caption: caption).exact
        guard !spent.contains(key) else { return false }
        let since = lookless[key] ?? restTime
        lookless[key] = since
        return restTime - since < Self.lookWait
    }

    /// Notes, each frame, whether the bars are at rest: fully in, with nothing moving them.
    mutating func noteBars(resting: Bool, at time: TimeInterval) {
        if resting, let since = restingAt { restTime += time - since }
        restingAt = resting ? time : nil
    }

    /// Starts a session: every caption may get its look again.
    mutating func beginSession() {
        session += 1
        spent = []
        boxed = []
        takenThisSession = []
        restTime = 0
        restingAt = nil
        lookless = [:]
    }

    /// The capture of `bars` at rest as this session's `attempt`.
    func capture(of bars: [BarLayout], attempt: Int) -> Capture {
        Capture(session: session, attempt: attempt, asked: bars.flatMap { bar in
            let rest = bar.atRest()
            return rest.captions.map { Self.keys(bar: rest, caption: $0) }
        })
    }

    /// The screens of `result` shot after the bars began to move at `movedAt`, if they did while it ran: their
    /// shots may have caught the bars moving. A screen shot before then caught them at rest, as a bar of names
    /// is shot moments before the pointer enters it and the host grows it.
    static func screensShotMoving(_ result: Result, movedAt: TimeInterval?) -> Set<String> {
        guard let movedAt else { return [] }
        return Set(result.taken.filter { $0.value > movedAt }.keys)
    }

    /// Takes in what `capture` found, but for the screens `moved`, shot after the bars began to move, unless it
    /// belongs to an earlier session. A caption it found no look for is spent; one on a screen it failed to capture,
    /// or shot moving, is asked about again, unless this was the last attempt.
    mutating func finish(_ capture: Capture, _ result: Result, movedOn moved: Set<String>) -> Outcome {
        guard capture.session == session else { return .stale }
        let lastAttempt = capture.attempt >= Self.attemptLimit
        let asked = Set(capture.asked.map(\.screen))
        guard moved.isEmpty || !asked.isSubset(of: moved) else {
            if lastAttempt { spent.formUnion(capture.asked.map(\.exact)) }
            return .moved
        }
        var retry = false
        for keys in capture.asked {
            if moved.contains(keys.screen) {
                if lastAttempt { spent.insert(keys.exact) } else { retry = true }
            } else if result.failed.contains(keys.screen) {
                if lastAttempt { spent.insert(keys.exact) } else { retry = true }
            } else if let captured = result.found[keys.exact] {
                if take(captured, for: keys, in: result) { takenThisSession.insert(keys.exact) } else { retry = true }
            } else {
                spent.insert(keys.exact)
            }
        }
        backgrounds.merge(result.backgrounds.filter { !result.failed.contains($0.key) && !moved.contains($0.key) }) {
            $1
        }
        return retry ? .retry : .kept
    }

    /// Takes in what `capture`, from an earlier session, found, for the screens it shot at rest that show, as this
    /// session began, the `current` background it was shot over. It leaves this session's captions be: none is
    /// spent or asked about again, and none this session's own captures have given a look is given its older one.
    /// Returns the screens it took looks for.
    mutating func finishLate(
        _ capture: Capture, _ result: Result, movedOn moved: Set<String>, showing current: [String: String]
    ) -> Set<String> {
        let screens = Set(result.backgrounds.filter { screen, background in
            !result.failed.contains(screen) && !moved.contains(screen) && current[screen] == background
        }.keys)
        for keys in capture.asked where screens.contains(keys.screen) && !takenThisSession.contains(keys.exact) {
            if let captured = result.found[keys.exact] { take(captured, for: keys, in: result) }
        }
        backgrounds.merge(result.backgrounds.filter { screens.contains($0.key) }) { $1 }
        return screens
    }

    /// The looks in use for `asked` that a capture can leave in use, by `Keys.exact`: those with `refreshLevels`, for
    /// the capture to compare with what it finds.
    func refreshable(_ asked: [Keys]) -> [String: NativeCaptionLook] {
        Dictionary(asked.compactMap { keys in
            exact[keys.exact].flatMap { $0.refreshLevels == nil ? nil : (keys.exact, $0) }
        }) { first, _ in first }
    }

    /// The plain image of each of `held`, by `Keys.exact`, that outlasts the look `found` holds for its caption.
    /// Compares plates: off the main thread.
    static func outlasting(
        _ held: [String: NativeCaptionLook], by found: [String: NativeCaptionLook]
    ) -> [String: CGImage] {
        held.reduce(into: [:]) { outlasting, entry in
            guard let fresh = found[entry.key], entry.value.outlasts(fresh), let image = entry.value.plain?.image
            else { return }
            outlasting[entry.key] = image
        }
    }

    /// Uses a captured look, unless it moves the caption from the look in use and no earlier capture
    /// agrees with it yet, or the look in use outlasts it, as `result` found.
    @discardableResult
    private mutating func take(_ captured: NativeCaptionLook, for keys: Keys, in result: Result) -> Bool {
        let held = exact[keys.exact]
        let outlasting = held?.plain.map { $0.image === result.outlasting[keys.exact] } ?? false
        let settled = NativeCaptionLook.settle(
            captured: captured, held: held, outlasting: outlasting, waiting: waiting[keys.exact])
        waiting[keys.exact] = settled.waiting
        guard let use = settled.use else { return false }
        exact[keys.exact] = use
        byName[keys.name] = use
        nameKeys[keys.exact] = keys.name
        return true
    }

    /// `screen`'s looks (a `Keys.screen`), to keep on disk: those in use, with what it showed behind them. Nil for
    /// a screen whose background isn't known.
    func screenLooks(_ screen: String) -> ScreenLooks? {
        guard let background = backgrounds[screen] else { return nil }
        let prefix = screen.count + 1
        let entries = exact.filter { Self.screen(ofKey: $0.key) == screen }.sorted { $0.key < $1.key }
            .compactMap { key, look in
                nameKeys[key].map { ScreenLooks.Entry(exact: String(key.dropFirst(prefix)),
                                                      name: String($0.dropFirst(prefix)), look: look) }
            }
        return ScreenLooks(background: background, entries: entries)
    }

    /// Takes looks kept on disk, by `BarKey.looks`, for `screens`: only those captured over what each
    /// screen shows now, its `current` background, by `Keys.screen`, and only for captions this run has no look
    /// for, on screens it hasn't captured over another background. Returns how many it took.
    mutating func adopt(
        _ stored: [String: ScreenLooks], screens: [ScreenInfo], current: [String: String]
    ) -> Int {
        var taken = 0
        for info in screens {
            guard let uuid = info.uuid,
                  let kept = stored[BarKey.looks(display: uuid, screen: info.frame.size)]
            else { continue }
            let screen = Self.screenKey(info.frame)
            guard current[screen] == kept.background, (backgrounds[screen] ?? kept.background) == kept.background
            else { continue }
            backgrounds[screen] = kept.background
            for entry in kept.entries where exact["\(screen)|\(entry.exact)"] == nil {
                let keys = Keys(screen: screen, exact: "\(screen)|\(entry.exact)", name: "\(screen)|\(entry.name)")
                exact[keys.exact] = entry.look
                if byName[keys.name] == nil { byName[keys.name] = entry.look }
                nameKeys[keys.exact] = keys.name
                taken += 1
            }
        }
        return taken
    }

    /// Drops the looks captured over another background than the screens show now, so their native
    /// captions show until they are captured again. Returns how many screens it dropped.
    mutating func dropLooks(capturedOver current: [String: String]) -> Int {
        let stale = Self.staleScreens(captured: backgrounds, current: current)
        guard !stale.isEmpty else { return 0 }
        exact = Self.dropping(exact, on: stale)
        byName = Self.dropping(byName, on: stale)
        nameKeys = Self.dropping(nameKeys, on: stale)
        waiting = Self.dropping(waiting, on: stale)
        spent = spent.filter { !stale.contains(Self.screen(ofKey: $0)) }
        for screen in stale { backgrounds[screen] = nil }
        return stale.count
    }

    /// The screens whose looks were captured over another background than they show now. A screen
    /// not connected keeps its looks until it is back to compare.
    static func staleScreens(captured: [String: String], current: [String: String]) -> Set<String> {
        Set(captured.compactMap { screen, background in
            current[screen].flatMap { $0 == background ? nil : screen }
        })
    }

    /// `entries`, keyed by `Keys`, without those of `screens`.
    static func dropping<Value>(_ entries: [String: Value], on screens: Set<String>) -> [String: Value] {
        entries.filter { !screens.contains(screen(ofKey: $0.key)) }
    }

    private static func screen(ofKey key: String) -> String {
        String(key.prefix { $0 != "|" })
    }

    /// The bar's height in a `Keys.exact`, its last part.
    private static func height(ofKey key: String) -> CGFloat? {
        key.split(separator: "|").last.flatMap { Double($0) }.map { CGFloat($0) }
    }
}

// MARK: - Backgrounds

extension CaptionLooks {

    /// What each screen shows behind its captions, by `Keys.screen`: which display it is, at what size
    /// and scale, the appearance, accent colour and contrast settings, and its wallpaper. A dynamic or
    /// shuffling wallpaper can change the picture without changing these. On the main thread: it takes
    /// a few milliseconds, once a capture.
    static func currentBackgrounds() -> [String: String] {
        let workspace = NSWorkspace.shared
        let appearance = "\(NSApp.effectiveAppearance.name.rawValue)|\(describe(NSColor.controlAccentColor))"
            + "|\(workspace.accessibilityDisplayShouldReduceTransparency)"
            + "|\(workspace.accessibilityDisplayShouldIncreaseContrast)"
        return Dictionary(NSScreen.screens.map { screen in
            let display = SpaceOrder.displayUUID(of: screen) ?? "unknown"
            let options = (workspace.desktopImageOptions(for: screen) ?? [:])
                .map { "\($0.key.rawValue)=\(describe($0.value))" }.sorted().joined(separator: ",")
            let image = workspace.desktopImageURL(for: screen)?.absoluteString ?? "none"
            let described = describeScreen(display: display, size: screen.frame.size, scale: screen.backingScaleFactor)
            return (screenKey(ScreenInfo.axFrame(of: screen)), "\(described)|\(appearance)|\(image)|\(options)")
        }) { first, _ in first }
    }

    /// A screen as its background names it: its display, and its size and scale as read, unrounded, unlike the keys
    /// `BarKey` makes: both caches' files hold backgrounds so.
    static func describeScreen(display: String, size: CGSize, scale: CGFloat) -> String {
        "\(display)|\(size.width)x\(size.height)@\(scale)"
    }

    /// An option's value, the same each time it is read: a colour's description can include its address.
    static func describe(_ value: Any) -> String {
        guard let color = value as? NSColor else { return "\(value)" }
        guard let rgb = color.usingColorSpace(.sRGB) else { return "colour" }
        return String(format: "%.3f %.3f %.3f %.3f", rgb.redComponent, rgb.greenComponent, rgb.blueComponent,
                      rgb.alphaComponent)
    }
}
