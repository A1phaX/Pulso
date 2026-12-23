# PULSO

Find the moment. Make it move.

Turns a long video into captioned vertical clips, entirely on this Mac.
Needs Apple Silicon, macOS 26 or later, and FFmpeg (`brew install ffmpeg`).

    ./scripts/build.sh                        # build
    .build/release/pulso setup                # link downloader, 37 MB
    .build/release/pulso doctor               # check this Mac
    .build/release/pulso clip <video or link> --count 10
    ./scripts/test.sh                         # tests

The app:

    ./scripts/app.sh                          # build build/PULSO.app
    open build/PULSO.app

Paste a link, choose how many clips, and press Find clips. Every clip shows why it was chosen, and its title,
captions, start, end and framing can be changed before exporting. Projects keep their clips and edits.

Test runs on real links: `scripts/streams.sh <run name> [count] [video ids]`, listed in `scripts/streams.txt`.

A stream that is still on can be clipped while it runs: paste its link in the app, or use `pulso live <link>`. PULSO records from that
moment and makes clips from every 10 minutes. Stopping the recording still clips what was recorded.

`pulso clip <video> --font MyFont.ttf` writes captions and titles in a font of your own. Setup in the app shows what is ready, and
switches between a dark and a light look.

Clips go to `~/Movies/PULSO` unless `--out` says otherwise. Run `pulso` for every option.
Stopping is safe: the same command continues from the last finished step.
Only import videos you have permission to use.

Speaker colours use [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache 2.0) and its Core ML conversion of
pyannote's Community-1 pipeline, with work by pyannote, WeSpeaker, BUT Speech@FIT and Fluid Inference
([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)). The model is 22 MB and is downloaded once, after you agree.

Design and roadmap: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
