// SPDX-License-Identifier: Apache-2.0
import ChartGraphicsCore
import ChartGraphicsStyles
import DesignTokens
import DiagramEngines
import DiagramRuntime
import Diagrams
import DocumentStyles
import DocumentStyleTokens
import Foundation
import MarkdownCompiler
import MarkdownSemantics
#if canImport(ChartGraphicsExport)
import ChartGraphicsExport
#endif

// usage: stable-consumers <Examples/Petrol> <output folder>
// Writes PDF, PNG and SVG per drawing and `values.txt` with everything that can be compared as text.

struct Drawing {
    var name: String
    var language: DiagramLanguage
    var source: String
    var style: DiagramStyle?
}

func hex(_ color: ChartRGB) -> String {
    "#" + [color.red, color.green, color.blue].map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
}

/// What a native chart will show, checked on every platform: its findings and the colour of each part.
func plan(of request: DiagramRequest) -> String {
    do {
        let source = try ChartGraphicsSource(request)
        let theme = try ChartTheme(profile: source.profile, context: source.theme)
        // Diagram Engine 0.11 has no `style` here and draws native charts without the document's style.
        let style = Mirror(reflecting: source).descendant("style") as? ChartStyle
        let colors = try (style.map(theme.styled) ?? theme).palette(for: source.plan)
        return (source.plan.diagnostics.map { "\($0.kind.rawValue): \($0.message)" } + colors.map { "\($0.key) \(hex($0.value))" }.sorted())
            .joined(separator: ", ")
    } catch { return "\(error)" }
}

/// A native chart. `look` holds the optional fields `profile` and `theme` of the source.
func chart(_ selector: String, _ data: String, _ context: String, _ look: String = "") -> String {
    #"{"selector": "\#(selector)", "data": \#(data), "context": \#(context)\#(look)}"#
}

// Neither the names nor the values are in the order that the context asks for.
let columns = """
    [{"category": "West", "segment": "Direct", "value": 7}, {"category": "East", "segment": "Partner", "value": 17},
     {"category": "North", "segment": "Direct", "value": 14}, {"category": "East", "segment": "Direct", "value": 11},
     {"category": "North", "segment": "Partner", "value": 9}, {"category": "West", "segment": "Partner", "value": 12}]
    """
