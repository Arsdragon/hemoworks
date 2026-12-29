"""Assemble the local Steamworks handoff, optionally export two native depots.

This tool never authenticates, invokes SteamCMD, uploads, or sets a build live.
With no IDs it emits templates plus review material, never a runnable VDF.
"""
from pathlib import Path
import argparse
import csv
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
PLATFORMS = {
    'windows': ('Windows Desktop', 'HEMOWORKS.exe', 'windows_release_x86_64.exe', 'steam_api64.dll'),
    'linux': ('Linux', 'HEMOWORKS.x86_64', 'linux_release.x86_64', 'libsteam_api.so'),
}
REQUIRED_IDS = ('app_id', 'dlc_id', 'windows_depot', 'linux_depot')
BRANDING = {
    'header_capsule.png': (920,430), 'main_capsule.png': (1232,706),
    'small_capsule.png': (462,174), 'vertical_capsule.png': (748,896),
    'page_background.png': (1438,810), 'shortcut_icon.png': (256,256),
    'app_icon.jpg': (184,184), 'icon_512.png': (512,512),
    'library_capsule.png': (600,900), 'library_hero.png': (3840,1240),
    'library_logo.png': (1280,720), 'library_header.png': (920,430),
}
MEDIA_ORDER = ['01-airlock','09-tumor','10-clot','08-route','02-defence','11-arrhythmia',
               '04-allergy','12-forecast','03-ambush','07-wings','06-phage','05-waves']
DOCS = ('steam_checklist.md', 'store_page.md', 'privacy_policy.md')
NOTICES = ('CREDITS.md', 'assets/fonts/Onest-OFL.txt', 'licenses/music_cc0.txt')


def read(name):
    return json.loads((ROOT/name).read_text(encoding='utf-8'))


def write(dest, content):
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_text(content, encoding='utf-8')


def copy_file(src, dst):
    if not src.is_file() or src.is_symlink():
        raise ValueError(f'Missing or linked input: {src}')
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src, dst)


def ids(values):
    if not any(v is not None for v in values.values()):
        return {key: '@' + key.upper() + '@' for key in REQUIRED_IDS}
    if set(values) != set(REQUIRED_IDS) or not all(
            isinstance(s,str) and re.fullmatch(r'[1-9][0-9]{0,9}',s) and int(s) <= 4294967295
            for s in values.values()):
        raise ValueError('Supply all four valid positive IDs together, or omit all four for templates.')
    if values['app_id'] == values['dlc_id']:
        raise ValueError('The game and the DLC must be separate applications.')
    if values['linux_depot'] == values['windows_depot']:
        raise ValueError('A different depot is required for each platform.')
    return values


def scripts(dest, values):
    template = str(values['app_id']).startswith('@')
    suffix = '.vdf.in' if template else '.vdf'
    parts = ['"AppBuild"', '{', f'    "AppID" "{values["app_id"]}"',
             '    "Desc" "HEMOWORKS local review"', '    "Preview" "1"',
             '    "ContentRoot" "../content/"', '    "BuildOutput" "../output/"',
             '    "Depots"', '    {']
    for platform in PLATFORMS:
        depot = values[platform + '_depot']
        parts.extend([f'        "{depot}"', '        {', '            "FileMapping"', '            {',
                      f'                "LocalPath" "{platform}/*"', '                "DepotPath" "."',
                      '                "Recursive" "1"', '            }',
                      '            "FileExclusion" "steam_appid.txt"', '            "FileExclusion" "*.pdb"',
                      '            "FileExclusion" "*.log"', '        }'])
    write(dest/'scripts'/('app_build'+suffix), '\n'.join(parts+['    }','}', '']))
    for p in [dest/'output', *(dest/'content'/name for name in PLATFORMS)]:
        p.mkdir(parents=True, exist_ok=True)
    launch = [{'system':key,'architecture':'x86_64','executable':v[1],
               'depot':values[key+'_depot'],'arguments':''} for key,v in PLATFORMS.items()]
    write(dest/'review'/'launch.json',json.dumps({'game':values['app_id'],'supporter':values['dlc_id'],
          'launch_options':launch},indent=2)+'\n')


