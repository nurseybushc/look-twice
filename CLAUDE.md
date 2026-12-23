# Look Twice

An open-source photo cleaner for iPhone, iPad and Apple silicon Macs. It groups look-alike photos, ranks large items,
makes smaller copies, and deletes only what the user has reviewed. Everything runs on the device: SwiftUI, PhotoKit,
Vision and AVFoundation, iOS 18 or later, no third-party code, no networking.

**Safe deletion is the product.** The app sends Photos only a list the user has just confirmed, rechecks that list
against the library at that moment, and never promises that a deleted photo can be recovered.

This file is the brief for coding agents. It carries both contracts and the rules for building with an agent.

## Where things are

| Path | Holds |
| --- | --- |
| `App/` | SwiftUI screens and navigation, with the string catalog |
| `Core/` | The Swift package with no UI. `LookTwiceCore` never imports Photos, Vision or AVFoundation. |
| `Core/Sources/LookTwiceCore/DeleteQueue/` | The safety contract. `Recheck.swift` is the last look before a delete is sent. |
| `Core/Sources/LookTwiceCore/CopyMaker/` | The copy contract |
| `Core/Sources/LookTwiceFake/` | A Photos library in memory, for the sample tour and the tests |
| `Core/Sources/LookTwiceStore/` | The SwiftData store |
| `Core/Sources/LookTwicePhotos/` | Photos, Vision and AVFoundation behind the protocols in `LookTwiceCore/Library/` |
| `Core/Sources/PhotosDeleteAdapter/` | The only delete request. The app links it only while the real-delete gate is open. |
| `Tests/` | A package of its own, because it needs Core built with the rule switches |
| `Widget/`, `Intents/`, `SampleLibrary/`, `Evaluation/`, `docs/` | What their names say |
| `Reference/`, `Gates/`, `.github/` | Protected. See below. |

## Commands

```sh
(cd Core && swift build)
(cd Tests && swift test)
# The rules that a script can check, and the tests of that script
python3 .github/rules/rules.py
python3 -m unittest discover -s .github/rules
# The app, the widget and the tests that run inside the app
xcodebuild build-for-testing -project LookTwice.xcodeproj -scheme LookTwice \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath .build/dd CODE_SIGNING_ALLOWED=NO
```

## How the code is written

- Words are the same everywhere. A *decision* is the user's choice to delete one item. A *keeper* is the photo a group
  keeps. A *support* is the keeper or copy a delete rests on. A *list* is what one final review froze. An *attempt* is one
  request to Photos. An item is *in view* when the app can fetch it.
- A comment says what the code cannot: why, which contract rule, what iOS does. It never repeats the code.
- A step that has to be whole is a plain function on an actor, with no suspension point.
- A failed write is never ignored where the contracts depend on it. A photo that cannot be fetched is never called deleted.
- Every starting value is in `StartingValues.swift`. A threshold, band width or floor is never in
  code: it lives in the evidence file of the test that set it.
- Tests use Swift Testing, and the fakes in `LookTwiceFake`. A test says in its name what must hold.

## Contracts

### Safety contract

Every delete request must satisfy all seven rules. Tests assert them over randomized orderings of edits, queue changes, regroups, copy jobs, decisions on copies, access changes, confirmations and callbacks.

