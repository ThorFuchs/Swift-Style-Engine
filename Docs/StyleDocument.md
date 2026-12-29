# One style in one file

```swift
let style = try StyleDocument.open(Data(contentsOf: url))    // Petrol.styledoc
let compiled = try style.compile()                           // theme, both modes, findings
let css = CSSThemeProjector.stylesheet(for: compiled.resolved, mode: .light)
```

`StyleDocument` in `DocumentStyleTokens` holds a complete style: the design tokens, fonts, surfaces and styles that the studios edit, and the [page styles](PageStyle.md) that belong to it. The theme is computed from it, so there is nothing to keep in step. The file is JSON with the extension `styledoc`.

| Field | Content |
| --- | --- |
| `format` | `swift-styles.styledoc/1` |
| `id` | A UUID that stays through renaming, editing and passing on. |
| `revision` | Counts up with each save. |
| `name`, `summary`, `category` | What a person sees. |
| `basedOn` | ID and revision of the style this one was copied from. |
| `tokens` | A DTCG 2025.10 resolver document with a `mode` modifier for light and dark. |
| `resources` | Fonts, tiles, backgrounds, lines and palettes. |
| `styles` | The styles, and which part of a document uses which. |
| `history` | The content digests of the last 32 saved versions, oldest first. |
| `pageStyles`, `pageStyle` | Page styles, and the ID of the one documents start with. |

- Fonts and images are named, never embedded. The file has no address to load them from.
- Fields that this version doesn't know stay in the file, also inside a page style and after an edit. They belong to their page style by its ID, whatever the order, and go only with the part they belong to. A new part in the place of a removed one starts without them.
- A text in a header or footer has no ID. If its words change, it counts as a new one and starts without them too.
- A file from a later format is refused with `newerFormat` and left alone. So is a style with errors.
- The same style always gives the same bytes. `contentDigest()` leaves out the revision and the history.

## What stays the same

From 1.0.0 on, every 1.x and 2.x version opens every `swift-styles.styledoc/1` file that any other of them wrote. The package has a new name since 2.0, the format doesn't.

- 1.x and 2.x only add to the format: new optional fields and new roles. An existing field keeps its name and its meaning, and none becomes required.
- An older app opens such a file, leaves out what it doesn't know and keeps it when it saves. For an assignment to a role it doesn't have, `compile()` gives the warning `role-unknown`.
- The style sheet inside stays at `/2` or below and the page styles at `formatVersion` 2 or below.
- A new value for an existing field, such as another paper name, would be refused by older versions. It therefore comes only as a new field beside the old one.
- Anything else needs `styledoc/2` and a new major version, which still opens `/1`.

Files from 0.8.0 and later are `styledoc/1` too and open the same way.

## Installed fonts

A style can name a font that is installed on the device, beside the fonts of the catalog and a person's own files.

```swift
try draft.setFontFamily("font.body", .installed("Avenir Next"))     // any installed family, spaces included
try draft.setFontFamily("font.body", .system())                     // the interface font, San Francisco on a Mac
try draft.useInstalledFont("sans.source", family: "Avenir Next")    // also takes the place of a bound file
```

In the file it is an entry of `families`:

```json
"font.body": { "family": "Avenir Next", "generic": "sans-serif", "installed": true }
```

- The style holds the name, not the font. It is looked up where the style is used, by the exact family name.
- If the font is missing, `StyleExporter` throws `InstalledFontError.notInstalled` with the name and writes nothing. So do
  `typst(availableFamilies:)` and `nativeText`. The style still opens, compiles and can be edited, and Style Studio shows a warning.
- An app that draws a compiled style itself, or passes on its `theme()`, calls `compiled.checkInstalledFonts()` first. A theme
  holds only the name.
- A missing weight or slant is the warning `installed-face-missing`. `nativeText` refuses it.
- An exported file names the font. Whether it is there on the reader's device can't be checked, so CSS and Word files keep a
  generic family for programs that don't have it.
- `InstalledFontCatalog.device` asks Core Text on Apple platforms and Fontconfig on Linux. A font that only the app itself
  registered doesn't count. Without Fontconfig the lookup throws `lookupUnavailable`.
- iOS shows an app only the built-in fonts. For fonts a person installed, turn on the Fonts capability with “Use Installed
  Fonts”. Font Studio then shows Apple's font picker, and the studio and export views ask for the fonts of a style they open.
  An app that draws a style itself calls `InstalledFontCatalog.request(_:)` with `sources.installedFamilies` first.
- Apple's private names, which start with a dot, are refused. Use `.system()`.
- Older versions open such a file and keep the field, but treat the name as a plain one and use the generic family instead.

## Web fonts

A style can take a font from Google Fonts, by the address of its page or of its CSS link. No API key is needed.

```swift
let web = try FontFamilyBinding.web("https://fonts.google.com/specimen/Literata", generic: .serif)  // no network

import WebFonts
let loader = WebFontLoader(store: ResourceStore(root: folder))
let loaded = try await loader.load(web)                              // only after the person asked for it
try draft.useWebFont("font.body", loaded)
let result = try StyleExporter.export(style, as: .word, webFonts: loader.catalog)
```

In the file it is an entry of `families` with the version, the license and the digest of every file:

