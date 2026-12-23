# PULSO development log

Newest first. "Passed" means it was run and looked at, not only built.

## 2026-12-22, work resumed

Melvin lifted the pause at 20:27 UTC.

**Implemented**
- Podcast choice follows ideas, not laughter. First and last lines are picked from candidates by reading them. Goodbyes are never clips, long clips must be the only way to finish a thought.
- Talk titles must use the words of the clip, and the model picks the one that names the main subject.
- Reference DNA (`Reference/DNA.swift`, `Look.swift`, `Lettering.swift`, `Ear.swift`): colours, scene, camera, cuts, fades, faces, font, text size, position, timing, tempo, instruments. `pulso reference FILE` prints it, `pulso create ... --like FILE --way closely|similar|cinematic|minimalist|modern|different` uses it.
- Reference screen in the app, with eight traits to keep or drop.

**Tested and passed**
- All 121 tests.
- Four videos of known style measured back: right font in all four, text size within 6 of 190, tempo within 1 beat.
- Four versions made from one reference and looked at.

**Failed or found**
- Words in the Cinematic style crashed the video maker when a shade was needed behind them. Fixed.
- Words appearing counted as cuts, and quick piano notes doubled the tempo. Both fixed.

**Incomplete**
- The reference screen has not been looked at in the running app. macOS needs Melvin's permission for that.
- References from TikTok or Instagram are untested. Music mood is a rough guess.

## Light work only, 2026-12-22 from 9:12 PM. Nothing here has been built or tested

Melvin was on battery and watching a film, so only code was written. The source as it was before is in `.test-runs/snapshot-2053`.

**Written, not built, not tested**
- `Highlighter.evened`: ratings from the first read of a conversation are placed among each other, because nearly every opening got a 10.
- `Frame/Protected.swift`: finds what a game always keeps on screen (text that stays in one place, still bars and icons) and works out a tall picture that cuts none of it: an ordinary crop, a split with those parts in rows above and below the action, or the whole picture. The renderer does not use it yet, on purpose. First run `pulso screen <file> <start> <seconds>` on the real gaming videos.
- Tests: `ProtectedTests` (6), two more in `TalkTests`.

**When heavy work is allowed again**: build, run all tests, then follow the list below. The podcast run needs the new build for the fairer ranking. Its saved reading still fits, because the stage version is unchanged.

**Research to use later (from another thread, not checked here)**: music sources and editing patterns, https://claude.ai/code/artifact/4ad33fc9-5873-47ae-8f0d-e6ad3fb0acdc, with `style-guide/audio_sources.json` and `style-guide/style_presets.json` in the project's files. Its main points: only bundle CC0 audio, and let the user download and import from other libraries. Shorts over a minute can be blocked by a copyright claim on the music. The editing recipes and the caption safe area rest on thin evidence, so treat them as defaults to test.
Update at 9:30 PM: `style_presets.json` was replaced. Its caption safe area now follows YouTube's ads template, reported as at least 672 px from the bottom and 192 px from the right on 1080 x 1920. That is made for ads, so it is on the strict side. Compare our caption positions with it.

## Paused by Melvin, 2026-12-22 at 8:53 PM. The pause is over, see above

