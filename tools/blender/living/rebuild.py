"""Rebuild one study, a selection or the complete Living Atlas over MCP stdio."""
import argparse
import asyncio
import json
from catalogue import ORDER, FIELD_PIXELS


def plan(names, release=False, from_masters=False, audit=False):
    """Batch the heavy renders to bound both working memory and tool duration."""
    yield "scene_info", {}
    for start in range(0, len(names), 4):
        batch = names[start:start + 4]
        if not from_masters and not audit:
            yield "make_models", dict(models=batch)
        yield "inspect_models", dict(models=batch)
        yield "verify_motion", dict(models=batch)
        if audit:
            continue
        yield "export_models", dict(models=batch)
        yield "render_models", dict(models=batch, view="portrait", size=896, samples=36)
        yield "render_models", dict(models=batch, view="field", size=512, samples=36)
        field = [key for key in batch if key in FIELD_PIXELS]
        if field:
            yield "render_motion", dict(models=field)
        if "valve" in batch:
            yield "render_models", dict(models=["valve"], view="field", size=512, samples=36, frame=37)
    if release:
        if not audit:
            yield "assemble_gallery", {}
        yield "gallery_check", {}
        if not audit:
            yield "gallery_render", dict(width=3400, samples=32)


def verify(tool, params, result):
    if tool == "scene_info":
        if not result["cycles"] or set(result["models"]) != set(ORDER):
            raise ValueError("Check Blender Cycles and the server catalogue.")
    elif tool in {"gallery_check", "assemble_gallery"}:
        if (result["external_links"] or set(result["specimens"]) != set(ORDER)
                or any(r["preview"] != [256, 256] for r in result["specimens"].values())):
            raise ValueError("Check gallery membership, linked data and asset previews.")
    elif "models" in params:
        if set(result) != set(params["models"]):
            raise ValueError("Incomplete batch returned by " + tool)
        for key, item in result.items():
            if tool == "inspect_models" and (item["nonmanifold_edges"] or item["degenerate"]
                                             or len(item["cameras"]) != 4 or item["actions"] < 1):
                raise ValueError("Check geometry, cameras and actions of " + key)
            if tool == "verify_motion" and not item["ok"]:
                raise ValueError("Check loop, deformation and framing of " + key)
            if tool == "render_motion" and (len(item["times"]) != 16 or item["pixels"] != FIELD_PIXELS[key]):
                raise ValueError("Check field animation of " + key)
            if tool == "export_models" and (item["glb_bytes"] <= 0 or item["duration"] <= 0):
                raise ValueError("Check animated GLB of " + key)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("models", nargs="*", help="Unique IDs from scene_info, e.g. heart valve")
    parser.add_argument("--release", action="store_true", help="All 28 models plus the gallery")
    parser.add_argument("--dry-run", action="store_true", help="Print jobs only, no Blender or MCP needed")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--from-masters", action="store_true", help="Keep existing individual .blend files")
    mode.add_argument("--audit", action="store_true", help="Read-only topology and motion checks")
    args = parser.parse_args()
    if args.release == bool(args.models):
        parser.error("Choose either --release or at least one model ID.")
    if not set(args.models) <= set(ORDER) or len(set(args.models)) != len(args.models):
        parser.error("Choose distinct models from " + ", ".join(ORDER))
    jobs = list(plan(ORDER if args.release else args.models, args.release, args.from_masters, args.audit))
    if args.dry_run:
        print(json.dumps(jobs, indent=2))
        return 0
    import client
    return asyncio.run(client.call(jobs, verify))


if __name__ == "__main__":
    raise SystemExit(main())
