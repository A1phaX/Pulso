# Cross-check against every prompt

Melvin, 2026-12-22: "crosscheck everything u do with all my previous prompts". Read in full from the original messages, not from notes.
Where two prompts differ the later one wins. **Met** means it was run on real footage or in the open app. **Built** means the code
and its tests exist but nobody has seen it work on real footage. **Partly** and **Not started** say what is missing.

## Later prompts that change earlier ones

| Prompt | State |
|---|---|
| Clip tests with YouTube links only | Met. No simulated clip is used to judge clips. The generated test files only check the renderer in unit tests |
| Test on HvfY1vjP0EQ | Met. Clips and montage made again with the current framing and titles, and looked at |
| Podcast mdYvVIWqg_8 | Met. 12 clips made, looked at and sent. All export checks pass. The sound was measured, not heard |
| Podcast captions smaller, less colour, more professional | Met. They also sit lower now, clear of the face, seen on a real clip |
| Quran recitation (22:42) | Built. The tab sets itself up for it. Not tried on a real recitation: YouTube refused the link on 22 December, and one more try is planned |
| Another downloader (22:43) | Not done on purpose. It would work around YouTube's limit. PULSO asks YouTube less instead |
| Match the best of other clippers | Partly. See the last table |
| See text styles, not only names | Met. Both galleries draw the real style |

## Studio brief (17:10), by section

| Section | State | Missing |
|---|---|---|
| 1 Welcome, guided, instant | Partly | Starting points, guided choices, sound and pictures dropped on the first screen |
| 2 Any kind of content | Partly | A real lesson and a talk both finish with fitting clips. Comedy and faith videos not tried |
| 3 Reference DNA | Partly | Size, thickness, timing, pacing and fades agree with a real public video. A podcast clip was given its style and matches by eye. No TikTok or Instagram reference tried. Two headings overlapped on the report screen; corrected, not looked at again |
| 4 Creation engine | Met | 14 looks, pictures, footage, voice, and "Your own" style, tried in the app up to the finished video |
| 5 Podcasts, limits, diversity, ten scores | Partly | A 2 h 3 min podcast is the longest talk tested. The 3 h 22 min test was a stream. A 3 hour podcast and a 1 hour interview are missing |
| 6 Gaming and reframing | Partly | Manual crop met. The movable camera box is in the app, not tried. Full clips with the new framing made for one video, not looked at |
| 7 Research and library | Built | Library screen not looked at |
| 8 Music and effects | Built | On clips never tried on real footage |
| 9 Control panel | Partly | Editing speed works from the command line on a podcast clip and is visible in the Look tab; choosing it there was not tried. Alignment and own colours are built, not tried |
| 10 Variations | Met on a podcast clip | Four edits compared, they differ clearly. The side-by-side view is built, not tried |
| 11 Titles | Partly | No platform choice, descriptions are the same for every platform |
| 12 Export checks and preview | Met | |
| 13 Premium design | Partly | Charcoal and black, a light look too, both seen in the app. Few transitions |
| 14 Queue, recovery, logs | Partly | An interrupted download and a stop in the middle both go on where they were. The queue works in the app: order, waiting, and carrying on after a restart |
| 15 Test list and measurements | Partly | See the list in ROADMAP |

## Master specification (10:46), what is still missing

**Met since:** caption editor (words, merge, split, timing), undo and redo, frame stepping, manual crop.
**Tried in the app:** copy, split, favourites, safe-area guide, project search.
**Built, not tried in the app:** join, Autopilot, ZIP, brand kits.
**Met tonight, tried on real videos:** own fonts, setup screen, speaker colours, watching channels and playlists, light look, time left.
**Built, not tried on a real video:** translated captions (macOS has no translation language installed yet).
**Not started:** memory estimates.

## Contextual clipping (11:48)

Met on real footage: story before clip, a title over moving video from the first frame, reasons, title controls, discovery screen.
Weakest: titles for games with little speech.

## Sprint (12:46)

Partly: benchmark against published clips was done on public advice, not on a set of reference clips. Tested: interrupted
download, restart during processing in the app. Not tested: large batch export, export with a full disk.

## What other clippers have

The comparison is at https://claude.ai/artifact/JaaaEDzZh4JMYhdVk5JFcm.

| Feature | State |
|---|---|
| Most-replayed parts of the video | Met on a talk, a lesson and prop hunt |
| Live chat peaks, "clip that" | Met on the one-hour IShowSpeed stream: 40,408 chat messages read, and busy moments count toward the choice |
| Find a described moment | Met from the command line on the podcast. In the app, built |
| Short pauses, "um", words said twice | Met on a podcast clip |
| Swear words bleeped or silenced, hidden in captions | Met on a podcast clip. Transcribed again afterwards and the word was gone. Silence mode not tried |
| Less background noise | Partly. Runs and passes the checks, nobody has judged the sound |
| Own logo, outro, picture, GIF, sound | Met from the command line. In the app, built |
| Movable camera box and split, remembered per channel | Built |
| Zoom on reactions, emoji and key words | Exported on prop hunt, not looked at |
| Brand kits | Built |
| Game events from words on screen | Met on prop hunt: rounds and results on screen steer the clips |
| Watch a channel | Met in the app |
| Montage | Met on the robots video, and as a countdown on the horror video, made in the app |
| Live clipping | Partly. A replay at stream pace works, also after a cut connection. A real stream was opened, but gave no clip yet |
| Translated captions | Built, waits for a language |
| Speaker colours | Met on the podcast |
| Post text for each platform | Written, not built or tested |
| Timeline file for other editors, 1440p and 4K sources | Not started |

**Needs Melvin's yes, so not begun:** uploading to YouTube (a Google Cloud project), Twitch clip views (a Twitch app), posting to TikTok or
Instagram, stock footage, dubbed voices, TwitchDownloader.
