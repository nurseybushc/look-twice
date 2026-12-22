# Name and icon

The source code of Look Twice is under the [MIT license](LICENSE). You may use it, change it, publish it and sell it,
as long as the license stays with it. That includes the sample photos in [SampleLibrary](SampleLibrary/README.md).

The license does not cover:

- the name Look Twice
- the app icon
- screenshots of the app, such as the two in `docs/`
- texts and pictures made for an app store

The reason is simple. This app can delete photos. Whoever installs an app called Look Twice should know who answers
for it, and that it is the one described here.

## Fine without asking

- Saying that your app is based on Look Twice, or uses code from it.
- Writing about Look Twice, also with your own screenshots of it.
- Building the app for yourself, name and icon included.
- Keeping a copy of the repository on GitHub to prepare a change for this project.

## What a fork has to change

If you give a version of your own to other people, it needs a name and an icon of its own, which nobody would take for
these. Also change:

| What | Where |
| --- | --- |
| The name under the icon | `CFBundleDisplayName` in `Config/App-Info.plist` and `Config/Widget-Info.plist` |
| The name in the app | Search `App/`, `Widget/` and `Intents/` for "Look Twice". It is in the string catalog and in several screens. |
| The icon | `App/Assets.xcassets/AppIcon.appiconset/` |
| The identifier | `LOOKTWICE_ID` in `Config/Shared.xcconfig`. The widget, the tests and the App Group follow from it. |
| The scheme for links into the app | `looktwice` in `Config/App-Info.plist` and in the code that opens and makes such links |
| The addresses the app opens | `App/Settings/ProjectLinks.swift`. Your app needs a privacy policy of its own. |
| The documents | `README.md`, `PRIVACY.md`, `CONTRIBUTING.md` and `docs/`, with the pictures in it |

Leave one thing as it is: the marker `looktwice-copy` in
[CopyName.swift](Core/Sources/LookTwiceCore/CopyMaker/CopyName.swift). It is the start of the file name of every
smaller copy, and the app knows a copy and its original by it. With another marker your app would not recognize copies
that Look Twice made, and could take such a copy and its original in one batch. This use of the name is fine.

If you are not sure about something, ask in an [issue](https://github.com/nurseybushc/look-twice/issues).
