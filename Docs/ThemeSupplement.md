# Patterns and font files beside a theme

A `ResolvedTheme` holds one color for a patterned surface and only the names of its fonts. `ThemeSupplement` in
`DocumentStyles` carries the rest to a document writer: finished texts and named files. The writer needs neither
Swift-Color nor tokens.

| Who | Does |
| --- | --- |
| `DocumentStyleTokens` | Writes the CSS and Typst for the patterns, the `@font-face` rules and the list of losses |
| The app | Gives the bytes of the font files, and only of those it may pass on |
| The document writer | Puts the texts after those of the theme, and embeds or links the files |

## Make one

```swift
let style = try document.compile()                      // a StyleDocument
let supplement = try style.supplement { binding in      // called once per bound font file
    mayEmbed(binding.license) ? try Data(contentsOf: url(of: binding)) : nil
}
```

Use `style.resolved` as the theme. A document's own changes go into `compile(overrides:)`, because they change the
theme's identity too.

## Use one

```swift
try supplement.validate(for: theme)                     // throws if it belongs to another theme
let css = CSSThemeProjector.stylesheet(for: theme, mode: .light)
    + (supplement.text(for: .page(.light)) { "data:\($0.mediaType);base64,\($0.data.base64EncodedString())" } ?? "")
```

| Output | Text | Files |
| --- | --- | --- |
| Page | `.page(mode)`, after `CSSThemeProjector.stylesheet` | Those of `files(for:)`, linked or as `data:` URL |
| E-book | `.book`, after `epubStylesheet`, for light and dark | The same, in the package and its manifest |
| Typst | `.typst`, a module used with `typstImportLines` after the theme's | All of `files`, as fonts of the compiler. Typst can't load a font from its source. |

The scope of the CSS is `main` on a page and `body` in a book, as in the projectors. `supplement(pageScope:bookScope:)`
changes it.

## What it promises

- **A digest of its own.** Two styles that differ only in the color of a pattern have the same `styleIdentity`. A cache of
  outputs needs `digest` beside it.
- **No font without its file.** A file is included only if its SHA-256 is the one in the style. Otherwise there is no
  `@font-face` rule and the font stays a name.
- **No silent loss.** `losses(in:)` names every pattern and font that a target doesn't get, by role and with the reason.

## Limits

- CSS draws patterns behind tables, their rows and cells, quotes and code. Typst draws them in the header row of a table,
  if they aren't rotated. Word, OpenDocument and LaTeX show the plain color.
- If the cells of a header have a surface of their own, it covers the pattern of the row.
- CSS can't choose a face of a font collection, and Typst reads no WOFF files. Both are losses of that target.
- The 0.5 pt lines that `CompiledStyleProject.css` and `typst` add to tables are not part of it. The theme draws the lines.
