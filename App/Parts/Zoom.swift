import SwiftUI

/// How far a picture is zoomed in, and on which part of it. Two pictures can share one, so they show the
/// same part.
struct Zoom: Equatable {
    private static let range = 1.0...8.0

    private(set) var scale = 1.0
    /// The part of the picture in the middle of its space.
    private(set) var center = UnitPoint.center

    var canGrow: Bool { scale < Self.range.upperBound }
    var canShrink: Bool { scale > Self.range.lowerBound }

    mutating func scale(to scale: Double) {
        self.scale = min(max(scale, Self.range.lowerBound), Self.range.upperBound)
        if !canShrink { center = .center }
    }

    /// Moves the picture under a finger.
    mutating func move(by distance: CGSize, picture: CGSize, in space: CGSize) {
        center.x -= distance.width / (picture.width * scale)
        center.y -= distance.height / (picture.height * scale)
        center = shown(picture: picture, in: space)
    }

    func offset(picture: CGSize, in space: CGSize) -> CGSize {
        let shown = shown(picture: picture, in: space)
        return CGSize(
            width: (0.5 - shown.x) * picture.width * scale, height: (0.5 - shown.y) * picture.height * scale)
    }

    /// The center that leaves no gap at an edge while the picture is larger than its space.
    private func shown(picture: CGSize, in space: CGSize) -> UnitPoint {
        func within(_ center: Double, _ picture: Double, _ space: Double) -> Double {
            let half = space / (2 * picture * scale)
            return half >= 0.5 ? 0.5 : min(max(center, half), 1 - half)
        }
        return UnitPoint(
            x: within(center.x, picture.width, space.width), y: within(center.y, picture.height, space.height))
    }
}

/// Fits a picture into its space and zooms it. Everything a gesture does here a button does too.
struct Zoomable<Picture: View>: View {
    let ratio: Double
    @Binding var zoom: Zoom
    @ViewBuilder let picture: Picture

    @State private var space = CGSize.zero
    @State private var start: Zoom?
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        let fitted = fitted
        // The picture is an overlay, so it never makes the space grow that it was measured by.
        Color.clear
            .overlay {
                picture
                    .frame(width: fitted.width * zoom.scale, height: fitted.height * zoom.scale)
                    .offset(zoom.offset(picture: fitted, in: space))
            }
            .clipped()
            .contentShape(.rect)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
            .gesture(drag, isEnabled: zoom.canShrink)
            .simultaneousGesture(pinch)
            .onTapGesture(count: 2) { change { $0.scale(to: zoom.canShrink ? 1 : 2.5) } }
            .accessibilityZoomAction { action in
                change { $0.scale(to: action.direction == .zoomIn ? zoom.scale * 1.5 : zoom.scale / 1.5) }
            }
    }

    private var fitted: CGSize {
        guard space.width > 0, space.height > 0 else { return CGSize(width: 1, height: 1) }
        let width = min(space.width, space.height * ratio)
        return CGSize(width: width, height: width / ratio)
    }

    private var drag: some Gesture {
        DragGesture()
            .onChanged { drag in
                var moved = start ?? zoom
                start = moved
                moved.move(by: drag.translation, picture: fitted, in: space)
                zoom = moved
            }
            .onEnded { _ in start = nil }
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .onChanged { pinch in
                let before = start ?? zoom
                start = before
                zoom.scale(to: before.scale * pinch.magnification)
            }
            .onEnded { _ in start = nil }
    }

    private func change(_ change: (inout Zoom) -> Void) {
        withAnimation(reducesMotion ? nil : .snappy) { change(&zoom) }
    }
}

struct ZoomButtons: View {
    @Binding var zoom: Zoom
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        ControlGroup {
            Button("Zoom out", systemImage: "minus.magnifyingglass") { scale(by: 1 / 1.5) }
                .disabled(!zoom.canShrink)
                .keyboardShortcut(.zoomOut)
            Button("Zoom in", systemImage: "plus.magnifyingglass") { scale(by: 1.5) }
                .disabled(!zoom.canGrow)
                .keyboardShortcut(.zoomIn)
        }
        .labelStyle(.iconOnly)
    }

    private func scale(by factor: Double) {
        withAnimation(reducesMotion ? nil : .snappy) { zoom.scale(to: zoom.scale * factor) }
    }
}
