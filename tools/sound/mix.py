"""Edit the six Sound recordings into HEMOWORKS cues. No synthesis or network calls.

Install NumPy, SciPy and FFmpeg. Use the WAV takes from HEMOWORKS-Sound.zip.
All coordinates in this edit list are seconds in the unmodified recordings.
"""
from pathlib import Path
import argparse
import hashlib
import json
import shutil
import subprocess
import numpy as np
from scipy import signal
from scipy.io import wavfile

RATE = 48000
PROJECT = Path(__file__).resolve().parents[2]
TAKES = {
    "atlas": "160383409fc3e81872e1dd63427dd13a1738e3e3520810b52e804e6160ef2dec",
    "build": "9f9de44b1b7afbce809d55a5eb301ab17546ff9c9a3b7d5f4c83202e15660e72",
    "colony": "4e97548e6fbe88693e9625c19a6540eaf948370b94c52dee46c9378dd7458d76",
    "current": "2c46ca37f7653eb9c0281037a874d88ce9d13a1d4a1c82e6b421bbb5a6eff369",
    "immune": "4c9b6e3a682639548cd2e7ac0e430674835ea4e451be380f4ccf038f7eae32c1",
    "lens": "bf21de818349198ff33d079fb4bb87e3284a5a093c62d68c38d65e8926af3b86",
}


def digest(file):
    return hashlib.sha256(file.read_bytes()).hexdigest()


def amp(db):
    return 10 ** (db / 20)


def db(n):
    return float(20*np.log10(max(n, 1.e-9)))


def rms(wave):
    return np.sqrt(np.mean(wave**2))


def norm(wave, peak, bed=None):
    if np.max(abs(wave)) < 1.e-7:
        raise ValueError("Empty clip")
    mult = amp(peak) / np.max(abs(wave))
    if bed is not None:
        mult = min(mult, amp(bed) / rms(wave))
    return wave * mult


def eq(wave, lo, hi):
    filt = signal.butter(2, (lo, hi), btype="bandpass", fs=RATE, output="sos")
    return signal.sosfiltfilt(filt, wave, axis=0)


