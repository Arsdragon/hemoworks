"""Verify the installed bank and build the public Sound ZIP from an allowlist."""
import argparse
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZIP_DEFLATED
import hashlib
import wave
import mix

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[1]
TITLE = "HEMOWORKS-Sound"
GAME = PROJECT/"assets/audio"


def installed():
    rows = (HERE/"game.sha256").read_text(encoding="utf-8").splitlines()
    files = {}
    for entry in rows:
        digest, name = entry.split(maxsplit=1)
        file = GAME/name
        if name in files or file.is_symlink() or not file.resolve().is_relative_to(GAME) or mix.digest(file) != digest:
            raise ValueError(f"Unverified sound {name}")
        files[name] = file
    if len(files) != 96 or sum(n.startswith("lab/") for n in files) != 28:
        raise ValueError("Check number of events and loops")
    return files


def pcm(source, hz, channels, duration=None):
    with wave.open(str(source), "rb") as wav:
        if (wav.getframerate() != hz or wav.getnchannels() != channels or wav.getsampwidth() != 2 or
                duration is not None and abs(wav.getnframes()/hz - duration) > .0001):
            raise ValueError(f"Check WAV format and duration of {source.name}")


def pack(takes, edits, dest):
    files = installed()
    dest.mkdir(exist_ok=True,parents=True)
    master = dest/(TITLE+".zip")
    with TemporaryDirectory(dir=dest) as tmp:
        tmp = Path(tmp)
        planned = {"README.md":HERE/"README.md", "CREDITS.md":PROJECT/"CREDITS.md",
                   "tools/sound/game.sha256":HERE/"game.sha256","tools/sound/mix.py":HERE/"mix.py",
                   "tools/sound/pack.py":HERE/"pack.py","edit.json":edits/"edit.json"}
        for name, sha in mix.TAKES.items():
            src = takes/(name+".wav")
            if mix.digest(src) != sha:
                raise ValueError("Incorrect take for "+name)
            pcm(src,48000,2)
            planned["Takes/"+name+".wav"] = src
        for path, file in files.items():
            if mix.digest(file) != mix.digest(edits/"Game"/path):
                raise ValueError("Installed bank differs from edit "+path)
            planned["Game/"+path] = file
            if file.suffix == ".wav":
                pcm(file,24000 if path.startswith("lab/") else 44100,1)
                encoded = tmp/("lab-"+file.stem+".mp3" if path.startswith("lab/") else file.stem+".mp3")
                mix.encode(file,encoded)
                planned["MP3/"+str(Path(path).with_suffix(".mp3"))] = encoded
        for name, seconds in [(TITLE,30),("Living-Atlas",18),("Current",24)]:
            pcm(edits/(name+".wav"),48000,2,seconds)
            planned[name+".wav"] = edits/(name+".wav")
            if name=="Current":
                mix.encode(edits/(name+".wav"),tmp/"current.mp3")
                planned["MP3/current.mp3"] = tmp/"current.mp3"
            else:
                planned[name+".mp3"] = edits/(name+".mp3")
        checks = {name:mix.digest(file) for name,file in sorted(planned.items())}
        with ZipFile(tmp/master.name,"w",compression=ZIP_DEFLATED,compresslevel=5) as z:
            for name in checks:
                z.write(planned[name], TITLE+"/"+name)
            z.writestr(TITLE+"/SHA256SUMS.txt","".join(f"{h}  {n}\n" for n,h in checks.items()))
        with ZipFile(tmp/master.name) as z:
            for name, sha in checks.items():
                if hashlib.sha256(z.read(TITLE+"/"+name)).hexdigest() != sha:
                    raise ValueError("Verification failed for "+name)
        (tmp/master.name).replace(master)
    print(f"{len(checks)} files verified, {master.stat().st_size:,} bytes")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--takes",type=Path,required=True)
    cli.add_argument("--edits",type=Path,required=True)
    cli.add_argument("--dest",type=Path,required=True)
    opt = cli.parse_args()
    pack(opt.takes,opt.edits,opt.dest)
