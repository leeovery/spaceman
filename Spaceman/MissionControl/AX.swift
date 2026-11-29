//
//  AX.swift
//  Spaceman
//
//  The Accessibility calls the Spaces Bars' readers make of other apps' elements, and the system's answers to them.
//

import AppKit
import ApplicationServices

/// A Spaces Bar's thumbnail or name as Accessibility lists it: its element, its frame and its title.
typealias AXButton = (element: AXUIElement, frame: CGRect, title: String)

/// The Accessibility calls made of another app's elements to read its Spaces Bars: live, the system's, `AX`; in a
/// test, a fake app's. A call that fails, as on an element gone or an app that doesn't answer in time, answers nil or
/// no children.
protocol AXClient {
    /// The element of the app whose process is `pid`, its calls answering within `AXApps.axMessagingTimeout`.
    func element(ofProcess pid: pid_t) -> AXUIElement
    func children(of element: AXUIElement) -> [AXUIElement]
    func title(of element: AXUIElement) -> String?
    func identifier(of element: AXUIElement) -> String?
    func childCount(of element: AXUIElement) -> Int?
    func selectedChild(of list: AXUIElement) -> AXUIElement?
    func position(of element: AXUIElement) -> CGPoint?
    func frame(of element: AXUIElement) -> CGRect?
    /// Each element's frame, its position and size read in one call; nil if any can't be read.
    func frames(of elements: [AXUIElement]) -> [CGRect]?
}

extension AXClient {

    /// The elements below `root` that `isBar` picks out, looked for no further than `depthLimit` levels below its
    /// children, and never inside one picked.
    func spacesBars(in root: AXUIElement, depthLimit: Int,
                    matching isBar: (AXUIElement) -> Bool) -> [AXUIElement] {
        var found: [AXUIElement] = []
        func walk(_ element: AXUIElement, depth: Int) {
            guard depth <= depthLimit else { return }
            for child in children(of: element) {
                if isBar(child) { found.append(child); continue }
                walk(child, depth: depth + 1)
            }
        }
        walk(root, depth: 0)
        return found
    }

    func buttons(in bar: AXUIElement) -> [AXButton] {
        list(in: bar)?.buttons ?? []
    }

    /// The bar's list of thumbnails, and its buttons.
    func list(in bar: AXUIElement) -> (element: AXUIElement, buttons: [AXButton])? {
        for list in children(of: bar) {
            let found = children(of: list).compactMap { button -> AXButton? in
                guard let buttonFrame = frame(of: button) else { return nil }
                return (button, buttonFrame, title(of: button) ?? "")
            }
            if !found.isEmpty { return (list, found) }
        }
        return nil
    }
}

/// The system's Accessibility: stateless calls, safe from any thread.
struct AX: AXClient {

    func element(ofProcess pid: pid_t) -> AXUIElement {
        AXApps.element(ofProcess: pid)
    }

    func selectedChild(of list: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            list, kAXSelectedChildrenAttribute as CFString, &value) == .success
        else { return nil }
        return (value as? [AXUIElement])?.first
    }

    func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXChildrenAttribute as CFString, &value) == .success
        else { return [] }
        return value as? [AXUIElement] ?? []
    }

    func title(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXTitleAttribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    func identifier(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXIdentifierAttribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    func childCount(of element: AXUIElement) -> Int? {
        var count: CFIndex = 0
        guard AXUIElementGetAttributeValueCount(element, kAXChildrenAttribute as CFString, &count) == .success
        else { return nil }
        return count
    }

    func frames(of elements: [AXUIElement]) -> [CGRect]? {
        let attributes = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
        var frames: [CGRect] = []
        frames.reserveCapacity(elements.count)
        for element in elements {
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(
                element, attributes, AXCopyMultipleAttributeOptions(rawValue: 0), &values) == .success,
                  let pair = values as? [AnyObject], pair.count == 2,
                  let position = Self.value(pair[0], .cgPoint, as: CGPoint.zero),
                  let size = Self.value(pair[1], .cgSize, as: CGSize.zero), size.width > 0, size.height > 0
            else { return nil }
            frames.append(CGRect(origin: position, size: size))
        }
        return frames
    }

    /// `object` as an AX value of `type`; nil for anything else, such as the error a failed read gives.
    private static func value<Value>(_ object: AnyObject, _ type: AXValueType, as empty: Value) -> Value? {
        guard CFGetTypeID(object) == AXValueGetTypeID() else { return nil }
        let axValue = object as! AXValue  // swiftlint:disable:this force_cast
        var result = empty
        return AXValueGetType(axValue) == type && AXValueGetValue(axValue, type, &result) ? result : nil
    }

    func position(of element: AXUIElement) -> CGPoint? {
        var posRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXPositionAttribute as CFString, &posRef) == .success,
              let posRef, CFGetTypeID(posRef) == AXValueGetTypeID()
        else { return nil }
        var position = CGPoint.zero
        // swiftlint:disable:next force_cast
        AXValueGetValue(posRef as! AXValue, .cgPoint, &position)
        return position
    }

    func frame(of element: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(
            element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID()
        else { return nil }
        var position = CGPoint.zero
        var size = CGSize.zero
        // swiftlint:disable force_cast
        AXValueGetValue(posRef as! AXValue, .cgPoint, &position)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        // swiftlint:enable force_cast
        guard size.width > 0, size.height > 0 else { return nil }
        return CGRect(origin: position, size: size)
    }
}
