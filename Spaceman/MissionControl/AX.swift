//
//  AX.swift
//  Spaceman
//
//  Stateless Accessibility reads of other apps' elements: their children, titles, identifiers and frames.
//

import AppKit
import ApplicationServices

/// Stateless Accessibility reads, safe from any thread.
enum AX {

    typealias Button = (element: AXUIElement, frame: CGRect, title: String)

    static func spacesBars(in root: AXUIElement, depthLimit: Int,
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

    static func buttons(in bar: AXUIElement) -> [Button] {
        list(in: bar)?.buttons ?? []
    }

    /// The bar's list of thumbnails, and its buttons.
    static func list(in bar: AXUIElement) -> (element: AXUIElement, buttons: [Button])? {
        for list in children(of: bar) {
            let found = children(of: list).compactMap { button -> Button? in
                guard let buttonFrame = frame(of: button) else { return nil }
                return (button, buttonFrame, title(of: button) ?? "")
            }
            if !found.isEmpty { return (list, found) }
        }
        return nil
    }

    static func selectedChild(of list: AXUIElement) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            list, kAXSelectedChildrenAttribute as CFString, &value) == .success
        else { return nil }
        return (value as? [AXUIElement])?.first
    }

    static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXChildrenAttribute as CFString, &value) == .success
        else { return [] }
        return value as? [AXUIElement] ?? []
    }

    static func title(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXTitleAttribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    static func identifier(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element, kAXIdentifierAttribute as CFString, &value) == .success
        else { return nil }
        return value as? String
    }

    static func childCount(of element: AXUIElement) -> Int? {
        var count: CFIndex = 0
        guard AXUIElementGetAttributeValueCount(element, kAXChildrenAttribute as CFString, &count) == .success
        else { return nil }
        return count
    }

    /// Each element's frame, its position and size read in one call; nil if any can't be read.
    static func frames(of elements: [AXUIElement]) -> [CGRect]? {
        let attributes = [kAXPositionAttribute, kAXSizeAttribute] as CFArray
        var frames: [CGRect] = []
        frames.reserveCapacity(elements.count)
        for element in elements {
            var values: CFArray?
            guard AXUIElementCopyMultipleAttributeValues(
                element, attributes, AXCopyMultipleAttributeOptions(rawValue: 0), &values) == .success,
                  let pair = values as? [AnyObject], pair.count == 2,
                  let position = value(pair[0], .cgPoint, as: CGPoint.zero),
                  let size = value(pair[1], .cgSize, as: CGSize.zero), size.width > 0, size.height > 0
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

    static func position(of element: AXUIElement) -> CGPoint? {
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

    static func frame(of element: AXUIElement) -> CGRect? {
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
