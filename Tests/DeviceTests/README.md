# Tests on a device

A person runs these before a gate opens, on an iPhone or iPad that is used for nothing else. The tests add copies to its
library, and some of them delete from it. They refuse a Mac, and any library with an item in it that is no fixture.

Go through the list once on each version of iOS the app supports. Commit first, because a gate names the commit.

## 1. Prepare the device

- [ ] Sign it in to an Apple Account made for tests, with an empty photo library.
- [ ] Turn iCloud Photos on. The second round of deletes needs it off.
- [ ] Put your team into `Config/Signing.local.xcconfig`, which git ignores: `DEVELOPMENT_TEAM = <your team ID>`.

## 2. Fill its library

Make the fixtures on your Mac:

```sh
swift Tests/Fixtures/MakeFixtures.swift SampleLibrary .build/fixtures
swift Tests/Fixtures/MakeFixtures.swift SampleLibrary .build/many 20000
```

Send the first folder to Photos on the device with AirDrop, all but the files of the two Live Photos, `fixture-ferry-1`
and `fixture-fireworks-1`: they would arrive as a photo and a video each. The second folder makes the library a large
one. Leave it until everything else is done, and then upload it at iCloud.com.

The rest no program can make. Each round of deletes takes one of a kind away, so have a few of everything.

| Kind | How to get it |
| --- | --- |
| Screenshot | Take it with the buttons of the device |
| Live Photo, portrait photo, HDR photo | Take it with the camera |
| Burst | Hold the shutter for ten photos. Make four, two for each round, and pick no favorites in them |
| Edited photo, edited video | Edit one of the others in Photos: a filter, and a video cut shorter |
| RAW photo | `fixture-raw.dng`, and ProRAW from an iPhone Pro |
| RAW and JPEG pair | Put both `fixture-summit` files into `DCIM/100TEST` on a memory card, and import them in Photos |
| HDR, 60 fps, slow-motion and Cinematic video | Record half a minute of each |
| Spatial video, video with spatial sound | The same, on an iPhone 16 or later |
| Only in iCloud | Turn on Optimize iPhone Storage, upload a video and a Live Photo at iCloud.com, and do not open them |

Photos you took have names such as `IMG_0012.HEIC`. The test `theLibraryHoldsFixturesAndNothingElse` lists every name it
does not know, twenty at a time. Look at each of these in Photos. If it is a fixture, add its name to the line below.

## 3. Run

```sh
export TEST_RUNNER_COMMIT=$(git rev-parse --short HEAD)
export TEST_RUNNER_FIXTURES='IMG_0012.HEIC, IMG_0013.MOV'
run() {
    xcodebuild test -project LookTwice.xcodeproj -scheme 'LookTwice Device Tests' \
        -destination "platform=iOS,name=NAME OF THE DEVICE" -allowProvisioningUpdates \
        -resultBundlePath ".build/device/$1.xcresult" "-only-testing:$2"
    xcrun xcresulttool export attachments --path ".build/device/$1.xcresult" --output-path ".build/device/$1"
    cat ".build/device/$1"/*.txt
}
```

The tests in `OnADevice` tell you on the screen what to do. Most tests leave a report in the words of a gate's file, and
the last line above prints them. Move the results away before you run the same tests again.

- [ ] **The first launch.** Delete the app before each of these but `review`, which goes on after `full`.
      - `run welcome LookTwicePhotosUITests/LibraryFlowTests`
      - `run limited LookTwicePhotosUITests/FirstLaunchTests/testLimitedAccess`
      - `run declined LookTwicePhotosUITests/FirstLaunchTests/testDeclinedAccess`
      - `run full LookTwicePhotosUITests/FirstLaunchTests/testFullAccess`
      - `run review LookTwicePhotosUITests/FirstLaunchTests/testFullAccessThenAFinalReview`
- [ ] **Kills of a copy job.** `run kills LookTwicePhotosUITests/CopyKillTests`. For another run, delete the app and the
      copies it made, and allow full access again.
- [ ] **Reading, sizes and copies.** `run library LookTwicePhotosTests`. The report on the kinds of items says which are
      missing. The one on the copies of each kind puts everything a copy has to keep beside the original's.
- [ ] **Changes made in Photos.** `run changes LookTwiceDeviceTests/OnADevice/Changes`

The next ones ask iOS for deletes. Open the gate for real deletes first, as `Gates/README.md` says.

- [ ] **What a delete removes**, once with iCloud Photos on and once with it off.
      `run deletes LookTwiceDeviceTests/OnADevice/Deletes`
- [ ] **What can come in between.** `run outcomes LookTwiceDeviceTests/OnADevice/Outcomes` and
      `run prompt LookTwicePhotosUITests/DeletePromptTests`
- [ ] **A large library.** Upload the second folder and wait until all of it is on the device.
      `run large LookTwiceDeviceTests/OnADevice/LargeLibrary`. The first of its two tests kills the app in the middle of
      a scan, and Xcode calls that a crash. The second has to pass. After it,
      `run long 'LookTwiceDeviceTests/OnADevice/Deletes/aLongList(of:)'` deletes 1,200 photos in two requests.

## 4. Look for yourself

After the deletes, with the reports beside you:

- [ ] What a report calls gone is gone from Photos, and nothing else is. No half of a pair and no video of a Live Photo
      is left.
- [ ] The rest of each burst is still on show, here and on another device with the same account.

To see copies on the app's own screens while their gate is closed, set `LOOK_TWICE_KILL_COPY_JOB` to `never` in the
scheme, and leave that change out of your commit.

- [ ] A copy looks and sounds like its original: upright, with its HDR, its edits and all of its sound. Spatial sound
      still plays as such, and Photos still offers Audio Mix for it.
- [ ] A 1080p copy of a square, a 4:3 and a cropped video comes out, or the app says why not.
- [ ] Go to the Home Screen, lock the device and turn on Low Power Mode during an export. The job waits and starts
      again, and is not listed as failed.
- [ ] Turn on airplane mode. A Live Photo and a video that are only in iCloud say that they cannot be loaded.
- [ ] No photo is marked as edited that you never edited. Try Portrait, Night mode and a photographic style.
- [ ] A hidden photo and one in a shared album never appear.
- [ ] With limited access, add a photo to the selection and take one out, with the app open and with it closed. The app
      follows. Then swap the whole selection while it is closed. It must not say that this is another library.

## 5. Where the results go

| Gate | Needs |
| --- | --- |
| `copy-jobs` | Kills, reading, sizes and copies, the edited original among the changes, and the looks at copies |
| `raw-ios-…` | `aRAWPhoto` and `aRAWAndJPEGPair` in both rounds, on that version |
| `burst-ios-…` | `somePhotosOfABurst` in both rounds, on that version, and the look at the rest of the burst |
| None | Everything else. When something fails, open an issue and stop: real deletes stay closed until it is settled |

RAW and burst photos stay locked in the app until their gates open. The test can delete them all the same, because it
runs an engine of its own with these two gates open. That engine is only in the test bundle, so no build that anybody
gets can do this.
