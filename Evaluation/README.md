# Evaluation

How alike two photos have to be before the app groups them is not in the code. A person finds it out here, with two sets
of labeled photos. The same sets settle whether the face band, the Only here line and the list of utility images are
switched on. A coding agent may change these tools. It does not shoot, label, measure, choose a number or open a gate.

| Set | What it is for |
| --- | --- |
| `tuning/` | Choosing the numbers. Look at it as often as you like. |
| `held-out/` | Judging the numbers you chose, once. It holds photos from other sessions. |

Each set is a folder with two files: `labels.csv`, which you write, and `measurement.json`, which a test device makes.
Every command below runs at the root of the repository.

## 1. Shoot

A session is one occasion, such as an afternoon in a park. Give each session to one set and never to both.

- Shoot the way people do whose library needs this app: a few tries at one picture, then the next one. The app compares
  only photos taken within a minute of each other.
- Take pictures that are close and still not alike. Turn to another subject in the same place, or let a scene change.
- Take groups of people in which everybody shows a face in every photo, and others in which somebody turns away.
- Take some receipts, notes and labels with the camera.
- Mark a few photos as favorites and edit a few, as in any library.
- Leave out bursts, RAW photos and screenshots. The app does not compare those.

How many it takes depends on what goes wrong. This is the least that the held-out set has to show:

| To judge | At least |
| --- | --- |
| A level | 59 groups if all are correct, 93 with one that is wrong, 300 with up to eight |
| Standard, as well | 100 photos that could go: all but one of each set, and no favorite or edited photo |
| The face band | Groups with the same faces in every photo, and groups in which their number differs |
| The Only here line | 20 photos in which the app finds more faces than in their keeper |
| The list of utility images | 29 photos that Vision takes for one if all of them are, 46 with one that is not |

A strict level finds fewer groups than you labeled, so bring at least twice as many sets of look-alikes.

## 2. Label

Label both sets before you judge anything. `labels.csv` has a line for each photo, and Numbers can export it:

```csv
file,session,scene,look-alikes,keeper,faces,utility
IMG_0101.HEIC,park,bench,bench 1,,2,
IMG_0102.HEIC,park,bench,bench 1,yes,3,
IMG_0103.HEIC,park,pond,,,0,
IMG_0104.HEIC,cafe,receipt,,,,yes
```

| Column | What goes in |
| --- | --- |
| `file` | The name of the original file, with its ending. Image Capture on a Mac shows it. |
| `session` | The occasion. |
| `scene` | What the photo shows. A level that puts two different scenes into one group fails. |
| `look-alikes` | One word for all versions of the same picture, of which you would keep one. Else empty. |
| `keeper` | `yes` for the one you would keep. |
| `faces` | How many faces you count. Empty says that nobody has counted, so write 0 for none. |
| `utility` | `yes` for a picture of something to remember and not to look at, such as a receipt. |

Go by what you see, and not by what you expect of the app. Then look for mistakes:

```sh
swift run --package-path Tests evaluate labels
```

## 3. Measure

Use a test device that is signed in to a test Apple Account and holds nothing but photos like these. Put both sets on it
and wait until the originals are there. No two photos may have the same file name. Turn off Auto-Lock. Then run this for
the tuning set, and again with `SET=held-out`:

```sh
SET=tuning
rm -rf .build/$SET .build/$SET.xcresult
cp Evaluation/$SET/labels.csv Tests/DeviceTests/
xcodebuild test -project LookTwice.xcodeproj -scheme 'LookTwice Device Tests' \
    -destination 'platform=iOS,name=THE NAME OF YOUR TEST DEVICE' -allowProvisioningUpdates \
    -only-testing:LookTwiceDeviceTests/MeasurePhotoSet -derivedDataPath .build/dd -resultBundlePath .build/$SET.xcresult
rm Tests/DeviceTests/labels.csv
xcrun xcresulttool export attachments --path .build/$SET.xcresult --output-path .build/$SET
```

Xcode signs with the team in `Config/Signing.local.xcconfig`, which `Config/Shared.xcconfig` explains. Allow full access
to Photos when the device asks. The test finds the photos by name, looks at each one the way the app does, and changes
nothing. `.build/tuning` then holds a list called `manifest.json` and one more file. Move that one to
`Evaluation/tuning/measurement.json`, and `evaluate labels` also says whether both files name the same photos.

Measure both sets again when `VisionAnalyzer.swift` or `PhotoKitImages.swift` has changed.

## 4. Tune

```sh
swift run --package-path Tests evaluate tune
```

This prints what each threshold would give on the tuning set, then the same for other limits on what is compared, then
how often each width of the face band finds the keeper you chose. It suggests nothing. The choice is yours:

- a threshold for each level you want to offer
- the least share of removable photos that Standard has to find, its usefulness floor. 60% is the value to start from.
- a width for the face band, if it helps

The limits are in `StartingValues.swift`. If others are worth it, change them there first and run this again, because a
threshold is right only for the limits it was chosen with.

## 5. Freeze

Put your numbers into `Evaluation/frozen.json`. Leave out a level you do not want, or the face band to do without it.

```json
{
    "levels": {"strict": …, "standard": …, "relaxed": …},
    "usefulnessFloor": …,
    "faceBandWidth": …
}
```

Commit it with both sets. The history then shows that the labels and the numbers were there before the result.

## 6. Judge

```sh
swift run --package-path Tests evaluate judge
```

This judges the frozen numbers on the held-out set. Where the set is too small for a result, it says what is missing.
The lines it prints in quotes go into the files of the gates as they are, together with your numbers. `Gates/README.md`
says how to open a gate.

A held-out set is good for one choice of numbers. Once you have seen what came out, any other choice is made to fit it.

- Keep the result, also when a level does not pass.
- The same numbers can be judged again, after a change to the code for example.
- For other numbers, move these sessions to the tuning set and measure it again. The next held-out set takes new ones.

## Once a gate is open

CI runs `evaluate check` on every commit. It judges each open level again on the held-out set, at the numbers in its
gate, and fails when one no longer passes or a file is missing. The gates also cover the held-out set, so a change to it
closes them until you have judged again.

## What may be in here

Labels, measurements and numbers. A measurement holds no picture and no place. It does say when each photo was taken and
on what kind of device. Your labels are public as well, so name no person and no address in them.

A photo may enter the repository only if the rights to it are clear and everybody who can be recognized in it has
agreed. Nothing here needs the photos themselves, so in any other case leave them out.