1. Only a confirmed snapshot is sent. A snapshot is the exact list shown on the final review, frozen with each photo’s state and the state of every keeper or copy that a delete in it rests on.
2. A snapshot is rechecked immediately before sending. If any photo in it changed, vanished, became protected or locked, or if a keeper or copy that one of its deletes rests on fails its row in the table below, nothing is sent.
3. A snapshot is used once. After one send attempt it can never be sent again.
4. A group decision is sent only while its keeper stays: the keeper can be fetched, holds no delete decision, has not changed since the decision, and is not a copy of the photo being deleted. No group is emptied in one batch either. When every photo of a group is queued, its keeper is held back and shown under “Needs another look”.
5. A locked photo is never sent. A protected photo is sent only if the user overrode that photo after the protection applied.
6. Nothing is sent while an earlier attempt is unresolved. An attempt is unresolved from the moment it is written to the journal, before the iOS prompt appears, until its outcome is recorded.
7. An original queued with a smaller copy as its replacement is sent only while that copy is intact: it can be fetched, it passed both checks, neither it nor its original has changed since, and it holds no delete decision. An original and a copy made from it are never sent in the same batch, whether or not the copy passed. The recheck reads pairs from the library, through each copy’s file name, as well as from the store.

Rules 4 and 7 are two cases of one idea: a delete that rests on another item staying. The table lists every kind there is. A delete outside it rests on nothing but the user’s own decision on that photo.

| A delete of | Rests on | The recheck requires | If the app’s record is lost |
| --- | --- | --- | --- |
| A photo queued by a group decision | That group’s keeper | The keeper can be fetched, holds no delete decision, has not changed since the decision, and is not a copy of the photo. | The decision is lost with it, so nothing is sent. |
| An original queued as replaced by its copy | That copy | The copy can be fetched, passed both checks and holds no delete decision. Neither it nor the original has changed since the checks. | The pair is rebuilt from the copy’s file name. The check result is not, so the copy is no replacement until it passes Check again. |
| Every photo of a group, by any decisions | One of them staying | The keeper is held back, so no group is emptied in one batch. | Groups come back with the next scan. |
| An original and its copy, by any decisions | One of them staying | The two are never in one batch, whether or not the copy passed. | The pair is rebuilt from the copy’s file name. |
| Some photos of a burst | The rest staying in place and on show in Photos | Burst queueing is on only for iOS versions where a device test showed both. | Nothing is stored. |

In this table, changed has a fixed meaning. A copy has changed when it carries an edit or its file no longer has the checked digest. A keeper or an original has changed when its content was edited or reverted in Photos, and a change the app cannot classify counts as one. A feature that would make a delete rest on another item in a new way needs a row in this table, a clause in the recheck and a fixed case before it is built.

### Copy contract

The copy maker is the second module that changes the library, so it has a contract of its own. Every copy job must satisfy all seven rules.

1. A copy job only adds. It never deletes, replaces or edits a library item, and it never queues one.
2. Every copy is journaled before it exists. The new item’s identifier is written to the copy journal inside the save request, before the save commits. If that write fails, the request is given no file to save.
3. Nothing a job saved is removed automatically. A copy from a failed or interrupted job stays in the library and is shown to the user, who keeps it or queues it like any other item.
4. A copy is offered as a replacement only after it passes both checks: the file check before saving and the library check after. The offer is withdrawn if the copy or its original changes afterwards.
5. A copy and its original never both hold a delete decision. Queueing one removes the other’s decision, and while one is in an unresolved attempt the other is locked. They never share a look-alike group, so a copy is never the keeper for its own original.
6. A copy job runs only with full Photos access, one at a time, in the foreground.
7. Every copy names its original in the library. Its file name carries a fixed marker and the original’s file name, so the pair can be rebuilt after the store is lost. The name also carries a mark when the original was edited at the time. The marker is chosen before the first release and never changes.

Rule 7 of the safety contract enforces rules 4 and 5 again at the moment of sending, so a fault in the copy maker still cannot send an original as replaced without an intact copy. It reads pairs from the library as well as from the store, so losing the store cannot unpair a copy. Rule 4 there backs up the grouping in the same way: it refuses a group decision whose keeper is a copy of the photo.

## Building with an agent

This section is quoted from the design of v1. That design is what “this spec” means here. It is not in the repository.

A coding agent can build most of v1, but eight of the eleven milestones cannot exit without a person or a real device. These rules keep the agent from passing a check it cannot run, opening a gate, softening a contract test or touching real photos. They bind the agent and the person who merges its work.

