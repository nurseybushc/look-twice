import Foundation
import LookTwiceCore
import LookTwicePhotos
import Photos
import Testing
import UniformTypeIdentifiers

@testable import LookTwice

extension OnFixtures {
    /// `PhotoKitLibrary` says what Photos holds, no more and no less.
    @Suite struct Reading {
        private let photos = Fixtures.photos

        @Test func everySeededFileIsFoundOnce() throws {
            let items = Fixtures.items(), names = try Fixtures.files().keys.sorted()
            func stem(_ name: String?) -> String? { (name as NSString?)?.deletingPathExtension }
            for name in names {
                // iOS can give the film of a Live Photo a name of its own, so that one goes by its still.
                let still = name.hasSuffix(".mov") ? names.first { $0 != name && stem($0) == stem(name) } : nil
                let count = items.count { item in
                    if let still { return item.fileName == still && item.files.count { $0.role == .pairedVideo } == 1 }
                    return item.files.contains { $0.name == name }
                }
                #expect(count == 1, "\(name) is there \(count) times.")
            }
        }

        /// A mark that iOS does not take from the file is written down. One that no file gave would be a mistake.
        @Test func everyFixtureHasTheFactsOfItsFile() async throws {
            var notes: [String] = []
            for sample in try SampleManifest.load().items {
                guard let item = Fixtures.item(from: sample.id) else { continue }
                let (expected, _, placement) = try await sample.entry()
                let name = "\(item.fileName ?? "")"
                #expect(item.media == expected.media, "\(name)")
                #expect(item.pixelWidth == expected.pixelWidth, "\(name)")
                #expect(item.pixelHeight == expected.pixelHeight, "\(name)")
                #expect(abs(item.duration - expected.duration) < 0.1, "\(name)")
                #expect(item.isLive == expected.isLive, "\(name)")
                // An edit adds files of its own.
                if !item.isEdited { #expect(item.files.count == (expected.isLive ? 2 : 1), "\(name)") }
                #expect(item.traits.subtracting(expected.traits).isEmpty, "\(name) has a mark its file does not give.")
                if item.traits != expected.traits { notes.append("\(name): not a \(sample.kind?.rawValue ?? "")") }
                if (item.burst == nil) != (sample.burst == nil) { notes.append("\(name): no part of a burst") }
                if let film = item.files.first(where: { $0.role == .pairedVideo }) {
                    notes.append("\(name): its film is called \(film.name ?? "nothing")")
                }

                if let taken = expected.capturedAt, let captured = item.capturedAt {
                    #expect(showsTheSameTime(captured, taken), "\(name) was taken at \(taken), not at \(captured).")
                } else {
                    notes.append("\(name): iOS says it was taken \(item.capturedAt?.formatted() ?? "at no time")")
                }
                let place = PhotoKitCopySaver().placements(of: [item.id])[item.id]?.place
                if let given = placement.place, let place {
                    #expect(abs(place.latitude - given.latitude) < 0.001, "\(name)")
                    #expect(abs(place.longitude - given.longitude) < 0.001, "\(name)")
                } else {
                    #expect(place == nil && placement.place == nil, "\(name) was taken at another place.")
                }
            }
            Attachment.record(TestRun.report("What iOS makes of the fixtures", notes), named: "facts.txt")
        }

        /// Not every file says in which time zone it was taken, and iOS then takes one of its own.
        private func showsTheSameTime(_ a: Date, _ b: Date) -> Bool {
            let apart = abs(a.timeIntervalSince(b)), quarter = apart.remainder(dividingBy: 900)
            return apart < 26 * 3600 && abs(quarter) < 1
        }

        @Test func aFileIsMarkedRAWExactlyWhenItIsOne() throws {
            let files = Fixtures.items().flatMap(\.files).filter { [.photo, .alternatePhoto].contains($0.role) }
            for file in files {
                let ext = ((file.name ?? "") as NSString).pathExtension
                let isRAW = UTType(filenameExtension: ext)?.conforms(to: .rawImage) ?? false
                #expect(file.isRAW == isRAW, "\(file.name ?? "") is \(file.type).")
            }
            if !files.contains(where: \.isRAW) { try Test.cancel("There is no RAW file here.") }
        }

        /// The app asks for every photo of a burst. Photos by itself gives only the ones it would show.
        @Test func aBurstIsReadWithAllItsPhotosAndPicks() throws {
            let bursts = Dictionary(grouping: Kind.burst.all()) { $0.burst! }
            if bursts.isEmpty { try Test.cancel("There is no burst here.") }
            for (burst, items) in bursts {
                let options = PHFetchOptions()
                options.includeAllBurstAssets = true
                var all: Set<ItemID> = [], picks: Set<ItemID> = []
                PHAsset.fetchAssets(withBurstIdentifier: burst, options: options).enumerateObjects { asset, _, _ in
                    all.insert(ItemID(asset.localIdentifier))
                    if asset.burstSelectionTypes.contains(.userPick) { picks.insert(ItemID(asset.localIdentifier)) }
                }
                #expect(items.count > 1)
                #expect(Set(items.map(\.id)) == all)
                #expect(Set(items.filter(\.isBurstPick).map(\.id)) == picks)
            }
            let lines = bursts.values.map { "\($0.count) photos, \($0.count(where: \.isBurstPick)) picked" }
            Attachment.record(TestRun.report("Bursts", lines), named: "bursts.txt")
        }

        @Test func everyWayToFetchAnItemGivesTheSameFacts() {
            let ids = photos.identifiers()
            let items = photos.items(Set(ids))
            #expect(Set(items.keys) == Set(ids))
            #expect(items.count == ids.count)
            let near = photos.items(capturedNear: Set(items.values.compactMap(\.capturedAt)))
            let dated = items.values.filter { $0.capturedAt != nil }
            #expect(near.count == dated.count)
            #expect(Set(near) == Set(dated))
        }

        @Test func anIdentifierOfAnotherLibraryFindsNothing() {
            let unknown: Set<ItemID> = [ItemID("\(UUID().uuidString)/L0/001"), "no identifier at all"]
            #expect(photos.items(unknown).isEmpty)
        }
    }
}
