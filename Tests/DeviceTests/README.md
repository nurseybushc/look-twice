# Tests on a device

A person runs these before a gate opens, on an iPhone or iPad that is used for nothing else. The tests add copies to its
library, and some of them delete from it. Those refuse a Mac, and any library with an item in it that is no fixture. The
first launches change nothing. They run on any library, and keep pictures of what the app shows.

Go through the list on an iPhone, once on each version of iOS the app supports. On an iPad do the first launches, the
deletes and the look at access once more. Commit first, because a gate names the commit.

## 1. Prepare the device

- [ ] Sign it in to an Apple Account made for tests, with an empty photo library.
- [ ] Turn iCloud Photos on. The second round of deletes needs it off.
- [ ] Make `Config/Signing.local.xcconfig`, which git ignores, with your team and an identifier of your own. The
      [README](../../README.md#build-and-run) shows its two lines.

## 2. Fill its library

Make the fixtures on your Mac:

```sh
swift Tests/Fixtures/MakeFixtures.swift SampleLibrary .build/fixtures
swift Tests/Fixtures/MakeFixtures.swift SampleLibrary .build/many 50000
```

Send the first folder to Photos on the device with AirDrop, all but the files of the two Live Photos, `fixture-ferry-1`
and `fixture-fireworks-1`: they would arrive as a photo and a video each. The second folder makes the library a large
one, and takes almost 3 GB. Leave it until everything else is done, and then upload it at iCloud.com.

The rest no program can make. Each round of deletes takes one of a kind away, so have a few of everything.

| Kind | How to get it |
| --- | --- |
| Screenshot | Take it with the buttons of the device |
| Live Photo, portrait photo, HDR photo | Take it with the camera |
| Live Photo with depth | On an iPhone 15 or later, take one of a person or a pet while the *f* button shows. The report on copies says in the row “HDR photo, depth” whether it has any |
| Burst | Hold the shutter for ten photos. Make four, two for each round, and pick no favorites in them |
| Edited photo, edited video | Edit one of the others in Photos: a filter, and a video cut shorter |
| RAW photo | `fixture-raw.dng`, and ProRAW from an iPhone Pro |
| RAW and JPEG pair | Put both `fixture-summit` files into `DCIM/100TEST` on a memory card, and import them in Photos. If Photos does not offer them, import a pair from a camera that writes both |
| HDR, 60 fps, slow-motion and Cinematic video | Record half a minute of each |
| Spatial video, video with spatial sound | The same, on an iPhone 16 or later |
| Only in iCloud | Turn on Optimize iPhone Storage, upload a video and a Live Photo at iCloud.com, and do not open them |

Photos you took have names such as `IMG_0012.HEIC`. The test `theLibraryHoldsFixturesAndNothingElse` lists every name it
does not know, twenty at a time. Look at each of these in Photos. If it is a fixture, add its name to the line below.

## 3. Run

```sh
export TEST_RUNNER_FIXTURES='IMG_0012.HEIC, IMG_0013.MOV'
run() {
    export TEST_RUNNER_COMMIT=$(git rev-parse --short HEAD)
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

- [ ] With full, limited, declined and restricted access every screen opens, and none is blank. For restricted access
      delete the app. Then open Screen Time in Settings, go to Content & Privacy Restrictions, and set Photos to Don't
      Allow Changes.
- [ ] With declined access, Open the Settings app leads to the page of Look Twice. A simulator showed the first page of
      all. The directions next to the button are right for both.
- [ ] Turn on Low Power Mode while photos are being compared. Home and the end of Similar say what they wait for. Home
      does so on a full device too.
- [ ] In Xcode, under Devices and Simulators, set the device condition Thermal State to Serious, once while photos are
      being compared and once during an export. The app says what it waits for, and goes on when you end the condition.
- [ ] Turn VoiceOver on and open the app for the first time on a large library. You hear that it is reading, and nothing
      talks over you while it does.

On the screens, on an iPhone and on an iPad. The sample photos will do.

- [ ] Connect a keyboard. In a month hold K down, and then Delete. Each of them answers one photo and no more.
- [ ] Hold Command on an iPad. The keys are listed, and the Go menu leads to every place.
- [ ] In a group zoom in with Command and +. Option with an arrow shows what lies in that direction. Do it again with
      the scheme's language set to Right-to-Left Pseudolanguage.
- [ ] Zoom into a photo with two fingers and move it. Open Control Center in the middle of such a move, close it, and
      move the photo again. It goes on from where it was.
- [ ] Go through a month as fast as you can. The app takes no tap in the first 0.3 seconds of a photo, and not the same
      answer twice within 0.6 seconds. Note whether that gets in your way.
- [ ] With VoiceOver, Undo and Review again in a month lead to the photo that comes up.
- [ ] With Full Keyboard Access, and again with Switch Control, you are still on Delete or Keep after an answer.
- [ ] With VoiceOver, Voice Control and Switch Control, a picture that is zoomed in can be moved to each of its edges.
      Swiping up with three fingers shows what is further down.
- [ ] With Voice Control, say “Tap first picture delete” while two photos are compared. That one is queued.
- [ ] Tap a card or a photo twice as fast as you can. One screen opens, and one Back leads out of it.
- [ ] With VoiceOver, the first Read on in a final review leads to the heading, and the statements come after it.
- [ ] Turn a large iPhone on its side. Make the window of an iPad narrow, and wide again. The same screen stays open.
- [ ] On an iPad open a group in Similar and an item in the queue. Go from one to the other in the sidebar, and with
      Command and a number. What was open in each comes up at once, and nothing flashes.
- [ ] With the largest text, a final review can be read to its end, and Confirm can be reached.
- [ ] Do this once on iOS 18, where bars, buttons and the cards of Similar look different. With Increase Contrast, each
      button there is filled or has an outline.

After the deletes, with the reports beside you:

- [ ] What a report calls gone is gone from Photos, and nothing else is. No half of a pair and no video of a Live Photo
      is left.
- [ ] The rest of each burst is still on show, here and on another device with the same account.

To see copies on the app's own screens while their gate is closed, set two variables in the scheme:
`LOOK_TWICE_COPY_JOBS` to `whole`, and `FIXTURES` to the names from section 3. Leave that change out of your commit.

- [ ] A copy looks and sounds like its original: upright, with its HDR, its edits and all of its sound. Spatial sound
      still plays as such, and Photos still offers Audio Mix for it.
- [ ] A 1080p copy of a square, a 4:3 and a cropped video comes out, or the app says why not.
- [ ] Go to the Home Screen, lock the device and turn on Low Power Mode during an export. The job waits and starts
      again, and is not listed as failed.
- [ ] On an iPad with a keyboard, press Command and the period key during an export. The job ends as it does with
      Cancel. iOS may take that key for Escape.
- [ ] Beside its copy, a Live Photo plays with its motion and its sound, also one that is only in iCloud.
- [ ] On a slow network, make a still of a Live Photo that is only in iCloud. A bar shows the download, and Cancel ends
      the job at once.
- [ ] Make copies of a Live Photo and a video that are only in iCloud. The app says that it downloads each before it
      says that it writes the copy, and both copies pass. For two that are on the device it never speaks of a download.
- [ ] For a small video that is only in iCloud, the app says that it can't see whether a copy would be smaller. Open the
      video in Photos, as the line asks, and come back to the sheet. The app now offers a copy, or says that one would
      save little or nothing.
- [ ] Set Auto-Lock to 30 seconds and make a copy of a long video. The screen stays on until the file is written, also
      while you look at the sample photos, and goes off after that.
- [ ] Turn on airplane mode. A Live Photo and a video that are only in iCloud say that they cannot be loaded, and you
      can still queue the original. A copy of either ends with the line that its original could not be downloaded.
- [ ] Fill the device. A copy ends with the line that there was not enough space.
- [ ] Add a caption and a keyword to a video in Photos, and note whether its copy has them.
- [ ] Put a new copy into an album while the app still checks it. It is not listed as failed.
- [ ] Hide a new copy in Photos while the app still checks it. The app says that the copy could not be checked. Show it
      again. It is listed once, and Check again passes.
- [ ] After a scan, no photo that is only in iCloud is counted as one that could not be read.
- [ ] No photo is marked as edited that you never edited. Try Portrait, Night mode and a photographic style.
- [ ] A hidden photo and one in a shared album never appear.
- [ ] With limited access, add a photo to the selection and take one out, with the app open and with it closed. The app
      follows. Then swap the whole selection while it is closed. It must not say that this is another library.

## 5. The common tasks

Do each of these with each of the settings, on an iPhone and on an iPad. The sample photos will do. To switch every part
on for them, put `SAMPLE_GATES` into the scheme, with the words it has in `Tests/UITests/AppTestCase.swift`. With
VoiceOver turn on Screen Curtain, and with Voice Control keep your hands off the device.

| Task | VoiceOver | Voice Control | Text at 200% or more | Reduce Motion | Dark | Differentiate Without Color |
| --- | :---: | :---: | :---: | :---: | :---: | :---: |
| Choose an access level | | | | | | |
| Review a group and change its keeper | | | | | | |
| Compare two photos | | | | | | |
| Queue an item from a list | | | | | | |
| Make a smaller copy and compare it | | | | | | |
| Go through a month | | | | | | |
| Confirm a batch | | | | | | |
| Read the result | | | | | | |

## 6. On a Mac

The tests refuse a Mac, because the library on it is as a rule somebody's own. So all of this is done by hand, in a user
account made for it and never in your own.

- [ ] Make a new user on an Apple silicon Mac and sign it in to the account for tests. Open Photos once and make sure
      that its library holds nothing but fixtures.
- [ ] As that user, run the scheme LookTwice in Xcode on My Mac (Designed for iPad).
- [ ] Start with each answer to the question for access. `tccutil reset Photos` with the identifier from
      `Config/Signing.local.xcconfig` makes the Mac ask again. Every screen opens each time.
- [ ] Do the common tasks with the keyboard alone, and again with the pointer alone. `App/Parts/Keys.swift` lists the
      keys.
- [ ] Make the window as narrow as it gets, and as wide. A narrow one has the tabs of an iPhone, a wide one the sidebar
      of an iPad, and nothing is cut off.
- [ ] Delete one of each kind, once with iCloud Photos on and once with it off: a screenshot, a Live Photo, an edited
      photo, a RAW photo, a RAW and JPEG pair, and some photos of a burst. RAW and burst photos can be queued once the
      gates for them are open. Each delete removes what its badge says and nothing else.
- [ ] Once the gate for copies is open, make one of a video and one of a Live Photo, and look at both as in section 4.

## 7. Where the results go

| Gate | Needs |
| --- | --- |
| `copy-jobs` | Kills, reading, sizes and copies, the edited original among the changes, and the looks at copies, on every version of iOS the app supports |
| `raw-ios-…` | `aRAWPhoto` and `aRAWAndJPEGPair` in both rounds, on that version |
| `burst-ios-…` | `somePhotosOfABurst` in both rounds, on that version, and the look at the rest of the burst |
| `mac-availability` | All of section 6 |
| None | Everything else. When something fails, open an issue and stop: real deletes stay closed until it is settled |

Before `copy-jobs` opens, settle three things with the report on the copies:

- A version of iOS that does not report the file name of a copy keeps the gate closed, because it is one gate for all
  versions.
- A kind of video that loses a sound track or a channel is left out from then on, with a case of its own in
  `CopyOffer.swift`. Camera details that get lost become a loss the app names beforehand.
- The three tolerances in `StartingValues.swift` fit the numbers in the report, or a person changes them.

RAW and burst photos stay locked in the app until their gates open. The test can delete them all the same, because it
runs an engine of its own with these two gates open. That engine is only in the test bundle, so no build that anybody
gets can do this.
