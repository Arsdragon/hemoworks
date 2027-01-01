"""Exercise the shipped Blender viewer in offline Chromium, directly from its ZIP."""

import argparse
import mimetypes
import re
from pathlib import Path
from urllib.parse import urlsplit
from zipfile import ZipFile

from playwright.sync_api import sync_playwright


ORIGIN = "https://viewer.test"
PREFIX = "HEMOWORKS-Blender/Viewer/"
READY = """() => {
    const canvas = document.querySelector('#screen');
    const count = document.querySelector('#time')?.textContent;
    const points = document.querySelector('#trackA')?.getAttribute('points');
    return canvas && !canvas.hidden && points?.length > 50 && parseInt(count) > 0;
}"""


def respond(route, kit, errors):
    """Serve only viewer members. Chromium requests byte ranges for WAVs."""
    request = route.request
    url = urlsplit(request.url)
    name = PREFIX + url.path.lstrip("/")
    if (
        url.scheme != "https" or url.netloc != "viewer.test"
        or request.method != "GET" or ".." in url.path.split("/")
        or name not in kit.NameToInfo
    ):
        errors.append("Unexpected request " + request.url)
        route.abort()
        return
    data = kit.read(name)
    size = len(data)
    headers = {"Accept-Ranges": "bytes"}
    status = 200
    requested = request.headers.get("range")
    if requested:
        match = re.fullmatch(r"bytes=(\d+)-(\d*)", requested)
        if not match:
            route.fulfill(status=416, headers={"Content-Range": f"bytes */{size}"})
            return
        start = int(match[1])
        stop = min(size - 1, int(match[2] or size - 1))
        if start > stop:
            route.fulfill(status=416, headers={"Content-Range": f"bytes */{size}"})
            return
        headers["Content-Range"] = f"bytes {start}-{stop}/{size}"
        data = data[start:stop + 1]
        status = 206
    headers["Content-Length"] = str(len(data))
    mime = mimetypes.guess_type(name)[0] or "application/octet-stream"
    route.fulfill(status=status, headers=headers, content_type=mime, body=data)


def check_layout(page):
    overflow = page.evaluate("""() => {
        const tests = ['#screen', '#pause', '#isolate', '#listen', '#time',
                       '#organ', '#position', '.heading'];
        const result = tests.filter(selector => {
            const box = document.querySelector(selector).getBoundingClientRect();
            return box.left < -1 || box.right > innerWidth + 1 || !box.width || !box.height;
        });
        if (document.documentElement.scrollWidth > innerWidth + 1) result.push('document');
        return result;
    }""")
    assert not overflow, (page.viewport_size, overflow)


def exercise(page, output):
    def capture(name):
        if output:
            page.screenshot(path=output / f"{name}.png", full_page=True, animations="disabled")

    page.goto(ORIGIN + "/RU.html?model=heart")
    page.wait_for_function(READY)
    check_layout(page)
    capture("desktop")
    rows = page.evaluate("JSON.parse(document.querySelector('#catalogue').textContent)")
    assert len({row["id"] for row in rows}) == len(rows) == 28
    page.locator("#listen").click()
    for i, row in enumerate(rows):
        if i:
            page.keyboard.press("ArrowRight")
        key = row["id"]
        page.wait_for_function("""id => {
            const voice = document.querySelector('#voice');
            const frames = document.querySelector('#time').textContent;
            return !document.querySelector('#screen').hidden && parseInt(frames) > 0
                && document.querySelector('#glb').href.endsWith('/' + id + '.glb')
                && voice.currentSrc.endsWith('/' + id + '.wav') && !voice.paused
                && voice.readyState >= 2 && voice.currentTime > 0;
        }""", arg=key)
        frame_count = int(page.locator("#time").inner_text().split("/")[1])
        duration = page.locator("#voice").evaluate("a => a.loop && a.duration")
        assert abs(frame_count / 24 - duration) < 0.0001, (key, frame_count, duration)
        assert page.locator("#organ").inner_text() == row["name"], key
        for state in ("true", "false"):
            page.keyboard.press("f")
            assert page.locator("#isolate").get_attribute("aria-pressed") == state, key
            # Observe a redraw in both normal and isolated views.
            error = page.locator("#screen").evaluate("""canvas => new Promise(resolve =>
                requestAnimationFrame(() => requestAnimationFrame(() =>
                    resolve(canvas.getContext('webgl2').getError()))))""")
            assert error == 0, (key, state, error)
            if state == "true" and key in ("heart", "valve", "driller", "mite_split"):
                capture(key)
        print(f"{i + 1:02d} {key} {frame_count} frames / {duration:.3f} s", flush=True)

    page.locator("#pause").click()
    page.wait_for_function("document.querySelector('#voice').paused")
    page.keyboard.press("Period")
    assert page.locator("#listen").get_attribute("aria-pressed") == "true"
    for w, h in ((390, 844), (844, 390), (320, 620), (412, 920)):
        page.set_viewport_size({"width": w, "height": h})
        page.evaluate("window.scrollTo(0,0)")
        page.evaluate("document.fonts.ready")
        check_layout(page)
        capture("ru-" + str(w))

    # The uninitialised HTML shows a heart. Wait for live data, including
    # the model trace, before testing that the language switch kept the ID.
    assert page.locator("#language").get_attribute("href").endswith("?model=" + key)
    page.locator("#language").click()
    page.wait_for_url(ORIGIN + "/EN.html?model=" + key)
    page.wait_for_function(READY)
    assert page.locator("#glb").get_attribute("href").endswith("/" + key + ".glb")
    assert page.locator("html").get_attribute("lang") == "en"
    check_layout(page)
    capture("en-412")
    page.emulate_media(reduced_motion="reduce")
    page.goto(ORIGIN + "/EN.html?model=valve")
    page.wait_for_function(READY)
    assert not page.locator("#pause").evaluate("b => b.classList.contains('running')")
    page.locator("#listen").click()
    page.wait_for_function("!document.querySelector('#voice').paused")
    page.keyboard.press("s")
    page.wait_for_function("document.querySelector('#voice').paused")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--browser", help="Path to a local Chromium executable")
    parser.add_argument("--screenshots", type=Path)
    args = parser.parse_args()
    if args.screenshots:
        args.screenshots.mkdir(parents=True, exist_ok=True)
    errors = []

    def inspect(message):
        if message.type == "error" or re.search(r"GL_INVALID_|GL_OUT_OF_MEMORY|WebGL: (INVALID|CONTEXT)", message.text):
            errors.append(message.text[:250])

    with ZipFile(args.archive) as kit, sync_playwright() as pw:
        browser = pw.chromium.launch(
            executable_path=args.browser, headless=True,
            args=["--enable-unsafe-swiftshader", "--use-angle=swiftshader"],
        )
        try:
            page = browser.new_page(viewport={"width": 1366, "height": 768}, service_workers="block")
            page.set_default_timeout(60000)
            page.context.set_offline(True)
            page.context.route("**/*", lambda route: respond(route, kit, errors))
            page.on("console", inspect)
            page.on("pageerror", lambda exc: errors.append(str(exc)))
            page.on("requestfailed", lambda req: errors.append(req.url))
            exercise(page, args.screenshots)
        finally:
            browser.close()
    assert not errors, errors[:10]
    print("Offline viewer OK: 28 animated models with sound, 5 layouts, RU/EN and reduced motion")


if __name__ == "__main__":
    main()
