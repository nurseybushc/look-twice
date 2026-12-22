# Privacy policy

Look Twice works on your device. It collects nothing about you and sends nothing to anyone.

This page says what the app reads, what it stores and for how long, and when iOS uses the network for it. The app has
not been released yet, and some parts described here are still switched off. The [README](README.md#where-it-stands)
says which ones. All of it can be checked in the source code. The [last section](#where-to-check-this) says where.

## What leaves your device

The app sends nothing. It has no server, no accounts, no ads, no purchases, no analytics and no tracking. There is no
code in it that opens a connection, and a check on every change to the code looks for that.

iOS uses the network for your photos in three cases:

- **You tap Full quality or Play.** If the original is in your iCloud Photos and not on this device, iOS downloads it.
- **You make a smaller copy.** If the original is not on this device, iOS downloads it for that.
- **You use iCloud Photos.** Then a copy that the app saved, and a delete that you confirmed, reach iCloud and your
  other devices like every other change to your library.

For everything else the app takes what is on the device. It downloads nothing to compare photos, to find out sizes or
to check a copy.

The links to this page and to the source code open in your browser. They lead to GitHub, which has a privacy policy of
its own.

## What the app reads

It reads nothing until you allow it. iOS asks you for that after you have tapped Continue, and not before. You can
allow your whole library or only some photos.

Then the app reads the list of your photos and videos: their kind, dates, sizes, lengths and file names, and marks
such as favorite, edited or part of a burst. It shows them to you. It compares photos that were taken at nearly the
same time.

To compare them it uses Vision, which is part of iOS and works on the device. Vision gets a preview of at most 512
pixels on the long edge. It says how alike two photos are, how good a photo and the faces in it look, and whether it
seems to be a receipt, a sign or the like. It finds faces and does not recognize them, so the app cannot tell who is
in a photo.

When you make a smaller copy, the app also reads the place of the original and the names of its albums, because the
copy gets both. It stores neither.

If you use an iCloud Shared Photo Library, its photos are among those the app sees. iOS does not say which ones they
are. The app never reads hidden photos or shared albums.

To pick a good moment for its work, the app also looks at how much space is free, how warm the device is and whether
Low Power Mode is on. It stores none of that.

## What the app stores

The app keeps its records in one folder on your device. There are no photos in it, no previews, no places and no names
of albums. Outside of that folder it stores only two things: that you have seen the welcome screen, and three numbers
for the widget.

| What | How long |
| --- | --- |
| For each photo and video: the identifier that Photos gave it, its kind, its dates, its size in pixels and in bytes, its length, its marks, how many faces were found in it, and whether it seems to be a receipt or the like. A file name only if this app made the item as a smaller copy. | As long as the app can see the item |
| How alike two photos are, as a number, and the groups that follow from it, with the photo the app suggests to keep and why | As long as the app can see the photos |
| What you decided: what is in the delete queue, which photo of a group you keep, and what you have already been through | Until you change it, or the item is gone |
| Your settings, such as whether you use a Shared Library, and how far the app has followed the changes in Photos | Until they change, or the app loses access to your photos |
| For each smaller copy you asked for: its original, when it was made, its file name, its length, a checksum, and how its checks came out | As long as the app can see the items |
| For a delete request that Photos has not answered: the identifiers of its items, and of the photos and copies tied to them | Until Photos answers, or else until you next start the app |
| For each earlier delete request: when it was, how it ended, and how many items it was about | Until you delete the app |
| After a delete: the identifiers of the photos and copies you kept instead, so that the app can tell you if one goes missing | 30 days |
| Messages from the app that you have not seen yet | Until you have seen them |

The app does nothing while it is closed. So what is due to go goes when you next open it.

## When you take access away

The app looks at its access whenever you open it or come back to it, and whenever Photos reports a change.

- **You allow fewer photos than before.** The app erases what it had stored about those it can no longer see. An
  erased record can stay readable inside the database file until something is written over it.
- **You take away access altogether.** The app deletes the whole database, with the delete queue and your settings in
  it, and its records of smaller copies. What stays: when earlier delete requests were, how they ended and how many
  items they were about, messages you have not seen yet, and that you have seen the welcome screen.
- **The app finds a different library than before.** It deletes everything it had stored about the old one, the
  numbers of earlier requests too.

If something cannot be erased, the app tries again the next time. If you never open the app again after taking access
away, it has no chance to erase anything. Its records then stay on the device until you delete the app.

## The widget and Shortcuts

They get three numbers from the app: how many items are in the delete queue, how many months are left to go through,
and how many photos were not compared. They get no photo, no name and no date. The numbers are cleared when the app
loses access to your photos.

## Smaller copies

A smaller copy is a new item in your library, and it is yours. It stays there when you delete the app.

It gets the date, the place, the favorite mark and the albums of its original. Its file name holds the file name of
the original, as in `looktwice-copy--IMG_0042.MOV.mov`. If you give the file to someone, they can read that name.

While the app makes a copy, it keeps the file in a temporary folder. It deletes the file when it is done. If it was
interrupted, it deletes the file when you next start the app.

## Backups

The app marks the folder with its records so that iOS leaves it out of backups of your device. The two things outside
of that folder can end up in a backup.

## Deleting the app

When you delete the app from an iPhone or iPad, iOS deletes its records with it.

The sample photos come with the app and have nothing to do with your library. What you do with them is not kept. It is
gone when the app quits.

## What Apple may pass on

iOS has a setting called Share With App Developers, under Privacy & Security and then Analytics & Improvements. If you
have turned it on, Apple can pass on crash reports and usage figures to the developers of your apps, and that would
include this one. The app adds nothing to it. [Apple describes its analytics settings
here](https://support.apple.com/108971).

## Questions and changes

Ask in an [issue on GitHub](https://github.com/nurseybushc/look-twice/issues). Issues are public, so please leave out
photos, file names and the names of people.

If this policy changes, [its history](https://github.com/nurseybushc/look-twice/commits/main/PRIVACY.md) shows when
and how.

## Where to check this

| Statement | File |
| --- | --- |
| No code opens a connection | [rules.py](.github/rules/rules.py), the rule `networking`, and Apple's privacy manifests for [the app](App/PrivacyInfo.xcprivacy) and [the widget](Widget/PrivacyInfo.xcprivacy) |
| What may make iOS download an original | [PhotoKitImages.swift](Core/Sources/LookTwicePhotos/PhotoKitImages.swift) and [MediaExporter.swift](Core/Sources/LookTwicePhotos/MediaExporter.swift) allow it, [Viewer.swift](App/Parts/Viewer.swift) holds the buttons, and [PhotoKitFiles.swift](Core/Sources/LookTwicePhotos/PhotoKitFiles.swift) does without |
| What the app can see | [InView.swift](Core/Sources/LookTwicePhotos/InView.swift) and [LibraryItem+Photos.swift](Core/Sources/LookTwicePhotos/LibraryItem+Photos.swift) |
| What Vision is asked | [VisionAnalyzer.swift](Core/Sources/LookTwicePhotos/VisionAnalyzer.swift) |
| What is stored about an item | [AssetRow.swift](Core/Sources/LookTwiceCore/Index/AssetRow.swift) |
| What else is stored | [Store.swift](Core/Sources/LookTwiceCore/Storage/Store.swift), [Batches.swift](Core/Sources/LookTwiceCore/Model/Batches.swift) and [Copies.swift](Core/Sources/LookTwiceCore/Model/Copies.swift) |
| What is erased, and when | [ReviewEngine.swift](Core/Sources/LookTwiceCore/Engine/ReviewEngine.swift), and the tests [StoredSessionTests.swift](Tests/StoreTests/StoredSessionTests.swift) and [StoreFileTests.swift](Tests/StoreTests/StoreFileTests.swift) |
| What the widget and Shortcuts are told | [SharedCounts.swift](Core/Sources/LookTwiceCore/Review/SharedCounts.swift) |
| What a copy job writes | [PhotoKitCopySaver.swift](Core/Sources/LookTwicePhotos/PhotoKitCopySaver.swift) and [CopyName.swift](Core/Sources/LookTwiceCore/CopyMaker/CopyName.swift) |
| Which folder it is, and that it stays out of backups | [DataFolder.swift](Core/Sources/LookTwiceCore/Storage/DataFolder.swift) |
