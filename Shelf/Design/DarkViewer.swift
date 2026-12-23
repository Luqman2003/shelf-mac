import SwiftUI

/// Something to look at on its own, over the window on near-black: a photo
/// or video from a comment, a picture from a book. Esc or × closes it. Make
/// the whole of it a `.menuLayer()`, with the commands it answers inside.
struct DarkViewer<Content: View>: View {
    var keys: [HeldKey] = []
    @ViewBuilder var content: Content

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.92)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Where the reader's Back is.
            RoundButton(systemImage: "xmark", label: "Close", style: .glass, size: 44, shortcut: "Esc") { dismiss() }
                .padding(.leading, 20)
                .padding(.top, 40)
        }
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .background { HeldKeys(keys: keys) }
        .onEscape { dismiss() }
        .menuCommand(.close, title: "Close") { dismiss() }
        .menuCommand(.back, title: "Close") { dismiss() }
        .presentationBackground(.clear)
    }
}
