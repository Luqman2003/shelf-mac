import PhotosUI
import SwiftUI
import UIKit

/// Move and scale: a picked photo behind a round window, to be dragged
/// into place and made larger with a pinch, a scroll or the slider.
private struct PhotoCropper: View {
    let image: UIImage
    let choose: (UIImage) -> Void

    @Environment(\.closeCard) private var closeCard
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    /// Where the photo was when the drag or pinch under way began.
    @State private var settledScale: CGFloat = 1
    @State private var settledOffset: CGSize = .zero

    private static let maxScale: CGFloat = 5
    /// The round window, and the height of the dark box around it.
    private static let side: CGFloat = 280
    private static let boxHeight: CGFloat = 320

    var body: some View {
        SheetPage(title: "Move and scale") {
            photo
            HStack(spacing: 14) {
                Image(systemName: "photo").font(.system(size: 12))
                ShelfSlider(
                    value: Binding(get: { Double(scale) }, set: { zoom(to: CGFloat($0)) }),
                    range: 1 ... Double(Self.maxScale), step: 0.05,
                    spoken: { "\(Int(($0 * 100).rounded())) percent" }
                )
                Image(systemName: "photo").font(.system(size: 18))
            }
            .foregroundStyle(Token.textMuted)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Size")
        } foot: {
            HStack(spacing: 12) {
                Button("Cancel") { closeCard() }
                    .buttonStyle(.shelf(.secondary))
                Button("Choose") {
                    let square = cropped()
                    closeCard { choose(square) }
                }
                .buttonStyle(.shelf(.primary))
                .returnShortcut()
            }
        }
        .cardHoldsInput(true)
    }

    private var photo: some View {
        Color.black
            .frame(height: Self.boxHeight)
            .overlay {
                Image(uiImage: image)
                    .resizable()
                    .frame(width: base.width * scale, height: base.height * scale)
                    .offset(offset)
            }
            .overlay { outsideOfWindow }
            .overlay {
                Circle()
                    .strokeBorder(.white.opacity(0.85), lineWidth: 1)
                    .frame(width: Self.side, height: Self.side)
            }
            .clipShape(RoundedRectangle(cornerRadius: Token.Radius.md))
            .contentShape(Rectangle())
            .gesture(drag.simultaneously(with: pinch))
            .gesture(ScrollWheel { zoom(to: scale * (1 + $0 / 300)) })
            .accessibilityElement()
            .accessibilityLabel("Your photo")
    }

    /// Everything outside the window, dimmed.
    private var outsideOfWindow: some View {
        Rectangle()
            .fill(.black.opacity(0.6))
            .overlay { Circle().frame(width: Self.side, height: Self.side).blendMode(.destinationOut) }
            .compositingGroup()
    }

    // MARK: Moving and scaling

    private var drag: some Gesture {
        DragGesture()
            .onChanged {
                offset = CGSize(
                    width: settledOffset.width + $0.translation.width,
                    height: settledOffset.height + $0.translation.height
                )
            }
            .onEnded { _ in withAnimation(.snappy(duration: 0.25)) { settle() } }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { scale = min(max(settledScale * $0.magnification, 0.8), Self.maxScale * 1.1) }
            .onEnded { _ in withAnimation(.snappy(duration: 0.25)) { settle() } }
    }

    private func zoom(to newScale: CGFloat) {
        scale = newScale
        settle()
    }

    /// Back inside the bounds: never smaller than the window, never so far
    /// over that the window shows past an edge.
    private func settle() {
        scale = min(max(scale, 1), Self.maxScale)
        let reachX = (base.width * scale - Self.side) / 2
        let reachY = (base.height * scale - Self.side) / 2
        offset = CGSize(
            width: min(max(offset.width, -reachX), reachX),
            height: min(max(offset.height, -reachY), reachY)
        )
        settledScale = scale
        settledOffset = offset
    }

    /// The photo's size at the smallest scale, just covering the window.
    private var base: CGSize {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return CGSize(width: Self.side, height: Self.side) }
        let fill = max(Self.side / size.width, Self.side / size.height)
        return CGSize(width: size.width * fill, height: size.height * fill)
    }

    /// What is inside the window, as a square image no bigger than it
    /// needs to be.
    private func cropped() -> UIImage {
        let shown = CGSize(width: base.width * scale, height: base.height * scale)
        // Points on screen to points of the picture.
        let ratio = image.size.width / shown.width
        let origin = CGPoint(
            x: ((shown.width - Self.side) / 2 - offset.width) * ratio,
            y: ((shown.height - Self.side) / 2 - offset.height) * ratio
        )
        let length = Self.side * ratio
        let out = min(length, 1200)
        let k = out / length
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: out, height: out), format: format).image { _ in
            image.draw(in: CGRect(
                x: -origin.x * k,
                y: -origin.y * k,
                width: image.size.width * k,
                height: image.size.height * k
            ))
        }
    }
}

/// Two fingers on a trackpad, or a mouse's wheel, up or down, with no
/// button held: how far each turn went.
private struct ScrollWheel: UIGestureRecognizerRepresentable {
    let onScroll: (CGFloat) -> Void

    func makeUIGestureRecognizer(context _: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.allowedScrollTypesMask = .all
        pan.allowedTouchTypes = []
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context _: Context) {
        onScroll(pan.translation(in: pan.view).y)
        pan.setTranslation(.zero, in: pan.view)
    }
}

/// A picked photo, waiting to be moved and scaled.
private struct PhotoToCrop {
    let image: UIImage
}

private struct PhotoCropFlow: ViewModifier {
    @Binding var item: PhotosPickerItem?
    let choose: (UIImage) -> Void
    @State private var cropping: PhotoToCrop?
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: item) { _, picked in
                if let picked { Task { await load(picked) } }
            }
            .shelfSheet(item: $cropping) { PhotoCropper(image: $0.image, choose: choose) }
            .messageDialog("Couldn’t open that photo", message: $problem)
    }

    private func load(_ picked: PhotosPickerItem) async {
        // Cleared, so the same photo can be picked again.
        defer { item = nil }
        do {
            if let data = try await picked.loadTransferable(type: Data.self), let image = await UIImage.unpacked(data) {
                cropping = PhotoToCrop(image: image)
            } else {
                problem = "Try another one."
            }
        } catch {
            problem = error.localizedDescription
        }
    }
}

extension View {
    /// When `item` is set by a photo picker, opens Move and scale on it,
    /// and hands back the square that was chosen.
    func movesAndScales(_ item: Binding<PhotosPickerItem?>, choose: @escaping (UIImage) -> Void) -> some View {
        modifier(PhotoCropFlow(item: item, choose: choose))
    }
}
