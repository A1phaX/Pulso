# PULSO architecture

## What this Mac has (checked 2026-12-22)

| | |
|---|---|
| Machine | M2 MacBook Air, 8 GB memory, 8 cores, 106 GB free disk |
| System | macOS 27.0.1, Swift 6.4 (Command Line Tools) |
| Present | FFmpeg 9.1 with VideoToolbox H.264, Homebrew |
| Missing | yt-dlp (needed for links), Ollama, whisper.cpp. Xcode is installed but its licence is not accepted |
| Built-in speech recognition | Works. English already installed. 10 s of speech transcribed with word timings in 0.5 s |
| Built-in language model | Works offline. 4,096-token context |
| Built-in sound classifier | Works. 303 sounds, including laughter, gasps, cheering and applause |

FFmpeg here is built without libass, so FFmpeg cannot burn in subtitles.

## Decision: one native Swift app, no Python engine

8 GB of memory decides this. Whisper, a general local LLM, OpenCV and a Python
runtime would compete with the video encoder for memory. macOS already ships
equivalents that run on the Neural Engine and are managed by the system.

| Job | Choice | Alternative considered |
|---|---|---|
| Interface | SwiftUI | Web UI in Electron or Tauri: more memory, weaker video playback |
| Speech | Apple SpeechTranscriber, whisper.cpp as an optional high-accuracy engine | faster-whisper: no Metal support on Mac |
| Understanding | Apple on-device model plus our own signal scoring, Ollama optional | Ollama as default: a multi-GB download that crowds 8 GB |
| Laughter, cheering, gasps | Apple SoundAnalysis | A separate audio model |
| Faces | Apple Vision | MediaPipe and OpenCV: Python dependencies |
| Decoding, audio, checks | FFmpeg and FFprobe | AVFoundation alone: no MKV or WebM |
| Captions | Our own Core Text renderer | libass: preview would not match the export |
| Encoding | VideoToolbox H.264 | x264: slower, hotter on a fanless Mac |
| Storage | SQLite plus one folder per project | |
| Links | yt-dlp | |

Consequences:

- The default setup needs no AI model download.
- The caption preview and the exported video use the same drawing code.
- PULSO needs macOS 26 or later.
- Only on-device models are used. Apple's Private Cloud Compute model is never called.
- Without Apple Intelligence, highlight selection falls back to signal scoring.

## Pipeline

    import -> transcribe -> signals -> highlights -> (review) -> frame -> render -> verify

Each stage saves its result before the next begins, with a fingerprint of its
inputs. A re-run skips finished stages, so a failure costs one stage.

- **Highlights.** The transcript is split into sentences. The language model
  reads it in overlapping windows and proposes moments by sentence number.
  Signal peaks (laughter, loudness) propose others. Each proposal is
  fitted to sentence boundaries near the target length, scored on eight
  dimensions, then de-duplicated by time and wording. For the leading ones the
  model labels neighbouring lines as same story or not, which finds the real
  beginning and ending. Clips do not cross a fade to black.
- **Framing.** Faces are tracked, mouth movement picks the speaker, and the
  camera holds still inside a dead zone. It resets at scene cuts.
- **Verify.** The finished file is measured, and transcribed again to compare
  caption timing against the audio that was actually exported.

## Measured on this Mac (phase 1)

- An 8-minute 1080p60 link: 61 s download, about 1.5 min to choose and title 5 clips, about 15 s per clip to render and check.
- `scripts/score_demo.py` compares chosen clips with moments planted in the demo
  podcast. Current result at 45 s: 92%, 99% and 100% of each moment kept.
- Known weak spots: titles repeat misheard words, and subject changes without a
  spoken transition can leave about 10 s of extra footage at the end.
- Hardware decoding through FFmpeg was six times slower than CPU decoding here,
  because frames are copied back. Encoding does use the hardware.

## Roadmap

1. Engine and `pulso` command: local video to finished vertical MP4.
2. The app: home, new project, discovery, export, live progress.
3. Links in the app (the engine already imports them), Autopilot, resumable batch queue, setup and diagnostics.
4. Editor and Subtitle Studio: timeline, waveform, word editing, undo.
5. Library, templates, brand profiles, split-screen and gaming layouts, translation.
6. Live Clipping, optional Whisper and Ollama engines, packaging.
