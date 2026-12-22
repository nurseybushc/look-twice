#if os(iOS)
import LookTwiceCore
import Photos
import UniformTypeIdentifiers

extension LibraryItem {
    /// Listing an item's files does not download them.
    init(_ asset: PHAsset) {
        self.init(
            id: ItemID(asset.localIdentifier), media: asset.mediaType == .video ? .video : .photo,
            traits: Traits(asset), capturedAt: asset.creationDate, modifiedAt: asset.modificationDate,
            contentChangedAt: asset.adjustmentTimestamp, pixelWidth: asset.pixelWidth, pixelHeight: asset.pixelHeight,
            duration: asset.duration, isFavorite: asset.isFavorite, isEdited: asset.hasAdjustments,
            burst: asset.burstIdentifier, isBurstPick: asset.burstSelectionTypes.contains(.userPick),
            files: PHAssetResource.assetResources(for: asset).map(LibraryFile.init))
    }
}

extension LibraryItem.Traits {
    init(_ asset: PHAsset) {
        let subtypes: [(PHAssetMediaSubtype, LibraryItem.Traits)] = [
            (.photoScreenshot, .screenshot), (.videoScreenRecording, .screenRecording), (.photoLive, .live),
            (.photoHDR, .hdr), (.photoDepthEffect, .depth), (.photoPanorama, .panorama), (.photoAnimation, .animated),
            (.videoHighFrameRate, .slowMotion), (.videoTimelapse, .timelapse), (.videoCinematic, .cinematic),
            (.spatialMedia, .spatial),
        ]
        self.init(subtypes.filter { asset.mediaSubtypes.contains($0.0) }.map(\.1))
        if asset.playbackVariation != .none { insert(.liveEffect) }
    }
}

extension LibraryFile {
    init(_ resource: PHAssetResource) {
        let type = if #available(iOS 26, *) { resource.contentType.identifier } else { resource.uniformTypeIdentifier }
        self.init(
            role: Role(resource.type), name: nil, type: type, isRAW: UTType(type)?.conforms(to: .rawImage) ?? false)
        if #available(iOS 27, *) {
            name = resource.filename
            byteCount = resource.dataSize.map(Int64.init)
        } else {
            name = resource.originalFilename
        }
    }
}

extension LibraryFile.Role {
    fileprivate init(_ type: PHAssetResourceType) {
        self =
            switch type {
            case .photo: .photo
            case .video: .video
            case .audio: .audio
            case .alternatePhoto: .alternatePhoto
            case .pairedVideo: .pairedVideo
            case .fullSizePhoto: .fullSizePhoto
            case .fullSizeVideo: .fullSizeVideo
            case .fullSizePairedVideo: .fullSizePairedVideo
            case .adjustmentData: .adjustmentData
            case .adjustmentBasePhoto: .adjustmentBasePhoto
            case .adjustmentBaseVideo: .adjustmentBaseVideo
            case .adjustmentBasePairedVideo: .adjustmentBasePairedVideo
            case .photoProxy: .photoProxy
            // Apple adds kinds of files with new versions of iOS.
            @unknown default: .other
            }
    }
}
#endif
