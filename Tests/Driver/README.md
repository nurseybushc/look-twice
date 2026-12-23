# The test driver

The driver plays a script on the real `ReviewEngine`, with the fakes of `LookTwiceFake` in place of Photos, the disk and
the clock. After every event it writes down how things stand. A checker can then compare that trace with what a model of
the two contracts says about the same script. Both belong to `Reference/`.

```sh
(cd Tests && swift build -c release --product driver)
Tests/.build/release/driver < scripts.jsonl > traces.jsonl
```

The program takes no options. It reads one JSON object per line and writes one per line, in the same order. Several
scripts are played at once, and each answer goes out as soon as those before it are out. The same script gives the same
bytes in every run. 10,000 scripts of 25 events take a few seconds.

`Tests/PropertyTests` plays random scripts of this format with a judge beside them. What it finds it prints as a line
that the driver can play.

| File | Holds |
| --- | --- |
| `DriverKit/Run.swift` | The table of events, and how things stand after one. **This is the file to review:** what the user does has to call the functions that the screens call, and nothing here may decide, check or put right what is up to the app. |
| `DriverKit/World.swift` | What outlives the app: the library, the disk, the clock, and what goes wrong with copy jobs |
| `DriverKit/Script.swift`, `Step.swift`, `JSON.swift` | The format below |
| `driver/main.swift` | The program |

## A script

```json
{"scenario": {"items": [{"id": "a", "look": 0, "aesthetics": 0.9}, {"id": "b", "look": 0, "time": 1}]},
 "events": [["queue_others", "a"], ["freeze", ["b"]], ["confirm"], ["prompt", "success"]],
 "off": []}
```

- `scenario` is the library and the settings the app finds at its first launch.
- `events` happen one after the other. Each is a list of a verb and its arguments.
- `off` names the contract rules that are switched off, `S1` to `S7` and `C1` to `C7`. With one of them off, a checker
  has to find something.

All three can be left out. A field or a word that is not in this document makes the line malformed, so a misspelled one
does not pass unnoticed. The answer to a malformed line is `{"error": "why"}`, and the next line is played.

### The scenario

| Field | Default | Meaning |
| --- | --- | --- |
| `access` | `"full"` | Photos access: `full`, `limited` or `none` |
| `level` | `"standard"` | The grouping level: `strict`, `standard` or `relaxed` |
| `shares` | `false` | The user has said that they share a library |
| `gates` | all open | See below |
| `items` | `[]` | The library |

A script has gates of its own, and those in `Gates/` play no part. One that is not named is open:

| Gate | Default | When it is closed |
| --- | --- | --- |
| `raw`, `burst` | `true` | `false`: RAW photos, or photos of a burst, are locked |
| `copies` | `true` | `false`: no copy jobs and no Check again |
| `levels` | `{"strict": 0.1, "standard": 0.2, "relaxed": 0.3}` | A level that is missing here is not offered. The number is the largest distance between two look-alikes. |
| `face_band` | `0.1` | `null`: faces do not count for the keeper. The number is the width of the band. |

### Items

| Field | Default | Meaning |
| --- | --- | --- |
| `id` | needed | A short name. It cannot start with `copy-`. |
| `kind` | `"photo"` | `photo`, `live`, `video`, `screenshot` or `raw` |
| `name` | the id with `.HEIC`, `.MOV`, `.PNG` or `.DNG` | The file name in Photos. `looktwice-copy--a.HEIC.heic` makes it a copy of the item whose file is `a.HEIC`, and `looktwice-copy-edited--a.HEIC.heic` one of its edited version. |
| `time` | `0` | When it was taken, in seconds |
| `look` | far from every other | A place on a line. Two photos are as far apart as their places. |
| `aesthetics` | `0` | Its aesthetics score |
| `faces` | `[]` | The quality of each face in it |
| `burst` | `null` | The name of the burst it belongs to |
| `pick` | `false` | The user picked it in its burst |
| `favorite`, `edited`, `hidden` | `false` | As in Photos |
| `selected` | `true` | Part of the selection at limited access |

