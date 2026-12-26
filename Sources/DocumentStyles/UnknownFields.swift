import Foundation

/// Which fields of a JSON object this version reads. Everything else came with a later one.
struct KnownFields: Sendable {
    /// The fields inside a field that is an object, or `nil` for one that is read as a whole.
    let members: [String: KnownFields?]

    init(_ plain: String..., objects: [String: KnownFields] = [:]) {
        var members: [String: KnownFields?] = [:]
        for name in plain { members[name] = .some(nil) }
        for (name, fields) in objects { members[name] = .some(fields) }
        self.members = members
    }
}

/// The fields of a JSON object that this version doesn't know, at their places. They go back into the object when it
/// is written, so that saving in an older app doesn't drop what a newer one set.
struct UnknownFields: Equatable, Sendable {
    private var values: [String: Value] = [:]
    private var members: [String: UnknownFields] = [:]
    /// The same for the objects of a list. They have no name, so each is kept with what this version reads of it.
    private var elements: [String: [Element]] = [:]

    private struct Element: Equatable, Sendable {
        var content: Value
        var unknown: UnknownFields
    }

    init() {}

    var isEmpty: Bool { values.isEmpty && members.isEmpty && elements.isEmpty }

    init(from decoder: any Decoder, known: KnownFields) throws {
        guard case .object(let object) = try Value(from: decoder) else {
            self.init()
            return
        }
        self.init(object, known: known)
    }

    private init(_ object: [String: Value], known: KnownFields) {
        for (name, value) in object {
            guard let fields = known.members[name] else {
                values[name] = value
                continue
            }
            guard let fields else { continue }
            switch value {
            case .object(let inner):
                let unknown = UnknownFields(inner, known: fields)
                if !unknown.isEmpty { members[name] = unknown }
            case .array(let list):
                let found = list.compactMap { element -> Element? in
                    guard case .object(let inner) = element else { return nil }
                    let unknown = UnknownFields(inner, known: fields)
                    guard !unknown.isEmpty else { return nil }
                    return Element(content: .object(inner.filter { fields.members[$0.key] != nil }), unknown: unknown)
                }
                if !found.isEmpty { elements[name] = found }
            default: break
            }
        }
    }

    /// Forgets the fields of the objects that the new value of a field no longer has.
    mutating func keepOnly(in name: String, of content: (some Encodable)?) {
        guard let unknown = members[name] else { return }
        guard let content, let data = try? JSONEncoder().encode(content),
              case .object(let object)? = try? JSONDecoder().decode(Value.self, from: data) else {
            members[name] = nil
            return
        }
        let kept = unknown.kept(in: object)
        members[name] = kept.isEmpty ? nil : kept
    }

    private func kept(in object: [String: Value]) -> UnknownFields {
        var result = self
        for (name, unknown) in members {
            guard case .object(let inner)? = object[name] else {
                result.members[name] = nil
                continue
            }
            let kept = unknown.kept(in: inner)
            result.members[name] = kept.isEmpty ? nil : kept
        }
        for (name, found) in elements {
            guard case .array(var list)? = object[name] else {
                result.elements[name] = nil
                continue
            }
            let kept = found.filter { element in
                guard let index = list.firstIndex(of: element.content) else { return false }
                list.remove(at: index)
                return true
            }
            result.elements[name] = kept.isEmpty ? nil : kept
        }
        return result
    }

    /// Writes `content` with these fields. The fields of an object that `content` no longer has are left out, and so are
    /// those of an object in a list that has changed.
    func encode(with content: some Encodable, to encoder: any Encoder) throws {
        let value = try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(content))
        try merged(into: value).encode(to: encoder)
    }

    private func merged(into value: Value) -> Value {
        guard case .object(var object) = value else { return value }
        for (name, value) in values where object[name] == nil { object[name] = value }
        for (name, unknown) in members {
            if let inner = object[name] { object[name] = unknown.merged(into: inner) }
        }
        for (name, var found) in elements {
            guard case .array(let list) = object[name] else { continue }
            object[name] = .array(list.map { element in
                guard let index = found.firstIndex(where: { $0.content == element }) else { return element }
                return found.remove(at: index).unknown.merged(into: element)
            })
        }
        return .object(object)
    }

    private enum Value: Codable, Equatable, Sendable {
        case null
        case bool(Bool)
        case number(Double)
        case string(String)
        case array([Value])
        case object([String: Value])

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                self = .null
            } else if let value = try? container.decode(Bool.self) {
                self = .bool(value)
            } else if let value = try? container.decode(Double.self) {
                self = .number(value)
            } else if let value = try? container.decode(String.self) {
                self = .string(value)
            } else if let value = try? container.decode([Value].self) {
                self = .array(value)
            } else {
                self = .object(try container.decode([String: Value].self))
            }
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .null: try container.encodeNil()
            case .bool(let value): try container.encode(value)
            case .number(let value): try container.encode(value)
            case .string(let value): try container.encode(value)
            case .array(let value): try container.encode(value)
            case .object(let value): try container.encode(value)
            }
        }
    }
}

extension KnownFields {
    private static let length = KnownFields("value", "unit")
    private static let margins = KnownFields(
        objects: ["top": length, "bottom": length, "inside": length, "outside": length])
    private static let columns = KnownFields("count", objects: ["gap": length])
    /// The parts of a side are a list.
    private static let content = KnownFields("text")
    private static let band = KnownFields(objects: ["inside": content, "center": content, "outside": content])
    private static let running = KnownFields(objects: ["recto": band, "verso": band])
    private static let watermark = KnownFields("text", "angle", "opacity")
    private static let variant = KnownFields(
        "background", objects: ["header": running, "footer": running, "watermark": watermark])
    private static let section = KnownFields(objects: ["margins": margins, "columns": columns])

    static let pageStyle = KnownFields(
        "formatVersion", "id", "revision", "origin", "name", "summary", "orientation", "sides", "binding", "chapterStart",
        "background",
        objects: [
            "paper": KnownFields("name", objects: ["width": length, "height": length]), "margins": margins,
            "columns": columns, "numbering": KnownFields("style", "start"), "header": running, "footer": running,
            "headerGap": length, "footerGap": length, "watermark": watermark, "bleed": length,
            "cover": KnownFields("background", "foreground", objects: ["margins": margins]), "opener": variant,
            "blank": variant, "landscape": section, "index": section,
        ])
}
