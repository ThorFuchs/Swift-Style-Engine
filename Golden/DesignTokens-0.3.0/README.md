# Swift-DesignTokens 0.3.0, recorded

Swift-DesignTokens is replaced by this package. This folder keeps what the `DesignTokens` module is compared with, so
the comparison needs no other repository. Everything was taken from the tag 0.3.0
(`711128dd4b7f2c42a7a38d902e26e2be893a6513`, Apache 2.0) on 27 December 2026, after that release had passed its own
eleven tests on Linux with Swift 6.4.2.

| File | Content |
| --- | --- |
| `Tests/` | The release's three test files, unchanged. |
| `public-symbols.json` | Its 141 public symbols with their declarations, from the compiler's symbol graph (`compare-symbols.py --record`). |
| `resources.sha256` | The digests of its four bundled JSON files. |
| `SHA256SUMS` | The digests of the files in this folder. |

`Scripts/compare-designtokens.sh <work directory>` checks the folder and compares. Do not edit these files: 0.3.0 does
not change any more.
