"""Render the 18-second Blender film over MCP and encode for the web."""
import argparse
import asyncio
import json
import os
from pathlib import Path
import struct
import subprocess
from tempfile import TemporaryDirectory
from reel_data import END, FPS, LENGTH, KEYS, SCENE, VIDEO, AUDIO

WIDTH = 1280
SAMPLES = 12
HERE = Path(__file__).resolve().parent


def plan(from_scene=False, audit=False):
    if not from_scene and not audit:
        yield "assemble_reel", {}
    yield "reel_check", {}
    if not audit:
        for first in range(1, END+1, FPS):
            frames = list(range(first, min(first+FPS, END+1)))
            yield "reel_render", dict(frames=frames, width=WIDTH, samples=SAMPLES)


def verify(tool, params, result):
    if result["file"] != SCENE or result["bytes"] <= 0:
        raise ValueError("Missing or unexpected timeline")
    if tool == "reel_render":
        if (result["frames"] != params["frames"] or
                result["directory"] != f"reel/{WIDTH}-{SAMPLES}"):
            raise ValueError("Incomplete rendered batch")
    elif (result["native_frames"] != END or result["fps"] != FPS or
          result["links"] or set(result["angles"]) != set(KEYS)):
        raise ValueError("Check links, specimen tracks and duration")


def inspect(path):
    data = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-of", "json", "-show_entries",
        "stream=codec_name,width,height,nb_frames,avg_frame_rate,duration,pix_fmt,channels,sample_rate",
        str(path)]))["streams"]
    if (len(data) != 2 or data[1]["codec_name"] != "aac" or data[1]["channels"] != 2 or
            data[1]["sample_rate"] != "48000" or abs(float(data[1]["duration"]) - END/FPS) > .035):
        raise ValueError("Check AAC effects, duration and channel layout")
    v = data[0]
    if (v["codec_name"] != "h264" or v["pix_fmt"] != "yuv420p" or
            v["width"] != WIDTH or v["height"] != WIDTH*9//16 or
            int(v["nb_frames"]) != END or v["avg_frame_rate"] != f"{FPS}/1" or
            abs(float(v["duration"]) - END/FPS) > .001):
        raise ValueError(f"Incorrect reel parameters: {v}")
    if path.stat().st_size >= 24*1024*1024:
        raise ValueError("Video too large for the site")
    return v


def encode(studio):
    folder = studio / "reel" / f"{WIDTH}-{SAMPLES}"
    for i in range(1, END+1):
        with (folder/f"{i:04d}.png").open("rb") as src:
            header = src.read(24)
        if (header[:8] != b"\x89PNG\r\n\x1a\n" or
                struct.unpack(">2I", header[16:24]) != (WIDTH, WIDTH*9//16)):
            raise ValueError(f"Missing or missized frame {i}")
    with TemporaryDirectory(dir=studio) as scratch:
        path = Path(scratch) / VIDEO
        subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-xerror",
            "-framerate", str(FPS), "-start_number", "1", "-i", str(folder/"%04d.png"),
            "-i", str(studio/AUDIO), "-map", "0:v:0", "-map", "1:a:0", "-t", str(END/FPS),
            "-c:a", "aac", "-b:a", "192k", "-ar", "48000", "-ac", "2",
            "-c:v", "libx264", "-threads", "2",
            "-preset", "medium", "-crf", "15", "-g", str(LENGTH), "-sc_threshold", "0",
            "-maxrate", "8000k", "-bufsize", "8000k", "-movflags", "+faststart",
            "-pix_fmt", "yuv420p", "-metadata", "title=HEMOWORKS · Living Atlas", str(path)],
            check=True)
        print(inspect(path))
        path.replace(studio/VIDEO)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--from-scene", action="store_true", help=f"Use an edited {SCENE}")
    modes.add_argument("--encode-only", action="store_true", help="Use existing frames")
    modes.add_argument("--audit", action="store_true", help="Check all shots without rendering")
    parser.add_argument("--dry-run", action="store_true", help="Print jobs only")
    opt = parser.parse_args()
    base = Path(os.environ.get("HEMOWORKS_MODEL_HOME", HERE.parents[2]/"build"/"models"))
    jobs = [] if opt.encode_only else list(plan(opt.from_scene, opt.audit))
    if opt.dry_run:
        print(json.dumps(jobs, indent=2))
        return 0
    if not opt.audit and not (base.resolve()/"studio"/AUDIO).is_file():
        parser.error("Place Living-Atlas.wav from the Sound or Blender pack in the studio directory.")
    if jobs:
        import client
        status = asyncio.run(client.call(jobs, verify))
        if status:
            return status
    if not opt.audit:
        encode(base.resolve()/"studio")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
