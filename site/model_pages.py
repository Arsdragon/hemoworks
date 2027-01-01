"""Build the standalone and hosted bilingual lab from the game exports."""
import base64
import json
from html import escape
from pathlib import Path
import shutil
import sys
import media
import pages

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
sys.path.insert(0,str(PROJECT/"tools/blender/living"))
from catalogue import ORDER as NAMES


def read(path):
    return json.loads((PROJECT/path).read_text(encoding="utf-8"))


def catalogue(lang):
    units = read("data/organs.json")
    organisms = units["organs"] | units["vessels"] | read("data/enemies.json")["enemies"]
    strings = read("locale/models.json")
    rows = []
    for i, key in enumerate(NAMES):
        group = "BODY" if i < 15 else "BLOOD" if i < 18 else "INFECTION" if i < 24 else "ELITE"
        name = (strings["LAB_"+key.upper()][lang] if key.startswith("mite_") else organisms[key]["name_"+lang])
        hint = strings["LAB_HINT_"+key.upper()][lang]
        kb = round((PROJECT/"assets/models"/(key+".glb")).stat().st_size/1000)
        rows.append(dict(id=key, name=name, hint=hint, layer=strings["LAB_LAYER_"+key.upper()][lang], kb=kb, group=group.lower(),
                         family=strings["LAB_"+group][lang]))
    return rows


def assets(dest, offline=False):
    base = dest if offline else dest/"models"
    (base/"thumb").mkdir(exist_ok=True,parents=True)
    (base/"audio").mkdir(exist_ok=True,parents=True)
    for mood in ("reef","artery","mirror"):
        shutil.copyfile(PROJECT/f"assets/depth/{mood}.webp", base/f"{mood}.webp")
    for key in NAMES:
        shutil.copyfile(PROJECT/f"assets/audio/lab/{key}.wav", base/f"audio/{key}.wav")
        media.convert(PROJECT/f"assets/sculpt/{key}.png", base/f"thumb/{key}.webp", 236, 89)
    if offline:
        shutil.copytree(HERE/"static"/"models",dest,dirs_exist_ok=True)
        for font in ["Onest","Orbitron"]:
            shutil.copyfile(HERE/f"static/fonts/{font}.woff2", dest/(font+".woff2"))
            shutil.copyfile(HERE/f"static/fonts/{font}-OFL.txt", dest/(font+"-OFL.txt"))
        records = {key:base64.b64encode((PROJECT/f"assets/models/{key}.glb").read_bytes()).decode() for key in NAMES}
        (base/"local.js").write_text("window.HemoSamples="+json.dumps(records)+";\n",encoding="utf-8")
    else:
        for key in NAMES:
            shutil.copyfile(PROJECT/f"assets/models/{key}.glb",base/(key+".glb"))


