//
//  BarFindingTests.swift
//  SpacemanTests
//

import ApplicationServices
import XCTest
@testable import Spaceman

/// Where WindowManager keeps its bars in its Accessibility. Its other facts are its `BarSource`'s.
final class BarFindingTests: XCTestCase {

    private let finding = BarFinding.windowManager

    /// WindowManager shows Mission Control while it shows a Spaces Bar, wherever its finding finds one: no child titled
    /// for it counts.
    func testMissionControlShowsWhileThereIsASpacesBar() {
        let tree = AXTree()
        tree.add(title: "Mission Control", under: tree.app)
        XCTAssertFalse(finding.showsMissionControl(tree.app, tree))
        tree.add(identifier: "mc.spaces", under: tree.add(under: tree.app))
        XCTAssertTrue(finding.showsMissionControl(tree.app, tree))
    }

    /// The bars are the groups identified `mc.spaces`, from the app's children down to three levels below it, as each
    /// display's group holds its own.
    func testTheBarsAreTheGroupsOfSpaces() {
        let tree = AXTree()
        let first = tree.add(identifier: "mc.spaces", under: tree.add(identifier: "mc.display", under: tree.app))
        var level = tree.app
        for _ in 1...2 { level = tree.add(under: level) }
        let deep = tree.add(identifier: "mc.spaces", under: level)
        tree.add(identifier: "mc.spaces", under: tree.add(under: level))

        XCTAssertEqual(tree.places(of: finding.bars(tree.app, tree)), tree.places(of: [first, deep]))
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
