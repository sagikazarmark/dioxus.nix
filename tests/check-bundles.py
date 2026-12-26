"""Verify deployed files, then run the installed server outside the bundle."""

import os
from pathlib import Path
import socket
import subprocess
import sys
import time
from urllib.error import URLError
from urllib.request import urlopen


def check_public(bundle):
    root = bundle / "public"
    html = (root / "index.html").read_text()
    js, = root.glob("assets/*.js")
    wasm, = root.glob("assets/*.wasm")
    css, = root.glob("assets/*.css")
    assert f'assets/{js.name}"' in html
    assert wasm.name in js.read_text()
    assert wasm.read_bytes().startswith(b"\0asm")
    assert "color" in css.read_text()
    for path in root.rglob("*"):
        if path.is_file():
            assert b"/nix/store/" not in path.read_bytes(), path
    return wasm, css


if len(sys.argv) == 2:
    # CI runs server-only bundles on their target OS. There is no Wasm client.
    bundle = Path(sys.argv[1])
    css, = bundle.glob("public/assets/*.css")
    assets = [css]
else:
    web, bundle, ssg = map(Path, sys.argv[1:4])
    check_public(web)
    check_public(ssg)
    assert not (web / "server").exists()
    assert not (ssg / "server").exists()
    assert "Dioxus on Nix" in (ssg / "public/nested/page/index.html").read_text()
    wasm, css = check_public(bundle)
    assets = [wasm, css]

with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    host, port = sock.getsockname()
url = f"http://{host}:{port}"
env = dict(os.environ, IP=host, PORT=str(port))
command = sys.argv[4:] or [bundle / "server"]
with subprocess.Popen(command, env=env) as server:
    try:
        deadline = time.monotonic() + 10
        while True:
            try:
                page = urlopen(url, timeout=5).read().decode()
                break
            except URLError:
                if server.poll() is not None or time.monotonic() >= deadline:
                    raise
                time.sleep(0.05)
        assert "Dioxus on Nix" in page and css.name in page
        for asset in assets:
            with urlopen(f"{url}/assets/{asset.name}", timeout=5) as response:
                assert response.read() == asset.read_bytes()
    finally:
        server.terminate()
