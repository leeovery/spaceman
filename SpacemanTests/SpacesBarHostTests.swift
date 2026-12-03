//
//  SpacesBarHostTests.swift
//  SpacemanTests
//

import ApplicationServices
import XCTest
@testable import Spaceman

/// The app drawing the Spaces Bar on each macOS, and where it keeps its bars. Its other facts are its `BarSource`'s.
final class SpacesBarHostTests: XCTestCase {

    func testTheDockHostsTheBarUpToMacOS26AndWindowManagerFrom27() {
        XCTAssertEqual(SpacesBarHost.host(onMajorVersion: 15), .dock)
        XCTAssertEqual(SpacesBarHost.host(onMajorVersion: 26), .dock)
        XCTAssertEqual(SpacesBarHost.host(onMajorVersion: 27), .windowManager)
        XCTAssertEqual(SpacesBarHost.host(onMajorVersion: 28), .windowManager)
    }

    func testThisMacsHostIsItsMacOSs() {
        XCTAssertEqual(
            SpacesBarHost.current,
            SpacesBarHost.host(onMajorVersion: ProcessInfo.processInfo.operatingSystemVersion.majorVersion))
    }

    func testEachHostKnowsItsAppsBundleID() {
        XCTAssertEqual(SpacesBarHost.dock.bundleID, "com.apple.dock")
        XCTAssertEqual(SpacesBarHost.windowManager.bundleID, "com.apple.WindowManager")
    }

    /// WindowManager shows Mission Control while it shows a Spaces Bar, wherever its finding finds one: no child
    /// titled for it counts, as the Dock's does.
    func testWindowManagerShowsMissionControlWhileItShowsASpacesBar() {
        let tree = AXTree()
        tree.add(title: "Mission Control", under: tree.app)
        XCTAssertFalse(SpacesBarHost.windowManager.showsMissionControl(in: tree.app, through: tree))
        tree.add(identifier: "mc.spaces", under: tree.add(under: tree.app))
        XCTAssertTrue(SpacesBarHost.windowManager.showsMissionControl(in: tree.app, through: tree))
    }

    func testTheDockShowsMissionControlWhileItsAppHasAChildOfThatTitle() {
        let tree = AXTree()
        tree.add(title: "Dock", under: tree.app)
        XCTAssertFalse(SpacesBarHost.dock.showsMissionControl(in: tree.app, through: tree))
        tree.add(title: "Mission Control", under: tree.app)
        XCTAssertTrue(SpacesBarHost.dock.showsMissionControl(in: tree.app, through: tree))
    }

    /// The Dock's bars are those titled so in the first of its app's children titled Mission Control, from its
    /// children down to four levels below it, never inside a bar.
    func testTheDocksBarsAreItsSpacesBarsInItsMissionControl() {
        let tree = AXTree()
        tree.add(title: "Spaces Bar", under: tree.add(title: "Dock", under: tree.app))
        let missionControl = tree.add(title: "Mission Control", under: tree.app)
        let shallow = tree.add(title: "Spaces Bar", under: missionControl)
        tree.add(title: "Spaces Bar", under: shallow)
        var level = missionControl
        for _ in 1...3 { level = tree.add(under: level) }
        let deep = tree.add(title: "Spaces Bar", under: level)
        tree.add(title: "Spaces Bar", under: tree.add(under: level))
        tree.add(title: "Spaces Bar", under: tree.add(title: "Mission Control", under: tree.app))

        XCTAssertEqual(tree.places(of: SpacesBarHost.dock.bars(in: tree.app, through: tree)),
                       tree.places(of: [shallow, deep]))
    }

    func testTheDockHasNoBarsWithoutMissionControl() {
        let tree = AXTree()
        tree.add(title: "Spaces Bar", under: tree.app)
        XCTAssertTrue(SpacesBarHost.dock.bars(in: tree.app, through: tree).isEmpty)
    }

    /// WindowManager's bars are its groups identified `mc.spaces`, from its app's children down to three levels below
    /// it, as each display's group holds its own.
    func testWindowManagersBarsAreItsGroupsOfSpaces() {
        let tree = AXTree()
        let first = tree.add(identifier: "mc.spaces", under: tree.add(identifier: "mc.display", under: tree.app))
        var level = tree.app
        for _ in 1...2 { level = tree.add(under: level) }
        let deep = tree.add(identifier: "mc.spaces", under: level)
        tree.add(identifier: "mc.spaces", under: tree.add(under: level))

        XCTAssertEqual(tree.places(of: SpacesBarHost.windowManager.bars(in: tree.app, through: tree)),
                       tree.places(of: [first, deep]))
    }

