"""Verify the shipped Sound recordings against their GLB actions without Godot."""
from array import array
from hashlib import sha256
from pathlib import Path
import json
import re
import struct
import sys
import wave

BASE = Path(__file__).resolve().parents[2]
AUDIO = BASE/"assets/audio"
MODELS = BASE/"assets/models"


def clip_length(path):
    data = path.read_bytes()
    magic, version, total, n, kind = struct.unpack_from("<4sIII4s", data)
    if (magic, version, total, kind) != (b"glTF", 2, len(data), b"JSON"):
        raise ValueError(f"{path.name} is not a binary glTF 2.0 scene")
    doc = json.loads(data[20:20+n])
    action = next(c for c in doc["animations"] if c.get("name") == "Life")
    channel = next(c for c in action["channels"] if c["target"]["path"] == "weights")
    track = action["samplers"][channel["sampler"]]
    keys = doc["accessors"][track["input"]]
    count = keys["count"]-1
    if count < 1 or abs(keys["max"][0]*24-count) > .0001 or keys["min"] != [0]:
        raise ValueError(f"{path.name} needs a continuous 24 fps action")
    return count*1000


def check_wav(file, loop):
    with wave.open(str(file), "rb") as audio:
        hz = 24000 if loop else 44100
        if (audio.getnchannels(),audio.getsampwidth(),audio.getframerate()) != (1,2,hz):
            raise ValueError(f"{file.name} must be mono PCM16 at {hz} Hz")
        n = audio.getnframes()
        samples = array("h",audio.readframes(n))
    if sys.byteorder != "little":
        samples.byteswap()
    if not n or n != len(samples):
        raise ValueError(f"Truncated file {file.name}")
    if max(map(abs,samples)) >= 32767 or sum(s*s for s in samples)/n < 400:
        raise ValueError(f"Silent or clipped sample {file.name}")
    if max(abs(samples[0]),abs(samples[-1])) > 18:
        raise ValueError(f"Check start and release on {file.name}")
    if loop:
        length = clip_length(MODELS/(file.stem+".glb"))
        settings = Path(str(file)+".import").read_text(encoding="utf-8").splitlines()
        if n != length or "edit/loop_mode=2" not in settings or "compress/mode=0" not in settings:
            raise ValueError(f"{file.name} must loop in sync with its AnimationPlayer")
    return n


def main():
    rows = Path(__file__).with_name("game.sha256").read_text(encoding="utf-8").splitlines()
    loops, files, groups = set(), set(), {}
    count = 0
    for row in rows:
        digest, name = row.split(maxsplit=1)
        if not re.fullmatch(r"(?:(?:lab/)?[a-z0-9_]+[.]wav|current[.]ogg)", name) or name in files:
            raise ValueError("Invalid or duplicate sound manifest entry")
        files.add(name)
        file = AUDIO/name
        if file.is_symlink() or sha256(file.read_bytes()).hexdigest() != digest:
            raise ValueError(f"Check Sound take or edit for {name}")
        if name == "current.ogg":
            if not file.read_bytes().startswith(b"OggS") or "loop=true" not in Path(str(file)+".import").read_text().splitlines():
                raise ValueError("The current must loop")
            continue
        loop = name.startswith("lab/")
        count += check_wav(file, loop)
        if loop:
            loops.add(file.stem)
        elif match := re.fullmatch(r"(.+)_(\d+)", file.stem):
            groups.setdefault(match[1],set()).add(int(match[2]))
    expected = {p.stem for p in MODELS.glob("*.glb")}
    if loops != expected or len(loops)!=28 or len(files)!=96 or "current.ogg" not in files:
        raise ValueError("Incomplete Sound library")
    for group, indexes in groups.items():
        if group+".wav" not in files or indexes != set(range(1, max(indexes)+1)):
            raise ValueError(f"Variant set for {group} is incomplete")
    print(f"Sound OK · {len(files)} files · {len(loops)} loops at 24 fps · {len(groups)} variant sets · {count} samples")


if __name__ == "__main__":
    main()
