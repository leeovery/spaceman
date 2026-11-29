//
//  AppSources.swift
//  SpacemanTests
//
//  The app's Swift sources, read to check where in them a type is used.
//

import XCTest

/// The scans read every line, comments too: a doc comment that names a type or a call is found as its use is.
enum AppSources {

    /// Each line of the app's sources, outside the files `homes`, that makes one of `types` or asks one of its statics,
    /// as `file:line`, failing if the sources weren't found.
    static func lines(using types: [String], outside homes: Set<String>, file: StaticString = #filePath,
                      line: UInt = #line) throws -> [String] {
        try lines(matching: types.map { NSRegularExpression.escapedPattern(for: $0) + "[(.]" }, outside: homes,
                  file: file, line: line)
    }

    /// Each line of the app's sources, outside the files `homes`, that any of the regular expressions `patterns`
    /// matches, as `file:line`, failing if the sources weren't found.
    static func lines(matching patterns: [String], outside homes: Set<String>, file: StaticString = #filePath,
                      line: UInt = #line) throws -> [String] {
        let expressions = try patterns.map { try NSRegularExpression(pattern: $0) }
        let app = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Spaceman")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        var read = 0
        var found: [String] = []
        for case let source as URL in files where source.pathExtension == "swift" {
            if homes.contains(source.lastPathComponent) { continue }
            read += 1
            let lines = try String(contentsOf: source, encoding: .utf8).components(separatedBy: "\n")
            for (number, text) in lines.enumerated() where expressions.contains(where: { $0.matches(text) }) {
                found.append("\(source.lastPathComponent):\(number + 1)")
            }
        }
        XCTAssertGreaterThan(read, 50, "the app's sources weren't found at \(app.path)", file: file, line: line)
        return found
    }
}

private extension NSRegularExpression {
    func matches(_ text: String) -> Bool {
        firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
