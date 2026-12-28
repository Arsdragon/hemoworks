"""Record localized 1080p gameplay in a disposable project with Godot's Movie Writer.

Stage the capture outside this checkout. No Steamworks or account access.
Use a Godot 4.7.2 editor with a working graphics driver. The required replay
saves are produced once (headless) and reused for both language tracks.
"""
from pathlib import Path
import argparse
import os
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def run(cmd,env,folder,log):
    with log.open('w',encoding='utf-8') as stream:
        result = subprocess.run(cmd, cwd=folder, env=env, stdout=stream, stderr=subprocess.STDOUT)
    lines = log.read_text(encoding='utf-8', errors='replace')
    if result.returncode or 'ERROR:' in lines or 'REEL ERROR' in lines or 'leaked at exit' in lines:
        raise RuntimeError('Recording failed. Inspect ' + str(log))
    return lines


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--dest',type=Path,required=True)
    p.add_argument('--replays',type=Path)
    p.add_argument('--lang',choices=['ru','en','both'],default='both')
    p.add_argument('--sample',action='store_true')
    p.add_argument('--godot',default=os.environ.get('GODOT','godot'))
    args = p.parse_args()
    out = args.dest.resolve()
    if out.is_relative_to(ROOT):
        p.error('Record outside the project to avoid importing footage')
    out.mkdir(exist_ok=True,parents=True)
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        project = Path(tmp)/'game'
        project.mkdir()
        for name in ('data','locale','assets','scripts','shaders','scenes'):
            shutil.copytree(ROOT/name,project/name,ignore=shutil.ignore_patterns('steam'))
        for name in ('icon.png','icon.svg','icon.png.import','icon.svg.import','project.godot',
                     'tools/record_gameplay.gd','tools/steam_replay.gd'):
            (project/name).parent.mkdir(exist_ok=True)
            shutil.copy2(ROOT/name,project/name)
        (project/'override.cfg').write_text('[display]\nwindow/size/viewport_width=1920\n'
            'window/size/viewport_height=1080\n[editor]\nmovie_writer/mjpeg_quality=0.94\n',encoding='utf-8')
        home = Path(tmp)/'user'
        home.mkdir()
        source = args.replays.resolve() if args.replays else out/'replays'
        env = dict(os.environ, HEMOWORKS_QA='1', HEMOWORKS_REPLAYS=str(source), XDG_DATA_HOME=str(home),
                   APPDATA=str(home))
        if sys.platform=='darwin':
            env['HOME'] = str(home)
        cmd = [args.godot,'--path',str(project)]
        run([*cmd,'--headless','--import'],env,project,out/'import.log')
        if not args.replays:
            run([*cmd,'--headless','--fixed-fps','15','--script','res://tools/steam_replay.gd','--',
                 '--frames=95000'],env,project,out/'replays.log')
        for lang in (['ru','en'] if args.lang=='both' else [args.lang]):
            stem = ('sample-' if args.sample else 'game-') + lang
            file = out/(stem+'.avi')
            if file.exists():
                p.error(f'Choose a new output folder. Existing movie: {file}')
            script = [*cmd,'--disable-vsync','--fixed-fps','30','--write-movie',str(file),
                      '--script','res://tools/record_gameplay.gd','--','--frames=15000']
            if lang=='en':
                script.append('--en')
            if args.sample:
                script.append('--sample')
            print('Recording',lang,flush=True)
            lines = run(script,env,project,out/(stem+'.log'))
            if 'REEL DONE '+lang+' true' not in lines:
                raise ValueError('Capture interrupted')
            print(file,flush=True)


if __name__ == '__main__':
    main()