def review(dest):
    # Use a narrow allowlist. A wildcard JSON pattern would sync the support secret.
    slots = ['profile.json','achievements.json','autosave.json','save_manual.json',
             'save_lesson.json','save_return.json']
    slots.extend(f'practice_{key}.json' for key in read('data/practice.json'))
    for row in read('data/rehearsals.json'):
        if not re.fullmatch('[a-z_]+',row['id']):
            raise ValueError('Unexpected ward id')
        slots.append('practice_ward_' + row['id'] + '.json')
    with (dest/'review'/'auto-cloud.csv').open('w', encoding='utf-8-sig',newline='') as f:
        w = csv.writer(f)
        w.writerow(['Root','Subdirectory','Pattern','Recursive','OS','Linux root override'])
        for slot in slots:
            w.writerow(['WinAppDataRoaming','HEMOWORKS/steam/{64BitSteamID}',slot,'No','Cross-Platform','LinuxXdgDataHome'])
    achievements = read('data/achievements.json')['achievements']
    with (dest/'review'/'achievements.csv').open('w', encoding='utf-8-sig',newline='') as f:
        w = csv.writer(f)
        w.writerow(['API name','Name RU','Description RU','Name EN','Description EN','Earned icon','Locked icon'])
        for key, a in achievements.items():
            if not re.fullmatch('[A-Z0-9_]+',key):
                raise ValueError('Invalid achievement API name')
            fields = [a[k] for k in ('name_ru','desc_ru','name_en','desc_en')]
            if not all(value.strip() and value[0] not in '=+-@' for value in fields):
                raise ValueError('Missing or invalid localized text for '+key)
            w.writerow([key,*fields,key+'.jpg',key+'_locked.jpg'])
    for name in DOCS:
        copy_file(ROOT/'docs'/'steam'/name,dest/'review'/name)
    write(dest/'README.txt',
        'HEMOWORKS   /   Steamworks   /   LOCAL PREPARATION ONLY\n\n'
        'Начните с review/steam_checklist.md. Файлы CSV и JSON служат для сверки полей.\n'
        'В комплекте нет ключей, сборок для отправки или Steamworks SDK.\n'
        'Read review/steam_checklist.md first. CSV and JSON files are field maps for manual review.\n'
        'No keys, uploadable game builds or Steamworks SDK are distributed in this kit.\n'
        'https://github.com/Arsdragon/hemoworks\n')
    return achievements


def dimensions(path):
    # Read the PNG IHDR or JPEG SOF. Do not transcode the rendered game frames.
    with path.open('rb') as f:
        if path.suffix=='.png':
            header = f.read(24)
            if not header.startswith(b'\x89PNG\r\n\x1a\n') or header[12:16]!=b'IHDR':
                raise ValueError(f'Not a PNG: {path}')
            return struct.unpack('>II',header[16:])
        if f.read(2) != b'\xff\xd8':
            raise ValueError(f'Not a JPEG: {path}')
        while f.read(1) == b'\xff':
            marker = f.read(1)
            while marker == b'\xff':
                marker = f.read(1)
            length = int.from_bytes(f.read(2),'big')
            if length < 2:
                break
            if marker in (b'\xc0',b'\xc1',b'\xc2'):
                h,w = struct.unpack('>HH',f.read(5)[1:])
                return w,h
            f.seek(length-2,1)
    raise ValueError(f'Unsupported image: {path}')


def media(dest, src, achievements):
    required = {Path('branding')/key: size for key,size in BRANDING.items()}
    for key in achievements:
        for ext in ['.jpg','_locked.jpg']:
            required[Path('achievements')/(key+ext)] = (256,256)
    for lang in ['ru','en']:
        for key in MEDIA_ORDER:
            required[Path('screenshots')/lang/(key+'.jpg')] = (1920,1080)
    for name, expected in required.items():
        if dimensions(src/name) != expected:
            raise ValueError(f'{name} must be {expected}')
        copy_file(src/name,dest/name)
    write(dest/'review'/'screenshot-order.txt','\n'.join(key+'.jpg' for key in MEDIA_ORDER)+'\n')
    print(f'{len(required)} checked images')