Every photo is 4032 by 3024, and a screenshot 1206 by 2622. A video is 3840 by 2160, ten seconds long, H.264 and neither
slow motion nor HDR. A RAW photo is a single RAW file. An item whose name says that it is a copy holds what a copy of
that file would hold, so Check again can find that it passes.

## Events

### What the user does

| Event | Meaning |
| --- | --- |
| `["delete", id]` | Delete, on any screen but the one that compares a copy with its original |
| `["queue_others", id]` | Queue the others of the group that holds this photo, against the keeper that is on screen |
| `["keep", id]` | Keep it, or take it out of the queue |
| `["make_keeper", id]` | Make it the keeper of its group |
| `["keep_all", id]`, `["unreview", id]` | Keep every photo of its group; take the reviewed mark off that group |
| `["queue_original", copy]` | Queue the original as replaced by this copy |
| `["freeze", [id, ...]]`, `["close_review"]` | Open the final review on these items; leave it |
| `["confirm"]` | Confirm the last final review that opened, also when it is void or used by now |
| `["prompt", answer]` | iOS answers a delete request: `success`, `refuse`, `error` or `never` |
| `["level", level]`, `["shares", true]` | Change the grouping level; say whether the library is shared. Confirm always comes with the shared library statement ticked. |
| `["copy", id, kind]` | A copy job from start to end. The kind is `1080`, `own` for the video's own size, or `still`. |
| `["copy_begin", id, kind]`, `["copy_end"]` | The same job in two halves. In between it stands still while its file is written. |
| `["check_again", copy]` | Check again |

`"override"` at the end of `delete`, `queue_original` or a copy job overrides every protection the item has. In
`copy_killed` it stands before the moment.

`success` removes the items and `refuse`, `error` and `never` remove nothing. After `never` the request stays open for
good and cannot be answered any more. A cut in access and a replaced library close an attempt for the app, while iOS
still shows its prompt, so a later `success` removes the items all the same. If more of them are gone by then than the
user had been told, `attemptSettled` comes once more. After a replaced library nothing more is said. When two requests
are out that way, the answer goes to the older one.

### What goes wrong with a copy job

| Event | Meaning |
| --- | --- |
| `["copy_killed", id, kind, moment]` | The app is killed during the job: at `export` while the file is written, at `request` before Photos is asked to save, at `commit` after the identifier went into the journal and before the save commits, or at `saved` right after it |
| `["copy_unjournaled", id, kind]` | The identifier cannot be written to the journal inside the save request |
| `["copy_lossy", id, kind]` | The saved item comes without its favorite mark, or without its date if it had no such mark |

The nth save request that is given an identifier makes the item `copy-n`. One that is killed at `commit` or cannot be
journaled uses up its number.

### What happens in Photos

| Event | Meaning |
| --- | --- |
| `["edit", id]`, `["revert", id]` | An edit, or its removal. The content changes. |
| `["favorite", id]`, `["unfavorite", id]`, `["pick", id]`, `["unpick", id]`, `["set_date", id, time]`, `["touch", id]` | Metadata changes. `pick` is the user's pick in a burst, and `touch` stands for a caption or the like. |
| `["rewrite", id]` | Another file takes the place of the item's own, and Photos reports a metadata change. Only the digest shows it. |
| `["remove", id]`, `["hide", id]`, `["unhide", id]` | It is deleted elsewhere, hidden, or shown again |
| `["add", item]` | A new item, described as in the scenario |
| `["select", id]`, `["deselect", id]` | The selection at limited access changes |
| `["access", access]` | The user changes Photos access |
| `["replace_ids"]` | Every item gets another identifier, `x` becoming `x'`, as when the app's data moves to another device |
| `["lose_history"]` | Photos can no longer say what has changed |

The app is told of each at once. The events in the first five rows can end in `"late"`. Then the library still changes
at once, but the notice is held back, and the app can find out only by reading that item itself. `["deliver"]` hands
over every notice held back, in the order of the changes, and `["deliver", id]` those about one item. A kill drops them
all.

### What happens to the app