### Who verifies each milestone

The agent finishes what the simulator and the fake library can prove. Every other check belongs to a person. The agent reports that milestone as ready for device checks and stops.

| Milestones | The agent can finish | A person must do |
| --- | --- | --- |
| M0, M1 | All of it, on the simulator and the fake library | Create the repository with its protections, and supply the sample photos |
| M2, M5, M6 | The code, the simulator tests and the device test harness | Run the device checks on a test device and sign each gate |
| M3 | The engine, the screens, the evaluation harness and the synthetic tests | Shoot and label both photo sets, run the evaluation, judge each Only here line, freeze the thresholds and sign each level’s gate |
| M4 | All of it, on the simulator | Spot-check limited access on a test device |
| M7 | The layouts, the widget, Shortcuts and their unit tests | Run the Mac tests on a Mac with a test library, and switch Mac availability |
| M8 | The string catalog, the pseudo-language run and draft translations | Choose the languages, and have a fluent reader sign each safety statement |
| M9, M10 | The privacy manifest, automated audits, draft store text and review notes | The VoiceOver and Voice Control pass, the soak run, App Store Connect, TestFlight and submission |

The agent never records a person’s check as passed. Until the sample photos arrive, it uses generated placeholder images.

### Gates start closed

Every gated feature is switched off in the first commit and stays off until its evidence is merged. A gate is a file under `Gates/` that the build reads. To open, it must name the test, the result, the device and iOS version, the date and the person who ran it. It also names the source paths its test covers and a hash of them. When that hash no longer matches the code, the gate counts as closed until the test is rerun.

| Gate | While closed | Opens on |
| --- | --- | --- |
| Real deletes | The delete queue reaches only the fake library, and the app holds no code path to a Photos delete | M1’s contract tests passing in CI, opened by a person before M2’s device checks |
| Each grouping level | The level is not offered. With no level open, no groups are shown. | That level’s precision result, and for Standard the usefulness floor |
| Face band | The field is equal for every photo | Its validation test |
| Only here line | The line is not shown | Its precision result |
| Utility list | The list is hidden | Its precision result |
| RAW queueing, per iOS version | RAW photos are locked | The device delete matrix for that version |
| Burst queueing, per iOS version | Burst photos are locked | The device delete matrix for that version |
| Copy jobs | Both copy features are hidden | M6’s kill matrix and fidelity checks on a device |
| Mac availability | Off in App Store Connect | The Mac tests |

A threshold, band width or floor lives in the evidence file of the test that set it. Without that file the value does not exist, so the code has nothing to guess with. The starting values in this spec are named constants in one file, and the agent does not tune them. The evaluation stores its pair distances with its evidence, so CI recomputes each level’s precision and usefulness on every commit. A grouping gate closes when the recomputed result fails, or when anything that produced those distances changes.

### Files the agent cannot change

- `Reference/` holds an executable model of both contracts, the fixed cases from the reviews, and the checker that compares the app’s behavior with the model. It is written before M1, in a separate session from the implementation, and reviewed by a person. It is frozen only after both contracts pass a review with no open finding, because a model and an implementation can agree and both be wrong. It is not written in Swift, so it shares no code with the app.
- `Gates/` holds the gate files.
- The agent works on branches and opens pull requests. Only a person merges into the main branch.
- A pull request that touches `Reference/`, `Gates/` or the CI rules fails a required check, so merging it takes a deliberate override by a person.
- The agent never deletes, skips or loosens a test to make a build pass. It reports the failing sequence, or says why it believes the test is wrong, and waits.

The app exposes one test driver. It feeds an event sequence into the same entry points the screens use and writes a trace. In its fake library a change to one item can be delivered late. An access change, a replaced library and a lost history are noticed at once, and a request in flight when the app is killed removes nothing. The checker compares that trace with the model on every fixed case and on 10,000 random sequences per CI run, a starting value. A person reviews the driver once, in M1, to confirm it calls the real entry points.