def stage(dest, values, runtime):
    if any(not v.isdecimal() for v in values.values()):
        raise ValueError('Unassigned IDs cannot be used to create an export.')
    if any('"' in p or '\n' in p for p in [runtime.as_posix(),dest.as_posix()]):
        raise ValueError('Unexpected quote or newline in a path')
    for _, _, template, library in PLATFORMS.values():
        for file in (template,library,'GodotSteam-LICENSE.txt'):
            src = runtime/file
            if not src.is_file() or src.is_symlink() or not src.stat().st_size:
                raise ValueError(f'Missing native module distribution input {file}')
    project = dest/'project'
    project.mkdir()
    for name in ('scenes','scripts','shaders','data','locale','assets'):
        def ignore(folder, names):
            if Path(folder)==ROOT/'assets'/'branding':
                return {'steam'}
            return {s for s in names if s.startswith('.') or s.endswith(('.key','.pem','.pfx','.jks','.log','.sqlite'))}
        for item in (ROOT/name).rglob('*'):
            if item.is_symlink():
                raise ValueError('Linked files may not be staged')
        shutil.copytree(ROOT/name,project/name,ignore=ignore)
    for name in ('icon.png','icon.svg','icon.png.import','icon.svg.import'):
        copy_file(ROOT/name,project/name)
    cfg = read('data/support.json')
    cfg.update(steam_app_id=int(values['app_id']),supporter_dlc_app_id=int(values['dlc_id']))
    write(project/'data/support.json',json.dumps(cfg,indent=2)+'\n')
    # GodotSteam module on Godot 4.7.x. Unmodified editor, custom release templates.
    config = (ROOT/'project.godot').read_text(encoding='utf-8')
    config = config.replace('config/custom_user_dir_name="HEMOWORKS"','config/custom_user_dir_name="HEMOWORKS/steam/bootstrap"')
    if 'config/custom_user_dir_name="HEMOWORKS/steam/bootstrap"' not in config:
        raise ValueError('Missing isolated Steam startup directory')
    write(project/'project.godot',config+'\n[steam]\n\ninitialization/app_data/app_id='+values['app_id']+
          '\ninitialization/processes/initialize_on_startup=false\ninitialization/processes/embed_callbacks=true\n')
    presets = (ROOT/'export_presets.cfg').read_text(encoding='utf-8').split('[preset.2]')[0]
    if presets.count('custom_features=""') != 2 or presets.count('custom_template/release=""')!=2:
        raise ValueError('Desktop presets changed. Review preset order.')
    presets = presets.replace('custom_features=""','custom_features="steam"')
    for _,_,template,_ in PLATFORMS.values():
        presets = presets.replace('custom_template/release=""',
                                  f'custom_template/release="{(runtime/template).as_posix()}"',1)
    write(project/'export_presets.cfg',presets)
    return project


