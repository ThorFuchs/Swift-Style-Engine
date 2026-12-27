// SPDX-License-Identifier: Apache-2.0
// The device's fonts: Core Text on Apple platforms, Fontconfig on Linux.
import Foundation
#if canImport(CoreText)
import CoreText

extension InstalledFontCatalog {
    /// The fonts installed on this device. A file that only this app registered doesn't count.
    ///
    /// On iOS these are the built-in fonts. For those a person installed, the app needs the Fonts capability with
    /// “Use Installed Fonts” and calls ``request(_:)`` first.
    public static let device = InstalledFontCatalog(
        lookup: { deviceFaces($0) },
        list: {
            let names = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
            return names.filter { !deviceFaces($0).isEmpty }
        })

    private static func deviceFaces(_ name: String) -> [InstalledFontFace] {
        let wanted = CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: name] as CFDictionary)
        // Without the mandatory attribute Core Text answers with a similar font.
        let mandatory = Set([kCTFontFamilyNameAttribute as String]) as CFSet
        let found = CTFontDescriptorCreateMatchingFontDescriptors(wanted, mandatory) as? [CTFontDescriptor] ?? []
        return found.compactMap { face($0, family: name) }
    }

    private static func face(_ descriptor: CTFontDescriptor, family: String) -> InstalledFontFace? {
        let font = CTFontCreateWithFontDescriptor(descriptor, 12, nil)
        guard CTFontCopyFamilyName(font) as String == family else { return nil }
        let file = CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL
        if let file, belongsToApp(file) { return nil }
        return InstalledFontFace(
            familyName: family, postScriptName: CTFontCopyPostScriptName(font) as String, weight: weight(font),
            italic: CTFontGetSymbolicTraits(font).contains(.traitItalic), file: file)
    }

    /// Whether only this app has the font.
    private static func belongsToApp(_ file: URL) -> Bool {
        #if os(macOS)
        return CTFontManagerGetScopeForURL(file as CFURL) == .process
        #else
        // There is no way to ask for the scope here. The app's own fonts are in its bundle or its container.
        let path = file.resolvingSymlinksInPath().path
        return [Bundle.main.bundleURL, URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)].contains {
            path.hasPrefix($0.resolvingSymlinksInPath().path + "/")
        }
        #endif
    }

    /// The `wght` value of a variable font's instance, else the weight in the font's OS/2 table.
    private static func weight(_ font: CTFont) -> Int {
        let wght = NSNumber(value: 0x7767_6874)
        if let variation = CTFontCopyVariation(font) as? [NSNumber: NSNumber], let value = variation[wght] {
            return Int(value.doubleValue.rounded())
        }
        guard let table = CTFontCopyTable(font, CTFontTableTag(kCTFontTableOS2), []) as Data?, table.count >= 6 else {
            return CTFontGetSymbolicTraits(font).contains(.traitBold) ? 700 : 400
        }
        let bytes = [UInt8](table.prefix(6))
        return Int(bytes[4]) << 8 | Int(bytes[5])
    }
}
#elseif canImport(Glibc)
import Glibc

extension InstalledFontCatalog {
    /// The fonts Fontconfig knows on this device. Throws ``InstalledFontError/lookupUnavailable`` without Fontconfig.
    public static let device = InstalledFontCatalog(
        lookup: { name in
            guard let fontconfig = Fontconfig.shared else { throw InstalledFontError.lookupUnavailable }
            return fontconfig.faces(of: name)
        },
        list: {
            guard let fontconfig = Fontconfig.shared else { throw InstalledFontError.lookupUnavailable }
            return fontconfig.families()
        })
}

/// Fontconfig, loaded when it is first needed, so that building and running without it still works.
private final class Fontconfig: Sendable {
    static let shared = Fontconfig()

    private typealias Pointer = UnsafeMutableRawPointer
    /// `FcFontSet`.
    private struct FontSet {
        var count: Int32
        var capacity: Int32
        var fonts: UnsafeMutablePointer<Pointer?>?
    }
    private typealias CreatePattern = @convention(c) () -> Pointer?
    private typealias AddString = @convention(c) (Pointer, UnsafePointer<CChar>, UnsafePointer<CChar>) -> Int32
    private typealias AddObject = @convention(c) (Pointer, UnsafePointer<CChar>) -> Int32
    private typealias List = @convention(c) (Pointer?, Pointer, Pointer) -> Pointer?
    private typealias Destroy = @convention(c) (Pointer) -> Void
    private typealias GetString =
        @convention(c) (Pointer, UnsafePointer<CChar>, Int32, UnsafeMutablePointer<UnsafePointer<CChar>?>) -> Int32
    private typealias GetInteger = @convention(c) (Pointer, UnsafePointer<CChar>, Int32, UnsafeMutablePointer<Int32>) -> Int32
    private typealias GetDouble = @convention(c) (Pointer, UnsafePointer<CChar>, Int32, UnsafeMutablePointer<Double>) -> Int32
    private typealias Weight = @convention(c) (Double) -> Double

