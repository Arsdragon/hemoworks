"""Verify the packaged game art, or recreate it from the offline HEMOWORKS art collection."""
import argparse
import csv
from hashlib import sha256
from pathlib import Path
import subprocess
import sys
import zipfile

PROJECT = Path(__file__).resolve().parents[1]
MANIFEST = PROJECT / "tools/art-manifest.tsv"


def digest(path):
    return sha256(path.read_bytes()).hexdigest() if path.is_file() else None


def transcode(row, source, out):
    # Format conversion only. Mipmaps and game-side compression live in the .import files.
    out.parent.mkdir(exist_ok=True, parents=True)
    cmd = ["magick", "-limit", "thread", "1", "png:-", "-filter", "Lanczos",
           "-resize", row["resize"], "-depth", "8", "-strip"]
    if out.suffix == ".ico":
        cmd.extend(["-define", "icon:auto-resize=256,128,64,48,32,16"])
    elif out.suffix == ".webp":
        cmd.extend(["-quality", row["quality"]])
    elif out.suffix == ".png":
        cmd.extend(["-define", "png:compression-level=4"])
    subprocess.run(cmd + [str(out)], input=source, check=True)


def verify_files(rows, archive, out_dir):
    errors = []
    for row in rows:
        rel = row["output"]
        target = (out_dir / rel).resolve()
        if out_dir not in target.parents:
            raise ValueError("Output outside of art root")
        if archive is not None:
            member = "HEMOWORKS/" + row["source"]
            if archive.getinfo(member).file_size > 32 << 20:
                raise ValueError(f"Unexpected file size for {member}")
            data = archive.read(member)
            if sha256(data).hexdigest() != row["source_sha256"]:
                raise ValueError(f"Source does not match the manifest: {member}")
            transcode(row, data, target)
        if digest(target) != row["output_sha256"]:
            errors.append(rel)
    if errors:
        for file in errors:
            print(f"Missing or changed file: {file}", file=sys.stderr)
        if archive:
            print("Different ImageMagick or codec versions can change encoded bytes.", file=sys.stderr)
        sys.exit(1)
    print(f"Verified {len(rows)} outputs from {len({r['source'] for r in rows})} source illustrations.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--from-zip", type=Path, metavar="ART_ZIP",
                        help="Rebuild into build/art from HEMOWORKS-Art-236.zip using ImageMagick 7.")
    args = parser.parse_args()
    with MANIFEST.open(encoding="utf-8", newline="") as stream:
        rows = list(csv.DictReader(stream, delimiter="\t"))
    if not rows or len(set(r["output"] for r in rows)) != len(rows):
        raise ValueError("Empty manifest or duplicate destination")
    if args.from_zip:
        output = (PROJECT / "build" / "art").resolve()
        output.mkdir(parents=True, exist_ok=True)
        (output / ".gdignore").touch()
        with zipfile.ZipFile(args.from_zip) as z:
            verify_files(rows, z, output)
    else:
        verify_files(rows, None, PROJECT)


if __name__ == "__main__":
    main()
