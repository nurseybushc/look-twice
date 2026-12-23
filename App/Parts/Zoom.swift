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

    /// Zooms in with a point of the space in the middle, or out again.
    mutating func toggle(at point: CGPoint, picture: CGSize, in space: CGSize) {
        guard !canShrink else { return scale(to: 1) }
        scale = 2.5
        // Before, the whole picture lay in the middle of its space.
        center = UnitPoint(
            x: 0.5 + (point.x - space.width / 2) / picture.width,
            y: 0.5 + (point.y - space.height / 2) / picture.height)
        center = shown(picture: picture, in: space)
    }

    /// Brings a point of the space to its middle.
    mutating func show(_ point: CGPoint, picture: CGSize, in space: CGSize) {
        let distance = CGSize(width: space.width / 2 - point.x, height: space.height / 2 - point.y)
        move(by: distance, picture: picture, in: space)
    }

    /// Moves the picture under a finger.
    mutating func move(by distance: CGSize, picture: CGSize, in space: CGSize) {
        center = shown(picture: picture, in: space)
        center.x -= distance.width / (picture.width * scale)
        center.y -= distance.height / (picture.height * scale)
        center = shown(picture: picture, in: space)
    }

    /// Shows more of the picture on one side, up to half of what is on screen at once.
    mutating func look(toward edge: Edge, picture: CGSize, in space: CGSize) {
        let across = edge == .leading ? 0.5 : edge == .trailing ? -0.5 : 0
        let down = edge == .top ? 0.5 : edge == .bottom ? -0.5 : 0
        move(by: CGSize(width: across * space.width, height: down * space.height), picture: picture, in: space)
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

/// Fits a picture into its space and zooms it. Everything a gesture does here a button, a key and an action do too.
struct Zoomable<Picture: View>: View {
    /// What VoiceOver calls the picture.
    let name: String
    let ratio: Double
    @Binding var zoom: Zoom
    @ViewBuilder let picture: Picture

    @State private var space = CGSize.zero
    /// The zoom that a gesture began with. It has to go also when iOS takes the gesture away before its end.
    @GestureState private var start: Zoom?
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        let fitted = fitted
        // The picture is an overlay, so it never makes the space grow that it was measured by.
        let element = Color.clear
            .overlay {
                picture
                    .frame(width: fitted.width * zoom.scale, height: fitted.height * zoom.scale)
                    .offset(zoom.offset(picture: fitted, in: space))
            }
            .clipped()
            .background { if zoom.canShrink { looks { $0.key($1) }.hidden() } }
            .contentShape(.rect)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { space = $0 }
            .gesture(drag, isEnabled: zoom.canShrink)
            .simultaneousGesture(pinch)
            .gesture(taps)
            .accessibilityElement(children: .ignore)
            .accessibilityActions { if zoom.canShrink { looks { button, _ in button } } }
            .accessibilityLabel(name)
            .accessibilityAddTraits(.isImage)
            .accessibilityZoomAction { action in
                change { $0.scale(to: action.direction == .zoomIn ? zoom.scale * 1.5 : zoom.scale / 1.5) }
            }
        // A picture that is all on screen leaves the scrolling to the page around it.
        return (zoom.canShrink ? element.accessibilityScrollAction { look(toward: $0) } : element)
            // An offset is mirrored where people read from right to left, and a finger is not.
            .environment(\.layoutDirection, .leftToRight)
    }

    /// A button for each side of a zoomed picture, for whoever doesn't touch it.
    @ViewBuilder private func looks(
        _ button: (Button<Text>, KeyboardShortcut) -> some View
    ) -> some View {
        button(Button("Show more on the left") { look(toward: .leading) }, .showLeft)
        button(Button("Show more on the right") { look(toward: .trailing) }, .showRight)
        button(Button("Show more above") { look(toward: .top) }, .showAbove)
        button(Button("Show more below") { look(toward: .bottom) }, .showBelow)
    }

    private func look(toward edge: Edge) { change { $0.look(toward: edge, picture: fitted, in: space) } }

    private var fitted: CGSize {
        guard space.width > 0, space.height > 0 else { return CGSize(width: 1, height: 1) }
        let width = min(space.width, space.height * ratio)
        return CGSize(width: width, height: width / ratio)
    }

    private var drag: some Gesture {
        DragGesture()
            .updating($start) { drag, start, _ in
                var moved = start ?? zoom
                start = moved
                moved.move(by: drag.translation, picture: fitted, in: space)
                zoom = moved
            }
    }

    /// A second tap zooms. A single one moves a zoomed picture, for whoever can't drag it.
    private var taps: some Gesture {
        SpatialTapGesture(count: 2)
            .onEnded { tap in change { $0.toggle(at: tap.location, picture: fitted, in: space) } }
            .exclusively(
                before: SpatialTapGesture().onEnded { tap in
                    if zoom.canShrink { change { $0.show(tap.location, picture: fitted, in: space) } }
                })
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .updating($start) { pinch, start, _ in
                let before = start ?? zoom
                start = before
                zoom.scale(to: before.scale * pinch.magnification)
            }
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
                .key(.zoomOut)
            Button("Zoom in", systemImage: "plus.magnifyingglass") { scale(by: 1.5) }
                .disabled(!zoom.canGrow)
                .key(.zoomIn)
        } label: {
            // The narrowest phones have room for one button beside a long title. iOS puts the two in a menu then, and
            // this is its button.
            Label("Zoom", systemImage: "plus.magnifyingglass")
        }
        .labelStyle(.iconOnly)
    }

    private func scale(by factor: Double) {
        withAnimation(reducesMotion ? nil : .snappy) { zoom.scale(to: zoom.scale * factor) }
    }
}