    private let createPattern: CreatePattern
    private let addString: AddString
    private let destroyPattern: Destroy
    private let createObjects: CreatePattern
    private let addObject: AddObject
    private let destroyObjects: Destroy
    private let list: List
    private let destroySet: Destroy
    private let getString: GetString
    private let getInteger: GetInteger
    private let getDouble: GetDouble
    private let openTypeWeight: Weight

    private init?() {
        guard let library = dlopen("libfontconfig.so.1", RTLD_NOW | RTLD_LOCAL) else { return nil }
        func symbol<T>(_ name: String, _: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: T.self) } }
        guard let createPattern = symbol("FcPatternCreate", CreatePattern.self),
              let addString = symbol("FcPatternAddString", AddString.self),
              let destroyPattern = symbol("FcPatternDestroy", Destroy.self),
              let createObjects = symbol("FcObjectSetCreate", CreatePattern.self),
              let addObject = symbol("FcObjectSetAdd", AddObject.self),
              let destroyObjects = symbol("FcObjectSetDestroy", Destroy.self),
              let list = symbol("FcFontList", List.self),
              let destroySet = symbol("FcFontSetDestroy", Destroy.self),
              let getString = symbol("FcPatternGetString", GetString.self),
              let getInteger = symbol("FcPatternGetInteger", GetInteger.self),
              let getDouble = symbol("FcPatternGetDouble", GetDouble.self),
              let openTypeWeight = symbol("FcWeightToOpenTypeDouble", Weight.self)
        else { return nil }
        self.createPattern = createPattern
        self.addString = addString
        self.destroyPattern = destroyPattern
        self.createObjects = createObjects
        self.addObject = addObject
        self.destroyObjects = destroyObjects
        self.list = list
        self.destroySet = destroySet
        self.getString = getString
        self.getInteger = getInteger
        self.getDouble = getDouble
        self.openTypeWeight = openTypeWeight
    }

    func faces(of family: String) -> [InstalledFontFace] {
        fonts(family: family, properties: ["family", "postscriptname", "weight", "slant", "file"]) { font in
            // Fontconfig ignores case and spaces when it compares names, so the name is compared again. A variable
            // font also lists itself with a range of weights, which has no single value; its instances follow.
            guard strings(font, "family").contains(family), let weight = weight(font) else { return nil }
            var slant: Int32 = 0
            _ = getInteger(font, "slant", 0, &slant)
            return InstalledFontFace(
                familyName: family, postScriptName: strings(font, "postscriptname").first ?? "", weight: weight,
                italic: slant != 0, file: strings(font, "file").first.map { URL(fileURLWithPath: $0) })
        }
    }

    func families() -> [String] {
        Array(Set(fonts(family: nil, properties: ["family"]) { strings($0, "family").first }))
    }

    private func fonts<T>(family: String?, properties: [String], _ read: (Pointer) -> T?) -> [T] {
        guard let pattern = createPattern(), let objects = createObjects() else { return [] }
        defer {
            destroyObjects(objects)
            destroyPattern(pattern)
        }
        if let family { _ = addString(pattern, "family", family) }
        for property in properties { _ = addObject(objects, property) }
        guard let found = list(nil, pattern, objects) else { return [] }
        defer { destroySet(found) }
        let set = found.assumingMemoryBound(to: FontSet.self).pointee
        return (0..<Int(set.count)).compactMap { index in set.fonts?[index].flatMap(read) }
    }

    private func weight(_ font: Pointer) -> Int? {
        var value = 0.0
        guard getDouble(font, "weight", 0, &value) == 0 else { return nil }
        let weight = openTypeWeight(value)
        return weight > 0 ? Int(weight.rounded()) : nil
    }

    private func strings(_ font: Pointer, _ property: String) -> [String] {
        var result: [String] = []
        var value: UnsafePointer<CChar>?
        while getString(font, property, Int32(result.count), &value) == 0, let text = value {
            result.append(String(cString: text))
        }
        return result
    }
}
#else
extension InstalledFontCatalog {
    /// This platform can't list its fonts.
    public static let device = InstalledFontCatalog(
        lookup: { _ in throw InstalledFontError.lookupUnavailable }, list: { throw InstalledFontError.lookupUnavailable })
}
#endif

extension InstalledFontCatalog {
    /// Makes fonts a person installed on iOS known to this app until it quits, so that ``device`` finds them, and
    /// returns the families that are still missing. The app needs the Fonts capability with “Use Installed Fonts”.
    /// Other platforms have nothing to ask for and only look.
    @discardableResult
    public static func request(_ families: [String]) async -> [String] {
        func missing() -> [String] { families.filter { (try? device.faces(of: $0))?.isEmpty ?? true } }
        let wanted = missing()
        #if os(iOS) || os(visionOS)
        guard !wanted.isEmpty else { return [] }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let descriptors = wanted.map {
                CTFontDescriptorCreateWithAttributes([kCTFontFamilyNameAttribute: $0] as CFDictionary)
            }
            CTFontManagerRequestFonts(descriptors as CFArray) { _ in continuation.resume() }
        }
        return missing()
        #else
        return wanted
        #endif
    }
}