def soften(wave, attack=.002, tail=.023):
    wave = wave.copy()
    for part, seconds in [(wave, attack), (wave[::-1], tail)]:
        n = min(len(part)//2, round(RATE * seconds))
        if n:
            part[:n] *= np.sin(np.linspace(0, np.pi/2, n))[:,None]**2
    return wave


def mix(duration, *events):
    # Events are (seconds, stereo clip, dB, optional pan).
    track = np.zeros((round(RATE * duration), 2))
    for pos, clip, gain, *pan in events:
        start = round(RATE * pos)
        if start < 0:
            clip, start = clip[-start:], 0
        count = min(len(clip), len(track) - start)
        if count < 1:
            raise ValueError("Cue outside the region")
        pair = np.array([1.,1.])
        if pan:
            pair = np.sqrt([1.-pan[0], 1.+pan[0]])
        track[start:start+count] += clip[:count] * pair * amp(gain)
    return track


def speed(wave, ratio=1):
    if ratio == 1:
        return wave
    return signal.resample_poly(wave, 1000, round(1000 * ratio), axis=0)


def write(file, wave, hz=RATE, mono=False):
    if hz != RATE:
        wave = signal.resample_poly(wave, hz, RATE, axis=0)
    if mono:
        wave = wave.mean(axis=1)
    if np.max(abs(wave)) > .985 or not np.isfinite(wave).all() or rms(wave) < .0008:
        raise ValueError("Check levels for " + file.name)
    file.parent.mkdir(parents=True, exist_ok=True)
    wavfile.write(file, hz, np.rint(wave * 32767).astype("<i2"))


def encode(src, dest):
    subprocess.run(["ffmpeg","-v","error","-n","-i",str(src),"-codec:a","libmp3lame",
                    "-q:a","2",str(dest)],check=True)
    # The decoder applies the gapless playback fields in the MP3 header.
    check = subprocess.check_output(["ffmpeg","-v","error","-xerror","-i",str(dest),
                                     "-f","s16le","-"])
    original = wavfile.read(src)[1]
    if abs(len(check)-original.nbytes) > 4608:
        raise ValueError("MP3 length mismatch for "+src.name)


def library(folder):
    source = {}
    for name, sha in TAKES.items():
        path = folder / (name+".wav")
        if digest(path) != sha:
            raise ValueError("Incorrect take for " + name)
        hz, x = wavfile.read(path)
        if hz != RATE or x.dtype != np.int16 or x.shape[1] != 2:
            raise ValueError("Expected stereo 48 kHz PCM")
        source[name] = x.astype(float)/32768

    def cut(key, a, b, ratio=1, lo=55, hi=11500, fade=.025):
        x = source[key][round(a*RATE):round(b*RATE)]
        z = soften(eq(speed(x,ratio),lo,hi), .0015, fade)
        return norm(z, -1.5, -12)

    # A heartbeat keeps two physical transients at the atrial and ventricular
    # contractions. The gel, ceramic and shell clicks also work as short layers.
    parts = {
        "pulse": cut("atlas",.01,.57,1,63,760,.20),
        "air": cut("atlas",3.33,5.25,.84,181,4500,.31),
        "shut": cut("atlas",5.92,6.10,.88,170),
        "drift": cut("atlas",9.36,11.86,.59,260,4700,.28),
        "ping": cut("atlas",11.92,12.32,.83,270,8100,.083),
        "flick": cut("atlas",15.13,15.48,.85,120),
        "split": cut("atlas",15.48,15.95,.78,85,7200),
        "drop": cut("build",.003,.295),
        "drip": cut("build",1.501,1.66,1.12),
        "tip": cut("build",3.003,3.184,.91),
        "bubble": cut("build",7.491,7.79,.74),
        "glass": cut("build",16.451,16.98,.86,250,8100),
        "pat": cut("colony",.11,.625,.87,129,6200),
        "crawl": cut("colony",.73,2.52,1.03,105,7200,.053),
        "wing": cut("colony",3.25,4.965,.74,340,7500,.24),
        "gulps": cut("colony",6.08,7.62,1.04,99,4600,.08),
        "sip": cut("colony",6.72,7.35,1.1),
        "call": cut("colony",9.01,11.91,1,40,5200,.25),
        "growl": cut("colony",12.02,14.95,1,40,7200,.22),
        "wave": cut("colony",15.01,17.92,1,52,8500,.24),
        "bead": cut("colony",18.212,18.375,1.03,130,7800),
        "tick": cut("colony",18.405,18.706,.81,115,6300),
        "snap": cut("colony",19.204,19.65,1.12),
        "beads": cut("colony",21.03,23.357,1.14,155,7600,.15),
        "spark": cut("colony",23.37,23.891,.78,150,6300),
        "dart": cut("immune",1.999,2.121,1.0,170,4900),
        "bolt": cut("immune",2.153,2.291,1.0,168,4700),
        "zap": cut("immune",2.32,2.465,1.0,184,5200),
        "rapid": cut("immune",.0,.581,1.13,210,6300),
        "crack": cut("immune",5.993,6.34,.83,165,5500),
        "ice": cut("immune",7.988,8.925,.95,182,8200,.17),
        "crush": cut("immune",9.991,10.281,.83,176,5800),
        "peel": cut("immune",12.004,12.492,1,110,7400),
        "splash": cut("immune",13.99,15.63,.93,90,6200,.2),
        "wash": cut("immune",16.03,17.586,1,69,9900,.14),
        "motor": cut("immune",17.972,19.47,.94,125,9200,.14),
        "open": cut("lens",.067,.902,1.28,85,7600,.083),
        "tap": cut("lens",2.388,2.54,.87,220,7700),
        "chime": cut("lens",4.837,6.39,.89,229,7900,.15),
        "key": cut("lens",9.596,9.742,1,290,7900),
        "stop": cut("lens",9.795,9.942,1,240,7900),
        "drill": cut("lens",11.96,13.23,.79,274,2900,.37),
        "teeth": cut("lens",14.556,16.351,.73,880,7300,.18),
        "drum": cut("lens",16.792,17.067,.96,60,2200,.086),
        "knock": cut("lens",17.094,18.53,1.01,70,2900,.21),
        "close": cut("lens",19.07,19.54,1.18,65,6200,.084),
    }
    # The current crosses the seam in the middle of continuous material. Equal
    # power over four seconds avoids a dip in the cabin while the game is idle.
    liquid = eq(source["current"], 52, 6500)
    liquid += eq(liquid, 390, 4100)*1.8
    n = 4*RATE
    cross = np.linspace(0, np.pi/2, n)[:,None]
    loop = liquid[-n:]*np.cos(cross) + liquid[:n]*np.sin(cross)
    parts["water"] = norm(np.vstack((loop,liquid[n:-n])), -8, -23.5)
    return parts


def layering(parts):
    def edit(length, *layers, peak=-7, level=-24, fade=.035):
        result = []
        for cue in layers:
            when, key, gain, *options = cue
            rate = options[0] if options else 1
            pan = options[1] if len(options)>1 else 0
            piece = speed(parts[key], rate)
            result.append((when, piece, gain, pan))
        wave = soften(mix(length,*result),.0025,fade)
        return norm(wave, peak, level)
    return edit


def gameplay(parts):
    edit = layering(parts)
    sounds = {}

    def add(key, duration, db_peak, *layers, level=-23.0, fade=.03):
        clip = edit(duration, *layers, peak=db_peak, level=level, fade=fade)
        parts[key] = sounds[key] = clip

    def variants(key, duration, peak, sets, level=-24):
        for i, stack in enumerate(sets,1):
            add(f"{key}_{i}",duration,peak,*stack,level=level)
        sounds[key] = sounds[key+"_1"]
        parts[key] = sounds[key]

    # Short building cues. An artery already has a distinct pitch in the game.
    variants("vessel_place", .154, -11, [
        [(0,"drip",-3,1.08),(.01,"key",-5,1.29)],
        [(0,"tip",-4,1.27),(.014,"tap",-5,1.34)],
        [(0,"bead",-6,1.38),(.012,"drip",-6,.92)]], -27)
    variants("place", .36, -7, [
        [(0,"drum",-3,.9),(.016,"drop",0,.89),(.058,"flick",-6,1.5)],
        [(0,"close",-3,1.25),(.045,"bubble",0,1.19),(.012,"tip",-8,1.04)],
        [(0,"bead",-7,.9),(.015,"drop",0,.75),(0,"knock",-2,1.34)]])
    variants("membrane_place", .218, -8, [
        [(0,"drum",-1,1.16),(.009,"bead",-2,.69),(.022,"tap",-9)],
        [(0,"drum",0,1.09),(.005,"tick",-3,1.46),(.01,"key",-10)]])
    add("remove",.295,-10,(0,"tap",-4),(.011,"drop",0,1.19),(.016,"open",-4,1.95))
    add("valve_close",.235,-9,(0,"shut",-1,.81),(.036,"drum",0,.73),(.073,"tip",-10))
    add("valve_open",.271,-12,(0,"key",-4),(.009,"open",-3,1.9),(.05,"drip",-3,.89))
    add("valve",.165,-10,(0,"stop",-1),(0,"drum",-4,1.18))
    add("organ_connected",.591,-12,(0,"bead",-3),(.027,"ping",-7,1.14),(.067,"chime",-1,1.18))
    add("organ_disconnected",.43,-10,(0,"tap",-2),(0,"close",-1,.82),(.07,"tick",-1,.73))
    variants("heartbeat", .393, -7, [
        [(0,"pulse",-8,.88),(.004,"drum",0,.86),(.163,"knock",-1,1.08)],
        [(0,"pulse",-8,.96),(.002,"drum",0,.92),(.181,"knock",-1,1.14)],
        [(0,"pulse",-8,1.01),(.006,"drum",0,.98),(.174,"knock",-1,1.18)]],-26)
    add("heart_skip",.56,-8,(0,"drum",0,.77),(.09,"heartbeat_1",-2),(.26,"stop",-4))
    # Preserve the short tails, spatial audio and existing polyphony caps.
    variants("shot",.137,-10,[
        [(0,"dart",-3,.81),(0,"bead",-3,1.29)],
        [(0,"bolt",-5,.87),(.003,"tip",-4,1.16)],
        [(0,"dart",-3,.94),(.002,"tap",-6,1.22)],
        [(0,"zap",-4,.87),(0,"bead",-4,1.48)]],-28.0)
    variants("burst",.29,-9,[
        [(0,"rapid",-3,1.3),(0,"drum",0,1.45),(.012,"flick",-2,1.22)],
        [(0,"peel",-3,1.2),(.025,"bolt",-4,1),(.1,"tip",-3)],
        [(0,"drum",-1,1.3),(.003,"zap",-3,.72),(.081,"dart",-8,.96)]],-27)
    variants("nk_lance",.56,-7,[
        [(0,"ice",-3,1.33),(0,"rapid",-3,.78),(.029,"ping",-3,1.24)],
        [(0,"rapid",0,.93),(.023,"spark",-5,1.28),(.061,"wing",-8,1.43)]],-23.5)
    variants("enemy_hit",.15,-11,[
        [(0,"key",-7),(0,"bead",0,.85)],
        [(0,"tip",-2,1.1),(0,"crush",-1,1.37)],
        [(0,"bead",-3,1.27),(.01,"drum",-1,1.21)],
        [(0,"stop",-4),(.005,"flick",0,1.31)]],-28.5)
    variants("wall_hit",.218,-10,[
        [(0,"crack",-4,.81),(.007,"drum",-1,.68)],
        [(0,"crush",-4,1.04),(.001,"drum",-1,1.05)],
        [(0,"peel",-4,1.26),(0,"knock",-1,.86)]],-26.5)
    variants("macrophage_bite",.268,-9,[
        [(0,"crush",-2,1.07),(.061,"tick",-3,1.28)],
        [(0,"snap",0,1.31),(.018,"ice",-2,1.22)],
        [(0,"peel",-1,1.11),(.044,"tip",0,.86)]],-25)
    variants("enemy_die",.296,-10,[
        [(0,"spark",-5,1.31),(.01,"flick",-3)],
        [(0,"ice",0,1.25),(.023,"tick",-4,1.1)],
        [(0,"peel",0,1.34),(.02,"drip",-4,.88)],
        [(0,"bead",0,.79),(0,"splash",-3,1.38)],
        [(0,"drop",-5,1.09),(0,"flick",0,1.25)]],-28)
    add("phage_inject",.34,-10,(0,"key",-4),(.007,"ping",-2,.89),(.073,"stop",-6,1.22),level=-27)
    add("infect",.417,-9,(0,"peel",-2,1.11),(.031,"splash",0,.85),(.044,"bolt",-5,.53))
    add("rupture",.655,-5,(0,"crack",-4),(.018,"splash",-1,.75),(.049,"ice",-4),level=-21)
    add("mould_burst",.87,-6,(0,"crush",-6,.83),(.011,"gulps",0,1.46),(.034,"ice",-5,.86),level=-21)
    add("sac_pop",.752,-6,(0,"peel",-4),(0,"splash",0,1.24),(.078,"spark",-7,1.21),level=-22)
    add("boss_roar",2.69,-3,(0,"drum",-3,.68),(0,"call",0,1.04),(.26,"growl",-5,1.1,.12),
        (.5,"ice",-11,.91,-.33),level=-17,fade=.25)
    add("boss_die",2.48,-3,(0,"growl",0,1.43),(.405,"wave",-2,1.28,-.12),
        (.074,"crack",-2,.68),(.84,"beads",-6,1.22,.16),level=-18,fade=.33)
    # The microscope uses separate low-volume mechanical cues.
    add("lab_open",.55,-10,(0,"open",0,1.24),(.26,"key",-6,1.09),level=-26)
    add("lab_close",.41,-10,(0,"tap",-2),(.024,"close",0,1.2),level=-26)
    add("lab_select",.19,-14,(0,"stop",-2,1.16),(.009,"drip",-7,.87),level=-30)
    add("lab_isolate",.52,-12,(0,"key",-3),(.011,"chime",-1,1.39),level=-27,fade=.11)
    add("lab_whole",.32,-12,(0,"stop",-3),(0,"open",0,1.97),level=-27,fade=.066)
    add("lab_freeze",.13,-13,(0,"stop",0),(.002,"drum",-8,1.1),level=-30)
    add("lab_resume",.17,-14,(0,"tap",0,1.34),(.008,"bead",-5,1.12),level=-30)
    return sounds


def specimens(parts):
    # Durations match the native Blender actions at 24 fps. Each cue has its
    # own edit, including asymmetric movement between the two key poses.
    shots = {
        "heart": (36, [( .039,"heartbeat_1",0),(.789,"heartbeat_2",0)]),
        "lung": (84, [(.015,"air",0,.89,-.21),(1.72,"air",-3,1.3,.24),(.48,"drift",-21,1.42)]),
        "gut": (60, [(.153,"gulps",0,.81,-.19),(1.71,"sip",-4,1.1,.19)]),
        "liver": (72, [(.07,"drift",-1,1.33),(.92,"flick",-3,.84,-.36),(1.42,"tick",-3,.71,.24)]),
        "membrane": (60, [(.035,"open",-2,.68),(1.07,"close",0,.8), (1.51,"bead",-3,.79)]),
        "mast_cell": (54, [(.29,"flick",-2,.76),(.69,"bubble",0),(.97,"wing",-6,1.59),(1.28,"tick",-3,1.26)]),
        "antibody_gland": (60, [(.31,"teeth",-3,1.38),(.91,"key",-1,.84),(1.5,"spark",0,1.39)]),
        "lymph_node": (72, [(.09,"beads",-2,.89,-.33),(1.42,"sip",-1,.88,.25),(1.89,"tip",-3,.93)]),
        "nerve_node": (36, [(.37,"ping",0,1.26,-.38),(.79,"chime",-1,1.29,.35)]),
        "pump": (36, [(.025,"drum",0,.78),(.253,"shut",-6,.84),(.779,"drum",0,.83),(1.01,"shut",-5,.87)]),
        "stem_cell": (84, [(.34,"wing",-3,1.0),(.75,"drift",-4,1.61),(1.62,"split",-2,.95), (2.43,"drip",-3,.7)]),
        "macrophage": (66, [(.156,"crawl",-4,1.2),(1.29,"snap",-2,.69),(1.727,"crush",-1,.77),(1.83,"sip",-4,.94)]),
        "complement": (48, [(.12,"teeth",-5,1.63),(.85,"crack",-4,.91), (1.228,"bead",-2,1.09)]),
        "spleen": (72, [(.16,"beads",-2,.79),(.91,"drum",0,1.12),(2.14,"close",-2,.92)]),
        "nk_cell": (48, [(.18,"open",-2,1.07),(.64,"key",-6,1.32),(1.06,"ice",-2,1.28),(1.133,"bolt",-5,.76)]),
        "vessel": (48, [(.06,"drift",0,2.0),(.247,"drum",-3,.88),(.53,"sip",-6,.93),(1.22,"tick",-5,.78)]),
        "artery": (36, [(.012,"pulse",0,.89),(.04,"air",-5,1.56),(.875,"pulse",-3,1.06)]),
        "valve": (72, [(.024,"drift",-11,1.61),(.763,"drum",-4,.74),(1.415,"valve_close",6),
                       (2.162,"valve_open",4),(2.329,"sip",-6,1.47)]),
        "spore_mite": (24, [(.01,"pat",0,1.4,-.23),(.141,"key",-3,1.25),(.491,"pat",-2,1.6,.33),(.844,"tap",-5,1.42)]),
        "driller": (48, [(.017,"drill",-5,.88),(.035,"motor",-2,.93),(.38,"crawl",-7,1.26),(1.69,"tap",-8,.84)]),
        "phage": (36, [(.035,"teeth",-1,1.71),(.429,"key",-3,1.1),(.812,"ping",-4,.89),(.899,"tap",-6,1.2)]),
        "spore_mother": (60, [(.018,"call",0,1.21),(.405,"crawl",-9,1.07),(1.723,"splash",-8,1.84)]),
        "spore_sac": (72, [(.16,"gulps",-1,1.01),(.952,"bubble",-3,.87),(1.651,"splash",0,1.45)]),
        "tumor": (84, [(.21,"growl",0,1.0),(.547,"drift",-3,1.61),(1.5,"pulse",-2,.68),(2.49,"sip",-1,.84)]),
        "mite_armor": (30, [(.038,"pat",-4,1.2),(.201,"crack",-1,1.27),(.698,"pat",-5,1.33),(.759,"crush",-1,1.26)]),
        "mite_fast": (18, [(.005,"pat",0,2.06),(.126,"stop",-5,1.32),(.372,"pat",-1,1.92),(.49,"stop",-7,1.59)]),
        "mite_split": (30, [(.018,"pat",-5,1.24),(.21,"flick",-2,1.37),(.721,"split",-3,1.32),(.87,"drip",-4,.9)]),
        "mite_regen": (30, [(.041,"teeth",-2,2.35),(.21,"drip",-2,.84),(.762,"chime",-6,1.8),(.822,"tip",-4,1.33)]),
    }
    edit = layering(parts)
    trim = {"driller":-3, "lung":-2, "liver":-2, "vessel":-3, "phage":-2,
            "nerve_node":-3, "mite_split":-2, "stem_cell":-2, "spore_sac":-1.5,
            "mast_cell":1, "mite_fast":1, "gut":1, "spleen":1}
    return {key: edit(frames/24, *events, peak=-9, level=-26, fade=.067) * amp(trim.get(key, 0))
            for key, (frames, events) in shots.items()}


def film(parts, loops):
    length = 18
    order = ("heart","lung","valve","driller","phage","mite_split")
    bed = parts["water"][RATE*2:RATE*(length+2)]
    events = [(0, bed, -6.5)]
    for i, key in enumerate(order):
        # The reel uses continuous frame numbers, even for the hidden rigs.
        start = i*3*RATE
        src = loops[key]
        clip = src[np.arange(start, start+3*RATE)%len(src)]
        events.append((i*3,soften(clip,.019,.092),0, -.13 if i%2 else .13))
        if i:
            events.append((i*3-.036,parts["key"],-25))
    events += [(.0,parts["open"],-25),(6.25,parts["beads"],-24,.27),
               (12.06,parts["wing"],-22,-.26),(17.65,parts["close"],-20)]
    return norm(soften(mix(length,*events),.028,.24),-2,-18.5)


def listen(parts, reel):
    # A short Sound-only listening reel, never shipped in the game data.
    events = [(0, reel, -1), (18,parts["water"],-4)]
    for index,name in enumerate(("vessel_place_1","vessel_place_2","vessel_place_3",
                                  "place_1","membrane_place_2","organ_connected")):
        events.append((18.24+index*.329, parts[name],2,-.55+.18*index))
    for pos,key,gain,pan in [(20.9,"valve_close",4,-.2),(21.34,"valve_open",4,.3),
                             (21.71,"sac_pop",1,-.38),(22.58,"burst_1",3,.56),
                             (22.81,"enemy_hit_3",5,-.35),(23.1,"shot_2",4,.42),
                             (23.31,"macrophage_bite_3",4,-.34),(23.63,"enemy_die_4",4,-.33),
                             (24.12,"boss_roar",-1,.17),(26.53,"nk_lance_2",4,-.67),
                             (26.77,"boss_die",-2,.19),(29.34,"lab_close",2,0)]:
        events.append((pos,parts[key],gain,pan))
    return norm(soften(mix(30,*events),.018,.38),-2,-19.5)


def produce(folder, out, install=False, mp3=True):
    if out.exists() and any(out.iterdir()):
        raise ValueError("Choose an empty output folder")
    parts = library(folder)
    fx = gameplay(parts)
    loops = specimens(parts)
    if len(loops) != 28:
        raise ValueError("Incomplete specimen library")
    scene = film(parts, loops)
    for name,wave in fx.items():
        write(out/"Game"/(name+".wav"), wave, 44100, True)
    for name,wave in loops.items():
        write(out/"Game/lab"/(name+".wav"), wave, 24000, True)
    write(out/"Current.wav", parts["water"])
    # A random Ogg stream serial would otherwise change checksums on every build.
    subprocess.run(["ffmpeg","-v","error","-n","-i",str(out/"Current.wav"),
                    "-codec:a","libvorbis","-q:a","5","-fflags","+bitexact",
                    str(out/"Game/current.ogg")],check=True)
    write(out/"Living-Atlas.wav",scene)
    write(out/"HEMOWORKS-Sound.wav",listen(parts, scene))
    if mp3:
        for name in ("Living-Atlas","HEMOWORKS-Sound"):
            encode(out/(name+".wav"), out/(name+".mp3"))
    if install:
        for src in (out/"Game").rglob("*"):
            if src.is_file():
                dest = PROJECT/"assets/audio"/src.relative_to(out/"Game")
                dest.parent.mkdir(parents=True,exist_ok=True)
                shutil.copyfile(src,dest)
    rows = {p.relative_to(out).as_posix():digest(p) for p in sorted(out.rglob("*")) if p.is_file()}
    (out/"edit.json").write_text(json.dumps(rows,indent=2)+"\n",encoding="utf-8")
    print(f"Checked {len(fx)} event samples, {len(loops)} loops, one environment and two mixes.")


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--takes",type=Path,required=True)
    cli.add_argument("--out",type=Path,required=True)
    cli.add_argument("--install",action="store_true",help="Replace audio in the game checkout")
    cli.add_argument("--no-mp3",action="store_true")
    args = cli.parse_args()
    produce(args.takes,args.out,args.install,not args.no_mp3)
