# Night of 2026-12-23, activity only

Times are Melvin's (UTC+3). Source for the one-page night report Melvin asked for at 02:46.

- 02:43 Go-ahead for the night. Access to PULSO and Finder granted, Mac kept awake, on power at 75%.
- 02:45 Built the code written during the film. One name clash fixed. All 157 tests pass.
- 02:47 Looked at the three prop hunt clips. Found: the map sat in a mostly empty blurred band; one title was nonsense ("Did SAUVETAGF Really Use Robot in Prop Hunt?").

## Needs Melvin
- YouTube upload, Twitch view counts, TikTok and Instagram posting: each needs an account or app in Melvin's name.

## 03:02 to 03:16
- First screen rearranged so that nothing leaves a small window. Tabs beside a clip now stay in place while the panel scrolls.
- App screens added for: montage, timelines for other editors, own fonts, translated captions, hand-set colour, caption side.
- "Describe a moment to find" tried in the app on the TED talk with "the panic monster wakes up": 2 new clips, the right moment first.
- Melvin asked at 03:02 for Reddit stories as picture posts. The TikTok example opened on the second try (10 or fewer pictures, 1170 wide, a question card and then one card for each answer). Built as its own screen, "Reddit story", and as `pulso story`. 5 new tests pass. Tried in the app: paste, preview, save.
- For Melvin: stories are pasted as text for now. Reading a Reddit link by itself needs a Reddit account key.
- 03:08: I overwrote an existing test file with a new one of the same name. Found at 03:40 because the number of tests had dropped, and restored in full from the 20:53 copy (44 tests). A copy of all source is now taken before each round of edits.
- 03:41 to 04:00: The IShowSpeed stream's odd titles had two causes. My test copy of the picture reader was broken (the one inside the app works), and the noisy crowd made the speech recogniser write words nobody said. PULSO now ignores lines it could not hear clearly when it chooses clips and writes titles, and never accuses anyone unless someone says so clearly in the clip. 175 tests pass.
- 03:45 to 04:05: Built watching a channel or playlist. Tried in the app with The Diary Of A CEO: 15 latest videos read from YouTube's public feed, nothing downloaded.

## 04:05 to 05:35
- Speaker colours: each voice in a conversation can have its own caption colour. Built with FluidAudio 0.18.8 (Apache 2.0), a 22 MB voice model (CC BY 4.0) that asks before downloading. Tried on The Diary Of A CEO: 2 voices found in 2 hours of talk in 48 s.
- Robots montage and clips rendered again: K.O., VICTORY and DEFEAT are whole, and scraps of a logo are gone.
- IShowSpeed stream rendered again. Fixed: a guest shown as the player, a title on a caption, cover text over faces. Some titles are still weak.
- New Setup screen (what is ready, how big each download is), time left while a video is processed, a light look, and `--font` for a font file of your own. Setup, light look and font tried; time left is tried next.
- 04:57: a crash in my own ranking change stopped the horror and prop hunt runs. Fixed, no other place in the code does the same, and both ran again.
- Horror: a clip that is 62% black, still screen ranked first. My first rule only covered videos classed as gaming, and this one counts as a streamer video. PULSO now measures how much of a clip is dark and still. That clip went from first to last.
- Four edits of one podcast clip (Fast, Cinematic, Clean, Documentary) rendered and compared. Cinematic was too dark. The first correction changed nothing in the real video, although its test passed, because the frames used an older copy of the settings. Measured after the real fix: face area 49.8 before, 67.9 after, 75.1 untouched.
- Prop hunt: maps readable, BEST PLAY and YOU ARE ELIMINATED whole, first clip ends before the next round, and a mostly empty strip on clip 5 is gone.
- Titles: "JollyZ Shot by Figure in Hallway" claimed something nobody in the clip establishes. Titles that say who shot, killed or caught someone now need it said or shown. "JollyZ Shout" becomes "JollyZ Shouts". 196 tests pass.

## Downloads tonight
- FluidAudio source and build files, about 94 MB (only for building). Voice model, 22 MB.
- NASA live channel: 14 s through PULSO (1.3 MB). By mistake also about 35 minutes (06:07 to 06:42): a recorder started by hand for a 70-second check was not stopped. Its size was not measured, because its folder had already been deleted.
- IShowSpeed stream in Shenzhen, 3 h 22 min, for the long-video test (size added when done).
- Bangers test font, 93 KB, kept in the test folder and not installed on the Mac.

## Needs Melvin (added)
- Translated captions need one language allowed in a macOS window. None is installed for translation now.

## 05:35 to 06:25
- Live clipping built, in the app and as `pulso live`. It records a stream while it is on, makes clips every 10 minutes, and connects again after a drop.
  - Replay of the saved prop hunt video at stream pace: 13:31 recorded, 9 clips in three rounds, first clips while it was still coming in.
  - Recorder killed on purpose after 119 s: PULSO recorded again 8 s later, and nothing from before was lost.
  - Real stream, NASA's live channel: opened, but stopped after 14 s without a reason. The recorder by itself kept going without trouble. Not proven why. PULSO now logs the reason and connects again. A second try follows.