def page(dest, info, en=False, offline=False):
    root = "../../" if en else "../"
    lang = "en" if en else "ru"
    L = lambda ru,eng: eng if en else ru
    base = "./" if offline else root+"models/"
    fonts = base if offline else root+"fonts/"
    model = "../GLB/" if offline else base
    home = (pages.url+("/en/" if en else "/")) if offline else "../"
    alt = (L("EN.html","RU.html") if offline else root+L("en/models/","models/"))
    launch = (pages.url+"/" if offline else root)+"play/?lang="+lang
    folder = dest if offline else (dest/"en/models" if en else dest/"models")
    folder.mkdir(exist_ok=True,parents=True)
    name = lang.upper()+".html" if offline else "index.html"
    rows = catalogue(lang)
    view = L("Лаборатория 3D","3D lab")
    reason = L("Вращайте объект, меняйте масштаб и изучайте движение по кадрам.","Rotate, zoom and study each motion frame by frame.")
    svg = pages.svg
    def icon(paths, cls=""):
        return f'<svg aria-hidden="true" class="ico {cls}" viewBox="0 0 24 24"><path d="{paths}"/></svg>'
    icons = [icon(p) for p in ("M5 12h14M12 5v14","M5 12h14",
        "M3 10a9 9 0 1 1 2 8M3 4v6h6",
        "M7 5h3v14H7zM14 5h3v14h-3z",
        "M5 5h14v14H5zM12 8v8M8 12h8",
        "M3 6l9-4 9 4v12l-9 4-9-4zM3 6l9 5 9-5M12 11v11")]
    cards = []
    for i,item in enumerate(rows):
        key = item["id"]
        caption = escape(item["name"], quote=True)
        sel = ' aria-current="true"' if i==0 else ""
        cards.append(f'<button class="sample" type="button" aria-label="{caption}" data-idx="{i}" data-group="{item["group"]}" title="{caption}"{sel}><img width="80" height="80" src="{base}thumb/{key}.webp" alt=""></button>')
    if offline:
        kit = f'<a href="../HEMOWORKS.blend" download="HEMOWORKS.blend">{icons[5]} Blender</a>'
        local = '<script src="./local.js" defer></script>'
    else:
        scene = info[pages.files["blend"]]["url"]
        pack = info[pages.files["models"]]["url"]
        kit = f'<a href="{scene}">{icons[5]} {L("Сцена Blender","Blender scene")}</a><a href="{pack}">{svg("folder")} {L("Все файлы","All files")} · ZIP</a>'
        local = ""
    meta = json.dumps(rows,ensure_ascii=False,separators=(",",":")).replace("<","\\u003c")
    html = f'''<!doctype html>
<html lang="{lang}"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>{view} · HEMOWORKS</title>
<meta name="theme-color" content="#070e1c">
<meta name="description" content="HEMOWORKS · {view}. {reason}">
<link rel="icon" href="{base}thumb/heart.webp" type="image/webp">
<style>@font-face{{font-family:Onest;src:url("{fonts}Onest.woff2") format("woff2");font-display:swap;font-weight:100 900}}
@font-face{{font-family:Orbitron;src:url("{fonts}Orbitron.woff2") format("woff2");font-display:swap;font-weight:400 900}}</style>
<link rel="stylesheet" href="{base}lab.css?v={pages.rev}">{local}
<script src="{base}glb.js?v={pages.rev}" defer></script><script src="{base}lab.js?v={pages.rev}" defer></script>
</head><body data-group="body" data-base="{base}" data-model="{model}" data-launch="{launch}">
{pages.sprite}
<header class="wrap"><a class="brand" href="{home}">{pages.wordmark}</a><span class="division"></span>
<span class="lab-title">{view}</span>
<a class="lang" id="language" hreflang="{L('en','ru')}" href="{alt}">{svg("globe")}{L('EN','RU')}</a>
<a class="home" href="{home}">{svg('prev')} {L('К игре','Game page')}</a></header>
<main class="wrap">
<div class="exhibit">
<section class="stage" aria-label="{view}">
<div class="dish">
<div class="ring"></div>
<img id="fallback" width="510" height="510" alt="{rows[0]['name']}" src="{base}thumb/heart.webp">
<canvas id="screen" width="700" height="700" role="img" aria-label="{rows[0]['name']}" tabindex="0" aria-describedby="gesture"></canvas>
</div>
<button id="prev" class="circle" aria-label="{L('Предыдущая модель','Previous model')}">{svg('prev')}</button>
<button id="next" class="circle" aria-label="{L('Следующая модель','Next model')}">{svg('next')}</button>
<div class="bottom"><button class="circle" data-3d id="minus" aria-label="{L('Отдалить','Zoom out')}">{icons[1]}</button>
<span id="gesture" role="status">{L("Загрузка модели…","Loading model…")}</span>
<button class="circle" data-3d id="plus" aria-label="{L('Приблизить','Zoom in')}">{icons[0]}</button></div>
</section>
<div class="heading" aria-live="polite" aria-atomic="true">
<div class="tag"><span id="family">{rows[0]["family"]}</span><span id="number">01 / 28</span></div>
<h1 id="organ">{rows[0]["name"]}</h1></div>
<div class="hint"><div class="reveal"><strong id="anatomy">{rows[0]["layer"]}</strong><button id="isolate" aria-pressed="false" data-3d>{L("Выделить","Isolate")}</button></div><p id="hint">{rows[0]["hint"]}</p></div>
<div class="controls">
<div class="timeline"><button id="pause" data-3d class="circle">{svg("play","start")}{icons[3]}</button>
<button id="listen" data-3d class="circle" aria-pressed="false" aria-label="{L("Слушать","Listen")}">
<svg class="ico" viewBox="0 0 24 24" aria-hidden="true"><path d="M3 9h4l5-4v14l-5-4H3z"/><path class="audible" d="M15.5 9a4 4 0 0 1 0 6M18.5 6a8 8 0 0 1 0 12"/><path class="silent" d="m16 10 5 5m-5 0 5-5"/></svg></button>
<audio id="voice" loop preload="none"></audio>
<div class="curve">
<svg id="trace" viewBox="0 0 240 24" preserveAspectRatio="none" aria-hidden="true"><polyline id="trackB"/><polyline id="trackA"/><line id="now" x1="0" x2="0" y1="0" y2="24"/></svg>
<input data-3d type="range" min="0" max="1000" value="0" id="position" aria-label="{L("Фаза движения","Animation phase")}" title="{L("Клавиши ← и → перемещают на один кадр","Use ← and → to move one frame")}"></div>
<output id="time" for="position">0 / 36</output></div>
<div class="angles">
<button id="above" data-3d>{icons[4]} {L("Сверху","Top view")}</button>
<button id="home" data-3d>{icons[2]} {L("Сбросить вид","Reset view")}</button>
</div></div>
<div class="actions">
<a id="glb" class="main-action" href="{model}heart.glb" download="heart.glb">{svg("save")} {L("Скачать GLB","Download GLB")} <small id="bytes"></small></a>
<a id="game" href="{launch}&amp;model=heart">{svg('play')} {L("В игре","In game")}</a></div>
</div>
<section class="rack" aria-labelledby="samples">
<div class="row"><h2 id="samples">{L("Все образцы","Specimens")}</h2><div class="files">{kit}</div></div>
<div class="cards">{''.join(cards)}</div>
</section>
</main><script type="application/json" id="catalogue">{meta}</script>
</body></html>'''
    (folder/name).write_text(html,encoding="utf-8")
