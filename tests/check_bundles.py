"""Verify deployed files and run installed servers outside their bundles."""

from contextlib import contextmanager
import os
from pathlib import Path
import signal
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


@contextmanager
def serve(command):
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        host, port = sock.getsockname()
    url = f"http://{host}:{port}"
    env = dict(os.environ, IP=host, PORT=str(port))
    with subprocess.Popen(command, env=env, start_new_session=True) as server:
        try:
            deadline = time.monotonic() + 10
            while True:
                try:
                    page = urlopen(url, timeout=5).read().decode()
                    break
                except URLError:
                    if server.poll() is not None:
                        raise RuntimeError(f"{command} exited with status {server.returncode}") from None
                    if time.monotonic() >= deadline:
                        raise
                    time.sleep(0.05)
            yield url, page
        finally:
            # PRoot waits for the server, so stop the whole process group.
            if server.poll() is None:
                os.killpg(server.pid, signal.SIGTERM)
                try:
                    server.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(server.pid, signal.SIGKILL)


if __name__ == "__main__":
    if len(sys.argv) in (2, 3):
        # A server-only bundle, optionally launched via its bin/<pname> entry.
        bundle = Path(sys.argv[1])
        command = sys.argv[2:] or [bundle / "server"]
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
        command = sys.argv[4:] or [bundle / "server"]

    with serve(command) as (url, page):
        assert "Dioxus on Nix" in page and css.name in page
        for asset in assets:
            with urlopen(f"{url}/assets/{asset.name}", timeout=5) as response:
                assert response.read() == asset.read_bytes()
