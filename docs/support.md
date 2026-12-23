# Support

The app is new and has not been released. Several parts are still switched off. In the app, Settings lists them under
Left out of this version.

## Why can't I delete anything from my own library?

Deleting from your own library is still switched off. You can put items into the queue and look at the final review.
When you tap Confirm, the app says that nothing was sent, and your photos stay as they are.

The sample photos show how a delete works. You find them in Settings, under Look at the sample photos. As long as the
app has no access to your own photos, it shows them anyway. Nothing you do with them touches your library.

## Why is there no more space after a delete?

Photos usually moves what you delete to Recently Deleted first. It still takes up space on your device there. That
changes when iOS removes it for good, or when you do:

1. Open Photos and find Recently Deleted. It is listed with the utilities.
2. Unlock it if Photos asks, and look through it. It also holds what you deleted elsewhere.
3. Select what should go, or everything, and delete it there.

Emptying Recently Deleted is final. Look Twice cannot do it for you.

If you use iCloud Photos with Optimize iPhone Storage, many originals are in iCloud and only small versions are on
your device. A delete then changes little on the device itself. [Apple explains that setting
here](https://support.apple.com/105061).

The sizes in the app say how large an item is. They do not promise that you get that much space.

## What happens to deleted photos?

After you tap Confirm, iOS asks you once more. If you agree, Photos deletes the items. The app says this before every
delete:

> Deleted photos usually stay in Recently Deleted for 30 days. If iCloud storage is over its limit, they are deleted
> at once and cannot be recovered.

So do not count on getting a photo back. If you miss one, look in Recently Deleted right away. Look Twice cannot look
into it and cannot bring anything back. [Apple explains deleting here](https://support.apple.com/104967).

Some items go with everything that belongs to them: a Live Photo with its video, a RAW photo with its JPEG, and an
edited photo with its original.

## What does iCloud Photos change?

> With iCloud Photos on, these photos are deleted from every device on the account.

It also takes a while until one device knows what was deleted on another. Until then, two devices can suggest
different photos to keep from the same group. If you follow both, you can lose a photo and the one you kept in its
place. So clean up on one device, let iCloud finish, and only then go on with another one.

## What if I use a Shared Library?

> In a Shared Library, a deleted photo disappears for everyone, and only the person who added it can recover it.

iOS does not tell the app which photos are shared, so the app asks whether you use a Shared Library. If you say yes,
you have to tick this statement before every delete. If you are not sure, say yes. You can change the answer in
Settings.

Smaller copies go to your Personal Library only.

## Why can't I put an item into the queue?

**It is locked.** The app then says why:

- It is a RAW photo or part of a burst. Such an item consists of several files or photos, and no test on a device has
  shown yet what a delete takes with it. Until then they stay locked.
- Photos has not answered a request to delete it, or to delete its copy or its original.
- A smaller copy of it is being made.

**It is protected.** That goes for favorites, edited photos, RAW photos and the photos you picked in a burst. The app
never suggests deleting one, and it asks you before it queues one.

**It is not there at all.** Hidden photos and shared albums do not appear in the app, and neither do photos that the
Finder or iTunes put on the device. If you have allowed only some photos, the others do not appear either.

A copy and its original are never in the queue together. When you queue one, the other one leaves the queue.

## Why can't I make a smaller copy?

The app makes copies of videos and stills of Live Photos, and it names the reason when it cannot. It leaves out:

- slow-motion, cinematic and spatial videos, and Log and RAW footage
- Live Photos with an effect such as Loop, and Live Photos that were edited
- videos where a copy would save little or nothing
- videos that it cannot read
- items that Photos gives no file name for, or one that is too long
- items that are being deleted or copied right now

For now, smaller copies are switched off altogether, until a test on a device has passed.

## What does "Needs another look" mean?

Something has changed since you put the item into the queue, so your decision may no longer fit. The app says what it
was. For example:

- The photo was edited, or you marked it as a favorite.
- The photo you wanted to keep instead was edited, is gone, or is in the queue too.
- Every photo of a group is in the queue. Then one is held back.
- The smaller copy that was to replace it is gone or has changed.

The app does not send such an item. Look at it again and tap Keep or Delete. It waits there until you do, also if the
change is undone.

## What if Photos does not answer?

After you tap Confirm, the app waits for the answer from Photos. Until it comes, nothing else is sent, and the request
cannot be taken back.

1. If the question from iOS is still on the screen, answer it.
2. If there is no question, restart the device and open the app again. It then ends the request and checks which of the
   items are still in your library.
3. Items that it cannot find are reported as not checked, because the app cannot tell whether they were deleted or
   hidden. Look in Photos, under Recently Deleted and Hidden.

The app never sends a request a second time by itself.

## How do I change what the app can see?

In the app, open Settings and tap Open the Settings app. Go to Apps, Look Twice, Photos, and choose Limited Access or
Full Access. iOS may take you to Look Twice right away, and then only Photos is left to tap.

- With Limited Access the app sees only the photos you choose. To add some, tap Choose more photos in the app.
- Smaller copies need Full Access.
- If iOS does not let you change this, a restriction on the device, such as Screen Time, may be the reason.

When you allow less than before, the app erases what it had stored about the photos it can no longer see. The [privacy
policy](https://github.com/nurseybushc/look-twice/blob/main/PRIVACY.md#when-you-take-access-away) says exactly what
goes and what stays.

## How do I report a problem?

Open an [issue on GitHub](https://github.com/nurseybushc/look-twice/issues). Write down:

- what you did, step by step
- what you expected, and what happened instead
- the version of the app, which is in Settings under About
- your device and its version of iOS

**Everybody can read an issue. Do not post photos, screenshots that show your photos, file names, or the names of
people, places or albums.** If a screenshot helps, take it with the sample photos.

If something was deleted that should not have been, look in Recently Deleted first. Then report it, and say in the
title that photos were lost.

If you have found a security problem, do not describe it in an issue.
[CONTRIBUTING.md](https://github.com/nurseybushc/look-twice/blob/main/CONTRIBUTING.md#if-something-goes-wrong) says
what to do instead.
