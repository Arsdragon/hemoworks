"""Reproduce the Blender pack in a source checkout after the MCP render tasks."""
from argparse import ArgumentParser
from hashlib import sha256
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZIP_DEFLATED
import json
import shutil
import sys
import struct
from catalogue import ORDER as NAMES, FIELD_PIXELS

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parents[2]
sys.path.insert(0,str(PROJECT/"site"))
import model_pages
import film

def digest(file):
    with file.open("rb") as src:
        h = sha256()
        for block in iter(lambda: src.read(1048576), b""):
            h.update(block)
    return h.hexdigest()


def populate(studio, update=False, require_match=True):
    """Stable Godot import metadata lives in Git, with the portable assets."""
    pairs = [(studio/"glb"/(key+".glb"),PROJECT/"assets/models"/(key+".glb")) for key in NAMES]
    pairs += [(studio/"field-512-1"/(key+".png"), PROJECT/"assets/sculpt"/(key+".png")) for key in NAMES]
    pairs.append((studio/"field-512-37/valve.png",PROJECT/"assets/sculpt/valve_shut.png"))
    pairs += [(studio/"motion"/(key+".png"), PROJECT/"assets/sculpt/motion"/(key+".png")) for key in FIELD_PIXELS]
    for src,dst in pairs:
        if not src.is_file() or src.stat().st_size==0:
            raise ValueError(f"Missing render or export {src.name}")
        if src.suffix == ".png":
            with src.open("rb") as png:
                signature = png.read(24)
            width = 4*FIELD_PIXELS[src.stem] if src.parent.name == "motion" else 512
            if (len(signature)!=24 or signature[:8]!=b"\x89PNG\r\n\x1a\n" or
                    struct.unpack(">2I",signature[16:24])!=(width,width)):
                raise ValueError("Unexpected field image dimensions: "+str(src))
        else:
            glb = src.read_bytes()
            magic,version,length,chars,kind = struct.unpack_from("<4sIII4s",glb)
            if (magic,version,length,kind)!=(b"glTF",2,len(glb),b"JSON"):
                raise ValueError("Invalid GLB: "+src.name)
            doc = json.loads(glb[20:20+chars])
            if doc["scenes"][0]["name"]!=src.stem or doc["animations"][0]["name"]!="Life":
                raise ValueError("Model or motion mismatch: "+src.name)
    for src,dst in pairs:
        if update:
            dst.parent.mkdir(exist_ok=True,parents=True)
            shutil.copyfile(src,dst)
        if require_match and (not dst.is_file() or digest(dst)!=digest(src)):
            raise ValueError(f"Run --install and reimport the project before packing {dst.name}.")
    print(f"Checked {len(pairs)} game assets")


def ready(file):
    if file.is_symlink() or not file.is_file() or file.stat().st_size==0:
        raise ValueError("Missing or unsafe file: "+str(file))
    return file


def pack(studio, dest, image):
    dest.mkdir(exist_ok=True,parents=True)
    master = ready(studio/"HEMOWORKS.blend")
    film.inspect(ready(studio/film.VIDEO))
    title = "HEMOWORKS-Blender"
    archive = dest/(title+".zip")
    tmp = dest/(title+".zip.tmp")
    if image.name!=str(image) or image.suffix.lower()!=".png":
        raise ValueError("Specify a gallery render by filename only.")
    with TemporaryDirectory() as work:
        viewer = Path(work)/"Viewer"
        model_pages.assets(viewer, True)
        for en in (False,True):
            model_pages.page(viewer, {}, en, True)
        planned = {
            "HEMOWORKS.blend":master, "Atlas.png":studio/image, "README.md":HERE/"README.md",
            film.SCENE:studio/film.SCENE, film.VIDEO:studio/film.VIDEO, film.AUDIO:studio/film.AUDIO,
            "assets/fonts/Onest.ttf":PROJECT/"assets/fonts/Onest.ttf",
            "assets/fonts/Onest-OFL.txt":PROJECT/"assets/fonts/Onest-OFL.txt",
            "CREDITS.md":PROJECT/"CREDITS.md", "tools/blender/make_sprites.py":HERE.parent/"make_sprites.py",
            "Field/valve_shut.png":studio/"field-512-37/valve.png",
        }
        for f in viewer.rglob("*"):
            if f.is_file():
                planned["Viewer/"+f.relative_to(viewer).as_posix()]=f
        for f in HERE.iterdir():
            if f.suffix==".py" and f.name!="package_models.py":
                planned["tools/blender/living/"+f.name]=f
        for key in NAMES:
            for folder, source, ext in [("Blender","","blend"),("GLB","glb","glb"),
                         ("Portrait","portrait-896-1","png"),("Field","field-512-1","png")]:
                planned[f"{folder}/{key}.{ext}"]=studio/source/f"{key}.{ext}"
        for key in FIELD_PIXELS:
            planned[f"Motion/{key}.png"]=studio/"motion"/(key+".png")
        checksums = {key:digest(ready(file)) for key,file in sorted(planned.items())}
        with ZipFile(tmp,"w",compression=ZIP_DEFLATED,compresslevel=5) as z:
            for key, file in sorted(planned.items()):
                z.write(file,title+"/"+key)
            z.writestr(title+"/SHA256SUMS.txt","".join(f"{h}  {n}\n" for n,h in checksums.items()))
        with ZipFile(tmp) as z:
            for key,h in checksums.items():
                if sha256(z.read(title+"/"+key)).hexdigest()!=h:
                    raise ValueError("Archive verification failed: "+key)
    tmp.replace(archive)
    shutil.copyfile(master,dest/master.name)
    print(f"Verified {len(checksums)} files. {archive.name} {archive.stat().st_size:,} bytes")
    print(master.name,digest(dest/master.name))


if __name__=="__main__":
    arg=ArgumentParser(description=__doc__)
    arg.add_argument("studio",type=Path,help="Directory containing the finished Blender masters")
    arg.add_argument("--install",action="store_true",help="Replace GLBs and field sprites in the game source")
    arg.add_argument("--dest",type=Path,help="Write the ZIP and standalone Blender scene here")
    arg.add_argument("--image",type=Path,default=Path("HEMOWORKS-3400-1.png"))
    opt=arg.parse_args()
    populate(opt.studio, opt.install)
    if opt.dest:
        pack(opt.studio, opt.dest, opt.image)
