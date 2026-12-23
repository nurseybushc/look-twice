import AVKit
import LookTwiceCore
import PhotosUI
import SwiftUI

/// The original of one item. It is read only when the user asks, because iOS may have to download it.
@Observable
final class Original {
    enum State {
        case notAsked, loading, failed
        case picture(CGImage)
        case film(AVPlayer)
        case livePhoto(PHLivePhoto)
    }

    /// An item with the content it has now. After an edit in Photos it is another one.
    nonisolated struct Subject: Equatable {
        let item: ItemID
        let changedAt: Date?

        init(_ row: AssetRow) {
            item = row.id
            changedAt = row.state.contentChangedAt
        }
    }

    private(set) var state = State.notAsked
    /// What the state is about.
    private var subject: Subject?
    /// Goes up each time a Live Photo is to play.
    private(set) var plays = 0
    private var reading: Task<Void, Never>?

    /// The state for this photo. A screen that goes on to another one closes this a moment later, and SwiftUI can leave
    /// that out. The last photo must not stand under the name of the next one meanwhile.
    func state(of row: AssetRow) -> State { subject == Subject(row) ? state : .notAsked }

    func showFullQuality(of row: AssetRow, in session: Session) {
        read(row) { .picture(try await session.pictures.media.fullImage(of: row.id)) }
    }

    /// Plays a video, or a Live Photo with its sound, from the start.
    func play(_ row: AssetRow, in session: Session) {
        switch state(of: row) {
        case .film(let player):
            player.seek(to: .zero)
            player.play()
        case .livePhoto:
            plays += 1
        default:
            let media = session.pictures.media
            read(row) {
                guard row.media == .video else { return .livePhoto(try await media.livePhoto(of: row.id)) }
                let player = AVPlayer(playerItem: try await media.playerItem(of: row.id))
                player.play()
                return .film(player)
            }
        }
    }

    /// Lets go of what was read and stops what plays. A screen calls it when it goes or shows another item.
    func close() {
        reading?.cancel()
        if case .film(let player) = state { player.pause() }
        state = .notAsked
    }

    private func read(_ row: AssetRow, _ original: @escaping () async throws -> State) {
        close()
        subject = Subject(row)
        state = .loading
        reading = Task {
            let read = (try? await original()) ?? .failed
            if !Task.isCancelled { state = read }
        }
    }
}

/// One item, as large as its space allows: what this device holds, or the original once it was read.
struct ItemViewer: View {
    let row: AssetRow
    /// nil where the user can't ask for it.
    var original: Original?
    @Binding var zoom: Zoom

    var body: some View {
        let state = original?.state(of: row) ?? .notAsked
        Group {
            switch state {
            case .film(let player):
                // It brings controls of its own.
                VideoPlayer(player: player)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(row.spokenName)
            case .livePhoto(let photo):
                LivePhotoPlayer(photo: photo, plays: original?.plays ?? 0)
                    .aspectRatio(photo.size, contentMode: .fit)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.spokenName)
                    .accessibilityAddTraits(.isImage)
            case .picture(let image):
                Zoomable(name: row.spokenName, ratio: row.ratio, zoom: $zoom) {
                    Image(decorative: image, scale: 1).resizable()
                }
            case .notAsked, .loading, .failed:
                Zoomable(name: row.spokenName, ratio: row.ratio, zoom: $zoom) { ItemPicture(item: row.id) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if case .loading = state {
                ProgressView().padding().background(.background, in: .circle)
                    // Apart from the picture. A screen gives that a name and actions, and this would get them as well.
                    .accessibilityElement(children: .contain)
            }
        }
    }
}

/// Full quality and Play, with the note that belongs to both.
struct OriginalButtons: View {
    let row: AssetRow
    let original: Original
    @Environment(Session.self) private var session

    var body: some View {
        VStack(spacing: 6) {
            FlowLayout(spacing: 8) {
                if row.moves {
                    Button("Play", systemImage: "play.fill") { original.play(row, in: session) }
                        .key(.play)
                }
                if row.media == .photo {
                    Button("Full quality", systemImage: "photo.badge.arrow.down") {
                        original.showFullQuality(of: row, in: session)
                    }
                    .key(.fullQuality)
                }
            }
            .buttonStyle(.roomy)
            OriginalNote(original: original)
        }
    }
}

/// What reading an original can mean, or that it did not work.
struct OriginalNote: View {
    let original: Original

    var body: some View {
        switch original.state {
        case .notAsked, .loading:
            Text("iOS may first download the original from iCloud.").font(.footnote).foregroundStyle(.secondary)
        case .failed:
            Label("The original could not be loaded. It may be in iCloud and out of reach right now.", systemImage: "exclamationmark.icloud")
                .font(.footnote)
        case .picture, .film, .livePhoto:
            EmptyView()
        }
    }
}

nonisolated extension AssetRow {
    /// There is something to play: a video, or a Live Photo.
    var moves: Bool { media == .video || traits.contains(.live) }
    /// Width over height, as the item is shown.
    var ratio: Double { pixelWidth > 0 && pixelHeight > 0 ? Double(pixelWidth) / Double(pixelHeight) : 1 }
}

private struct LivePhotoPlayer: UIViewRepresentable {
    let photo: PHLivePhoto
    let plays: Int

    func makeUIView(context: Context) -> PHLivePhotoView {
        let view = PHLivePhotoView()
        view.contentMode = .scaleAspectFit
        view.livePhoto = photo
        view.startPlayback(with: .full)
        return view
    }

    func updateUIView(_ view: PHLivePhotoView, context: Context) {
        if view.livePhoto != photo { view.livePhoto = photo }
        if context.coordinator.plays != plays {
            context.coordinator.plays = plays
            view.startPlayback(with: .full)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(plays: plays) }

    final class Coordinator {
        var plays: Int
        init(plays: Int) { self.plays = plays }
    }
}