    /// Each host's finding, which its bar source and so its reader hold, finds the bars and Mission Control as the host
    /// does, through whichever Accessibility it is handed.
    func testEachHostsFindingFindsItsBarsAsTheHostDoes() {
        let tree = AXTree()
        let missionControl = tree.add(title: "Mission Control", under: tree.app)
        let dockBar = tree.add(title: "Spaces Bar", under: missionControl)
        let windowManagerBar = tree.add(identifier: "mc.spaces", under: tree.app)

        XCTAssertEqual(tree.places(of: SpacesBarHost.dock.finding.bars(tree.app, tree)), tree.places(of: [dockBar]))
        XCTAssertEqual(tree.places(of: SpacesBarHost.windowManager.finding.bars(tree.app, tree)),
                       tree.places(of: [windowManagerBar]))
        XCTAssertTrue(SpacesBarHost.dock.finding.showsMissionControl(tree.app, tree))
        XCTAssertTrue(SpacesBarHost.windowManager.finding.showsMissionControl(tree.app, tree))
    }

    /// The Dock's button that adds a desktop is its bar's own child identified `mc.spaces.add`; none deeper, nor
    /// another's.
    func testTheDocksAddButtonIsTheBarsChildIdentifiedForIt() {
        let tree = AXTree()
        let bar = tree.add(title: "Spaces Bar", under: tree.app)
        tree.add(identifier: "mc.spaces.add", under: tree.add(identifier: "mc.spaces.list", under: bar))
        let add = tree.add(identifier: "mc.spaces.add", under: bar)
        let bare = tree.add(title: "Spaces Bar", under: tree.app)

        let found = SpacesBarHost.dock.finding.addButton(bar, tree)
        XCTAssertEqual(tree.places(of: found.map { [$0] } ?? []), tree.places(of: [add]))
        XCTAssertNil(SpacesBarHost.dock.finding.addButton(bare, tree))
    }

    /// WindowManager has no button that adds a desktop, as B0's probe found on both rows: none is looked for, even
    /// where a child is identified as the Dock's is.
    func testWindowManagerHasNoAddButtonAndLooksForNone() {
        let tree = AXTree()
        let bar = tree.add(identifier: "mc.spaces", under: tree.app)
        tree.add(identifier: "mc.spaces.add", under: bar)

        XCTAssertNil(SpacesBarHost.windowManager.finding.addButton(bar, tree))
        XCTAssertEqual(tree.asked, 0)
    }

    /// The native look on every version: on 26 under thumbnails as on the names, from 27 on the names row alone.
    func testTheNativeLookIsAllowedOnEveryVersionUnderThumbnailsUpToMacOS26() {
        XCTAssertTrue(TrackerEnvironment.live.allowsNativeLook)
        XCTAssertEqual(
            TrackerEnvironment.live.allowsThumbnailLooks,
            ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27)
    }
}

/// Accessibility as a tree of made-up elements, each titled or identified or neither, and nothing else: what a host's
/// bar finding asks of it. Each element is an application element of a process no test runs, its own by its pid.
private final class AXTree: AXClient {
    private static let firstPID: pid_t = 95_000

    private var nodes: [(element: AXUIElement, title: String?, identifier: String?, children: [AXUIElement])] = []
    /// How many of its elements' children, titles and identifiers have been asked for.
    private(set) var asked = 0

    /// The app's element, the tree's root.
    var app: AXUIElement { nodes[0].element }

    init() {
        nodes = [(AXUIElementCreateApplication(Self.firstPID), nil, nil, [])]
    }

    /// A new element, last of `parent`'s children.
    @discardableResult
    func add(title: String? = nil, identifier: String? = nil, under parent: AXUIElement) -> AXUIElement {
        let element = AXUIElementCreateApplication(Self.firstPID + pid_t(nodes.count))
        nodes.append((element, title, identifier, []))
        if let index = place(of: parent) { nodes[index].children.append(element) }
        return element
    }

    /// Each element's place among those made, for a test to compare.
    func places(of elements: [AXUIElement]) -> [Int?] {
        elements.map(place(of:))
    }

    private func place(of element: AXUIElement) -> Int? {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        let place = Int(pid - Self.firstPID)
        return nodes.indices.contains(place) ? place : nil
    }

    func element(ofProcess pid: pid_t) -> AXUIElement { app }
    func children(of element: AXUIElement) -> [AXUIElement] {
        asked += 1
        return place(of: element).map { nodes[$0].children } ?? []
    }
    func title(of element: AXUIElement) -> String? {
        asked += 1
        return place(of: element).flatMap { nodes[$0].title }
    }
    func identifier(of element: AXUIElement) -> String? {
        asked += 1
        return place(of: element).flatMap { nodes[$0].identifier }
    }
    func childCount(of element: AXUIElement) -> Int? { nil }
    func selectedChild(of list: AXUIElement) -> AXUIElement? { nil }
    func position(of element: AXUIElement) -> CGPoint? { nil }
    func frame(of element: AXUIElement) -> CGRect? { nil }
    func frames(of elements: [AXUIElement]) -> [CGRect]? { nil }
}
