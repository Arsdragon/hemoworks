"""Check the generated static site, links and Web game against a local release."""
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urljoin, urlsplit
from zipfile import ZipFile
import argparse
import gzip
import json
import re
import subprocess
import build
import pages


class Page(HTMLParser):
    def __init__(self,path):
        super().__init__()
        self.ids, self.links, self.files, self.labels, self.hashes = set(), [], {}, [], []
        self.lang = None
        self.feed(path.read_text(encoding="utf-8"))
        self.close()

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if "id" in a:
            if a["id"] in self.ids:
                raise ValueError("Duplicate ID "+a["id"])
            self.ids.add(a["id"])
        if tag == "html":
            self.lang = a["lang"]
        if tag == "img" and "alt" not in a:
            raise ValueError("Missing alt text")
        if tag == "a" and "data-file" in a:
            self.files[a["download"]] = (int(a["data-size"]),a["href"])
        if "data-copy" in a:
            self.hashes.append(a["data-copy"])
        for k in ("aria-labelledby","aria-controls","aria-describedby"):
            self.labels.extend(a.get(k,"").split())
        for k in ("src","href","poster","srcset"):
            if a.get(k):
                self.links.append(a[k])


def check(dest, files):
    info,sums = build.manifest(files)
    if (dest/"SHA256SUMS.txt").read_text(encoding="utf-8") != sums:
        raise ValueError("Incorrect website checksum manifest")
    roots = ("index.html","en/index.html","play/index.html","art/index.html","en/art/index.html","models/index.html","en/models/index.html")
    docs = {key:Page(dest/key) for key in roots}
    count = 0
    for name,doc in docs.items():
        if doc.lang != ("en" if name.startswith("en/") else "ru"):
            raise ValueError("Missing language code for "+name)
        for label in doc.labels:
            if label not in doc.ids:
                raise ValueError(f"{name} has no {label} element")
        for link in doc.links:
            u = urlsplit(urljoin("https://site.invalid/"+name,link))
            if u.netloc != "site.invalid":
                if not link.startswith((pages.base, pages.url+"/")):
                    raise ValueError("Unexpected external destination "+link)
                continue
            rel = u.path.lstrip("/")
            if not rel or rel.endswith("/"):
                rel += "index.html"
            if not (dest/rel).is_file():
                raise ValueError(f"Bad reference in {name}: {link}")
            if u.fragment and rel in docs and u.fragment not in docs[rel].ids:
                raise ValueError(f"Missing fragment in {name}: {link}")
            count += 1
        if name in ("index.html","en/index.html"):
            if doc.files != {k:(v["size"],v["url"]) for k,v in info.items()}:
                raise ValueError("Incorrect release links on "+name)
            if sorted(doc.hashes) != sorted(v["sha256"] for v in info.values()):
                raise ValueError("Bad embedded checksum in "+name)
    print(f"{len(docs)} pages, {count} internal references, {len(info)} download links in each language")
    for css in dest.rglob("*.css"):
        for path in re.findall(r"url\(['\"]?([^'\"\)]+)", css.read_text(encoding="utf-8")):
            if not (css.parent/path).is_file():
                raise ValueError(f"Bad CSS resource in {css.name}: {path}")
    assets = json.loads((dest/"art/catalogue.js").read_text(encoding="utf-8").split(" = ",1)[1].strip()[:-1])
    counts = {len(set(x[f"chapter_{k}"] for x in assets)) for k in ("en","ru")}
    if counts != {20} or len(assets) != 236 or len(set(x["id"] for x in assets)) != 236:
        raise ValueError("Unexpected atlas size")
    for p in assets:
        for prefix in "mp":
            image = dest/"art/plates"/f"{prefix}{p['id']:03}.webp"
            if not p["ru"] or not p["en"] or image.read_bytes()[8:12] != b"WEBP":
                raise ValueError(f"Missing illustration or title for #{p['id']}")
    print("236 plate pairs with RU and EN titles")
    for lang in ("ru","en"):
        film = dest/f"game-{lang}.mp4"
        tracks = json.loads(subprocess.check_output(["ffprobe","-v","error","-of","json",
                            "-show_entries","stream=codec_name,width,height,duration",str(film)]))["streams"]
        if {x["codec_name"] for x in tracks} != {"h264","aac"} or abs(float(tracks[0]["duration"])-36.067)>0.05:
            raise ValueError(f"Bad video or audio for {lang}")
        subtitles = (dest/f"film-{lang}.vtt").read_text(encoding="utf-8")
        if not subtitles.startswith("WEBVTT") or subtitles.count("-->") != 8:
            raise ValueError("Missing captions")
    print("Both trailers and captions present")
    table = json.loads((dest/"play/data-map.js").read_text(encoding="utf-8").split(" = ",1)[1].strip()[:-1])
    with ZipFile(files/"HEMOWORKS-Web.zip") as game:
        for key in ("index.wasm","index.pck"):
            payload = b"".join((dest/"play/data"/file).read_bytes() for file in table[key]["parts"])
            data = gzip.decompress(payload)
            if data != game.read("HEMOWORKS-Web/"+key) or len(data) != table[key]["size"]:
                raise ValueError("Invalid game file "+key)
            print(f"{key} identical to Web ZIP, {len(data)} bytes")
    for path in dest.rglob("*"):
        if path.is_symlink() or path.name.startswith(".") or path.stat().st_size >= 24 * 1024 * 1024:
            raise ValueError(f"Invalid static asset {path.name}")
    clip = dest/"models/Living-Atlas.mp4"
    with ZipFile(files/pages.files["models"]) as pack:
        if clip.read_bytes() != pack.read("HEMOWORKS-Blender/Living-Atlas.mp4"):
            raise ValueError("The clip differs from the Blender pack")
    streams = json.loads(subprocess.check_output(["ffprobe","-v","error","-of","json",
        "-show_entries","stream=codec_name,width,height,nb_frames,duration,avg_frame_rate",clip]))["streams"]
    if (len(streams) != 2 or streams[1]["codec_name"] != "aac" or abs(float(streams[1]["duration"])-18.) > .04
            or streams[0]["codec_name"] != "h264" or streams[0]["nb_frames"] != "432"
            or streams[0]["avg_frame_rate"] != "24/1" or float(streams[0]["duration"]) != 18.0
            or (streams[0]["width"],streams[0]["height"]) != (1280,720)):
        raise ValueError("Check Living Atlas video and sound")
    for lang in ("ru", "en"):
        cues = (dest/f"models/living-{lang}.vtt").read_text(encoding="utf-8")
        if cues.count("-->") != 6 or "00:00:18.000" not in cues:
            raise ValueError("Missing video descriptions for " + lang)
    with ZipFile(files/pages.files["sound"]) as sounds:
        for ext in ("mp3","wav"):
            name = "HEMOWORKS-Sound."+ext
            if (dest/"models"/name).read_bytes() != sounds.read("HEMOWORKS-Sound/"+name):
                raise ValueError(f"Incorrect audio demo {name}")
    for key in build.model_pages.NAMES:
        game_audio = build.HERE.parent/f"assets/audio/lab/{key}.wav"
        if (dest/f"models/audio/{key}.wav").read_bytes() != game_audio.read_bytes():
            raise ValueError(f"Bad lab loop {key}")
        game_file = build.HERE.parent/"assets/models"/(key+".glb")
        if (dest/f"models/{key}.glb").read_bytes() != game_file.read_bytes():
            raise ValueError(f"Bad model export {key}")
    for name in ("models/glb.js","models/lab.js","client.js","play/player.js","art/atlas.js","art/catalogue.js","play/data-map.js"):
        subprocess.run(["node","--check",dest/name],check=True)
    subprocess.run(["node",build.HERE.parent/"tools/check_web_audio.mjs",dest/"play/index.js"],check=True)
    subprocess.run(["node",Path(__file__).with_name("stream_check.mjs"),dest,files],check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dom",action="store_true",help="Run offline DOM checks after npm ci --ignore-scripts --prefix site/tests")
    parser.add_argument("--files",type=Path,required=True)
    parser.add_argument("--site",type=Path,required=True)
    args=parser.parse_args()
    check(args.site.resolve(), args.files.resolve())
    if args.dom:
        subprocess.run(["node",Path(__file__).with_name("tests")/"models.mjs",args.site.resolve()],check=True)
        subprocess.run(["node",Path(__file__).with_name("tests")/"client.mjs",
                        args.site.resolve(),args.files.resolve()],check=True)