def export(dest, project, runtime, godot):
    with tempfile.TemporaryDirectory(dir=dest) as temp:
        args = [godot,'--headless','--path',str(project)]
        env = dict(os.environ, APPDATA=temp, XDG_DATA_HOME=temp, HEMOWORKS_QA='1')
        subprocess.run([*args,'--import'],env=env,check=True)
        notice = Path(temp)/'Godot.txt'
        subprocess.run([godot,'--headless','--script',str(ROOT/'tools/export_notices.gd'),
                        '--',str(notice)],cwd=temp,env=env,check=True)
        for kind, (preset, binary, _, library) in PLATFORMS.items():
            folder = dest/'content'/kind
            exe = folder/binary
            subprocess.run([*args,'--export-release',preset,str(exe)],env=env,check=True)
            if not exe.is_file() or not exe.stat().st_size:
                raise ValueError('No executable produced')
            if kind == 'linux':
                exe.chmod(0o755)
            copy_file(runtime/library, folder/library)
            copy_file(notice,folder/'licenses/Godot.txt')
            copy_file(runtime/'GodotSteam-LICENSE.txt',folder/'licenses/GodotSteam-LICENSE.txt')
            for name in NOTICES:
                copy_file(ROOT/name,folder/name)
            expected = {binary,library,'licenses/Godot.txt','licenses/GodotSteam-LICENSE.txt',*NOTICES}
            for path in folder.rglob('*'):
                if path.is_symlink() or (path.is_file() and path.relative_to(folder).as_posix() not in expected):
                    raise ValueError(f'Unexpected depot file {path.name}. Inspect before proceeding.')


def bundle(dest, target):
    # No SDKs, exports, staging paths or account IDs in the public handoff.
    if not (dest/'scripts/app_build.vdf.in').is_file() or target.exists():
        raise ValueError('The public bundle requires placeholders and a new archive name')
    selected = [dest/'README.txt',dest/'scripts/app_build.vdf.in']
    for category in ['review','branding','screenshots','achievements']:
        selected.extend(sorted(f for f in (dest/category).rglob('*') if f.is_file()))
    selected.sort()
    target.parent.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(target,'x',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
        prefix = 'HEMOWORKS-Steam-Prep/'
        lines = []
        for f in selected:
            key = f.relative_to(dest).as_posix()
            if f.is_symlink() or f.suffix not in {'.md','.in','.csv','.json','.txt','.png','.jpg'}:
                raise ValueError(f'Unexpected public file {key}')
            lines.append(hashlib.sha256(f.read_bytes()).hexdigest()+'  '+key)
            z.write(f,prefix+key)
        z.writestr(prefix+'SHA256SUMS.txt','\n'.join(lines)+'\n')
    with zipfile.ZipFile(target) as z:
        if z.testzip():
            raise ValueError('Archive readback failed')


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--out',type=Path,required=True,help='New, empty directory outside the source checkout')
    p.add_argument('--media',type=Path,help='Folder containing branding, achievements and screenshots/{ru,en}')
    p.add_argument('--zip',type=Path,help='New archive for a public kit with placeholder IDs')
    p.add_argument('--runtime',type=Path,help='Local native GodotSteam templates and redistributable libraries')
    p.add_argument('--godot',default=os.getenv('GODOT','godot'))
    for key in REQUIRED_IDS:
        p.add_argument('--'+key.replace('_','-'))
    args = p.parse_args()
    dest = args.out.resolve()
    try:
        values = ids({k:getattr(args,k) for k in REQUIRED_IDS})
        if dest.is_relative_to(ROOT) or (dest.exists() and (not dest.is_dir() or any(dest.iterdir()))):
            raise ValueError('Choose a new or empty staging folder outside the project')
        if args.zip and (args.runtime or args.app_id or not args.media):
            raise ValueError('Use --zip only with --media and no IDs or runtime')
        if args.runtime and not args.app_id:
            raise ValueError('No native exports without assigned IDs')
        if read('data/support.json').get('steam_app_id') != 0 or read('data/support.json').get('supporter_dlc_app_id') != 0:
            raise ValueError('Keep the shared project free of Steam IDs')
        dest.mkdir(parents=True,exist_ok=True)
        scripts(dest,values)
        achievements = review(dest)
        if args.media:
            media(dest,args.media.resolve(),achievements)
        if args.runtime:
            runtime = args.runtime.resolve()
            staged = stage(dest,values,runtime)
            export(dest,staged,runtime,args.godot)
        if args.zip:
            bundle(dest,args.zip.resolve())
        print(f'Prepared local review in {dest}. No connection to Steamworks.')
    except (ValueError,OSError,subprocess.CalledProcessError) as error:
        p.error(str(error))


if __name__ == '__main__':
    main()
