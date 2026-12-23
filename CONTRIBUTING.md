# Contributing

Help is welcome. This app can delete photos, so some changes need more care than others. If you plan more than a small
fix, open an [issue](https://github.com/nurseybushc/look-twice/issues) first and say what you have in mind.

## If something goes wrong

**Photos are lost, or nearly were.** First look in Recently Deleted in the Photos app. Then open an issue right away,
also if you are not sure that this app was the cause. Say in the title that photos were lost. Write down what you did,
step by step, what you expected and what happened, with the version of the app, the device and the version of iOS.

**You have found a security problem.** Please do not describe it in an issue, because everybody can read those. Open
the Security tab of the repository on GitHub and choose Report a vulnerability. If it is not offered there, open an
issue that says only that you have found something, and wait for an answer.

**Anything else** belongs in an issue.

Issues are public. Never post photos, screenshots that show your photos, file names, or the names of people, places or
albums. If a screenshot helps, take it with the sample photos.

## Build and test

The [README](README.md#build-and-run) says how to run the app. Before you open a pull request, run this, with the name
of a simulator you have in the last command:

```sh
# Core, and its tests on the imitation of the library
(cd Tests && swift test)

# The gates, the rules a script can check, and the tests of these scripts
python3 Gates/gates.py check
python3 .github/rules/rules.py
python3 -m unittest discover -s .github/rules

# The app, and the tests inside it
xcodebuild test -project LookTwice.xcodeproj -scheme LookTwice -only-testing:LookTwiceTests \
    -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -derivedDataPath .build/dd \
    -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO
```

- `swift test` ends with "3 known issues". They are the [gaps in the rules](README.md#gaps-in-the-rules-themselves).
  Core Data prints a few errors on the way, from tests that hand the app a damaged file.
- The tests inside the app share one application and its main thread, so they run one after the other, here and in the
  CI. At once, one test can change what another looks at, such as whether the screen stays on.
- The UI tests are in the same scheme, and all of them take more than half an hour. Run the class that goes with your
  change, for example with `-only-testing:LookTwiceUITests/GroupTests`, and leave the others to the CI.

The CI runs the same tests and takes every warning for an error. Its job `reference` fails until `Reference/` exists,
so that failure has nothing to do with your change.

To work on a part that is switched off, open its gate for the sample photos. In a debug build the environment variable
`SAMPLE_GATES` does that, for example with `standard onlyHere utility raw burst copies`. It has no effect on a real
library.

### Where the tests are

| Folder in `Tests/` | What it tests | What runs it |
| --- | --- | --- |
| `ContractTests/` | Each rule of the two contracts, the fixed cases, and what goes wrong with a rule switched off | `swift test` |
| `CoreTests/`, `StoreTests/` | Each part of Core by itself, and what it keeps on disk | `swift test` |
| `PropertyTests/` | Both contracts on random sequences. The [driver](Tests/Driver/README.md) plays them, and it can play others for a checker outside. | `swift test` |
| `Evaluation/` | The program that measures the grouping on [labeled photos](Evaluation/README.md) | `swift test` |
| `AppTests/` | The app from the inside, on a library in memory | the scheme LookTwice |
| `UITests/` | The app from the outside, on the sample photos | the scheme LookTwice |
| `PhotosTests/`, `PhotosUITests/` | What reads a photo library and saves copies, a first launch, and a copy job that is ended midway | the scheme LookTwice Photos Tests |
| `DeviceTests/` | What only a device can show. A person goes through [its list](Tests/DeviceTests/README.md) before a gate opens. | the scheme LookTwice Device Tests |

`Bench/`, `UIShared/` and `PhotosShared/` hold what several of these need. `Fixtures/` makes the test photos.

### Tests on a photo library

The schemes LookTwice Photos Tests and LookTwice Device Tests work on the photo library of the simulator or device they
run on. Use them only where that library holds nothing but test photos. Never run them where your own photos are.

For the first of them, make a simulator that you use for nothing else, and start it. Fill it once, because a second time
adds everything again:

```sh
# With the identifier that `xcrun simctl list` shows
export IPHONE='platform=iOS Simulator,id=IDENTIFIER'
export TEST_RUNNER_FIXTURE_FOLDER="$PWD/.build/fixtures"
swift Tests/Fixtures/MakeFixtures.swift SampleLibrary .build/fixtures
python3 .github/rules/seed.py "${IPHONE##*id=}" .build/fixtures
```

Then build the tests and run those that go with your change. The first lines of `photos_tests.sh` say how it is called,
and the job `photos` in the [CI](.github/workflows/ci.yml) calls it for each of them:

```sh
xcodebuild build-for-testing -project LookTwice.xcodeproj -scheme 'LookTwice Photos Tests' \
    -destination "$IPHONE" -derivedDataPath .build/dd CODE_SIGNING_ALLOWED=NO
bash .github/rules/photos_tests.sh library full LookTwicePhotosTests
```

If `CopyKillTests` is among them, run it first, because it takes every smaller copy in the library for one of its own.
Before another run of it, delete the app and all smaller copies.

## What every change needs

- A test for what is new or was broken. Its name says what must hold.
- No test deleted, skipped or loosened to make a build pass. If you think that a test is wrong, leave it as it is and
  say why, with the steps that show it.
- The words of the project. [CLAUDE.md](CLAUDE.md#how-the-code-is-written) lists them, with the other habits of the
  code.
- No networking, and no code from others. See below.

## Changes to the safety core

The safety core is what decides about deletes and copies, and what has to be on disk before either happens:

- in `Core/Sources/LookTwiceCore/`: `DeleteQueue/`, `CopyMaker/`, `Engine/`, `Storage/` and `Model/`
- `Core/Sources/LookTwicePhotos/PhotoKitCopySaver.swift`
- `Core/Sources/PhotosDeleteAdapter/`

Read both contracts in [CLAUDE.md](CLAUDE.md#contracts) before you touch it. A change there needs more:

- Say in the pull request which rules it touches, and why they still hold.
- Add a test in `Tests/ContractTests/` that fails without your change.
- With the rule switched off, its tests still have to show what goes wrong. A rule that nobody would miss is a rule
  that nobody tests.
- Think of what can happen in between: a write that fails, access that is taken away, a change on another device, or
  the app being ended at any moment. A failed write is never ignored.
- A delete that would rest on another item in a new way needs three things before any code: a row in the table of the
  safety contract, a clause in the last look before a delete, and a fixed case for the tests. That is a decision about
  the contract, so it starts with an issue.

When you change code that an open gate covers, the gate counts as closed until a person has run its test again.

## What only the owner changes

- `Gates/`, because opening a gate says that somebody has run its test and signs for it
- `Reference/`, the independent model of both contracts, which is not written yet
- `.github/`, the CI and the rules it checks
- the wording of the two contracts and of the approved safety statements

A pull request that touches one of the three folders fails the check `protected`. That is on purpose. If something in
them should change, describe it in an issue.

The checks guard nothing by themselves. These settings on GitHub do, and only the owner can make them:

- A ruleset for `main`: changes come in by pull request only, nobody can force a push or delete the branch, and these
  checks have to pass: `rules`, `core`, the four that begin with `app`, `photos`, `device` and `protected`. `reference`
  joins them once `Reference/` is there. `protected` is always run as it is on `main`, so it starts to work with the
  first merge.
- Pages, from the branch `main` and the folder `/docs`. That is the support page the App Store asks for.
- Private vulnerability reporting, under Security.

## A release

Before the first one, read the texts in `App/Safety.xcstrings` that are not in `.github/rules/approved-statements.json`
yet, and add those you approve. Then, in App Store Connect:

- Turn off availability on Apple silicon Macs. Apple turns it on by default, and it stays off until the gate
  `mac-availability` is open.
- Give the address of [PRIVACY.md](PRIVACY.md) as the privacy policy, and answer the questions about privacy with Data
  Not Collected.
- For iPhone and for iPad, declare the accessibility features that passed in section 5 of the
  [device tests](Tests/DeviceTests/README.md), and no others. Sufficient Contrast is not among them, because iOS draws
  its own buttons and small gray words with less contrast than Apple asks for.

Once the first release is in the App Store, take out of `README.md`, `PRIVACY.md` and `docs/` that nothing has been
released.

Then, for every release:

1. Compare the reasons in `App/PrivacyInfo.xcprivacy` and `Widget/PrivacyInfo.xcprivacy` with the list that Apple has
   on that day.
2. Raise `CURRENT_PROJECT_VERSION` in `Config/Shared.xcconfig`, and `MARKETING_VERSION` with every new version.
3. When that is merged and every check has passed, tag the commit with both numbers, as in `v1.0-7`.
4. Take `LOOKTWICE_ID` out of `Config/Signing.local.xcconfig`, where it would win over the one in the tag. Then check
   out the tag and archive it. Nothing else goes to the App Store, so anybody can see what a build was made from.

## Code and photos from elsewhere

- No packages, no frameworks and no copied files. The app uses its own code and what comes with iOS.
- No code from projects under the GPL, or under a license that rules out commercial use. That goes for parts of it and
  for translations into Swift too. Their terms do not fit the MIT license.
- What you contribute is published under the [MIT license](LICENSE), like the rest of the code. Contribute only what
  is yours to give.
- A photo has to be your own or in the public domain. Everyone who can be recognized in it has to have agreed that it
  is published under this license. Remove the location from the file. [SampleLibrary](SampleLibrary/README.md) says
  how the sample photos are kept.

## Texts in the app

- The texts are in `App/Localizable.xcstrings`, and those of the widget in `Widget/Localizable.xcstrings`. Write a new
  one where the code uses it and build once in Xcode, which adds it to the catalog. A text with a number needs its forms
  for one and for several.
- What the final review says about the consequences of a delete is in `App/Safety.xcstrings`, with the lines about a
  kept photo that is gone. Before a release a person approves every text in it word for word. Those that are approved
  stand in `.github/rules/approved-statements.json`, and a pull request leaves them as they are.
- No other text says "freed", "recover" or "30 days", and a check looks for that. No text promises that a photo or
  space comes back, calls two photos identical, or claims that nothing would be lost.
- A new language needs somebody who speaks it fluently and has checked every safety statement in it. That person
  approves the pull request, and it names them. Open an issue before you start.
- The first one also needs two catalogs that English does without: `App/InfoPlist.xcstrings` for the line in the iOS
  question for access, `NSPhotoLibraryUsageDescription`, and `App/AppShortcuts.xcstrings` for the phrases in `Intents/`.

## With a coding agent

A coding agent wrote most of this project, and you may use one too. It has to keep the rules in
[CLAUDE.md](CLAUDE.md), and you answer for what it writes. Do not let it work with a real photo library.
