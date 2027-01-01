//
//  MissionControlCaches.swift
//  Spaceman
//
//  What the Mission Control labels keep in Spaceman's caches folder, so the first session after a launch is
//  labelled from its first frame: the bands its plates are cut from and which bars magnify.
//

import AppKit
import ImageIO
import os

/// Files in folders of Spaceman's caches folder, one property list each, read and written in order off the main
/// thread.
enum CacheFiles {

    private static let log = Logger(subsystem: Constants.AppInfo.bundleId, category: "missionControlLook")
    private static let queue = DispatchQueue(label: "\(Constants.AppInfo.bundleId).caches", qos: .utility)

    private static func folder(_ name: String) -> URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Constants.AppInfo.bundleId, isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
    }

    /// Writes what `encode` gives, worked out off the main thread, as `file` in the folder `name`.
    static func write(_ file: String, in name: String, _ encode: @escaping () -> Data?) {
        queue.async { store(encode(), as: file, in: name) }
    }

    private static func store(_ data: Data?, as file: String, in name: String) {
        guard let folder = folder(name), let data else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: folder.appendingPathComponent("\(file).plist"), options: .atomic)
        } catch {
            log.log("Couldn't keep \(file, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Reads every file in the folder `name` that `decode` makes sense of, by file name, in order with the
    /// writes, and hands them to `done` on the main thread.
    static func readAll<Value>(
        in name: String, decode: @escaping (Data) -> Value?, done: @escaping ([String: Value]) -> Void
    ) {
        queue.async {
            var read: [String: Value] = [:]
            let files = folder(name).flatMap {
                try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)
            }
            for file in files ?? [] where file.pathExtension == "plist" {
                guard let data = try? Data(contentsOf: file), let value = decode(data) else { continue }
                read[file.deletingPathExtension().lastPathComponent] = value
            }
            DispatchQueue.main.async { done(read) }
        }
    }

    static func png(of image: CGImage) -> Data? {
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png, "public.png" as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? png as Data : nil
    }

    static func image(png: Data) -> CGImage? {
        CGImageSourceCreateWithData(png as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
}

// MARK: - Magnification

/// Which bars magnify, as learned, kept on disk in one file of a folder.
enum BarMagnificationStore {

    private static let file = "magnification"
    private static let version = 1

    private struct Stored: Codable {
        let version: Int
        /// Whether each bar magnifies, by `BarKey.magnification`.
        let magnifies: [String: Bool]
    }

    static func save(_ learned: [String: BarMagnification.Learned], in folder: String) {
        CacheFiles.write(file, in: folder) { encode(learned) }
    }

    /// Reads what was learned, kept in `folder`, and hands it to `done` on the main thread: nothing when none was kept.
    static func load(in folder: String, _ done: @escaping ([String: BarMagnification.Learned]) -> Void) {
        CacheFiles.readAll(in: folder, decode: decode) { read in done(read[file] ?? [:]) }
    }

    static func encode(_ learned: [String: BarMagnification.Learned]) -> Data? {
        try? PropertyListEncoder().encode(Stored(version: version, magnifies: learned.mapValues { $0 == .magnifies }))
    }

    static func decode(_ data: Data) -> [String: BarMagnification.Learned]? {
        guard let stored = try? PropertyListDecoder().decode(Stored.self, from: data), stored.version == version
        else { return nil }
        return stored.magnifies.mapValues { $0 ? .magnifies : .doesNotMagnify }
    }
}
