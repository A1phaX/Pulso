# PULSO studio roadmap

Written 2026-12-22 after an audit of the code, for Melvin's studio brief of the same day.
Progress and test results are in [DEVLOG.md](DEVLOG.md). Design reasons are in [ARCHITECTURE.md](ARCHITECTURE.md).

## Audit

**Architecture.** One Swift package, about 4,600 lines plus 530 of tests. `PulsoKit` is the engine, `pulso` the command,
`PulsoApp` the window. Every step saves its result with a fingerprint of its inputs (`Store.swift`), so work resumes.

**Works and stays**

| Part | Files |
|---|---|
| Links, file checks, resumable steps | `Ingest/RemoteSource`, `Media/Probe`, `Pipeline/Pipeline`, `Store/Store` |
| Speech, sounds, screen text, scene notes | `Speech/Transcriber`, `Analyze/Signals`, `Analyze/Sight` |
| Story-based selection and checked titles | `Analyze/Highlighter`, `Analyze/Timeline`, `Analyze/Titles`, `Analyze/Language` |
| Framing: speaker, face, manual, blur, player camera over game | `Frame/*` |
| Captions, opening title, Tighten | `Caption/*`, `Render/Tighten` |
| Rendering and checks of the finished file | `Render/ClipRenderer`, `Render/QualityCheck` |

**Limits found**

1. `Pipeline.analyze` refuses anything without both picture and sound, and `AppModel.chooseFile` only offers video.
2. `RenderJob` is one range of one source. Nothing can put together images, text, several shots or music.
3. `ClipRenderer.mux` handles one sound track. There is no music, no effects and no ducking.
4. `HighlightPreferences.count` is a fixed 10. Clip limits do not follow the length of the recording.
5. `Highlighter` compares clips by wording and time, not by subject.
6. `ContentFocus` knows gaming, streamer and conversation only, and `Scores.weights` are the same for all.
7. The vertical crop protects big results (`wideShots`), but not kill feeds, scores, health or ammo.
8. There is no colour grading, no transitions and no zooms.
9. `AspectRatio` has four fixed shapes and no custom size.
10. The app has three screens and no queue. A second job cannot wait behind the first.
11. Calls to the language model have no time limit, so one stuck answer can hold a whole run.
12. Longest recording tested so far: about 24 minutes.

**What could break.** Saved projects must still open (`Clip.swift` reads older files on purpose). Changing the fingerprint
strings makes old results count as not done. Preview and export share drawing code and must keep doing so.

## Plan

New work goes through one new idea: a **composition**, which is a list of shots, texts and sounds on a timeline.
A clip from a recording stays a `RenderJob`. Both use the same frame drawing, encoder and checks.

| Phase | New files | Changed files | Counts as done when |
|---|---|---|---|
| 1 Audit | `docs/ROADMAP`, `docs/DEVLOG` | | This page exists and work has begun |
| 2 Welcome, guided and instant | `Model/Brief`, `Ingest/Intake`, `App/Welcome`, `App/Guided` | `AppModel`, `Main`, `Pipeline`, `Probe` | Video, sound, picture, text and link each lead to a finished file |
| 3 Reference DNA | `Reference/DNA`, `Reference/Typography`, `Reference/MusicEar`, `App/Reference` | `Store`, `pulso` | Values measured from real videos agree with what is visible and audible in them |
| 4 Creation in a style | `Create/Composition`, `Create/Director`, `Create/Styles`, `Render/Composer` | `ClipRenderer` (shared encoder), `QualityCheck` | One quote gives visibly different videos per style, and kept traits match the reference |
| 5 Podcasts and interviews | `Analyze/Topics` | `Highlighter`, `Clip` (limits, ten scores), `Language` | A 1 to 3 hour recording gives at most 10 to 12 clips, all distinct and complete |
| 6 Gaming and reframing | `Analyze/GameEvents`, `Frame/Protected` | `Camera`, `ClipRenderer`, `Timeline`, `Titles` | No important screen text is cut in the test videos |
| 7 Any content | `Analyze/ContentProfile` | `Highlighter`, `Language`, `Clip` | An unknown category still gets sensible weights, pace and style |
| 8 Music and effects | `Audio/Library`, `Audio/Mixer`, `Audio/Cues` | `ClipRenderer.mux`, `Composer` | Speech stays clear over music, and effects are rare and can be turned off |
| 9 Variations and controls | `Create/Variations`, `Render/Grade`, `App/Controls`, `App/Compare` | `Clip` (settings, custom size), `Clips` | Variations differ in cuts and pace, not only in colour |
| 10 Creative library | `Reference/Playbook` | `Director` | Every entry names its source, and references add to it |
| 11 Export checks | | `QualityCheck`, `ClipRenderer` | Each new check catches a deliberately broken file |
| 12 Polish and long tests | | all | The whole test list below has run |

## Decisions

- **Music.** Music made on the Mac by PULSO itself needs no licence and works offline. The person's own files can be added.
  Outside libraries are only used where their licence clearly allows it, with the credit kept beside the file.
- **Backgrounds.** The person's own pictures and footage first, then moving backgrounds drawn by PULSO.
  Nothing is taken from a reference video: PULSO measures its style and does not reuse its picture or sound.
- **Religious quotations.** PULSO sets the words exactly as given. It does not write, complete or correct scripture.
- **Memory.** One model or decoder-heavy step at a time. 8 GB is the limit everything is planned around.

## Tests on real footage

3-hour podcast, 1-hour interview, gaming with a lot on screen, livestream, educational video, reference video,
pictures only, music without speech, several speakers, several shapes. YouTube links only, as Melvin asked, except where
the brief itself needs a local picture or sound file.
