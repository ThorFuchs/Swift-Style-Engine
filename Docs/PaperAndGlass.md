# Paper and Glass

The look of an app itself, beside the styles of its documents. The window is translucent, the controls are Liquid Glass, and what a person reads or edits lies on opaque paper. `PaperAndGlass` has the surfaces, `DocumentSharing` has sharing and printing. Neither needs the other, and neither needs another product of this package. All texts come from the app.

[Client 18](../Clients/18-SurfaceGallery) shows every surface in one window. `Clients/18-SurfaceGallery/app.sh macos` builds it as an app. With `swift run` the system draws the bars in the look of macOS 15, without Liquid Glass, because SwiftPM records the oldest supported system as the SDK. An app that Xcode builds isn't affected.

## In an app

```swift
import PaperAndGlass

WindowGroup {
    NavigationSplitView { Sidebar() } detail: { Detail() }
        .windowMaterial()          // once for each window, at its root
}
```

| Place | Use | iPhone and iPad |
|---|---|---|
| Root of the window | `windowMaterial()` | no effect, the background stays the system's |
| List, table or form that fills its column | `paperPanel()` | no effect, lists reach the edges there |
| Document, article, preview | `paper(fill:cornerRadius:)` | the same |
| Card in a grid | `paperCard(selected:padding:)` | the same, on `systemGroupedBackground` |
| Selected row in a list of the app's own | `rowHighlight(_:)` | the same |
| The app's own controls that float over content | `floatingPanel(cornerRadius:interactive:)` | the same |
| Distances, corners, text | `Spacing`, `Radius`, `TextRole` | the same |

- Don't use these in the sidebar, the toolbar, the inspector, sheets and menus. The system draws Liquid Glass there, and a surface of your own would cover it.
- A PDF needs no paper. Its pages already are paper.
- On the Mac the toolbar has no background of its own, so what scrolls has to end below it: use `paperPanel()` or `clipped()`. Use `clipped()` only on the Mac. On iPad it cuts off the large title.
- With Reduce Transparency the system makes material and glass opaque, and the toolbar gets its background back. With Increase Contrast edges and highlights are stronger. An app does nothing for either.
- Before macOS 26 and iOS 26 there is no Liquid Glass, and `floatingPanel` uses a standard material. On visionOS it uses that system's own glass.

## The studio windows

`StyleStudioView`, `PageStudioView` and `FontLibraryStudio` bring this look on the Mac: the window's material, and the editor, the sample pages or the families on paper. An app that opens one in a window of its own adds nothing. Give each its own window, because the material reaches the whole window it is in.

## Sharing

```swift
import DocumentSharing

ShareFileButton(String(localized: "Share"), help: String(localized: "Share as PDF"), file: file)
```

`SharedFile` has a name, a type and bytes, and also goes to `draggable` and `copyable`. PDF, PNG, JPEG, SVG, HTML, JSON, ZIP, EPUB and plain text go out as their own type, everything else as data under its file name. The bytes are made when the receiver takes them. If an export can fail for a reason that a person should read, run it before you offer the file.

## Printing

```swift
do {
    try await PDFPrinting.run(pdf, jobName: title, in: window)
} catch {
    // The app's own message. `false` only means Cancel.
}
```

On iPhone and iPad leave out `in:`, and check `isAvailable` before you offer the command.

## Checked

The tests draw paper, cards and rows in light and dark and read the pixels, look at the material behind the window, receive each shared type and refuse data that isn't a PDF. They run on the Mac. `Clients/18-SurfaceGallery/pictures.sh <out-dir>` takes a picture of each page in light and dark, and CI keeps them as `surface-gallery-macos`. Look at them, and at the gallery with Reduce Transparency and with Increase Contrast. Printing and sharing with the system's panels need a hand.
