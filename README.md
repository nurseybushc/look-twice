# Look Twice

Look Twice helps you clear out the photo library of an iPhone or iPad. It lists the items that take the most space,
shows photos that look alike side by side, and takes you through your library month by month. It can make smaller
copies of videos and Live Photos. It deletes only what you have looked at and confirmed.

It is for people with a full library who would rather keep a photo too many than lose one they wanted.

Everything happens on the device. The app has no accounts, and no code in it opens a connection. It needs iOS 18 or
later.

**The project is new. Nothing has been released, and the app is not in the App Store. Several parts are still switched
off, above all deleting from your own library.**

| One month, item by item | The final review |
| :---: | :---: |
| <img src="docs/month.jpg" width="280" alt="A photo from July 2026 with its date and size, and the buttons Delete, Keep and Undo."> | <img src="docs/review.jpg" width="280" alt="Three items with their size, and what deleting them means. Confirm stays gray until the text has been read to its end."> |

The photos in both pictures are the samples that come with the app. They are drawn, not taken.

## Where it stands

You can build the app and try it out. No test on a real device is on record yet.

Whatever could harm a library or give bad advice is switched off until a test has shown that it works. Each of these
switches is called a gate. Only a person can open one, after running its test and signing for the result. Today every
gate is closed. [Gates/README.md](Gates/README.md) lists them and says what each one waits for.

This is what an app built from this repository does today:

| Part | In your own library |
| --- | --- |
| Lists of the largest videos, screen recordings, screenshots and Live Photos | On |
| Going through a month, with Keep, Delete and Undo | On |
| What takes space, by kind | On |
| The delete queue and the final review | On, up to Confirm. Then the app says that nothing was sent. |
| Deleting | Off. The build has no code that could delete a photo. |
| Groups of similar photos, with a suggestion which one to keep | Off. Only bursts are listed. |
| Smaller copies of videos, and stills of Live Photos | Off |
| Putting RAW photos and burst photos into the delete queue | Off |
| A list of receipts, signs and the like | Off |
| Apple silicon Macs | Not offered. The iPad app could run there, but nobody has tested it. |

So for now the app reads your library and changes nothing in it. To try a delete, use the sample photos. They exist
only inside the app.

### What is left to do

