# Checking the packages that use Swift-Styles

> These checks compare two versions of Swift-Styles, the name of this package before 2.0. They are kept as they were for 1.0.0, because the engines still ask for that name. They move to Swift-Style-Engine together with the engines. The workflow `consumers.yml` belongs to them.

A new version of Swift-Styles has to work with the packages that draw with it, and with the versions of them that an app gets. Three questions, three checks:

| Question | Check |
| --- | --- |
| Does a released package shut the new version out? | `release_graph.py plan Swift-Styles=<version>` in [ThorFuchs/github](https://github.com/ThorFuchs/github). It reads public tags only. No local check replaces it. |
| Does one resolution with every package build? | `Scripts/check-consumers.sh draw`, client 17. |
| Do they draw the same as before? | `Scripts/compare-consumers.py`, and each package's own tests with `Scripts/check-consumers.sh suite`. |

`Scripts/check-consumers.sh` compares three states:

| State | Swift-Styles | Engines |
| --- | --- | --- |
| `released` | newest 0.x tag | newest public tags |
| `baseline` | newest 0.x tag | candidates |
| `candidate` | candidate of 1.0.0 | candidates |

Only Swift-Styles differs between `baseline` and `candidate`, so a difference there belongs to this package. A difference between `released` and `baseline` belongs to an engine.

A candidate gets its tag in a copy of its repository in the work directory, which SwiftPM reads as a mirror. Every requirement is resolved by version, as in an app. Nothing public changes.

```sh
export STYLES_CANDIDATE=<commit>
for state in released baseline candidate; do
  Scripts/check-consumers.sh mirrors $state <work-dir>
  Scripts/check-consumers.sh draw $state <work-dir>
done
Scripts/compare-consumers.py drawings <work-dir>/baseline <work-dir>/candidate
Scripts/check-consumers.sh suite candidate <work-dir> Swift-Chart-Graphics 0.7.0
```

It needs Swift 6.4. The workflow `consumers.yml` runs it on a Mac and keeps the drawings as an artifact for review.

## What client 17 draws

Synthetic numbers only, in the plain and the rounded profile, light and dark: categories, a sequential scale with a missing value, a diverging scale, a gauge above its bound that marks it and one that refuses it, and more categories than the palette has. Then a style with a pattern and a gradient on three languages: categories take the fill, colours that carry a quantity must stay plain. `values.txt` holds the colours, the scales, the font bindings and the findings of every chart, and the fonts and text of each PDF.

## Limits

- Linux has no chart backend. There the client compares plans, colours, font bindings, HTML and Typst, not drawings.
- PDFs are compared through their page as PNG, their fonts and their text. The files themselves hold a date.
- An app's `Package.resolved` and its own version ranges are not checked here. Each app has to update and build once.
