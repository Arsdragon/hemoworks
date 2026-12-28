"""Edit the localized, unmodified game viewport into a 30 fps Steam trailer.

Run after tools/capture_reel.py. Requires ffmpeg with libx264 and ffprobe.
The game supplies the effects, title plate and existing CC0 music.
"""
from pathlib import Path
import argparse
import json
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
FPS, OUTRO = 30, 96
SHOTS = ['pulse', 'branch', 'plan', 'allergy', 'scan', 'clear', 'tumor']


def probe(file):
    args = ['ffprobe','-v','error','-show_entries',
            'stream=codec_name,codec_type,width,height,avg_frame_rate,duration,nb_frames,channels',
            '-of','json',str(file)]
    return {s['codec_type']:s for s in json.loads(subprocess.check_output(args))['streams']}


def render(source, target, lang, sample):
    base = ('sample-' if sample else 'game-') + lang
    video = source/(base+'.avi')
    metadata = probe(video)
    v = metadata['video']
    if v['avg_frame_rate']!='30/1' or v['width']*9!=v['height']*16 or 'audio' not in metadata:
        raise ValueError('Expect 16:9 30 fps Movie Writer footage with audio')
    log = (source/(base+'.log')).read_text(encoding='utf-8',errors='replace')
    ranges = re.findall(r'^CUT (\w+) (\d+) (\d+)',log,re.M)
    if [s[0] for s in ranges] != (SHOTS[:2] if sample else SHOTS) or 'REEL DONE '+lang+' true' not in log:
        raise ValueError('Missing or incomplete source footage')
    intervals = [(int(start)+1,int(end)-1) for _,start,end in ranges]
    for a,b in intervals:
        if not 0<=a<b<=int(v['nb_frames']):
            raise ValueError('Cut lies outside captured film')
    count = sum(b-a for a,b in intervals)
    duration = (count+OUTRO)/FPS
    plate = ROOT/'assets/branding/boot_splash.png'
    theme = ROOT/'assets/audio/music_tension.ogg'
    output = target/(('sample-' if sample else '')+'HEMOWORKS-Gameplay-'+lang.upper()+'.mp4')
    if output.exists():
        raise ValueError('Choose a fresh destination for '+output.name)
    sequence = '+'.join(f'between(n,{a},{b-1})' for a,b in intervals)
    video_chain = (f"[0:v]select='{sequence}',setpts=N/({FPS}*TB),"
                   "scale=1920:1080:flags=lanczos:in_range=full:out_range=tv:out_color_matrix=bt709,"
                   "setsar=1,format=yuv420p,fade=in:0:4,fade=out:" + str(count-8) + ":8[live]")
    card = (f"[1:v]trim=end_frame={OUTRO},setpts=N/({FPS}*TB),scale=1920:1080:flags=lanczos:out_color_matrix=bt709,"
            "setsar=1,format=yuv420p,fade=in:0:8,fade=out:79:17[card]")
    n = len(intervals)
    audio = [f"[0:a]asplit={n}"+''.join(f"[s{i}]" for i in range(n))]
    for i,(a,b) in enumerate(intervals):
        d = (b-a)/FPS
        audio.append(f"[s{i}]atrim=start={a/FPS:.8f}:end={b/FPS:.8f},asetpts=PTS-STARTPTS,"
                     f"afade=in:d=0.02,afade=out:st={d-0.045:.5f}:d=0.045[f{i}]")
    audio.append(''.join(f'[f{i}]' for i in range(n))+f'concat=n={n}:v=0:a=1,aresample=48000,volume=1.10[fx]')
    # Music is already part of the project. Use the same wave theme as the
    # game, continuous under cuts. There is no music in the effects track.
    audio.extend([
        f'[2:a]atrim=duration={duration:.8f},asetpts=PTS-STARTPTS,aresample=48000,'
        f'volume=0.78,afade=in:d=0.35,afade=out:st={duration-1.7:.8f}:d=1.7[theme]',
        '[theme][fx]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.87:level=0:latency=1[out]',
    ])
    graph = ';'.join([video_chain,card,'[live][card]concat=n=2:v=1:a=0[v]',*audio])
    cmd = ['ffmpeg','-hide_banner','-nostats','-loglevel','error','-n','-filter_complex_threads','2',
           '-i',str(video),'-loop','1','-framerate',str(FPS),'-i',str(plate),'-i',str(theme),
           '-filter_complex',graph,'-map','[v]','-map','[out]','-t',f'{duration:.8f}',
           '-r','30','-pix_fmt','yuv420p','-c:v','libx264','-threads','2','-preset','medium',
           '-crf','16','-maxrate','20M','-bufsize','36M','-g','60','-colorspace','bt709',
           '-color_primaries','bt709','-color_trc','bt709','-c:a','aac','-b:a','256k',
           '-ar','48000','-ac','2','-map_metadata','-1','-metadata','title=HEMOWORKS',
           '-metadata','artist=Arsdrako','-movflags','+faststart',str(output)]
    subprocess.run(cmd,check=True)
    encoded = probe(output)
    v,a = encoded['video'],encoded['audio']
    if (v['codec_name']!='h264' or v['width']!=1920 or v['height']!=1080
        or int(v['nb_frames'])!=count+OUTRO or a['codec_name']!='aac' or a['channels']!=2
        or abs(float(a['duration'])-duration)>0.06):
        raise ValueError('Encoded video failed length or format checks')
    print(f'{output}  {duration:.2f}s   {count+OUTRO} frames',flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--source',type=Path,required=True)
    p.add_argument('--dest',type=Path,required=True)
    p.add_argument('--lang',choices=['ru','en','both'],default='both')
    p.add_argument('--sample',action='store_true')
    args = p.parse_args()
    args.dest.mkdir(parents=True,exist_ok=True)
    for language in (['ru','en'] if args.lang=='both' else [args.lang]):
        render(args.source,args.dest,language,args.sample)


if __name__ == '__main__':
    main()
