"""Bilingual static pages. File sizes and digests come from the release artifacts."""
from pathlib import Path

here = Path(__file__).resolve().parent
base = "https://github.com/Arsdragon/hemoworks"
rev = "v0.3.1-rc.3"
sources = base
guide = base + "/blob/" + rev + "/docs/visual-remake/README.md"
release = base + "/releases/tag/" + rev
url = "https://hemoworks.mysticdough256.chatgpt.site"
files = {
    "windows":"HEMOWORKS-Windows.zip", "android":"HEMOWORKS-Android.apk",
    "linux":"HEMOWORKS-Linux.zip", "arm":"HEMOWORKS-Linux-ARM64.zip",
    "web":"HEMOWORKS-Web.zip", "source":"HEMOWORKS-Source.zip",
    "artbook":"HEMOWORKS-Artbook.pdf", "art":"HEMOWORKS-Art-236.zip",
    "blend":"HEMOWORKS.blend", "models":"HEMOWORKS-Blender.zip",
    "sound":"HEMOWORKS-Sound.zip",
    "studio":"HEMOWORKS-Studio.zip", "steam":"HEMOWORKS-Steam-Prep.zip",
    "filmru":"HEMOWORKS-Gameplay-RU.mp4", "filmen":"HEMOWORKS-Gameplay-EN.mp4"
}

svgs={
'globe':'<circle cx="12" cy="12" r="9.3"/><ellipse cx="12" cy="12" rx="4" ry="9.3"/><path d="M3 12h18"/>',
'network':'<circle cx="12" cy="12" r="9.6"/><ellipse cx="12" cy="12" rx="4.35" ry="9.6"/><path d="M3 8.5h18M3 15.5h18"/>',
'down':'<path d="m6 9 6 6 6-6"/>',
'prev':'<path d="m14.5 5.5-6.5 6.5 6.5 6.5"/>',
'next':'<path d="m9.5 5.5 6.5 6.5-6.5 6.5"/>',
'close':'<path d="M5.5 5.5l13 13m-13 0 13-13"/>',
'menu':'<path d="M3 6h18M3 12h18M3 18h18"/>',
'shield':'<path d="M12 2.2c2 1.8 5.5 3.1 8.1 3.2V12c0 5-5.1 8.8-8.1 9.9C9 20.8 3.9 17 3.9 12V5.4C6.5 5.3 10 4 12 2.2Z"/><path d="m8.8 11.7 2.2 2.2 4.4-4.5"/>',
'cloud':'<path d="M6.4 18.6C3.8 18.5 2 16.5 2 14s1.7-4.4 4-4.8C6 5.8 8.6 3.6 12.1 3.6c3.4 0 6.3 2.6 6.4 6.1A4.4 4.4 0 0 1 22 14c0 2.5-1.8 4.4-4.5 4.6M12 10.8v10M8.8 17.5l3.2 3.4 3.2-3.4"/>',
'save':'<path d="M3.5 15.3v3.4a2 2 0 0 0 2 2h13a2 2 0 0 0 2-2v-3.4M12 3.5v12m-4.6-4.6 4.6 4.6 4.6-4.6"/>',
'play':'<path d="M6.1 4.6a1.6 1.6 0 0 1 2.45-1.36l12 7.38a1.63 1.63 0 0 1 0 2.76l-12 7.38A1.6 1.6 0 0 1 6.1 19.4Z" fill="currentColor" stroke="none"/>',
'view':'<path d="M8.5 4H4v4.5M15.5 4H20v4.5M8.5 20H4v-4.5M15.5 20H20v-4.5"/>',
'copy':'<rect x="8" y="8" width="12.3" height="13" rx="2"/><path d="M4.6 16H4a1.6 1.6 0 0 1-1.5-1.6V4.5a2 2 0 0 1 2-2h9.9A1.6 1.6 0 0 1 16 4v.6"/>',
'code':'<path d="m7.5 6.5-5.5 5.5 5.5 5.5M16.5 6.5l5.5 5.5-5.5 5.5M14 4l-4 16"/>',
'add':'<path d="M5 12h14m-7-7v14"/>',
'disc':'<path d="M2 5c4-2 7-2 10 .1C15 3 18 3 22 5v15c-4-2-7-2-10 .1C9 18 6 18 2 20ZM12 5v15"/>',
'ok':'<path d="M4.5 12.5 10 18l10-11"/>',
'folder':'<path d="M2.5 7.5A2.5 2.5 0 0 1 5 5h5l2 2h7.5a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-15a2 2 0 0 1-2-2Z"/>',
}
for name in ['windows11','android','linux','github']:
 p=(here/'icons'/(name+'.svg')).read_text()
 svgs[name.replace('11','')]='<g fill="currentColor" stroke="none">'+p[p.index('<path'):p.rindex('</svg>')]+'</g>'
def svg(k,c=''):
 return f'<svg aria-hidden="true" class="ico {c}" width="24" height="24"><use href="#i-{k}"/></svg>'
