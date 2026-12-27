#if canImport(SwiftUI)
// SPDX-License-Identifier: Apache-2.0
// Chooses a font of the device for a style. iOS doesn't list the fonts a person installed, so there Apple's own
// picker shows them; it runs outside the app and hands over only the chosen one.
import DocumentStyleTokens
import SwiftUI
#if os(iOS) || os(visionOS)
import UIKit
#endif

enum InstalledFontChoice: Equatable {
    case family(String)
    /// The interface font.
    case system
}

#if os(iOS) || os(visionOS)
struct InstalledFontSheet: UIViewControllerRepresentable {
    let selector: String
    /// The chosen font, or `nil` to cancel.
    let choose: (InstalledFontChoice?) -> Void

    func makeUIViewController(context: Context) -> UIFontPickerViewController {
        let picker = UIFontPickerViewController()
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIFontPickerViewController, context: Context) {
        context.coordinator.choose = choose
    }

    func makeCoordinator() -> Coordinator { Coordinator(choose: choose) }

    @MainActor final class Coordinator: NSObject, UIFontPickerViewControllerDelegate {
        var choose: (InstalledFontChoice?) -> Void

        init(choose: @escaping (InstalledFontChoice?) -> Void) { self.choose = choose }

        func fontPickerViewControllerDidPickFont(_ viewController: UIFontPickerViewController) {
            guard let descriptor = viewController.selectedFontDescriptor else { return choose(nil) }
            let family = UIFont(descriptor: descriptor, size: 17).familyName
            // The interface font has a private name.
            choose(family.hasPrefix(".") ? .system : .family(family))
        }

        func fontPickerViewControllerDidCancel(_ viewController: UIFontPickerViewController) { choose(nil) }
    }
}
#else
/// The fonts installed on this device, for a style that names one instead of binding a file.
struct InstalledFontSheet: View {
    let selector: String
    /// The chosen font, or `nil` to cancel.
    let choose: (InstalledFontChoice?) -> Void
    @State private var families: [String]?
    @State private var problem: String?
    @State private var query = ""
    @State private var selection: String?

    private var shown: [String] {
        (families ?? []).filter { query.isEmpty || $0.localizedStandardContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Installed Font for \(selector)").font(.headline)
            TextField("Search installed fonts", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("font-studio.installed.search")
            List(shown, id: \.self, selection: $selection) { name in
                HStack {
                    Text(name)
                    Spacer()
                    Text("Aa").font(.custom(name, size: 17)).accessibilityHidden(true)
                }
                .tag(name)
            }
            .overlay {
                if let problem {
                    ContentUnavailableView("No Fonts", systemImage: "textformat", description: Text(problem))
                } else if families == nil {
                    ProgressView()
                }
            }
            Text("The style names the font and doesn’t contain it. On a device without it, the style can be edited but not exported.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Use System Font") { choose(.system) }
                    .help("The interface font, which every device has")
                    .accessibilityIdentifier("font-studio.installed.system")
                Spacer()
                Button("Cancel", role: .cancel) { choose(nil) }.keyboardShortcut(.cancelAction)
                Button("Use Font") { choose(selection.map(InstalledFontChoice.family)) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(selection.map { !shown.contains($0) } ?? true)
            }
        }
        .padding()
        .frame(minWidth: 380, minHeight: 440)
        .task {
            let found = await Task.detached { Result { try InstalledFontCatalog.device.families() } }.value
            switch found {
            case .success(let names): families = names
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }
}
#endif
#endif