- Found through the replay: a gaming video named like a file was taken for a conversation. PULSO now also goes by words only games write on screen. File names, and headings of PULSO's own instructions ("Established facts"), no longer end up in titles.
- Interrupted download: stopped at 4.01 GB, the same command carried on.
- 202 tests pass.

## 06:25 to 06:50
- NASA from the app: opened and shown as live, then no recording. First the Mac could not look up youtube.com for a moment, then "Requested format is not available" three times. The other recorder (see downloads) was running at the time, so its part in this is unknown. PULSO now also accepts separate picture and sound. Not tried yet.
- Bug found by the restart test: a stop did nothing while the picture was being read, so for a few minutes two runs worked on the same video. The Stop button in the app goes the same way. Fixed, with a test.

## 06:50 to 06:57
- Stopping during picture reading: measured over 40 s on a build that had never run (macOS prepares its text reader, and that cannot be interrupted), 0.3 s afterwards. A stop now returns at once: 0.3 s on a new build too. Restarting after a stop kept the finished steps (download, speech, sounds).
- Reading the picture from key frames only would save about 7 minutes on a 3 h 22 min video, but they are about 5 s apart and short words on screen would be missed. Left as it is.
- 205 tests pass.

## 06:57 to 07:30
- In the app: copy, split at the preview, undo, favourite, the safe area guide and drawing a camera box work. Montage, timelines, copy, split and join are now in the menu bar as well. Fixed: a menu command could act on the clip that was selected before.
- The 3-hour video got stuck. macOS's text reader waited for a reply that never came, and PULSO waited with it. This could have happened to any long video. PULSO now waits 20 s, cancels and asks again, up to three times, and otherwise says what to do. Seen for real three times since: the first ended a montage with an error (before the second try was in every step), the next two were asked again and the montage finished.
- Reading the picture now saves its progress. Checked: 90 pictures read from the middle are identical to those of one whole pass.
- 3 h 22 min video: picture read in 772.6 s (12 min 53 s).
- Countdown montage (horror). Fixed: a name on screen was torn ("BLUN"), a stray letter at the edge, and a top moment that was mostly a black screen. Unrelated words crossing the same spot at different times were taken for fixed information, which had zoomed the picture out for nothing. Layouts of prop hunt, stream and robots samples stayed the same.
- YouTube answered a channel check with 503 at 07:29. No requests on purpose for a good while.
- 210 tests pass.

## 07:30 to 07:49
- Channel watching keeps its pace between starts and waits longer after a refusal (1, 2, then 4 hours). Before, every start of PULSO asked at once.
- A video made from words opened on an empty first frame. It now shows a frame with the words and a play button.
- New: "Your own" style for videos made from words: background, colours, letters, movement, pace and music, with a live picture. Tried in the app: capitals and word count changed, and the finished video follows them.
- 3 h 22 min video: choosing the clips took 1,163.9 s (19 min 24 s), with the test app in use beside it.

### 07:57 to 08:40
- The 3-hour video was chosen, titled and rendered again with the night's fixes: 12 clips, no failed export check, 210 MB of memory. "Chad" is gone from every title.
- Found and fixed: a birthday clip was titled after the push-ups of another clip. A title can no longer take its subject from other clips, claim a record nobody mentioned, or treat "Chat" as one person.
- Editing speed (Fast, Cinematic) rendered on a podcast clip. Fast took about 1.4 seconds of pauses out of a 51-second clip.
- Style of a reference video, tried on the same podcast clip with the saved quotes video. Font, colours and caption place came through. The letters were too thin at first; stroke thickness is now measured separately, and a second render matches well by eye.
- Not good yet: some titles of the 3-hour video are weak or odd, and some captions are misheard in crowd noise.

### 08:40 to 08:50
- Queue tried in the app with two saved videos: they wait in order, and after PULSO was closed in the middle it carried on by itself. It now shows a video's title instead of its link.
- Found while watching it: an export replaced any file with the same name. PULSO now replaces only its own earlier export of the same clip and numbers everything else. The exports folder was copied first, and the queue was restarted with the change before it exported anything.
- 223 tests pass.
- 08:51 Seen on real files: two new robots clips had the names of older ones and got a number. Every older file is identical to its copy.
- Both morning reports sent (Claude Docs): night L2TgyvFkD4djFQB6gGJmnU, full KR7N3s5tL2m6JrWNkG5A19.

### After the reports, 08:55 to 09:12
- Queue: both videos finished in order, 5 clips each, all checks passed.
- Four edits from the app, side-by-side view, "Play together" and "Use this edit" work. The fourth video was cut off, so the videos are smaller now.
- Full disk, tested on a 30 MB virtual disk: no broken file, but noticed only after the work and with a technical message. PULSO now checks the space before each clip. 224 tests pass.
- Four edits: making them again no longer leaves copies, and the whole view fits. My extra test copies are removed.
- 09:21 Big batch started: six saved videos in one queue, nothing downloaded.
