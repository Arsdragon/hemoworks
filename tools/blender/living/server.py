"""HEMOWORKS Blender tools over MCP stdio. No socket or arbitrary Python endpoint."""
from pathlib import Path
import json
import os
import shutil
import subprocess
import tempfile

from mcp.server.fastmcp import FastMCP
from catalogue import ORDER as NAMES, FIELD_PIXELS
from reel_data import KEYS, END, LENGTH

HERE = Path(__file__).resolve().parent
OUT = Path(os.environ.get("HEMOWORKS_MODEL_HOME", HERE.parents[2] / "build" / "models")).resolve()
mcp = FastMCP("HEMOWORKS Blender", log_level="WARNING")


def run(action, models=None, **options):
    names = models or []
    if not set(names) <= set(NAMES) or len(set(names)) != len(names):
        raise ValueError("Use unique model IDs from scene_info.")
    if options.get("original") and not set(names) <= set(NAMES[:15]+NAMES[18:24]):
        raise ValueError("The seven new studies exist only in the living collection.")
    if action != "info" and not names:
        raise ValueError("Choose at least one model.")
    exe = shutil.which(os.environ.get("BLENDER", "blender"))
    if not exe:
        raise RuntimeError("Blender not found. Set BLENDER to the executable.")
    OUT.mkdir(exist_ok=True, parents=True)
    job = dict(action=action, names=names, output=str(OUT), **options)
    with tempfile.TemporaryDirectory(prefix="blender-mcp-", dir=OUT) as tmp:
        result = Path(tmp) / "result.json"
        log = Path(tmp) / "worker.log"
        cmd = [exe, "-b", "--factory-startup", "--disable-autoexec", "-t",
               str(max(1, min(32, int(os.environ.get("BLENDER_THREADS", 2))))),
               "--python-exit-code", "2", "-P", str(HERE / "worker.py"), "--",
               json.dumps(job), str(result)]
        with log.open("wb") as stream:
            p = subprocess.run(cmd, stdout=stream, stderr=subprocess.STDOUT, timeout=7200,
                               env=dict(os.environ, PYTHONDONTWRITEBYTECODE="1"))
        if p.returncode or not result.is_file():
            raise RuntimeError(log.read_text(encoding="utf-8", errors="replace")[-1750:])
        return json.loads(result.read_text(encoding="utf-8"))


@mcp.tool()
def scene_info() -> dict:
    """Inspect Blender, its render engines and the model IDs in this project."""
    return dict(models=NAMES, **run("info"))


@mcp.tool()
def make_models(models: list[str], original: bool = False) -> dict:
    """Build editable Blender files in the configured output directory. Original renders are isolated."""
    return run("make", models, original=original)


@mcp.tool()
def render_models(models: list[str], view: str = "sprite", size: int = 384, samples: int = 16,
                  frame: int = 1, original: bool = False) -> dict:
    """Render the saved models from the sprite, portrait, side or reverse camera, or use field for vivid game-size art."""
    if view not in ("sprite", "portrait", "side", "reverse", "field") or not 64 <= size <= 2048:
        raise ValueError("Unknown camera or unsupported size.")
    if original and view != "sprite":
        raise ValueError("The original pipeline has only the sprite camera.")
    if not 1 <= samples <= 512 or not 1 <= frame <= 240:
        raise ValueError("Invalid sample count or animation frame.")
    return run("render", models, view=view, size=size, samples=samples, frame=frame, original=original)


@mcp.tool()
def inspect_models(models: list[str], original: bool = False) -> dict:
    """Re-open files in a clean Blender process and inspect geometry and materials."""
    return run("inspect", models, original=original)


@mcp.tool()
def verify_motion(models: list[str]) -> dict:
    """Check all four cameras at every frame of the saved clips, loop closure and actual deformation."""
    return run("motion", models)


@mcp.tool()
def export_models(models: list[str], reduction: float = .115) -> dict:
    """Build portable animated glTF 2.0 binaries from the saved master meshes and their painted colours."""
    if not .05 <= reduction <= 1:
        raise ValueError("Choose a triangle fraction between 0.05 and 1.")
    return run("export", models, reduction=reduction)


@mcp.tool()
def render_motion(models: list[str], samples: int = 24) -> dict:
    """Bake a 4 by 4 action sheet for each of the 24 free-standing battlefield models."""
    if not set(models) <= FIELD_PIXELS.keys() or not 1 <= samples <= 128:
        raise ValueError("Choose field models and between 1 and 128 samples.")
    return run("motion_sheet", models, samples=samples)


@mcp.tool()
def assemble_gallery() -> dict:
    """Append all master meshes as independent collection assets to a portable, lit Blender exhibition."""
    return run("gallery", NAMES)


@mcp.tool()
def gallery_check() -> dict:
    """Re-open the exhibition in an empty Blender process and verify all animated collection assets."""
    return run("gallery_check", NAMES)


@mcp.tool()
def gallery_render(width: int = 1500, samples: int = 16, frame: int = 1) -> dict:
    """Render the assembled tabletop in Cycles."""
    if not 480 <= width <= 6144 or not 1 <= samples <= 512 or not 1 <= frame <= 240:
        raise ValueError("Invalid width, sample count or frame.")
    return run("gallery_render", NAMES, width=width, samples=samples, frame=frame)


@mcp.tool()
def assemble_reel() -> dict:
    """Create an editable six-shot turntable reel, with its own camera, coloured dial and keyed captions."""
    return run("reel", KEYS)


@mcp.tool()
def reel_check() -> dict:
    """Re-open the turntable project and verify every cut and the packed font."""
    return run("reel_check", KEYS)


@mcp.tool()
def reel_render(frames: list[int], width: int = 1280, samples: int = 12) -> dict:
    """Render up to one shot's worth of frames from the six-shot Blender timeline."""
    if not 1 <= len(frames) <= LENGTH or min(frames)<1 or max(frames)>END or len(set(frames))!=len(frames):
        raise ValueError(f"Choose 1 to {LENGTH} distinct frames in 1..{END}.")
    if not 320 <= width <= 2560 or width%32 or not 1 <= samples <= 128:
        raise ValueError("Invalid width, aspect ratio or sample count.")
    return run("reel_render",KEYS,frames=frames,width=width,samples=samples)


if __name__ == "__main__":
    mcp.run(transport="stdio")
