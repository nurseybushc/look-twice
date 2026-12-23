# Gates

A gate keeps a feature switched off until its test has passed. This folder holds one file per gate. `gates.py` judges
them, the build puts its answer into the app, and nothing else opens a gate for the user's own library. A file that is
missing, damaged or out of date means closed, and a debug build is no exception.

Only a person opens a gate, after running its test. A coding agent never does.

Copy jobs have to be tested before their gate can open. `App/Shell/TestRun.swift` switches them on for that, in a debug
build and on a library that holds nothing but fixtures.

| Gate | What it opens | The test behind it |
| --- | --- | --- |
| `real-deletes` | Deletes in the user's own library | The contract tests, passing in CI |
| `level-strict`, `level-standard`, `level-relaxed` | One grouping level each | How precise the level is on the held-out photos, and for Standard also how useful |
| `face-band` | The face band of the keeper ranking | Its validation test |
| `only-here` | The Only here line | How precise it is |
| `utility-list` | The list of utility images | How precise it is |
| `raw-ios-18`, `raw-ios-26`, `raw-ios-27` | Queueing RAW photos on that iOS version | The delete matrix on a device with that version |
| `burst-ios-18`, `burst-ios-26`, `burst-ios-27` | Queueing burst photos on that iOS version | The delete matrix on a device with that version |
| `copy-jobs` | Smaller copies and stills | The kill matrix and the fidelity checks on a device |
| `mac-availability` | Nothing in the app. See the end. | The Mac tests |

A closed gate holds `{"state": "closed"}` and nothing else.

## To open a gate

1. Commit everything, then run the test on that commit. Device tests run on a test device whose library holds only
   fixture photos.
2. Write down what happened in the gate's file:

   ```json
   {
       "state": "open",
       "test": "What ran, and on which commit",
       "result": "What came out, with its numbers",
       "device": "iPhone 17",
       "iOS": "27.3",
       "date": "2027-01-31",
       "person": "Who ran it",
       "covers": [],
       "hash": ""
   }
   ```

   For a test that CI ran, `device` names the runner and `iOS` the version of its SDK. `iOS` takes one version. When the
   test ran on several, name the newest there, and in `result` say what came out on each. Some tests also set a number,
   and it lives nowhere but here. A level adds its `threshold`, Standard its `usefulnessFloor` as well, and the face
   band its `bandWidth`.
3. Run `python3 Gates/gates.py check`. It lists the code this gate has to cover at least. Put those paths into `covers`,
   and add any other code your test relied on. A path can be a file or a folder in `App`, `Core/Sources`, `Evaluation`,
   `Intents` or `Widget`, a file in `Config`, or `Core/Package.swift`. Tests cannot be covered. `test` names the commit
   they ran on.
4. Run `python3 Gates/gates.py hash` followed by the same paths, and put what it prints into `hash`.
5. Change what `README.md`, `PRIVACY.md` and `docs/` say about this part. They call it switched off, and no check reads
   them.
6. Run `check` again. Once it passes, open a pull request. Its check `protected` fails on purpose. Overriding it is how
   a person signs for the gate.

## Real deletes

While this gate is closed the app holds no code that could delete a photo. So two more changes belong in the same pull
request:

- In Xcode, open the target LookTwice, then General, then Frameworks, Libraries, and Embedded Content, and add
  `PhotosDeleteAdapter`.
- In `Config/App.xcconfig`, add `SWIFT_ACTIVE_COMPILATION_CONDITIONS = $(inherited) REAL_DELETES`. The app hands the
  engine its deleter only inside `#if REAL_DELETES`.

The app builds only with all three or with none.

## When covered code changes

The gate counts as closed from the next build on. The build warns, and `check` fails in CI. Run the test again on the
new code and write down the new evidence, or close the gate. Never replace the hash alone: it says that somebody saw
this very code pass.

With the real-delete gate the app stops building too, because the code for a delete is still in it. Until the test has
passed again, take out the link and the flag.

## A new iOS version

RAW and burst photos stay locked on a version that has no gate. To add one, add the version to `VERSIONS` in `gates.py`
and to `.github/rules/every-gate-open.json`, and make its two files, closed.

Copy jobs have one gate for all versions, so they stay on. Run their tests on the new version, and close the gate if one
of them fails.

## Mac availability

The switch itself is in App Store Connect. Apple has it on by default, so it has to go off before the first release. The
file is the record of the tests it rests on, so open the gate first and flip the switch after. When `check` says that
the gate is out of date, the switch has to go off by hand.