```json
"font.body": {
  "family": "Literata", "generic": "serif",
  "web": {
    "provider": "google-fonts", "version": "v40", "license": "SIL Open Font License 1.1",
    "faces": [{ "weight": 400, "style": "normal", "postScriptName": "Literata-Regular", "sha256": "…" }]
  }
}
```

What is checked:

- **The address.** Only `https://fonts.google.com/specimen/…` and `https://fonts.googleapis.com/css2?family=…` (or `css`) are
  read, and only the family name is taken from them. The address itself is never requested.
- **The license.** The family needs an open license in Google's public font repository. Its text is kept beside the font. Google
  also serves a few fonts without one, such as Product Sans. They are refused.
- **The files.** They come from `fonts.gstatic.com`, without redirects and up to a size limit. Each has to be a complete font
  that has the same family name inside. If one check fails, nothing is kept.

What happens then:

- Opening, compiling and exporting a style never use the network. The files stay in the store and are found by their digest.
- If a file is missing, `StyleExporter`, `typst(availableFamilies:)` and `nativeText` throw `WebFontError.notLoaded` with the
  names, and nothing takes the font's place. The style still opens and can be edited, and Style Studio shows a warning. An app
  that draws a compiled style itself calls `compiled.checkWebFonts(loader.catalog)` first.
- `load` gets exactly the files that the style names. If Google has others by now, it throws `WebFontLoadError.changed`.
  `acceptingChanges: true` takes the new ones.
- `load` asks for regular and bold, upright and italic. Pass `cuts` for other weights, for example from
  `compiled.fontCuts(of:)`. Cuts that the family lacks are left out.
- An exported file names the font and doesn't contain it. The export has the note `web-font-needed`.
- Older versions open such a file and keep the field, but treat the name as a plain one.

For Font Studio, set `fonts.webFonts = WebFontLoader(store: store)` on the `FontSessionModel`. **Use** then has the button
“Google Font…” and lists web fonts of the style that aren't loaded. Without it, neither is shown.

Google sees the network address of a person who loads a font. Say so in the app's privacy notes. A sandboxed Mac app needs the
entitlement `com.apple.security.network.client`.

Google doesn't document that it sends complete TrueType files to programs that aren't browsers. If that changes, loading stops
with an error, and fonts that were loaded before keep working.

## Older files

`StyleDocument.open(_:)` also takes

- a theme (`StyleTheme`, formats 1 to 8). Every resource becomes a token and every role a style of its own. The computed theme styles a document exactly as the original. A color that stands for another one stays an alias in the tokens, and the computed theme holds its value. A personal theme keeps its ID and revision, a built-in one gives a new style based on it.
- a project exported from Style Studio (`swift-styles.project-file/1`). It has no ID, so the ID comes from its content: the same file always gives the same one.

The original is only read. An app that still works with themes gets one from `theme()`.

## A folder of styles

`StyleDocumentLibrary` keeps one file per style.

```swift
let library = StyleDocumentLibrary(root: folder)
var style = try library.save(StyleDocument(theme: BuiltinThemes.all[0]))   // revision 1
style.name = "Reports"
style = try library.save(style)                      // rename: same ID, revision 2
let copy = try library.save(style.customizedCopy())  // duplicate: new ID, basedOn
try library.remove(copy.id)

switch try library.compare(received) {               // a style from another app
case .newer(let revision): …                         // offer it
default: …
}
try library.add(received, replacing: true)           // keeps its ID and revision
```

- `save` refuses with `revisionConflict` if someone else saved the style since it was opened, and never overwrites a file it can't read.
- Nothing is updated on its own. `newer` means that the received style was made from the version in the folder: its `history` contains that version's digest. If neither comes from the other, the answer is `diverged`, whatever the revisions say, and taking one loses the changes of the other. A version more than 32 saves away counts as `diverged` too. A theme has no history, so a changed theme with the ID of a stored style is `diverged` as well.
- An app that writes style files itself calls `style.nextRevision(after: previous)` before each save. It counts the revision up and keeps the history.
- An app keeps its own folder and its own copy of each style a document uses. Apps that share a container can use a second folder together. The style of a document must not depend on it.
- The check and the write are two steps. Apps that save the same style in the same moment need a file coordinator around `save`.

`StyleStudioModel(styles:style:)` opens Style Studio on a style of a folder. `StyleProjectDraft(sources: style.sources, baseRevision: style.revision)` gives the same edits without a window.

## All properties

The style sheet inside the file has the format `swift-styles.stylesheet/2`. Beside the properties of `/1` a style can set `size`, `leading`, `measure`, `weight`, `slant`, `decoration`, `alignment`, `firstLineIndent`, `indent`, `itemSpacing`, `markerPosition`, `marker` and `palette`, so it covers everything a theme can say.

- `size`, `leading` and `weight` win over the parts of `typography`, from any style in the chain.
- `resources` can name a font family without a file (`families`), a background color or gradient (`fills`), a line from a width and a color token (`borders`) and the colors of data series (`palettes`).
- `library` lists resources that the theme holds although no style uses them. Targets read some by name, such as `color/accent` and `scale/leading`.
- `targets.css.units` = `source` keeps `px` and `rem` as the tokens have them. Without it every length becomes rem, as before.

A project in format `/1` reads and compiles as before. Style Studio writes `/2` once an edit needs it, and releases before 0.8.0 refuse such a project instead of dropping what they don't know.
