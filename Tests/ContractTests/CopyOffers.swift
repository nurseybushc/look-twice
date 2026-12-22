import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// What a copy job is offered for, what is left out, and what the user is told first.
@Suite struct CopyOffers {
    let bench = QueueBench()

    @Test(arguments: [
        (LibraryItem.Traits.slowMotion, CopyExclusion.slowMotion), (.cinematic, .cinematic), (.spatial, .spatial),
    ])
    func aVideoThatCannotBeKeptWholeIsLeftOut(trait: LibraryItem.Traits, exclusion: CopyExclusion) async throws {
        var video = LibraryItem.video("item")
        video.traits.insert(trait)
        try await expectExclusion(of: video, exclusion, asking: [.video1080, .videoOwnSize])
    }

    /// A copy in HEVC would lose what this footage was shot for.
    @Test(arguments: [MediaFacts.DynamicRange.log, .raw])
    func footageForGradingIsLeftOut(range: MediaFacts.DynamicRange) async throws {
        bench.exporter.set(
            MediaFacts(duration: 10, pixelWidth: 3840, pixelHeight: 2160, dynamicRange: range), for: "item")
        try await expectExclusion(of: .video("item"), .logOrRAW, asking: [.video1080, .videoOwnSize])
    }

    @Test func aLivePhotoWithAnEffectOrAnEditIsLeftOut() async throws {
        var looping = LibraryItem.live("item")
        looping.traits.insert(.liveEffect)
        try await expectExclusion(of: looping, .liveEffect, asking: [.still])
        var edited = LibraryItem.live("item")
        edited.isEdited = true
        try await expectExclusion(of: edited, .editedLivePhoto, asking: [.still])
    }

    @Test func aPhotoHasNoSmallerKind() async throws {
        try await expectExclusion(of: .photo("item"), .noSmallerKind, asking: CopyKind.allCases)
    }

    /// The device tests have not passed, so nothing may happen to a RAW or a burst photo.
    @Test func aLockedLivePhotoIsLeftOut() async throws {
        var burst = LibraryItem.live("item")
        burst.burst = "burst"
        bench.library.add(burst)
        var gates = Gates.open
        gates.burstQueueing = false
        let (_, maker, _) = try await bench.launchWithCopies(gates: gates)
        #expect(try await maker.offer(for: "item").exclusion == .locked)
    }

    /// 1080p is for a larger video. The video's own size is for one the app can see is not HEVC yet.
    @Test(arguments: [
        (1920, 1080, true, [CopyKind.videoOwnSize]), (1080, 1920, true, [.videoOwnSize]),
        (3840, 2160, true, [.video1080, .videoOwnSize]), (1920, 1440, true, [.video1080, .videoOwnSize]),
        (3840, 2160, false, [.video1080]), (1280, 720, false, []),
    ])
    func aVideoIsOfferedWhatCanSaveSpace(width: Int, height: Int, isOnDevice: Bool, kinds: [CopyKind]) async throws {
        var video = LibraryItem.video("video")
        (video.pixelWidth, video.pixelHeight) = (width, height)
        bench.library.add(video, content: .file)
        bench.library.setOnDevice(isOnDevice, "video")
        let (_, maker, _) = try await bench.launchWithCopies()
        let offer = try await maker.offer(for: "video")
        #expect(offer.kinds == kinds)
        #expect(offer.exclusion == (kinds.isEmpty ? .noSaving : nil))
        // Asking never downloads.
        #expect(bench.library["video"]?.isOnDevice == isOnDevice)
    }

    /// The app never looks into a file that is only in iCloud. So it does not say that a copy of it would save nothing,
    /// which it can only say of a video it has read.
    @Test(arguments: [true, false])
    func aVideoOnlyInICloudIsNotCalledOneThatSavesNothing(isOnDevice: Bool) async throws {
        var video = LibraryItem.video("video")
        (video.pixelWidth, video.pixelHeight) = (1280, 720)
        bench.library.add(video, content: .file)
        bench.library.setOnDevice(isOnDevice, "video")
        bench.exporter.set(MediaFacts(duration: 10, pixelWidth: 1280, pixelHeight: 720, isHEVC: true), for: "video")
        let (_, maker, _) = try await bench.launchWithCopies()
        let offer = try await maker.offer(for: "video")
        #expect(offer.exclusion == .noSaving)
        #expect(offer.isUnread == !isOnDevice)
    }

