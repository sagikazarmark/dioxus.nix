"""Exercise the actual JS/Wasm bundles with Chromium inside the Nix sandbox."""
from contextlib import contextmanager
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import sys
from threading import Thread

from playwright.sync_api import expect, sync_playwright

from check_bundles import serve


@contextmanager
def static(root):
    handler = partial(SimpleHTTPRequestHandler, directory=root)
    with ThreadingHTTPServer(("127.0.0.1", 0), handler) as http:
        thread = Thread(target=http.serve_forever)
        thread.start()
        try:
            yield f"http://127.0.0.1:{http.server_port}"
        finally:
            http.shutdown()
            thread.join()


def counter(page, url, title):
    page.goto(url)
    expect(page.get_by_role("heading", name=title)).to_be_visible()
    button = page.get_by_role("button")
    expect(button).to_have_text("Clicks: 0")
    button.click()
    expect(button).to_have_text("Clicks: 1")


chromium, site, template, split, sqlite, widgets = sys.argv[1:]
with sync_playwright() as pw:
    browser = pw.chromium.launch(executable_path=chromium)
    page = browser.new_page()
    page.set_default_timeout(15000)
    expect.set_options(timeout=15000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    with static(site) as url:
        # Neither the Wasm loader nor the stylesheet can rely on /assets.
        page.goto(f"{url}/docs/")
        heading = page.get_by_role("heading", name="Dioxus on Nix")
        expect(heading).to_have_css("color", "rgb(128, 0, 128)")
    with static(template) as url:
        counter(page, url, "Hello, Dioxus!")
    with serve([split]) as (url, html):
        # Check the server response before Chromium runs any client code.
        assert "Dioxus on Nix" in html and "Clicks: 0" in html and "disabled" in html, html[:2000]
        counter(page, url, "Dioxus on Nix")
    with static(sqlite) as url:
        page.goto(url)
        expect(page.get_by_text("SQLite File Format", exact=True)).to_be_visible()
    with static(widgets) as url:
        page.goto(url)
        expect(page.get_by_role("heading", name="Date Converter")).to_be_visible()
        expect(page.locator(".home-page")).to_have_css("display", "grid")
    assert not errors, errors
    browser.close()