The work goes in eleven steps, M0 to M10. [CLAUDE.md](CLAUDE.md#who-verifies-each-milestone) says who checks each of
them. The code for M0 to M9 is here, and the CI tests what a simulator can show of it. The rest takes a person:

| Step | What a person has to do |
| --- | --- |
| M0, the project | Protect the branch `main` and turn on the support pages, as [CONTRIBUTING.md](CONTRIBUTING.md#what-only-the-owner-changes) says. Put real photos in the place of the drawn samples. |
| M1, the two contracts | Have `Reference/` written, an independent model of the rules below to compare the app with. Until it is there, the job `reference` of the CI fails on purpose. Read [Run.swift](Tests/Driver/DriverKit/Run.swift) once, to confirm that the test driver calls what the screens call. |
| M2, deleting | Open the gate for real deletes and run its tests on a device |
| M3, similar photos | Shoot, label and measure two sets of photos, choose the limits and judge them. [Evaluation/README.md](Evaluation/README.md) goes through it. |
| M4, months and access | Look at the app with limited access on a device |
| M5, RAW photos and bursts | Run the delete tests for both kinds on every version of iOS, with iCloud Photos on and off |
| M6, smaller copies | Run the tests that end the app in the middle of a copy, and look at copies of every kind, on a device |
| M7, iPad, Mac and widget | Run the access and delete tests on an iPad, and all of them by hand on a Mac |
| M8, languages | Choose the languages. For now there is English. Somebody fluent has to check each safety statement. |
| M9, the last checks | Do the common tasks with VoiceOver, with Voice Control, in large text and with less motion, and scan 50,000 photos on a device |
| M10, the release | Settle the name and the icon, and take the app through App Store Connect, TestFlight and the review. [CONTRIBUTING.md](CONTRIBUTING.md#a-release) says what comes before the first one. Two things can’t change after that: the identifier in `Config/Shared.xcconfig`, from the first upload on, and the marker `looktwice-copy` in the file names of copies, from the first release on. |

[Tests/DeviceTests/README.md](Tests/DeviceTests/README.md) lists every step on a device.

## The rules it keeps

Two contracts bind the code, one for deleting and one for copying. [CLAUDE.md](CLAUDE.md) holds both in full. Here are
their fourteen rules in short. Each one links to its tests. They also switch the rule off, and show what goes wrong
without it.

The tests run on an imitation of the photo library. They show that the app keeps its rules, and not how iOS behaves.
That is what the tests on a device are for.

### Deleting

1. Only a list you have just seen and confirmed goes to Photos, exactly as you saw it.
   ([S1ConfirmedList](Tests/ContractTests/S1ConfirmedList.swift))
2. Right before that, the app looks again at every item on the list and at every photo or copy that you keep instead,
   and a single change means that nothing is sent. ([S2Recheck](Tests/ContractTests/S2Recheck.swift))
3. A list can be sent once, whatever comes of it. ([S3UsedOnce](Tests/ContractTests/S3UsedOnce.swift))
4. When you keep one photo of a group and queue the others, they go only while the one you keep is still there, not
   edited and not queued itself, and no batch takes a whole group.
   ([S4KeeperStays](Tests/ContractTests/S4KeeperStays.swift))
5. A locked item is never sent, and a protected one, such as a favorite or an edited photo, goes only if you said yes
   to that very item after it became protected.
   ([S5LocksAndProtections](Tests/ContractTests/S5LocksAndProtections.swift))
6. As long as it is not known what came of one request, no other is sent.
   ([S6OneAttempt](Tests/ContractTests/S6OneAttempt.swift))
7. When a smaller copy is to replace its original, the original goes only while that copy is there and intact, and the
   two never go in the same batch. ([S7CopyStays](Tests/ContractTests/S7CopyStays.swift))

### Copying

1. Making a copy adds one item to your library and deletes, replaces or edits nothing.
   ([C1OnlyAdds](Tests/ContractTests/C1OnlyAdds.swift))
2. The app writes down which item it is about to add before Photos saves it, and if it cannot, nothing is saved.
   ([C2JournaledFirst](Tests/ContractTests/C2JournaledFirst.swift))
3. The app never removes a copy it has saved, not even one that failed its check, so what becomes of it is up to you.
   ([C3NothingRemoved](Tests/ContractTests/C3NothingRemoved.swift))
4. A copy counts as a replacement only after its file passed one check before saving and the saved item passed
   another, and no longer once the copy or its original changes.
   ([C4BothChecks](Tests/ContractTests/C4BothChecks.swift))
5. A copy and its original are never both marked for deletion. ([C5NeverBoth](Tests/ContractTests/C5NeverBoth.swift))
6. Copies are made one at a time, while the app is open, and only with access to your whole library.
   ([C6OneJobFullAccess](Tests/ContractTests/C6OneJobFullAccess.swift))
7. The file name of a copy names its original, so the app still knows the two as a pair after losing its own records.
   ([C7NamesItsOriginal](Tests/ContractTests/C7NamesItsOriginal.swift))

## What it cannot prevent

The app goes by what Photos shows on this device, at one moment, and it keeps nothing about a photo it can’t see. That
leaves three gaps open:

1. **While iOS is asking.** After Confirm, iOS asks you once more. By then the app has taken its last look. If the
   photo you are keeping is deleted in Photos while that question is open, the others still go.
2. **On another device.** A photo that was deleted on another device, or by someone you share a library with, still
   looks present here until iCloud has synced. Two devices can also suggest different photos to keep from the same
   group. If you clean up on both before they have synced, you can lose a photo and the one you kept in its place.
3. **A pair that is no longer recognized.** The app writes down which copy belongs to which original. It forgets that
   when it loses its records, and also when it can’t see one of the two for a while, because you hid it or took back
   the app’s access. From then on it matches them by file name and date. If the two dates differ by then, because
   somebody changed one in Photos, it takes the two for strangers, and both can go in one batch.

After the first two, the app can at least tell you. For 30 days after a batch it checks whether the photos and copies
that the batch relied on are still there, and says so once if one is missing. It reports the loss and cannot undo it.

### Gaps in the rules themselves

[ContractGaps](Tests/ContractTests/ContractGaps.swift) records three more sequences. In each of them the app keeps
every rule as it is written, and you still end up with less than you decided. To close them, the rules would have to
say more. That is for a person to decide, so the tests list them as known issues:

1. You queue a video by itself, and later decide that its smaller copy is to replace it. The first choice stands, so
   the delete does not depend on the copy. If the copy goes missing before the delete, the video still goes. The
   compare screen says that the two are not tied together, and how to tie them.
2. You make a copy of a copy, which the app offers only while it can’t see the first original. Then the one in the
   middle is deleted. The app takes the original and the last copy for strangers, so both can go in one batch.
3. You cut the app's access to your photos while iOS is asking about a delete. The app closes that request, but the
   question can stay on the screen. If you then decide the other way round and answer Delete both times, both photos
   are gone.

## What it does not do

- It queues and deletes nothing by itself. It only suggests.
- It cannot bring back a deleted photo, look into Recently Deleted or empty it.
- It does not look for exact duplicates. Photos has an album for those.
- It compares only photos taken at nearly the same time, and no videos.
- It leaves out hidden photos and shared albums.
- It does no work in the background.
- It has no accounts, ads, purchases or analytics. [PRIVACY.md](PRIVACY.md) says what it reads and what it stores.

## Build and run

You need a Mac with Xcode 27.

1. Get the code: `git clone https://github.com/nurseybushc/look-twice.git`
2. Open `LookTwice.xcodeproj`. Choose the scheme LookTwice and an iPhone or iPad simulator, and run it.
3. Tap "Try with sample photos". The samples need no access to a photo library.

To run the app on a device of your own, make the file `Config/Signing.local.xcconfig`, which git ignores, with this
line:

```
DEVELOPMENT_TEAM = <your team ID>
```

Also change `LOOKTWICE_ID` in `Config/Shared.xcconfig`, because an identifier belongs to one team. On a device of your
own the app works with your real library as soon as you allow it. The same goes for your Mac, which Xcode offers as a
destination too.

These commands build and test from the command line:

```sh
# Core, and its tests on the imitation of the library
(cd Core && swift build)
(cd Tests && swift test)

# The gates, the rules a script can check, and the tests of that script
python3 Gates/gates.py check
python3 .github/rules/rules.py
python3 -m unittest discover -s .github/rules

# The app, the widget and the tests that run inside the app
xcodebuild build-for-testing -project LookTwice.xcodeproj -scheme LookTwice \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/dd CODE_SIGNING_ALLOWED=NO
```

## Where things are

| Folder | Holds |
| --- | --- |
| `App/` | The screens and their texts |
| `Core/Sources/LookTwiceCore/` | Everything that decides. The two contracts live in `DeleteQueue/` and `CopyMaker/`. Nothing here touches Photos itself. |
| `Core/Sources/LookTwicePhotos/` | What reads the photo library, and what saves a copy |
| `Core/Sources/PhotosDeleteAdapter/` | The only code that asks Photos to delete. The app leaves it out while its gate is closed. |
| `Core/Sources/LookTwiceFake/` | The library in memory behind the sample photos and the tests |
| `Core/Sources/LookTwiceStore/` | The database |
| `Widget/`, `Intents/` | The widget and the Shortcuts. Neither can queue, copy or delete anything. |
| `SampleLibrary/` | The sample photos and films |
| `Tests/` | The tests. Those of the two contracts are in `ContractTests/`. [Tests/Driver](Tests/Driver/README.md) plays scripts on the app's core, so that a checker can compare it with a model of the rules. |
| `Evaluation/` | How well the grouping does on labeled photos. [Its README](Evaluation/README.md) says how it is measured. |
| `Gates/` | The gates, and the script that judges them |
| `Config/` | Build settings |
| `.github/` | The CI, and the rules it checks |
| `docs/` | The pages for users, such as [Support](docs/support.md) |

[CONTRIBUTING.md](CONTRIBUTING.md) says what a change needs, and how to report a problem that could cost somebody
photos.

## How it was made

A coding agent wrote most of this, the code as well as the tests and these documents. [CLAUDE.md](CLAUDE.md) holds the
rules it works under. It may not open a gate, loosen a test to make it pass or touch a real photo library, and what it
writes reaches the main branch only through a person. Take that into account when you decide whether to trust this app
with your photos.

## License

The source code is under the [MIT license](LICENSE). The name, the icon, screenshots and store texts are not.
[BRANDING.md](BRANDING.md) says what that means for a fork.