sprite='<svg aria-hidden="true" class="symbols" xmlns="http://www.w3.org/2000/svg"><defs>'+''.join('<symbol id="i-'+k+'" viewBox="0 0 24 24">'+v+'</symbol>' for k,v in svgs.items())+'</defs></svg>'
mark='''<svg class="heart-mark" width="40" height="38" viewBox="0 0 44 39" aria-hidden="true">
<path d="M22 37.5 5.2 21.6C-4.7 12.5 2.2-1.9 14.1 1.2c3.1.8 5.8 2.5 7.9 5.5 2.1-3 4.8-4.7 7.9-5.5C41.8-1.9 48.7 12.5 38.8 21.6Z" fill="currentColor"/>
<path d="M1 19h11.3l3.2-5.5 4.9 12.2 4.3-17L28 19h15" fill="none" stroke="#080d1d" stroke-linecap="round" stroke-linejoin="round" stroke-width="2.65"/>
</svg>'''
wordmark=mark+'<span class="brand-name">HEMOWORKS</span>'
heartline='''<svg class="trace" width="60" height="22" viewBox="0 0 60 22" fill="none" aria-hidden="true"><path d="M1 12H16L20 7 25 19 31 1.5 36 15 40 11H59" stroke="currentColor" stroke-linecap="round" stroke-linejoin="round" stroke-width="1.8"/></svg>'''
def sound_preview(wav, en):
    """Render the sampler's stereo peak envelope at build time. No client audio fetch."""
    from array import array
    import sys
    import wave
    bars = 180
    strokes = []
    with wave.open(str(wav), "rb") as src:
        rate = src.getframerate()
        if (rate,src.getsampwidth(),src.getnchannels(),src.getnframes()) != (48000,2,2,30*48000):
            raise ValueError("Expected the 30-second stereo Sound reel")
        for i in range(bars):
            data = array("h", src.readframes(src.getnframes()//bars))
            if sys.byteorder != "little":
                data.byteswap()
            peak = max(max(data), -min(data))
            height = max(1, round(41 * (peak/32768)**.55))
            strokes.append(f"M{i*4+2} {44-height}v{height*2}")
    wave_svg = f'''<svg class="sound-wave" viewBox="0 0 720 88" aria-hidden="true" focusable="false">
<defs><linearGradient id="playhead"><stop offset="0" stop-color="#ff94b0"/><stop class="sound-now" offset="0" stop-color="#ffce91"/><stop class="sound-now" offset="0" stop-color="#62eed4"/><stop offset="1" stop-color="#72cdff"/></linearGradient></defs>
<path stroke="url(#playhead)" fill="none" stroke-width="2.6" stroke-linecap="round" d="{"".join(strokes)}"/></svg>'''
    cues = [
        (0,"Сердце","Heart"), (3,"Лёгкое","Lung"), (6,"Клапан","Valve"),
        (9,"Бурильщик","Driller"), (12,"Фаг","Phage"), (15,"Деление","Fission"),
        (18,"Постройка","Building"), (22,"Бой","Combat"), (24,"Споровая Мать","Spore Mother")
    ]
    title = "Play from this sound" if en else "Слушать с этого звука"
    buttons = "".join(f'<button type="button" aria-controls="sound-reel" data-at="{at}"><span>0:{int(at):02d}</span> {english if en else russian}</button>'
                      for at,russian,english in cues)
    return wave_svg,f'<div class="sound-cues" role="group" aria-label="{title}" hidden>{buttons}</div>'


def page(dest, info, en=False):
 wave_svg,sound_cues=sound_preview(dest/'models/HEMOWORKS-Sound.wav',en)
 lang='en' if en else 'ru'
 root='../' if en else './'
 def L(r,e):return e if en else r
 media=root+'img/'
 labels={'windows':'Windows','android':'Android','linux':'Linux','arm':'Linux ARM64','web':'Web','source':L('Исходники','Source code')}
 def filelink(k):return info[files[k]]['url']
 def num(k):
    size=info[files[k]]['size']/1e6
    return f'{size:.1f}'.replace('.',L(',','.')).rstrip('0').rstrip('.,')+'&nbsp;'+L('МБ','MB')
 def attrib(k):
    return f'href="{filelink(k)}" data-file="{k}" data-size="{info[files[k]]["size"]}" download="{files[k]}"'
 def go(where,content,style=''):
    return f'<a href="{where}" class="{style}" rel="noopener" target="_blank">{content}</a>'
 def overlay_x():
    return f'<button type="button" data-dismiss class="round" aria-label="{L("Закрыть","Close")}">{svg("close")}</button>'
 mainnav=[('downloads',L('Скачать','Download')),('about',L('Об игре','About')),('gallery',L('Атлас','Atlas')),('install',L('Установка','Install'))]
 nav=''.join(f'<a href="#{k}" class="nav-item" data-to="{k}">{t}</a>' for k,t in mainnav)
 title=L('HEMOWORKS — скачать игру для Windows, Linux и Android','HEMOWORKS — Download for Windows, Linux and Android')
 sub=L('Станьте иммунной системой живого корабля.','Become the immune system of a living ship.')
 summary=L('Стройте сеть сосудов и сдерживайте инфекцию.','Build a network of vessels and fight off infections.')
 dl=L('Скачать','Download')
 badge='RC 3'
 payload_mb=round(sum(part.stat().st_size for part in (dest/'play'/'data').glob('*.bin'))/1e6)
 if payload_mb < 1:
    raise ValueError('Assemble the browser game before generating download pages')
 online=L('Играть в браузере','Play in browser')
 shalabel=L('Проверить файлы','Verify files')
 langs=L('Язык','Language')
 play=root+'play/'+'?lang='+lang
 canonical=url+('/en/' if en else '/')
 head=f'''<!doctype html>
<html lang="{lang}"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>{title}</title>
<meta name="description" content="{sub} {summary} {L('Скачайте игру для Windows, Linux и Android или играйте в браузере.','Get the game for Windows, Linux and Android or play it in your browser.')}">
<meta name="theme-color" content="#070a17">
<meta name="color-scheme" content="dark">
<meta property="og:title" content="{title}"><meta property="og:description" content="{sub} {summary}"><meta property="og:image" content="{url}/img/social.jpg"><meta property="og:url" content="{canonical}"><meta property="og:type" content="website">
<meta name="twitter:card" content="summary_large_image">
<link rel="icon" type="image/png" href="{media}icon.png">
<link rel="apple-touch-icon" href="{media}icon.png">
<link rel="canonical" href="{canonical}"><link rel="alternate" hreflang="ru" href="{url}/"><link rel="alternate" hreflang="en" href="{url}/en/">
<link rel="preload" as="font" href="{root}fonts/Onest.woff2" crossorigin type="font/woff2">
<link rel="preload" as="font" href="{root}fonts/Orbitron.woff2" crossorigin type="font/woff2">
<link rel="stylesheet" href="{root}style.css?v={rev}">
<script defer src="{root}vendor/sha256.umd.min.js"></script>
<script defer src="{root}client.js?v={rev}"></script>
</head>
<body id="top">{sprite}
<a href="#downloads" class="skip">{L('К выбору платформы','Skip to builds')}</a>
<header>
<div class="wrap bar">
<a href="#top" class="brand" aria-label="HEMOWORKS">{wordmark}</a>
<nav id="navigation" aria-label="{L('Основное меню','Main menu')}">{nav}</nav>
<div class="utility">
{go(sources,svg('github')+'<span>GitHub</span>','github')}
<span class="separator"></span>
<details class="language">
<summary aria-label="{langs}">{svg("globe")} {lang.upper()} {svg("down","small")}</summary>
<div class="picker"><a lang="ru" href="{root}" {"aria-current='page'" if not en else ""}>Русский {svg("ok") if not en else ""}</a>
<a lang="en" href="{root}en/" {"aria-current='page'" if en else ""}>English {svg("ok") if en else ""}</a></div>
</details>
<button class="nav-toggle" type="button" aria-label="{L('Меню','Menu')}" aria-controls="navigation" aria-expanded="false">{svg('menu')}{svg('close')}</button></div>
</div></header>'''
 primary=L('Скачать для Windows','Download for Windows')
 hero=f'''<main><section class="hero" aria-labelledby="heading">
<div class="art" aria-hidden="true">
<picture><source media="(max-width: 650px)" srcset="{media}carrier-small.webp">
<img src="{media}carrier.webp" width="1672" height="941" alt="" fetchpriority="high"></picture>
</div>
<div id="stars" aria-hidden="true"></div>
<div class="wrap hero-inner">
<div class="hero-text">
<div class="version">{heartline}<span>{L('Версия','Version')} 0.3.1</span><span class="version-sep">/</span><span>{badge}</span></div>
<h1 id="heading">HEMO<span>WORKS</span></h1>
<p class="tagline">{sub}<br class="desktop-break"> {summary}</p>
<div class="hero-actions">
<a class="btn btn-primary" {attrib('windows')} id="primary">
{svg('save')}<span>{primary}</span></a>
<a class="btn btn-secondary" href="{play}">{svg('play')}<span>{online}</span></a>
</div>
<div class="build-info" id="primary-meta"><span>ZIP</span> <span>x86-64</span> <span>{num("windows")}</span></div>
</div></div>
</section>'''
 def card(k,system,fmt,icon=''):
    islinux=k=='linux'
    trigger=(' data-linux="true" aria-haspopup="dialog"') if islinux else ''
    label=(L('Выбрать версию для Linux','Choose Linux architecture') if islinux else dl+' '+labels[k]+' · '+fmt.replace('&nbsp;',' '))
    return f'''<a class="build {k}" {attrib(k)} {trigger} aria-label="{label}">
    <span class="system-icon">{svg(icon or k)}</span>
    <span class="spec"><strong>{labels[k]}</strong><span>{system}</span></span>
    <span class="download-row"><span>{fmt}</span><span class="save-icon">{svg('save')}</span></span>
    </a>'''
 cards=card('windows','x86-64','ZIP · '+num('windows'))+card('android','Android 7.0+', 'APK · '+num('android'))+card('linux','x86-64 · ARM64','ZIP · '+L('от ','from ')+num(min(('arm','linux'),key=lambda x:info[files[x]]['size'])))+card('web','WebGL 2', 'ZIP · '+num('web'),'network')
 downloads=f'''<section class="wrap downloads" id="downloads" aria-labelledby="platform-title">
<div class="section-head"><h2 id="platform-title">{L('Все платформы','All platforms')}</h2>
<a class="quiet" href="{root}SHA256SUMS.txt" download="SHA256SUMS.txt" data-check aria-haspopup="dialog">{svg('shield')} <span>{shalabel}</span></a></div>
<div class="builds">{cards}</div>
<div class="more-builds">
<a {attrib("source")}>{svg('code')} {L("Исходный код","Source code")} <span>ZIP · {num('source')}</span></a>
{go(release,svg('disc')+L("Что нового","Release notes"))}
</div><noscript><a {attrib('arm')}>Linux ARM64 · {num("arm")}</a></noscript>
</section>'''

 shots=[
    ('07-wings',L('Два крыла','Twin Wings'),L('У каждого из 11 отсеков свой риф. Чтобы увидеть все раны, нажмите рамку рядом с сердцем на мини-карте или End. Повторное нажатие вернёт прежний ракурс.','Each of the 11 wards has its own reef. Tap the frame next to the heart on the minimap or press End to see every breach. Press again to return.')),
    ('01-airlock',L('Сеть органов','Organ network'),L('Сердце снабжает кровью лёгкие, печень и защитные клетки. От одной ветви может зависеть целое крыло корабля.','Connect the lungs, liver and defensive cells to the heart. An entire wing can depend on a single branch.')),
    ('09-tumor',L('Очаг опухоли','Tumour outbreak'),L('У каждого из 11 отсеков своя угроза. Успейте сдержать рост опухоли, пока она не заняла место для новых органов.','Each of the 11 wards faces a different threat. Contain the tumour before it fills the space you need for organs.')),
    ('08-route',L('Путь к сердцу','Path to the heart'),L('Проложите путь к клетке, которая осталась без питания. Перед постройкой сравните нагрузку на сосуд и артерию.','Plan a route to a starving cell. Compare the pressure on a regular vessel and an artery before building.')),
    ('11-arrhythmia',L('Аритмия','Arrhythmia'),L('Пульс сбивается, и давление в сети меняется. Проверьте, какие ветви выдержат следующий удар.','An irregular heartbeat changes network pressure. Check which branches will hold through the next beat.'))]
 def shotbutton(i,x):
    k,title,desc=x
    return f'''<button type="button" class="thumb" data-slide="{i}" aria-label="{title}" aria-pressed="{"true" if not i else "false"}" data-title="{title}" data-about="{desc}">
        <img width="160" height="90" loading="lazy" src="{media}{lang}/{k}.jpg" alt=""></button>'''
 def carousel_controls():
    return f'''<button class="round" data-step="-1" type="button" aria-label="{L('Предыдущий снимок','Previous screenshot')}">{svg('prev')}</button>
      <button class="round" data-step="1" type="button" aria-label="{L('Следующий снимок','Next screenshot')}">{svg('next')}</button>'''
 about=f'''<section class="showcase" aria-labelledby="about-header" id="about">
<div class="wrap deck">
<div class="explain">
<div class="eyebrow">{heartline}{L("Об игре","About the game")}</div>
<h2 id="about-header">{L("Внутри Носителя","Inside the Host")}</h2>
<div class="slide-caption" aria-live="polite" aria-atomic="true">
<h3 id="shot-name">{shots[0][1]}</h3><p id="shot-info">{shots[0][2]}</p></div>
<div class="deck-tools">{carousel_controls()}{go(guide,L("Руководство","Game guide"),"guide")}</div></div>
<div class="screen-group">
<button type="button" class="bigshot" aria-label="{L('Увеличить снимок','Enlarge screenshot')}" aria-haspopup="dialog">
<img id="current-shot" width="1920" height="1080" loading="lazy" src="{media}{lang}/{shots[0][0]}.jpg" alt="{shots[0][1]}"><span>{svg('view')}</span></button>
<div class="thumbs" role="group" aria-label="{L('Скриншоты','Screenshots')}">{''.join(shotbutton(i,x) for i,x in enumerate(shots))}</div>
</div></div></section>'''
 trailer=f'''<section id="film" class="wrap reel" aria-labelledby="film-title">
<div class="film-view"><video controls playsinline preload="none" width="1280" height="720" poster="{media}{lang}/09-tumor.jpg" aria-label="{L('Игровой ролик','Gameplay film')}">
<source src="{root}game-{lang}.mp4" type="video/mp4">
<track kind="captions" src="{root}film-{lang}.vtt" srclang="{lang}" label="{L('Русский','English')}">
</video></div>
<div class="reel-text"><div class="eyebrow">{heartline}{L('Геймплей','Gameplay')} · 00:36</div>
<h2 id="film-title">{L('От первого удара до штурма','From first pulse to siege')}</h2>
<p>{L('Посмотрите, как одна ветвь превращается в сеть органов и что происходит при встрече со Споровой Матерью.','Watch one vessel grow into a network of organs and face the Spore Mother.')}</p>
<div class="extras"><a {attrib('film'+lang)}>{svg('save')} {L('Скачать ролик','Download video')} · 1080p <small>{num('film'+lang)}</small></a>
<a {attrib(L('filmen','filmru'))} hreflang="{L('en','ru')}">{L('English version','Русская версия')} {svg('save')}</a></div>
</div></section>'''

 def extra(k,title,subtitle,fmt="ZIP"):
    return f'<a class="item" {attrib(k)}><span><strong>{title}</strong><small>{subtitle}</small></span><span class="weight">{fmt} · {num(k)} {svg("save")}</span></a>'
 gallery=f'''<section id="gallery" class="collection" aria-labelledby="collection-title">
<div class="wrap">
<div class="lab-feature">
<div class="film-view lab-film">
<video id="living-atlas" controls playsinline preload="none" width="1280" height="720" poster="{media}living-atlas.webp" aria-label="{L('Живой атлас. Шесть образцов в движении, 18 секунд со звуком','Living Atlas. Six specimens in motion, 18 seconds with sound')}">
<source src="{root}models/Living-Atlas.mp4" type="video/mp4">
<track kind="captions" src="{root}models/living-{lang}.vtt" srclang="{lang}" label="{L('Описание движений','Movement descriptions')}">
<a href="{root}models/Living-Atlas.mp4">{L('Смотреть ролик','Watch clip')}</a></video>
</div>
<div class="collection-copy"><div class="eyebrow">{heartline}{L('28 моделей · Blender','28 models · Blender')}</div>
<h2>{L('Лаборатория 3D','3D lab')}</h2>
<p>{L('Поверните сердце, прислушайтесь к его ритму и проследите за движением камер. Загляните внутрь клапана или остановите фага перед атакой.','Turn the heart and listen to its rhythm as the chambers contract. Look inside a valve or freeze a phage before it strikes.')}</p>
<div class="lab-links"><a href="models/" class="btn btn-secondary">{svg('view')}{L('Смотреть модели','Explore models')}</a>
<a class="quiet" href="{media}models.webp">{svg('disc')}{L('Общий стенд','Gallery image')}</a></div>
</div></div>
<div class="material-list">
{extra('blend',L('Общая сцена','Full scene'),L('Все образцы на одном стенде','All specimens on a single tray'),'BLEND')}
{extra('models',L('Исходники моделей','Model collection'),L('28 образцов, проект ролика, GLB и просмотр без сети','28 specimens, film project, GLBs and offline viewer'))}
</div>
<section class="sound-preview" id="sound" aria-labelledby="sound-title">
<div><div class="eyebrow">{heartline}{L("Звуки игры · 30 с","Game sounds · 30 s")}</div>
<h3 id="sound-title">{L("Как звучит Носитель","Inside the Host")}</h3>
<p>{L("От первого удара сердца до зова Споровой Матери. В этом фрагменте слышны только звуки игры.","From the first heartbeat to the Spore Mother’s call. Hear the game effects on their own.")}</p>
{sound_cues}
</div>
<div class="sound-player">
{wave_svg}
<audio id="sound-reel" controls preload="none" aria-labelledby="sound-title">
<source src="{root}models/HEMOWORKS-Sound.mp3" type="audio/mpeg">
<source src="{root}models/HEMOWORKS-Sound.wav" type="audio/wav">
</audio>
<div class="sound-links"><a href="{root}models/HEMOWORKS-Sound.wav" download>{svg("save")} WAV</a><a href="{root}models/HEMOWORKS-Sound.mp3" download>{svg("save")} MP3</a></div>
{extra("sound",L("Звуки и исходные записи","Sound effects and recordings"),L("Эффекты, течение и 28 циклов для моделей","Effects, ambience and 28 model loops"))}
</div></section>
<div class="cover">
<div class="collection-art" aria-hidden="true"><img loading="lazy" alt="" src="{root}art/plates/p039.webp"></div>
<div class="collection-copy"><div class="eyebrow">{heartline}{L('236 работ · 20 глав','236 works · 20 chapters')}</div>
<h2 id="collection-title">{L('Атлас Носителя','Atlas of the Host')}</h2>
<p>{L('От первых эскизов сердца до карт отсеков, чертежей органов и портретов инфекции.','Explore early heart sketches, ward maps, organ designs and portraits of the infection.')}</p>
<a href="art/" class="btn btn-secondary">{svg('disc')}{L('Листать атлас','Browse the atlas')}</a>
</div></div><div class="material-list">
{extra('artbook',L('Артбук','Art book'),L('Иллюстрации с подписями','Illustrations and captions'),'PDF')}
{extra('art',L('236 оригиналов','236 original images'),L('PNG и автономная галерея','PNG files and offline gallery'))}
{extra('studio',L('Мастерская','Studio files'),L('11 фонов, ткань, кораллы и сборка артбука','11 backgrounds, tissue, corals and art book tools'))}
{extra('steam',L('Подготовка к Steam','Steam preparation kit'),L('Снимки, значки и макеты магазина','Screenshots, badges and store artwork'))}
</div></div></section>'''
 def faq(k,label,answer,act):
    return f'''<details id="install-{k}"><summary>{svg(k if k not in ('web','source') else ('network' if k=='web' else 'code'))}<span>{label}</span>{svg('add','plus')}</summary>
<div class="answer">{answer}<div class="answer-actions">{act}</div></div></details>'''
 def faqa(k,txt):return f'<a {attrib(k)}>{svg("save")}{txt}</a>'
 faq1=faq("windows","Windows",L('<p>Скачайте ZIP и распакуйте папку целиком. Откройте <code>HEMOWORKS.exe</code>. Для игры нужна 64-разрядная версия Windows.</p><p>У тестовой сборки нет цифровой подписи. Перед запуском можно проверить архив по SHA-256.</p>', '<p>Download and extract the entire ZIP, then run <code>HEMOWORKS.exe</code>. A 64-bit version of Windows is required.</p><p>This test build is unsigned. You can verify the ZIP using its SHA-256 checksum before running it.</p>'),faqa('windows',dl+' ZIP'))
 faq2=faq("android","Android",L('<p>Нужен Android 7.0 или новее с OpenGL ES 3.0. Скачайте APK и откройте его в приложении «Файлы». Если Android попросит разрешение, предоставьте его только для этого источника и отключите после установки.</p><p>Можно играть без интернета, вертикально или горизонтально. Включите автоповорот в Android и поворачивайте телефон любой стороной. Для точной постройки задержите палец на поле, чтобы появилась лупа.</p><p>Один APK подходит для ARM64, ARMv7 и x86-64. Устанавливайте обновление поверх игры, чтобы сохранить партии.</p>','<p>Requires Android 7.0 or later and OpenGL ES 3.0. Open the downloaded APK in your Files app. If prompted, allow installs from this source only and revoke the permission afterwards.</p><p>Play offline in portrait or landscape. Turn on Android auto-rotate to use all four orientations. Hold a finger on the field to magnify a tile while building.</p><p>One APK covers ARM64, ARMv7 and x86-64. Install over the previous version to keep saved games.</p>'),faqa('android',dl+' APK'))
 faq3=faq("linux","Linux",L('<p>Выполните <code>uname -m</code> в терминале. Для <code>x86_64</code> скачайте версию x86-64, для <code>aarch64</code> выберите ARM64. Понадобится OpenGL 3.3.</p><p>Распакуйте архив. В папке с игрой запустите <code>./HEMOWORKS.x86_64</code> или <code>./HEMOWORKS.arm64</code>. Если нет прав на запуск, выполните <code>chmod +x</code> с именем нужного файла.</p>','<p>Run <code>uname -m</code> in a terminal. Choose x86-64 for <code>x86_64</code> or ARM64 for <code>aarch64</code>. You need OpenGL 3.3.</p><p>Extract the archive. In the game folder, run <code>./HEMOWORKS.x86_64</code> or <code>./HEMOWORKS.arm64</code>. If execution is denied, run <code>chmod +x</code> followed by the filename.</p>'),faqa("linux","Linux x86-64")+faqa("arm","Linux ARM64"))
 faq4=faq("web",L("В браузере","In your browser"),L('<p>Установка не нужна. Нажмите «Играть в браузере» на устройстве с поддержкой WebGL 2. При первом запуске загрузится около '+str(payload_mb)+' МБ. Сохранения хранятся в этом браузере.</p><p>Для запуска из ZIP распакуйте его. В папке с <code>index.html</code> выполните <code>python3 -m http.server 8080 --bind 127.0.0.1</code> и откройте <code>http://127.0.0.1:8080/</code>.</p>', '<p>No installation is needed. Select “Play in browser” on a device with WebGL 2. The first launch downloads around '+str(payload_mb)+' MB. Saved games stay in the current browser.</p><p>For local play, extract the ZIP. In the folder containing <code>index.html</code> run <code>python3 -m http.server 8080 --bind 127.0.0.1</code> and open <code>http://127.0.0.1:8080/</code>.</p>'),f'<a href="{play}">{svg("play")} {online}</a>'+faqa('web','Web ZIP'))
 preview=media+L('saves.webp','saves-en.webp')
 save_picture=f'''<a class="save-preview" href="{preview}" target="_blank" rel="noopener"><img src="{preview}" width="1600" height="900" loading="lazy" decoding="async" alt="{L('Увеличить снимок меню «Сохранения» с картой «Два крыла»','Enlarge the Saved games screen showing Twin Wings')}"></a>'''
 transfer=faq("save",L("Перенос сохранений","Move a saved game"),
    L('<p>На первом устройстве откройте <b>Сохранения</b>, выберите партию и нажмите <b>Скачать копию</b>. Перенесите файл JSON на второе устройство. В браузере сделайте копию перед очисткой данных сайта.</p><p>Откройте <b>Сохранения → Открыть файл</b>, сверьте карту и нажмите <b>Играть</b>. Чтобы оставить партию на устройстве, сохраните её в меню паузы. Обучение запоминает новые шаги автоматически.</p><p>Копия содержит одну партию. Профиль, награды и настройки остаются на первом устройстве. Для отсека кампании нужен доступ к нему на втором устройстве.</p>',
      '<p>On your first device, go to <b>Saved games</b>, select a run and choose <b>Export a copy</b>. Move the JSON file to your other device. In a browser, make a copy before clearing site data.</p><p>Choose <b>Saved games → Open file</b>, review the map and press <b>Play</b>. Save from the pause menu to keep the run on this device. The tutorial saves new steps automatically.</p><p>The file contains one run. Your profile, achievements and settings stay on the original device. Campaign wards must already be unlocked on the new device.</p>')+save_picture,
    f'<a href="{play}">{svg("play")} {online}</a>')
 install=f'''<section class="wrap install" id="install" aria-labelledby="install-title"><div><h2 id="install-title">{L("Установка","Installation")}</h2>
<p>{L("Выберите устройство или узнайте, как перенести партию.","Choose your device or learn how to move a saved game.")}</p></div>
<div class="faqs">{faq1}{faq2}{faq3}{faq4}{transfer}</div></section>'''
 footer=f'''</main><footer><div class="wrap endline"><a class="brand" href="#top">{wordmark}</a><span class="by">© Arsdrako</span>
<div class="footlinks">{go(sources,svg('github')+'GitHub')}{go(base+'/blob/'+rev+'/CREDITS.md',L('Авторы','Credits'))}{go(base+'/blob/'+rev+'/docs/steam/privacy_policy.md',L('Данные игрока','Privacy'))}<a href="{root}play/licenses/Godot.txt">Godot</a>
</div></div></footer>'''

 digestrows=''.join(f'''<li data-bytes="{item['size']}"><div><strong>{file}</strong>
<code>{item["sha256"]}</code></div><button type="button" class="round" aria-label="{L("Копировать SHA-256 для","Copy SHA-256 for")} {file}" data-copy="{item['sha256']}">{svg('copy')}</button></li>''' for file,item in info.items())
 def linuxlink(k,arch,cpu):
    return f'<a class="arch" {attrib(k)}><div><strong>{arch}</strong><span>{cpu}</span></div><div>ZIP · {num(k)} {svg("save")}</div></a>'
 dialogs=f'''<dialog id="linux" aria-labelledby="linux-title"><div class="sheet"><div class="sheet-top">{svg("linux","tux")}<h2 id="linux-title">{L("Скачать для Linux","Download for Linux")}</h2>{overlay_x()}</div>
 <p>{L("Для проверки архитектуры выполните в терминале","To check the architecture, run")} <code>uname -m</code>.</p>
 {linuxlink('linux','x86-64','Intel / AMD · x86_64')}
 {linuxlink('arm','ARM64','ARM · aarch64')}
 <a class="how" href="#install-linux" data-install="linux">{L("Как установить","How to install")}</a>
</div></dialog>
<dialog id="checks" aria-labelledby="checks-title"><div class="sheet">
<div class="sheet-top">{svg('shield','security')}<h2 id="checks-title">{L("Проверка файлов","File verification")}</h2>{overlay_x()}</div>
<p>{L("Выберите скачанный файл игры, ролик или материалы проекта. Сайт сверит его SHA-256 с оригиналом прямо в браузере. Файл останется на устройстве.","Select a downloaded game file, video or art package. Your browser will compare its SHA-256 hash with the original. The file stays on your device.")}</p>
<div id="verify-form"><input type="file" id="local-file" accept=".apk,.zip,.blend,.pdf,.mp4" hidden>
<button class="btn btn-primary" id="choose-file" type="button">{svg('folder')} {L("Выбрать файл","Choose file")}</button>
<output id="result" aria-live="polite"></output></div>
<details class="hashes"><summary>{L("Контрольные суммы","Checksums")} SHA-256 {svg("down")}</summary>
<ul>{digestrows}</ul><span id="copied" role="status"></span></details>
<a href="{root}SHA256SUMS.txt" class="save-list" download="SHA256SUMS.txt">{svg("save")}{dl} SHA256SUMS.txt</a>
</div></dialog>
<dialog id="viewer" aria-label="{L("Скриншоты игры","Game screenshots")}">
<div class="lightbox"><div class="viewer-top"><strong id="viewer-title"></strong>{overlay_x()}</div>
<img alt="" id="full-shot" width="1600" height="900">
<div class="viewer-foot">{carousel_controls()}<span id="viewer-index"></span></div></div></dialog>
<aside class="notice" hidden><div><span id="notice-file" role="status"></span><a id="notice-link" href="#install" data-install="">{L("Как установить","How to install")}</a></div><button aria-label="{L("Скрыть","Dismiss")}" type="button">{svg('close')}</button></aside>
</body></html>'''
 htmltext=head+hero+downloads+about+trailer+gallery+install+footer+dialogs
 p=(dest/'en' if en else dest)/'index.html'
 p.parent.mkdir(exist_ok=True, parents=True)
 p.write_text(htmltext, encoding="utf-8")
 print(p.name,len(htmltext),lang)

def gallery(dest, info, en=False):
    lang = "en" if en else "ru"
    root = "../../" if en else "../"
    folder = dest/"en/art" if en else dest/"art"
    folder.mkdir(exist_ok=True, parents=True)
    def L(ru, engl):
        return engl if en else ru
    title = L('Атлас Носителя','Atlas of the Host')
    gallery_path = L('/art/','/en/art/')
    artfile = files['art']
    original = info[artfile]["url"]
    line = L('Все 236 рисунков HEMOWORKS. Найдите эскиз по номеру, названию или главе.',
             'Browse all 236 HEMOWORKS illustrations by title, chapter or number.')
    code = f'''<!doctype html>
<html lang="{lang}">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>{title} · HEMOWORKS</title><meta name="description" content="{line}">
<meta name="color-scheme" content="dark"><meta name="theme-color" content="#070b17">
<link rel="canonical" href="{url}{gallery_path}">
<link rel="alternate" hreflang="ru" href="{url}/art/"><link rel="alternate" hreflang="en" href="{url}/en/art/">
<meta property="og:image" content="{url}/img/social.jpg"><meta property="og:title" content="{title} · HEMOWORKS">
<link rel="icon" href="{root}img/icon.png">
<link rel="stylesheet" href="{root}style.css?v={rev}"><link rel="stylesheet" href="{root}art/atlas.css?v={rev}">
<script defer src="{root}art/catalogue.js?v={rev}"></script><script defer src="{root}art/atlas.js?v={rev}"></script>
</head>
<body class="book" data-src="{root}art/plates/">
{sprite}
<header><div class="wrap bar">
<a class="brand" href="../">{wordmark}</a>
<div class="top-actions"><a class="return" href="../#gallery">{svg('prev')}{L('К игре','Back to game')}</a>
<a id="alternate" href="{root}{L('en/art/','art/')}" hreflang="{L('en','ru')}">{svg('globe')}{L('EN','RU')}</a></div>
</div></header>
<main class="wrap">
<div class="intro">
<div class="eyebrow">{heartline} {L('20 глав · 236 работ','20 chapters · 236 works')}</div>
<h1>{title}</h1>
<p>{L('Загляните внутрь живого корабля. Здесь собраны эскизы отсеков, клеток и первых вариантов интерфейса.','Look inside the living ship. Explore ward plans, cell designs and early interface experiments.')}</p>
</div>
<form class="filters" role="search">
<label class="find"><span class="visually-hidden">{L('Поиск по атласу','Search the atlas')}</span>
<svg width="22" height="22" viewBox="0 0 24 24" aria-hidden="true" class="ico"><circle cx="10" cy="10" r="6.5"/><path d="m15 15 5.5 5.5"/></svg>
<input id="find" type="search" maxlength="80" placeholder="{L('Название, глава или номер','Title, chapter or number')}" autocomplete="off"></label>
<label class="select"><span class="visually-hidden">{L('Выбор главы','Select a chapter')}</span>
<select id="chapter"><option value="">{L('Все главы','All chapters')}</option></select>{svg("down")}</label>
<output id="count" aria-live="polite"></output>
</form>
<div class="cards" id="plates"></div>
<div class="empty" hidden><p>{L('По этому запросу ничего не нашлось.','No illustrations match your search.')}</p>
<button id="reset" class="btn btn-secondary">{L('Показать все работы','Show all illustrations')}</button></div>
<noscript>{L('Для поиска включите JavaScript или откройте артбук.','Enable JavaScript to search or download the art book.')}</noscript>
<nav class="turn" aria-label="{L('Страницы галереи','Gallery pages')}">
<button class="round" id="prev" aria-label="{L('Предыдущая страница','Previous page')}">{svg('prev')}</button>
<span id="number"></span><button class="round" id="next" aria-label="{L('Следующая страница','Next page')}">{svg('next')}</button>
</nav>
<div class="bottom"><p>{L('Эскизы отражают разные этапы разработки. Правила и характеристики смотрите в самой игре.','These studies reflect different stages of development. Refer to the game for current rules and stats.')}</p>
<div class="extras"><a href="{info[files['artbook']]['url']}">{svg('save')}{L('Артбук','Art book')} · PDF</a><a href="{original}" download="{artfile}">{svg("save")}{L('Все оригиналы','All originals')} · ZIP</a></div></div>
</main>
<dialog id="plate" aria-label="{L('Просмотр рисунка','Illustration viewer')}">
<div class="topline"><span id="index"></span>
<button class="round" id="close" aria-label="{L('Закрыть','Close')}">{svg('close')}</button></div>
<div class="display"><img id="image" alt="" draggable="false"></div>
<div class="credit">
<div class="label" aria-live="polite"><small id="group"></small><h2 id="title"></h2></div>
<div class="stepper">
<a id="zoom" class="round" href="{root}art/plates/p001.webp" target="_blank" rel="noopener" aria-label="{L('Открыть отдельно','Open separately')}">{svg('view')}</a>
<button class="round" id="link" aria-label="{L('Скопировать ссылку','Copy link')}">{svg('copy')}</button>
<button class="round" id="back" aria-label="{L('Предыдущий рисунок','Previous illustration')}">{svg('prev')}</button>
<button class="round" id="forward" aria-label="{L('Следующий рисунок','Next illustration')}">{svg('next')}</button>
</div>
</div>
<p id="status" role="status"></p>
</dialog>
</body></html>'''
    (folder/'index.html').write_text(code,encoding='utf-8')