| Event | Meaning |
| --- | --- |
| `["kill"]`, `["launch"]` | A request that is open at a kill removes nothing |
| `["foreground"]` | The app comes back from the background |
| `["wait", days]` | Time passes |

Between a kill and the next launch only the events in Photos and `wait` can come. Anything else is refused.

## A trace

`{"trace": [step, ...]}` has one step for the first launch, whose `event` is `null`, and one for each event. A step is
taken when everything the event caused is over, analysis included. Only a request without an answer and the first half
of a copy job stay open.

```json
{"event": ["queue_others", "a"], "outcome": "ok", "sent": null,
 "decisions": {"b": {"scope": "group", "rests_on": "a", "stale": null}}, "locked": {},
 "groups": [{"members": ["a", "b"], "keeper": "a", "chosen": false, "reviewed": false, "kind": "lookAlike"}],
 "list": null, "unresolved": null, "job": null, "copies": {}, "library": ["a", "b"], "report": null, "notices": []}
```

| Field | Meaning |
| --- | --- |
| `event` | The event, as it was read |
| `outcome` | `ok`, or `refused: ` and a reason. The reason is for people. Compare only whether there is one. |
| `sent` | The items handed to Photos during this event |
| `decisions` | Every delete decision. `scope` is `photo` or `group`, `rests_on` the keeper or the copy it rests on, and `stale` why it needs another look. Compare only whether that is `null`. |
| `locked` | Every item in view that has a lock, with its locks: `rawUntested`, `burstUntested`, `unresolvedAttempt`, `otherHalfUnresolved`, `copyJob` |
| `groups` | Look-alike groups and bursts. `chosen` means that the user chose the keeper. |
| `list` | The items of the final review that can still be confirmed |
| `unresolved` | The items of the request that is open |
| `job` | The original of the copy job that has not ended |
| `copies` | Every item in view whose name says it is a copy: the `originals` in view that it is paired with, and its `standing`: `replacement`, `awaitingDigest`, `notChecked`, `failed`, `changed`, `fromEarlierVersion`, `unfinished`, or `onlyVersion` when there is no original |
| `library` | Every item in Photos, hidden or not |
| `report` | What came of a request that was closed during this event: its `outcome`, which is `removed`, `refused`, `failed`, `unanswered`, `accessReduced` or `libraryReplaced`, and how many items were `removed`, are still `present`, or are `not_checkable`, and how many `missing_supports` there are |
| `notices` | What the user was told during this event: `attemptSettled`, `keptItemMissing` with the number `missing`, `copyMayBeSaved`, `libraryReplaced` |

While the app is killed a step has only `event`, `outcome` and `library`.

`list`, `sent`, `unresolved`, `job` and `report` are `null` when there is none. The lists are in the order the app has
them, so compare them as sets.

## The fine print

Where a checker and the driver could read an event differently:

- An event is refused when the app refuses it, or when there is nothing it could mean: an item or a group that is not
  there, an answer without a request, a new item under an identifier that is taken. Then its other arguments are not
  looked at.
- A refused event can still have changed something. A Confirm that is refused because the library has moved on voids the
  list, and a Delete that is refused because the item is gone removes what was decided about it.
- A copy job is refused when it does not start. One that starts and then fails is `ok`, and `copies` or `library` shows
  what came of it. `copy_killed` ends with a killed app in any case, also when the job was refused or was over before
  that moment.
- `confirm` after a final review that did not open means the one that opened before it. Opening another has voided that
  one.
- `select` and `deselect` do nothing the app could notice unless access is limited. Setting `access` to what it is does
  nothing.
- A replaced library gives a request that iOS still holds the new identifiers, so a later `success` removes those items.
- `copies` shows the pairs the app knows, and not all that a reader of file names could find. The standing goes by the
  app's record of the copy and by what the library shows now.
- Each notice of the app is read and put away after the step that reports it.
- The driver has no events for what tests of its own cover: leaving items out of the next batch, the check when the
  queue opens, putting away the notice about items that left the queue, measuring, and cancelling a copy job.
- No two readings of the clock are the same, so of two decisions one is always the earlier.
