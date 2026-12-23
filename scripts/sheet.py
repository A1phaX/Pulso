#!/usr/bin/env python3
"""Makes one contact sheet per exported clip: first frame, first five seconds, middle, ending.
Also reports black and frozen stretches. Deletes nothing; working frames are overwritten in <output>/frames.

Usage: scripts/sheet.py <output folder> <clip.mp4> [more clips…]
"""
import re, subprocess, sys
from pathlib import Path

out = Path(sys.argv[1]); frames = out / "frames"; frames.mkdir(parents=True, exist_ok=True)
for clip in map(Path, sys.argv[2:]):
    d = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(clip)], capture_output=True, text=True, check=True).stdout)
    at = [0, 0.3, 1, 2, 3, 4, 5] + [d * p / 10 for p in range(2, 10)] + [d - 1.5, d - 0.6, d - 0.1]
    for i, s in enumerate(at):
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", f"{s:.2f}", "-i", str(clip), "-frames:v", "1", "-vf", "scale=270:-2", str(frames / f"{i:02d}.png")], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", str(frames / "%02d.png"), "-vf", "tile=6x3:padding=4", "-frames:v", "1", str(out / (clip.stem + ".png"))], check=True)
    e = subprocess.run(["ffmpeg", "-hide_banner", "-nostats", "-i", str(clip), "-vf", "blackdetect=d=0.1:pix_th=0.08,freezedetect=n=-60dB:d=0.6", "-an", "-f", "null", "-"], capture_output=True, text=True).stderr
    print(f"== {clip.stem} ({d:.1f} s)")
    print("\n".join(re.findall(r"black_start.*|freeze_(?:start|duration): .*", e)) or "no black or frozen stretches")
