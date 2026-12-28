"""Compatibility entry point for the Steam branding exporter.

Usage: python tools/make_capsules.py <extracted-HEMOWORKS> [output-directory].
Requires Node.js and ImageMagick 7. Runtime art is built by tools/art_assets.py.
"""
import argparse
from pathlib import Path
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("art", type=Path, help="HEMOWORKS inside the extracted art ZIP")
    parser.add_argument("output", type=Path, nargs="?", help="Defaults to build/steam/branding")
    args = parser.parse_args()
    cmd = ["node", str(Path(__file__).with_name("steam_media.mjs")), str(args.art)]
    if args.output:
        cmd.append(str(args.output))
    subprocess.run(cmd, check=True)


if __name__ == "__main__":
    main()