    /// A row asks about its video while it is on screen. When it scrolls away, that says nothing about the video.
    @Test func aQuestionThatIsCancelledBlamesNothingOnTheVideo() async throws {
        bench.library.add(.video("video"), content: .file)
        let (_, maker, _) = try await bench.launchWithCopies()
        let offer = try await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await maker.offer(for: "video")
        }.value
        #expect(offer.kinds == [.video1080, .videoOwnSize])
    }

    /// Its copy could not be compared with it, so there is no point in making one.
    @Test func aVideoThatCannotBeReadIsLeftOut() async throws {
        bench.exporter.onWrite { $0.unread = .failed("This is not a video.") }
        try await expectExclusion(of: .video("item"), .unreadable, asking: [.video1080, .videoOwnSize])
    }

    @Test func aVideoThatIsHEVCAlreadyIsNotEncodedAgainAtItsOwnSize() async throws {
        var video = LibraryItem.video("video")
        (video.pixelWidth, video.pixelHeight) = (1920, 1080)
        bench.library.add(video, content: .file)
        bench.exporter.set(MediaFacts(duration: 10, pixelWidth: 1920, pixelHeight: 1080, isHEVC: true), for: "video")
        let (_, maker, _) = try await bench.launchWithCopies()
        #expect(try await maker.offer(for: "video").exclusion == .noSaving)
        await #expect(throws: CopyRefusal.notOffered) { try await maker.make(.videoOwnSize, of: "video") }
    }

    /// The copy makes the edits permanent, so the user has to say so for this video.
    @Test func anEditedVideoNeedsAnOverride() async throws {
        bench.library.add(.video("video"), content: .file)
        bench.library.edit("video")
        let (queue, maker, journal) = try await bench.launchWithCopies()
        #expect(try await maker.offer(for: "video").needsOverride)
        await #expect(throws: CopyRefusal.needsOverride) { try await maker.make(.video1080, of: "video") }
        #expect(journal.records.isEmpty)
        #expect(queue.updates.value.locks == .open)
        #expect(try await maker.make(.video1080, of: "video", overriding: true).check == .passed)
        // The original is still edited, so queueing it as replaced takes an override of its own.
        await #expect(throws: DecisionRefusal.needsOverride([.edited])) {
            try await queue.deleteOriginal(replacedBy: "copy-1")
        }
        try await queue.deleteOriginal(replacedBy: "copy-1", overriding: .all)
    }

    /// There is no copy whose edits could become permanent, and none that could lose anything.
    @Test func anEditedVideoWithoutAnOfferAsksForNothing() async throws {
        var video = LibraryItem.video("video")
        (video.pixelWidth, video.pixelHeight, video.isEdited) = (1280, 720, true)
        bench.library.add(video, content: .file)
        bench.library.setOnDevice(false, "video")
        let (_, maker, _) = try await bench.launchWithCopies()
        let offer = try await maker.offer(for: "video")
        #expect(offer.kinds.isEmpty)
        #expect(!offer.needsOverride)
        #expect(offer.losses.isEmpty)
    }

    @Test func aLivePhotoSaysWhatItLoses() async throws {
        bench.library.add(.live("live"))
        let (_, maker, _) = try await bench.launchWithCopies()
        #expect(try await maker.offer(for: "live").losses == [.motionAndSound, .captionAndKeywords])
    }

    /// A job needs room for a file as large as its original, and leaves 200 MB.
    @Test(arguments: [(200_001_000, true), (200_000_999, false)] as [(Int64, Bool)])
    func aJobNeedsRoomOnTheDevice(free: Int64, isMade: Bool) async throws {
        let bench = EngineBench()
        bench.library.add(.video("video"), content: .file)
        bench.library.alter("video") { $0.item.files[0].byteCount = 1000 }
        var parts = bench.parts()
        parts.freeSpace = { free }
        let engine = try await bench.launch(parts)
        #expect(try await engine.copies.make(.video1080, of: "video").end == (isMade ? nil : .failed([.noSpace])))
        #expect(bench.library.entries.count == (isMade ? 2 : 1))
    }

    /// iOS reports no length for most videos. The estimate in the lists has to do then, and a job without the room for
    /// it ends before anything is downloaded.
    @Test(arguments: [true, false])
    func aJobOfUnknownSizeNeedsRoomForItsEstimate(hasRoom: Bool) async throws {
        let bench = EngineBench(), video = LibraryItem.video("video")
        bench.library.add(video, content: .file)
        bench.library.setOnDevice(false, "video")
        let needed = StartingValues.spareSpace + SizeProvider.size(of: video).bytes
        var parts = bench.parts()
        parts.freeSpace = { hasRoom ? needed : needed - 1 }
        let record = try await bench.launch(parts).copies.make(.video1080, of: "video")
        #expect(record.end == (hasRoom ? nil : .failed([.noSpace])))
        #expect(bench.library["video"]?.isOnDevice == hasRoom)
    }

    /// A copy is a video like any other. The new one names the copy, and the first original is no part of that pair.
    @Test func aCopyCanBeCopied() async throws {
        bench.library.add(.video("video"), content: .file)
        bench.library.holdNotices()
        let (queue, maker, _) = try await bench.launchWithCopies()
        _ = try await maker.make(.videoOwnSize, of: "video")
        #expect(try await maker.make(.video1080, of: "copy-1").check == .passed)
        #expect(bench.library["copy-2"]?.item.fileName == "looktwice-copy--looktwice-copy--video.MOV.mov.mov")
        let pairs = queue.updates.value.pairs
        #expect(pairs.originals(of: "copy-2") == ["copy-1"] && pairs.originals(of: "copy-1") == ["video"])
        // The second job was about the middle one only, so the first pair stands as it did.
        await queue.deliver(bench.library)
        try await queue.deleteOriginal(replacedBy: "copy-1")
        try await queue.keep("video")
        // The middle one is the other half of both.
        for id in ["video", "copy-2"] as [ItemID] { try await queue.delete(id, from: .videos) }
        #expect(try await queue.delete("copy-1", from: .videos).released == ["video", "copy-2"])
    }

    /// Running a job again takes the place of the one that came to nothing, and leaves alone a copy that was saved.
    @Test func aJobThatRunsAgainReplacesItsOldEntry() async throws {
        bench.library.add(.video("video"), content: .file)
        let (_, maker, journal) = try await bench.launchWithCopies()
        bench.exporter.onWrite { $0.error = .failed("No codec.") }
        for _ in 1...2 { #expect(try await maker.make(.video1080, of: "video").end == .failed([.exportFailed])) }
        #expect(journal.records.count == 1)
        bench.exporter.onWrite { $0.error = nil }
        for _ in 1...2 { #expect(try await maker.make(.video1080, of: "video").check == .passed) }
        #expect(journal.records.count == 2)
        #expect(bench.library.entries.count == 3)
    }

    private func expectExclusion(of item: LibraryItem, _ exclusion: CopyExclusion, asking kinds: [CopyKind]) async throws
    {
        bench.library.add(item)
        let (_, maker, journal) = try await bench.launchWithCopies()
        let offer = try await maker.offer(for: item.id)
        #expect(offer.exclusion == exclusion)
        #expect(offer.kinds.isEmpty)
        for kind in kinds {
            await #expect(throws: CopyRefusal.notOffered) { try await maker.make(kind, of: item.id, overriding: true) }
        }
        #expect(journal.records.isEmpty)
    }
}