Each rule of the two contracts also has a switch that exists only in test builds. With a rule switched off, the checker must report a violation. A rule whose removal goes unnoticed fails CI, so a softened test cannot hide.

The fixed cases are:

- Copy, queue the original, queue the copy, confirm both: no batch with both halves is sent.
- Three one-face photos with face scores 0.80, 0.70 and 0.60 and aesthetics scores 0.2, 0.5 and 0.8: the ranking has no loop.
- One hundred look-alikes half a second apart: nine groups of eleven.
- One photo added at the start of that series: the result equals a full regroup of the run.
- Access cut to limited during an unresolved attempt: unseen photos are not checkable, never gone.
- A kill between the save and the next journal entry: the saved item is found at launch and nothing is removed.
- Every identifier changed: the attempt closes as not checkable, no photo is reported as deleted, and pairs are rebuilt from file names.
- Access revoked and restored with a copy pair in the library: the pair is rebuilt from the copy’s file name, and no batch with both halves is sent.
- Queue the others, then queue the keeper: the group decisions go stale and are not sent.
- The copy is trimmed after the save and before the recovery check: the copy fails.
- A photo hidden during an unresolved attempt: not checkable, never removed.
- A capture date moves one photo along the timeline: both runs are regrouped, with at most 41 feature prints.
- A failed still copy ranks above its Live Photo: the two are not grouped, and a group decision that names the copy as keeper is not sent.
- The original is edited after its copy passed: the copy is no longer offered as a replacement.
- The keeper is edited between the final review and Confirm: nothing is sent.
- A keeper is removed after its batch is confirmed: it is reported once, with no promise of recovery.
- The copy is edited between the final review and Confirm: nothing is sent.
- The original is edited while its copy job runs: the copy fails its check.

### Rules CI enforces

- No file imports a networking API.
- A Photos change request is made only inside the delete queue and the copy maker, and a delete request only inside the delete queue.
- No code reads a Photos object by key, which rules out the undocumented `fileSize` key.
- No string outside the approved safety statements contains “freed”, “recover” or “30 days”. For each other language, a fluent reader lists the matching words.
- Every gate file is closed, or carries all of its evidence fields and a hash that still matches the paths it covers.
- While the real-delete gate is closed, the app target does not link the Photos delete adapter.
- Tests run on simulators only. CI holds no physical device and no signing identity.
- Every fixed case ran, the checker ran its full count of random sequences, and every switched-off rule was caught.

### Real photos

- The agent runs code only against the fake library and against a simulator library seeded with `xcrun simctl addmedia`.
- It never builds to, installs on or tests against a physical device.
- It never runs the iPad build on the Mac it works on, because that Mac’s Photos library is a real one.
- A person runs the device checks, on a test device signed in to a test Apple Account whose library holds only fixture photos.
- No test accepts the iOS delete prompt outside the simulator.

### When the agent stops and asks

The agent reports and waits. It does not choose.

- An open decision in this spec, or a starting value it wants to change.
- A named Apple API that is missing from the installed SDK, has a different shape, or is unavailable on the minimum iOS version. It never swaps in an older API, an undocumented key or an invented one.
- Behavior this spec marks as untested: a save request with no file, a file name that is not reported back, what an export does to audio tracks and camera tags, and what a burst delete removes.
- A contract test or fixed case it believes is wrong.
- A gate it believes should open.
- Anything that needs a device, App Store Connect, or photos of real people.
- Any conflict between this spec and what the code or the SDK shows.
- A feature or change that would make a delete rest on another item in a way the table under the safety contract does not list.

Every Apple API named in this spec is checked against the installed SDK before it is used. An API newer than the minimum iOS version is called only behind an availability check, with the fallback this spec names. `CLAUDE.md` at the repository root carries this section and both contracts, so every session starts with them.