**Where it stands**
- The podcast run (https://youtu.be/mdYvVIWqg_8) was stopped during its first read. No podcast clip exists yet, so the choice of clips, the conversation titles and the "Conversation" captions are not proven on real footage.
- The video, transcript, sounds, screen text and the part already read are saved in the test library. This continues from there:
  `PULSO_HOME="$HOME/Library/Application Support/PULSO Tests" .test-runs/bin/pulso clip "https://youtu.be/mdYvVIWqg_8" --out "exports/Diary Of A CEO"`
  Use that same build, or one with unchanged stage versions, so the saved reading is reused.
- build/PULSO.app opens and has the galleries, the welcome text and the words-to-video screen. It was built just before the last engine changes: the shorter first read, its saved progress, and no picture descriptions for talk. Those are in the source and in .test-runs/bin, and no test has run on them.

**Next, in order**
1. Finish the podcast run. Check every clip against the transcript and frames.
2. Look at the first-read ratings: nearly every opening gets 10, so they hardly rank anything.
3. Run all tests, then scripts/app.sh, then open the app once.
4. Gaming titles on the real gaming videos, then the phases in ROADMAP.md.

## 2026-12-22, evening: podcasts, visible styles, videos from words

**Implemented**
- Conversations are judged by their own weights (information, context, completeness, conclusion, opening, interest, originality and more) and may run longer, so a thought can finish.
- The length of a recording sets the most clips allowed: 5, 7, 10 or 12. Fewer are kept when fewer are good.
- Chapters from YouTube are used. Ad chapters are left out, and so is a teaser opening, which is also found without chapters by looking for lines that return later.
- Two clips on one subject are not both chosen (shared rare words and meaning of the story).
- Titles for conversations state the idea. A quote is only used when it was said word for word.
- Captions and opening title follow the kind of recording until a style is picked. Talk gets "Conversation" (small, white, no colour) and "Interview".
- Galleries show every caption and title style, drawn by the same code that makes the clips.
- The search for black frames remembers what it has already looked at.
- The on-device model gets a time limit, a wait and retry when macOS drops it, and smaller pieces when it refuses a passage.
- App: new welcome text, and a screen that makes a video from words (13 styles, own pictures, music, shape, pace).

**Tested and passed**
- 98 of 100 tests in the full run. The other two had test data that no longer fitted the new rules. They were corrected and pass.
- Galleries used in the app, on the first screen and in an old project.
- A video made in the app: 9.9 s, 1080 by 1920, with sound. Frames looked at, sound level measured, sound not heard.

**Failed or found**
- SwiftUI's VideoPlayer crashed the app after a video was made. Replaced with the Mac's own player view, then tested again.
- Apple's model refuses some passages of ordinary adult conversation. The smallest refused piece is judged by sound and wording only.

**Incomplete**
- Own pictures in the new screen are not tested through the app.

## 2026-12-22, studio work begins

**Implemented**
- Audit and roadmap ([ROADMAP.md](ROADMAP.md)).
- Titles: kill streaks a game announces on screen count as facts and make a plain title. Titles about how long a stream runs rank lower.

**Tested and passed**
- Story tests, 44 of 44.

**Failed or found**
- A gaming run took over 19 minutes. The cause was the search for black frames, which decoded the same footage again for every candidate. Fixed below.

**Incomplete**
- The new gaming titles have not yet run on the real videos.
- Phases 2 to 12.

## 2026-12-23, tools other clippers have

**Implemented**
- `Extras`: short pauses and "um", bleep or silence, noise reduction, logo, outro, emoji and key words, zoom on reactions, camera box, own pictures, GIFs and sounds. Command line and app.
- Most-replayed parts and live chat as signals. "Clip that". Finding a described moment.
- App: Extras tab, search field, brand kits, camera place remembered per channel, charcoal colours.

**Tested and passed**
- 148 of 148 tests, before the app changes and the last three fixes below.
- Podcast clip 9 with pauses cut, bleep, noise reduction, logo, outro, GIF and sound. All checks passed and frames were looked at.
- Search on the podcast: the Stephen King story and the trash story.

**Failed or found**
- The bleep ended before the word did, because the recogniser gives short words too little time. Fixed, transcribed again, the word is gone.
- macOS killed the picture helper at launch three times (invalid signature report, probably short memory). PULSO took that for a stop by the person and ended the run. A crash is now told apart from a stop, and the helper is tried again twice. The retry itself has not been seen working.
- One search returned a clip that began ten seconds before the story. Fixed.

**Where to continue (heavy work paused by Melvin on 2026-12-22, 22:33 UTC)**
1. Look at `exports/games/nWMEr3rL9_0` (three clips, finished, not looked at).
2. Run lKowgSsx8PY, HvfY1vjP0EQ and _RxjbdEp4ik with `.test-runs/bin/pulso-a1`.
3. Try the Extras tab, search, brand kits and camera box in the app. The screen must be unlocked.
4. Run all tests, then go down the tables in [CHECK.md](CHECK.md).

**Written during the pause, not built and not tested**
- Game events from the game's own words on screen: GTA first, then Fortnite, Call of Duty, Valorant, Rocket League, Minecraft and Souls games (`GameEvents.swift`, `GameTests.swift`). The title has to name the game.
- Post text for TikTok, YouTube Shorts and Instagram Reels, each inside its limit (`Post.swift`). Limits come from secondary pages read on 2026-12-23, not from the platforms' own help pages.
- Reference report: the picture has a fixed height now, so the heading below should no longer overlap.
- Recitation mode (`Recitation.swift`): no transcription, clips from pause to pause, nothing cut or added, captions off. It cannot know where a verse ends and says so on every clip.
- Language choice on the first screen. Until now every file from the Mac was taken for English, which gave a wrong transcript for any other language.
- Captions in Arabic and Hebrew stand from right to left. They were laid out from left to right before.
- YouTube refused Melvin's download on 2026-12-22 at 22:41 UTC ("confirm you're not a bot"), after an evening of test downloads. PULSO now remembers a link it looked at for a week, waits a second between requests, uses two connections in place of four, leaves a site alone for an hour after a refusal, and offers to open a file from the Mac next to that message. No third-party download site is used, because that would work around the limit.
- For testing: use the videos already saved, and space out new downloads.
