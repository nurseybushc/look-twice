#if os(iOS)
import LookTwiceCore
import Photos

extension PhotosAccess {
    /// The access the user has given. Reading it never asks.
    public static var current: PhotosAccess { PhotosAccess(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }

    /// Asks for access to read the library and to change it. iOS shows its prompt only once, so the app
    /// calls this when the user has chosen to continue.
    public static func request() async -> PhotosAccess {
        PhotosAccess(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    private init(_ status: PHAuthorizationStatus) {
        self =
            switch status {
            case .notDetermined: .notAsked
            case .restricted: .restricted
            case .limited: .limited
            case .authorized: .full
            case .denied: .declined
            // A level this version does not know is no access.
            @unknown default: .declined
            }
    }
}
#endif