let columnContext = #"{"categoryOrder": ["North", "West", "East"], "segmentOrder": ["Partner", "Direct"], "unit": "count"}"#
let grouped = "keyed-measures/bar/grouped-column"
// Row B has no value in column S.
let cells = #"[{"column": "N", "row": "A", "value": 5}, {"column": "S", "row": "A", "value": 2}, {"column": "N", "row": "B", "value": 8}]"#
let heatmap = "indexed-grids/heatmap-records/categorical-heatmap"
let gauge = "keyed-measures/gauge/bounded-value-gauge"
let beyond = #"[{"lower": 0, "name": "Tank level", "upper": 100, "value": 130}]"#
let stripes = "indexed-grids/heatmap-records/diverging-value-stripes"
let anomalies = #"[{"anomaly": -1.1, "period": "2024"}, {"anomaly": 0.2, "period": "2025"}, {"anomaly": 0.9, "period": "2026"}]"#
let crowd = (1...24).map { #"{"category": "Q1", "segment": "S\#($0)", "value": \#($0)}"# }.joined(separator: ", ")
let crowdOrder = (1...24).map { "\"S\($0)\"" }.joined(separator: ", ")

let palette = ["#7A1F5C", "#0B7285", "#C05621"].compactMap { DiagramColor(hex: $0) }
var filled = DiagramStyle(fontFamily: "Source Serif 4", ink: DiagramColor(hex: "#24102F"), background: DiagramColor(hex: "#FFF8EA"),
                          lineColor: DiagramColor(hex: "#8A5A44"), accent: palette[0], palette: palette)
filled.fills = [.gradient(DiagramGradient(angle: 90, colors: [DiagramColor(hex: "#E7A6CF")!, palette[0]])), .pattern(DiagramPattern("stripes.diagonal")),
                .pattern(DiagramPattern("dots.fine"))]

let vegaColumns = """
    {"$schema": "https://vega.github.io/schema/vega-lite/v6.json", "width": 260, "height": 160, "data": {"values": \(columns)},
     "mark": "bar", "encoding": {"x": {"field": "category", "type": "nominal", "sort": ["North", "West", "East"]},
      "y": {"field": "value", "type": "quantitative"}, "xOffset": {"field": "segment"}, "color": {"field": "segment", "type": "nominal"}}}
    """
let vegaCells = """
    {"$schema": "https://vega.github.io/schema/vega-lite/v6.json", "width": 160, "height": 160, "data": {"values": \(cells)},
     "mark": "rect", "encoding": {"x": {"field": "column", "type": "nominal"}, "y": {"field": "row", "type": "nominal"},
      "color": {"field": "value", "type": "quantitative"}}}
    """
let flow = "flowchart LR\n  A[Draft] -->|approved| B[Published]\n"

var drawings: [Drawing] = []
for (look, fields) in [("plain", #", "profile": "diagram-v1""#), ("rounded", "")] {
    for theme in ["editorial", "midnight"] {
        let fields = fields + #", "theme": "\#(theme)""#
        drawings += [
            Drawing(name: "columns.\(look).\(theme)", language: .swiftCharts, source: chart(grouped, columns, columnContext, fields)),
            Drawing(name: "missing.\(look).\(theme)", language: .swiftCharts, source: chart(heatmap, cells, #"{"unit": "points"}"#, fields)),
            Drawing(name: "diverging.\(look).\(theme)", language: .swiftCharts,
                    source: chart(stripes, anomalies, #"{"reference": "baseline", "unit": "degrees"}"#, fields)),
            Drawing(name: "overflow-marked.\(look).\(theme)", language: .swiftCharts,
                    source: chart(gauge, beyond, #"{"overflowPolicy": "mark", "unit": "litres"}"#, fields)),
        ]
    }
}
drawings += [
    Drawing(name: "overflow-rejected", language: .swiftCharts, source: chart(gauge, beyond, #"{"overflowPolicy": "reject", "unit": "litres"}"#)),
    Drawing(name: "palette-overflow", language: .swiftCharts,
            source: chart(grouped, "[\(crowd)]", #"{"categoryOrder": ["Q1"], "segmentOrder": [\#(crowdOrder)], "unit": "count"}"#)),
    Drawing(name: "columns.filled", language: .swiftCharts, source: chart(grouped, columns, columnContext), style: filled),
    // Gradients and patterns are for categories. These colours stand for numbers and have to stay plain.
    Drawing(name: "missing.filled", language: .swiftCharts, source: chart(heatmap, cells, #"{"unit": "points"}"#), style: filled),
    Drawing(name: "vega-columns.filled", language: .vegaLite, source: vegaColumns, style: filled),
    Drawing(name: "vega-numbers.filled", language: .vegaLite, source: vegaCells, style: filled),
    Drawing(name: "flowchart.filled", language: .mermaid, source: flow, style: filled),
]

@MainActor
func run() async throws {
    guard CommandLine.arguments.count == 3 else {
        print("usage: stable-consumers <Examples/Petrol> <output folder>")
        exit(2)
    }
    let petrol = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    var lines: [String] = []

    // The tokens as Swift-Chart-Graphics reads them: colours, fonts and scales of every look.
    for profile in DiagramProfile.allCases {
        for context in ChartTheme.Context.allCases {
            let theme = try ChartTheme(profile: profile, context: context)
            let label = "theme \(profile.rawValue) \(context.rawValue)"
            lines.append("\(label) ground \(hex(theme.background)) label \(hex(theme.label)) stroke \(hex(theme.stroke)) area \(hex(theme.areaFill))")
            var categories: [String] = []
            while let color = try? theme.color(.categorical(categories.count)) { categories.append(hex(color)) }
            lines.append("\(label) categories \(categories.count) \(categories.joined(separator: " "))")
            func tones(_ role: (Double) -> ColorRole, _ steps: [Double]) -> String {
                steps.map { (try? theme.color(role($0))).map(hex) ?? "none" }.joined(separator: " ")
            }
            lines.append("\(label) sequential \(tones(ColorRole.sequential, [0, 0.25, 0.5, 0.75, 1]))")
            lines.append("\(label) diverging \(tones(ColorRole.diverging, [-1, -0.5, 0, 0.5, 1])) missing \((try? theme.color(.missing)).map(hex) ?? "none")")
        }
        for (role, binding) in try profile.fontBindings().bindings.sorted(by: { "\($0.key)" < "\($1.key)" }) {
            lines.append("font \(profile.rawValue) \(role): \(binding)")
        }
    }

    let runtime = DiagramRuntime.standard()
    for drawing in drawings {
        let request = DiagramRequest(language: drawing.language, source: drawing.source, style: drawing.style)
        if drawing.language == .swiftCharts { lines.append("plan \(drawing.name): \(plan(of: request))") }
        do {
            let artwork = try await runtime.render(request)
            var line = "\(drawing.name): \(artwork.width) x \(artwork.height)"
            try artwork.pdf.write(to: output.appendingPathComponent("\(drawing.name).pdf"))
            if let svg = artwork.svg {
                try Data(svg.utf8).write(to: output.appendingPathComponent("\(drawing.name).svg"))
                line += ", svg"
            }
            #if canImport(ChartGraphicsExport)
            try artwork.png().write(to: output.appendingPathComponent("\(drawing.name).png"))
            let pdf = try PDFInspection(artwork.pdf)
            line += ", \(pdf.pages) page, \(pdf.rasters.count) images, fonts "
                + pdf.fonts.map { "\($0.name)\($0.embedded ? "" : " (not embedded)")" }.sorted().joined(separator: " ")
            line += ", text “\(pdf.text.split(whereSeparator: \.isWhitespace).joined(separator: " "))”"
            #endif
            lines.append(line)
        } catch let error as DiagramRenderError {
            lines.append("\(drawing.name): \(error.failure)")
        }
    }

    // A style of Swift-Styles through the document formats of Swift-Markdown-Engine.
    let sources = try StyleProjectSources(
        resolver: Data(contentsOf: petrol.appendingPathComponent("petrol.resolver.json")),
        resources: Data(contentsOf: petrol.appendingPathComponent("petrol.resources.json")),
        styles: Data(contentsOf: petrol.appendingPathComponent("petrol.styles.json")))
    let file = try StyleDocument(name: "Petrol", sources: sources, pageStyles: [BuiltinPageStyles.a4Report]).data()
    let theme = try StyleDocument.open(file).compile().resolved
    let text = "# Heading\n\nA paragraph with *emphasis* and `code`.\n\n> A quote.\n\n| Region | Value |\n| --- | ---: |\n| North | 14 |\n"
    let build = try await Compiler.build(CompilationRequest(source: SourceText(text), theme: theme))
    for target in [OutputTarget.html, .typst] {
        let folder = output.appendingPathComponent("document-\(target.rawValue)", isDirectory: true)
        var names: [String] = []
        for file in try build.write(target).files {
            let url = folder.appendingPathComponent(file.path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(file.data).write(to: url)
            names.append("\(file.path) \(file.data.count) B")
        }
        lines.append("document \(target.rawValue): \(names.sorted().joined(separator: ", "))")
    }

    try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: output.appendingPathComponent("values.txt"))
    print(lines.joined(separator: "\n"))
}

try await run()
