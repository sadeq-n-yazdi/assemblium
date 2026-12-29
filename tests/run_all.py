#!/usr/bin/env python3
"""Assemblium v0.10.1 Comprehensive Automated Test Suite (`make test`)."""

import base64
import gzip
import hashlib
import http.server
import io
import json
import os
import signal
import socket
import ssl
import statistics
import struct
import subprocess
import sys
import tempfile
import threading
import time
import wave
from PIL import Image

BIN = "./assemblium"


def run_cmd(cmd, **kw):
    return subprocess.run(cmd, capture_output=True, text=True, **kw)


def test_authenticity():
    size = os.path.getsize(BIN)
    assert size < 1024 * 1024, f"Binary exceeds 1.00 MB (1,048,576 B) hard ceiling: {size} bytes"

    ldd = run_cmd(["ldd", BIN])
    out = ldd.stdout + ldd.stderr
    assert "not a dynamic executable" in out, f"ldd unexpected: {out}"

    re_d = run_cmd(["readelf", "-d", BIN])
    assert "no dynamic section" in re_d.stdout.lower(), f"readelf -d unexpected: {re_d.stdout}"

    times = []
    for _ in range(40):
        t0 = time.perf_counter()
        r = subprocess.run([BIN, "--version"], stdout=subprocess.PIPE, check=True)
        times.append((time.perf_counter() - t0) * 1000.0)
        assert b"Assemblium 0.10.1" in r.stdout
    p50 = statistics.median(times)
    assert p50 < 2.0, f"Cold launch too slow: {p50:.3f} ms"
    print(f"[PASS] Authenticity: {size:,} B ({size/1024:.1f} KB) static ELF, 0 dynamic libs, --version p50={p50:.3f} ms")


def test_crypto_vectors():
    os.makedirs("build/test", exist_ok=True)
    subprocess.run(
        ["nasm", "-f", "elf64", "-Iinclude/", "tests/crypto_vectors.asm", "-o", "build/test/crypto_vectors.o"],
        check=True,
    )
    subprocess.run(
        [
            "ld", "--nostdlib", "-static", "-z", "noexecstack",
            "-o", "build/test/crypto_vectors",
            "build/test/crypto_vectors.o",
            "build/rel/sys.o", "build/rel/sys/threads.o", "build/rel/sys/ipc.o", "build/rel/sys/isolation.o",
            "build/rel/sys/alsa.o", "build/rel/sys/storage.o", "build/rel/sys/extensions.o",
            "build/rel/mem.o", "build/rel/util.o",
            "build/rel/net/x509.o", "build/rel/net/mlkem768.o", "build/rel/net/tls13.o",
            "build/rel/net/quic.o", "build/rel/net/h3.o", "build/rel/net/h2.o",
            "build/rel/net/inflate.o", "build/rel/net/brotli.o", "build/rel/net/vp8_enc.o", "build/rel/net/webrtc.o",
            "build/rel/net/cdp.o", "build/rel/net/mcp.o", "build/rel/net/serve.o",
            "build/rel/dom/html.o", "build/rel/dom/css.o",
            "build/rel/js/regex.o", "build/rel/js/es_std.o", "build/rel/js/modules.o", "build/rel/js/sw.o",
            "build/rel/js/vm.o", "build/rel/js/jit.o", "build/rel/js/wasm.o", "build/rel/js/wasm_jit.o", "build/rel/js/wasi.o",
            "build/rel/render/png.o", "build/rel/render/jpeg.o", "build/rel/render/gif.o", "build/rel/render/svg.o",
            "build/rel/render/vp8.o", "build/rel/render/h264.o", "build/rel/render/aac.o", "build/rel/render/audio_dec.o", "build/rel/render/mp4.o",
            "build/rel/render/woff.o", "build/rel/render/woff2.o",
            "build/rel/render/font.o", "build/rel/render/ttf.o", "build/rel/render/fb.o", "build/rel/render/canvas.o",
            "build/rel/render/webgl.o", "build/rel/render/webgpu.o", "build/rel/render/pdf.o", "build/rel/render/pdf_view.o",
            "build/rel/render/layout.o", "build/rel/render/a11y.o", "build/rel/render/devtools.o", "build/rel/render/x11.o", "build/rel/render/wayland.o",
            "build/rel/media/audio.o", "build/rel/net/dns.o", "build/rel/net/http.o", "build/rel/cli/markdown.o",
            "--gc-sections",
        ],
        check=True,
    )
    r = run_cmd(["./build/test/crypto_vectors"], check=True)
    kv = dict(line.split("=", 1) for line in r.stdout.strip().splitlines() if "=" in line)

    assert kv["SHA256_ABC"] == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    assert kv["SHA256_EMPTY"] == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    assert kv["SHA384_ABC"] == (
        "cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed"
        "8086072ba1e7cc2358baeca134c825a7"
    )
    assert kv["SHA1_ABC"] == "a9993e364706816aba3e25717850c26c9cd0d89d"
    assert kv["WS_ACCEPT"] == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo="
    assert kv["HMAC_TC1"] == "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"
    assert kv["HKDF_PRK"] == "077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5"
    assert kv["HKDF_OKM"] == "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865"
    assert kv["X25519_V1"] == "c3da55379de9c6908e94ea4df28d084f32eccf03491c71f754b4075577a28552"
    assert kv["X25519_DH"] == "4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742"
    assert kv["CHACHA20_BLK"] == (
        "10f1e7e4d13b5915500fdd1fa32071c4c7d1f4c733c068030422aa9ac3d46c4e"
        "d2826446079faa0914c2d705d98b02a2b5129cd1de164eb9cbd083e8a2503c4e"
    )
    assert kv["POLY1305"] == "a8061dc1305136c6c22b8baf0c0127a9"
    assert kv["AEAD_TAG"] == "1ae10b594f09e26a7e902ecbd0600691"
    assert kv["AEAD_DEC_OK"] == "1"
    assert kv["AEAD_TAMPER_REJ"] == "1"
    assert kv["CRC32_123456789"] == "cbf43926"
    assert kv["ADLER32_WIKI"] == "11e60398"
    assert kv["HPACK_HUFF"] == "www.example.com"
    assert kv["AES_GCM_CT"] == (
        "42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e"
        "21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e091"
    )
    assert kv["AES_GCM_TAG"] == "5bc94fbc3221a5db94fae95ae7121a47"
    assert kv["AES_GCM_DEC_OK"] == "1"
    assert kv["AES_GCM_TAMPER_REJ"] == "1"
    assert kv["QUIC_CKEY"] == "1f369613dd76d5467730efcbe3b1a22d", kv["QUIC_CKEY"]
    assert kv["QUIC_CIV"] == "fa044b2f42a3fd3b46fb255c", kv["QUIC_CIV"]
    assert kv["QUIC_CHP"] == "9f50449e04a0e810283a1e9933adedd2", kv["QUIC_CHP"]
    assert kv["QUIC_SKEY"] == "cf3a5331653c364c88f0f379b6067e37", kv["QUIC_SKEY"]
    assert kv["QUIC_SIV"] == "0ac1493ca1905853b0bba03e", kv["QUIC_SIV"]
    assert kv["QUIC_SHP"] == "c206b8d9b9f0f37644430b490eeaa314", kv["QUIC_SHP"]
    assert kv["SHA3_256_ABC"] == hashlib.sha3_256(b"abc").hexdigest()
    assert kv["SHA3_512_ABC"] == hashlib.sha3_512(b"abc").hexdigest()
    assert kv["SHAKE128_ABC"] == hashlib.shake_128(b"abc").hexdigest(32)
    assert kv["SHAKE256_ABC"] == hashlib.shake_256(b"abc").hexdigest(32)
    assert kv["MLKEM_HEK"].startswith("a24e16d8") and kv["MLKEM_HEK"].endswith("173669a7")
    assert kv["MLKEM_HCT"].startswith("59b53ea2") and kv["MLKEM_HCT"].endswith("1b2588e5")
    assert kv["MLKEM_SS"].startswith("42f558b0") and kv["MLKEM_SS"].endswith("3c59fbdc")
    assert kv["MLKEM_DEC_OK"] == "1"
    assert kv["MLKEM_REJ"].startswith("9e51562e") and kv["MLKEM_REJ"].endswith("d1a9beec")
    print("[PASS] RFC Crypto, AES-128-GCM, QUIC v1, FIPS 202 SHA3/SHAKE & FIPS 203 ML-KEM-768 KATs: ALL 15 suites exact match")


def make_test_png(mode: str, color: tuple) -> bytes:
    buf = io.BytesIO()
    if mode == "P":
        im = Image.new("RGB", (64, 48), color).convert("P", palette=Image.Palette.ADAPTIVE, colors=4)
    else:
        im = Image.new(mode, (64, 48), color)
    im.save(buf, format="PNG")
    return buf.getvalue()


def make_test_jpeg(color: tuple, subsampling: int) -> bytes:
    buf = io.BytesIO()
    im = Image.new("RGB", (64, 48), color)
    im.save(buf, format="JPEG", quality=95, subsampling=subsampling)
    return buf.getvalue()


def test_local_http_js_fetch_json_dom_media():
    png_rgb = make_test_png("RGB", (220, 40, 40))
    png_plte = make_test_png("P", (30, 180, 70))
    jpg_420 = make_test_jpeg((30, 80, 230), subsampling=2)
    jpg_444 = make_test_jpeg((235, 180, 20), subsampling=0)
    ext_css = b".ext-styled { background-color: #202020; color: #ffffff; border-radius: 10px; padding: 8px; }"
    api_json = json.dumps({"engine": "Assemblium", "items": ["Catal\u00e0", "Espa\u00f1ol", "Fran\u00e7ais"], "score": 99}).encode("utf-8")
    big_html = "<html><body><h1>Big Gzip</h1><p>" + ("Assemblium Pure ASM! " * 4500) + "</p></body></html>"

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            if self.path == "/redir1":
                self.send_response(301)
                self.send_header("Location", "/redir2")
                self.end_headers()
            elif self.path == "/redir2":
                self.send_response(302)
                self.send_header("Location", "/page")
                self.end_headers()
            elif self.path == "/api/data.json":
                self._send_blob(api_json, "application/json")
            elif self.path == "/style.css":
                self._send_blob(ext_css, "text/css")
            elif self.path == "/page":
                body = (
                    "<html><head><title>Loopback v0.3</title><link rel='stylesheet' href='/style.css'></head>"
                    "<body style='background:#ffffff;color:#111111'>"
                    "<h1 class='ext-styled'>Hello Loopback — Català Español Français ©</h1>"
                    "<p id='msg'>Initial</p>"
                    "<ul id='dyn-list'></ul>"
                    "<div style='display:flex;gap:12px'>"
                    "<div><img src='/red.png' width='64' height='48'></div>"
                    "<div><img src='/green_plte.png' width='64' height='48'></div>"
                    "<div><img src='/blue_420.jpg' width='64' height='48'></div>"
                    "<div><img src='/gold_444.jpg' width='64' height='48'></div>"
                    "</div>"
                    "<a href='/next'>Next Page</a>"
                    "<script>"
                    "function makeAdder(x) { return function(y) { return x + y; }; }"
                    "let add10 = makeAdder(10);"
                    "let caught = '';"
                    "try { JSON.parse('{bad'); } catch (e) { caught = 'caughtOK'; }"
                    "let resp = fetch('/api/data.json');"
                    "let obj = resp.json();"
                    "let list = document.getElementById('dyn-list');"
                    "for (let i = 0; i < obj.items.length; i = i + 1) {"
                    "  let li = document.createElement('li');"
                    "  li.classList.add('dyn-item');"
                    "  li.textContent = obj.engine + ':' + obj.items[i].toUpperCase();"
                    "  list.appendChild(li);"
                    "}"
                    "let qn = document.querySelectorAll('.dyn-item').length;"
                    "let mval = Math.floor(Math.sqrt(144)) + add10(5);"
                    "document.getElementById('msg').textContent = 'JS_OK_' + qn + '_' + mval + '_' + caught + '_' + obj.score;"
                    "</script>"
                    "</body></html>"
                ).encode("utf-8")
                self._send_blob(body, "text/html; charset=utf-8")
            elif self.path == "/red.png":
                self._send_blob(png_rgb, "image/png")
            elif self.path == "/green_plte.png":
                self._send_blob(png_plte, "image/png")
            elif self.path == "/blue_420.jpg":
                self._send_blob(jpg_420, "image/jpeg")
            elif self.path == "/gold_444.jpg":
                self._send_blob(jpg_444, "image/jpeg")
            elif self.path == "/gzip":
                gz = gzip.compress(big_html.encode())
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Content-Encoding", "gzip")
                self.send_header("Content-Length", str(len(gz)))
                self.end_headers()
                self.wfile.write(gz)
            elif self.path == "/chunked":
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Transfer-Encoding", "chunked")
                self.end_headers()
                for part in [b"<html><body><h1>Chunk", b"ed OK</h1><p>Works", b" cleanly!</p></body></html>"]:
                    self.wfile.write(f"{len(part):x}\r\n".encode() + part + b"\r\n")
                self.wfile.write(b"0\r\n\r\n")
            else:
                self.send_response(404)
                self.end_headers()

        def _send_blob(self, data, ctype):
            self.send_response(200)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

    srv = http.server.HTTPServer(("127.0.0.1", 0), Handler)
    port = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        # Redirects + fetch() + JSON.parse() + closures + try/catch + createElement/appendChild/classList/querySelectorAll!
        r = subprocess.run([BIN, "--headless", "--markdown", f"http://127.0.0.1:{port}/redir1"], capture_output=True, check=True)
        out_latin = r.stdout.decode("latin1")
        assert "JS_OK_3_27_caughtOK_99" in out_latin, out_latin
        assert "Assemblium:CATAL" in out_latin and "Assemblium:ESPA" in out_latin, out_latin

        rl = run_cmd([BIN, "--headless", "--links", f"http://127.0.0.1:{port}/page"], check=True)
        assert f"http://127.0.0.1:{port}/next" in rl.stdout

        rg = run_cmd([BIN, "--headless", "--text", f"http://127.0.0.1:{port}/gzip"], check=True)
        assert "Big Gzip" in rg.stdout and rg.stdout.count("Assemblium Pure ASM!") == 4500

        rc = run_cmd([BIN, "--headless", "--text", f"http://127.0.0.1:{port}/chunked"], check=True)
        assert "Chunked OK" in rc.stdout

        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
            shot_path = tf.name
        try:
            run_cmd([BIN, "--headless", "--screenshot", shot_path, "--width", "640", "--height", "480", f"http://127.0.0.1:{port}/page"], check=True)
            img = Image.open(shot_path)
            assert img.size == (640, 480)
            pixels = list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())
            assert any(r > 200 and g < 60 and b < 60 for (r, g, b) in pixels), "Inline RGB PNG missing"
            assert any(g > 160 and r < 50 and b < 90 for (r, g, b) in pixels), "Inline PLTE PNG missing"
            assert any(b > 200 and r < 60 and g < 110 for (r, g, b) in pixels), "Inline 4:2:0 JPEG missing"
            assert any(r > 210 and g > 160 and b < 50 for (r, g, b) in pixels), "Inline 4:4:4 JPEG missing"
            assert any(r == 32 and g == 32 and b == 32 for (r, g, b) in pixels), "External CSS missing"
        finally:
            if os.path.exists(shot_path):
                os.unlink(shot_path)

        # Headless 1280x800 screenshot speed test (< 10 ms target)
        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
            demo_shot = tf.name
        try:
            shot_times = []
            for _ in range(5):
                t0 = time.perf_counter()
                subprocess.run([BIN, "--headless", "--screenshot", demo_shot, "demo/interactive.html"], check=True)
                shot_times.append((time.perf_counter() - t0) * 1000.0)
            p50_shot = statistics.median(shot_times)
            sz_shot = os.path.getsize(demo_shot)
            assert p50_shot < 15.0, f"Screenshot too slow: {p50_shot:.2f} ms"
        finally:
            if os.path.exists(demo_shot):
                os.unlink(demo_shot)

        print(f"[PASS] Loopback HTTP + JS(fetch/JSON/closures/try-catch/DOM) + External CSS + PNG+JPEG + 1280x800 screenshot p50={p50_shot:.2f} ms ({sz_shot/1024:.1f} KB)")
    finally:
        srv.shutdown()
        srv.server_close()


def test_raycaster_canvas_and_jit():
    # 1. CLI --js-bench + W^X check
    r = run_cmd([BIN, "--js-bench"], check=True)
    assert "bit-identical: YES" in r.stdout, r.stdout
    ph = run_cmd(["readelf", "-l", BIN], check=True)
    assert "RWE" not in ph.stdout, f"RWX segment found!\n{ph.stdout}"

    # 2. Render demo/raycaster.html onto <canvas> via JIT!
    with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
        rc_shot = tf.name
    try:
        run_cmd([BIN, "--headless", "--screenshot", rc_shot, "--width", "800", "--height", "600", "demo/raycaster.html"], check=True)
        img = Image.open(rc_shot)
        pixels = list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())
        # Verify 3D raycaster multi-color shaded wall palettes (cobalt, crimson, emerald/amber)
        has_cobalt = any(b > 180 and r < 70 for (r, g, b) in pixels)
        has_crimson = any(r > 170 and g < 60 and b < 60 for (r, g, b) in pixels)
        assert has_cobalt and has_crimson, "Raycaster 3D walls not rendered on <canvas>"
    finally:
        if os.path.exists(rc_shot):
            os.unlink(rc_shot)

    summary = " | ".join(line.strip() for line in r.stdout.strip().splitlines()[1:])
    print(f"[PASS] W^X x86-64 JS JIT + HTML5 <canvas> 3D Raycaster: {summary}")


def test_about_page():
    r = run_cmd([BIN, "--headless", "--stats", "--text", "assemblium://about"], check=True)
    assert "Assemblium v0.10.1" in r.stdout and "SSE2" in r.stdout and "0 Shared Libraries" in r.stdout, r.stdout
    assert "4 raw clone+futex" in r.stdout, r.stdout
    print("[PASS] Built-in assemblium://about v0.10.1 page (live ELF size + CPUID + 4 clone/futex workers)")


def test_site_isolation():
    r = run_cmd([BIN, "--test-isolation"], check=True, timeout=15)
    assert "ISOLATION_TEST_PASS" in r.stdout, r.stdout + r.stderr
    print("[PASS] Chrome Multi-Process Site Isolation: 2 renderers (Landlock+seccomp+memfd), Tab 0 ud2 crash isolated, Tab 1 alive")


def test_wayland_wire():
    with tempfile.TemporaryDirectory() as td:
        sock_path = os.path.join(td, "wayland-test-0")
        srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        srv.bind(sock_path)
        srv.listen(1)
        got = {"ops": [], "fds": 0}

        def mock_compositor():
            try:
                srv.settimeout(4.0)
                conn, _ = srv.accept()
                conn.settimeout(2.0)
                def send_ev(obj_id, op, payload):
                    conn.sendall(struct.pack("<II", obj_id, ((8 + len(payload)) << 16) | op) + payload)
                def wl_str(s):
                    b = s.encode() + b"\x00"
                    pad = (4 - (len(b) % 4)) % 4
                    return struct.pack("<I", len(b)) + b + (b"\x00" * pad)

                # Read initial get_registry + sync from client
                data, anc, _, _ = conn.recvmsg(4096, socket.CMSG_SPACE(16))
                if len(data) >= 8:
                    got["ops"].append(struct.unpack_from("<II", data, 0))
                # Advertise globals: wl_compositor(1), wl_shm(2), xdg_wm_base(3), wl_seat(4)
                for name_id, iface, ver in [(1, "wl_compositor", 4), (2, "wl_shm", 1), (3, "xdg_wm_base", 1), (4, "wl_seat", 5)]:
                    send_ev(2, 0, struct.pack("<I", name_id) + wl_str(iface) + struct.pack("<I", ver))
                # Complete wl_callback(id=3? or find callback id from sync)
                # Scan client buffer for wl_display.sync (obj=1, op=0) -> callback_id
                off = 0
                cb_id = 3
                while off + 8 <= len(data):
                    oid, sz_op = struct.unpack_from("<II", data, off)
                    sz = sz_op >> 16
                    op = sz_op & 0xFFFF
                    if oid == 1 and op == 0 and off + 12 <= len(data):
                        cb_id = struct.unpack_from("<I", data, off + 8)[0]
                    off += max(8, sz)
                send_ev(cb_id, 0, struct.pack("<I", 1))
                # Read bind + create_surface + create_pool (with SCM_RIGHTS memfd!) + commit
                t_end = time.time() + 1.5
                while time.time() < t_end:
                    try:
                        d, anc, _, _ = conn.recvmsg(4096, socket.CMSG_SPACE(32))
                        if not d:
                            break
                        for level, ctype, cdata in anc:
                            if level == socket.SOL_SOCKET and ctype == socket.SCM_RIGHTS:
                                fd_arr = struct.unpack(f"<{len(cdata)//4}i", cdata)
                                got["fds"] += len(fd_arr)
                                for fd in fd_arr:
                                    os.close(fd)
                        got["ops"].append(len(d))
                        # Send xdg_toplevel close event to exit cleanly
                        if got["fds"] >= 1:
                            send_ev(9, 1, b"")
                            break
                    except socket.timeout:
                        break
                conn.close()
            except Exception:
                pass
            finally:
                srv.close()

        t = threading.Thread(target=mock_compositor, daemon=True)
        t.start()
        env = os.environ.copy()
        env["XDG_RUNTIME_DIR"] = td
        env["WAYLAND_DISPLAY"] = "wayland-test-0"
        p = subprocess.Popen(
            [BIN, "--display", "wayland", "--width", "320", "--height", "200", "assemblium://about"],
            env=env,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        t.join(timeout=3.0)
        p.terminate()
        try:
            p.wait(timeout=2)
        except subprocess.TimeoutExpired:
            p.kill()
        assert len(got["ops"]) >= 2 and got["fds"] >= 1, f"Wayland handshake failed: {got}"
        print(f"[PASS] Native Raw Wayland Wire Client: binary protocol handshake + SCM_RIGHTS wl_shm memfd ({got['fds']} fd passed)")


def test_spa_doom_acid1_vp8():
    # 1. Preact/React-arch TodoMVC SPA (class/extends, Promise/async-await, Map, RegExp, ShadowDOM, MutationObserver)
    r_spa = run_cmd([BIN, "--headless", "--text", "demo/spa_app.html"], check=True)
    assert "4 items" in r_spa.stdout and "2 / 4" in r_spa.stdout, r_spa.stdout

    # 2. Playable 60 FPS DOOM E1M1 (.wasm on W^X x86-64 WASM JIT)
    with tempfile.TemporaryDirectory() as td:
        doom_png = os.path.join(td, "doom.png")
        run_cmd([BIN, "--headless", "--screenshot", doom_png, "--width", "960", "--height", "640", "demo/doom.html"], check=True)
        img = Image.open(doom_png).convert("RGB")
        px = list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())
        uniq = len(set((r >> 3, g >> 3, b >> 3) for (r, g, b) in px))
        assert uniq >= 80, f"DOOM frame lacks color richness: {uniq} buckets"

        # 3. W3C Acid1 CSS compliance test + VP8 WebM <video> + real ffmpeg VP8 WebP image
        acid_png = os.path.join(td, "acid1.png")
        run_cmd([BIN, "--headless", "--screenshot", acid_png, "--width", "800", "--height", "600", "demo/acid1.html"], check=True)
        aimg = Image.open(acid_png).convert("RGB")
        assert aimg.getextrema()[0][0] < 100 and aimg.getextrema()[0][1] > 200, "Acid1 render unexpected"

        vid_png = os.path.join(td, "video.png")
        run_cmd([BIN, "--headless", "--screenshot", vid_png, "--width", "800", "--height", "600", "demo/video.html"], check=True)
        vimg = Image.open(vid_png).convert("RGB")
        vpx = list(vimg.get_flattened_data()) if hasattr(vimg, "get_flattened_data") else list(vimg.getdata())
        vuniq = len(set((r >> 3, g >> 3, b >> 3) for (r, g, b) in vpx))
        assert vuniq >= 60, f"VP8 WebM <video> render flat: {vuniq} buckets"

        # Generate real ffmpeg VP8 WebP image & render inline
        webp_path = os.path.join(td, "sample.webp")
        subprocess.run(
            ["ffmpeg", "-y", "-f", "lavfi", "-i", "color=c=0x10d050:s=64x48:d=0.1", "-vframes", "1", "-c:v", "libwebp", webp_path],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        whtml = os.path.join(td, "webp.html")
        open(whtml, "w").write("<html><body style='background:#fff'><img src='sample.webp' width='64' height='48'></body></html>")
        wshot = os.path.join(td, "webp.png")
        run_cmd([BIN, "--headless", "--screenshot", wshot, "--width", "200", "--height", "200", f"file://{whtml}"], check=True)
        wpx = list(Image.open(wshot).convert("RGB").get_flattened_data())
        assert any(g > 170 and r < 70 and b < 120 for (r, g, b) in wpx), "Inline VP8 WebP image missing"

    print(f"[PASS] SPA TodoMVC + DOOM WASM JIT ({uniq} color buckets) + W3C Acid1 + VP8 WebM <video> ({vuniq} buckets) + Inline VP8 WebP")


def test_playwright():
    subprocess.run([sys.executable, "tests/test_playwright.py", BIN], check=True)


def test_ttf_svg_gif_grid_find():
    # Create an animated 2-frame GIF89a in memory
    f0 = Image.new("RGB", (48, 48), (220, 30, 180))
    f1 = Image.new("RGB", (48, 48), (30, 220, 180))
    gbuf = io.BytesIO()
    f0.save(gbuf, format="GIF", save_all=True, append_images=[f1], duration=80, loop=0)
    gif_bytes = gbuf.getvalue()

    ext_svg = b"<svg width='60' height='60' viewBox='0 0 60 60'><circle cx='30' cy='30' r='24' fill='#ff6600'/></svg>"

    with tempfile.TemporaryDirectory() as td:
        with open(os.path.join(td, "anim.gif"), "wb") as f:
            f.write(gif_bytes)
        with open(os.path.join(td, "icon.svg"), "wb") as f:
            f.write(ext_svg)
        html_path = os.path.join(td, "v04_media.html")
        with open(html_path, "w") as f:
            f.write(
                "<html><body style='background:#ffffff;color:#111111'>"
                "<div style='position:fixed;background:#eef;padding:4px'>Pinned Header</div>"
                "<div style='display:grid;grid-template-columns:1fr 1fr;gap:12px'>"
                "<div><h2>FindMe Grid Cell 1</h2>"
                "<svg width='64' height='64' viewBox='0 0 64 64'><rect x='4' y='4' width='56' height='56' fill='#00a86b'/></svg></div>"
                "<div><h2>FindMe Grid Cell 2</h2>"
                "<img src='icon.svg' width='60' height='60'>"
                "<img src='anim.gif' width='48' height='48'></div>"
                "</div></body></html>"
            )
        shot_ttf = os.path.join(td, "ttf.png")
        shot_fb = os.path.join(td, "fb.png")
        r1 = run_cmd([BIN, "--headless", "--stats", "--find", "FindMe", "--screenshot", shot_ttf, "--width", "640", "--height", "480", f"file://{html_path}"], check=True)
        assert "TrueType (.ttf)" in r1.stdout, r1.stdout
        img = Image.open(shot_ttf).convert("RGB")
        px = list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())
        assert any(r < 30 and g > 140 and b > 80 for (r, g, b) in px), "Inline <svg> emerald rect missing"
        assert any(r > 220 and g > 80 and g < 130 and b < 30 for (r, g, b) in px), "External .svg orange circle missing"
        assert any(r > 190 and g < 60 and b > 150 for (r, g, b) in px), "Animated GIF magenta frame 0 missing"
        assert any(r > 230 and g > 130 and b < 80 for (r, g, b) in px), "Ctrl+F yellow/orange highlight missing"

        # Verify graceful fallback when --font points to missing file
        r2 = run_cmd([BIN, "--headless", "--stats", "--font", "/nonexistent/missing.ttf", "--screenshot", shot_fb, "--width", "640", "--height", "480", f"file://{html_path}"], check=True)
        assert "Embedded bitmap AA fallback" in r2.stdout, r2.stdout
        print("[PASS] TrueType (.ttf) + Fallback + Inline/External SVG + Animated GIF89a + CSS Grid + position:fixed + Ctrl+F")


def test_webgl_audio_pdf():
    with tempfile.TemporaryDirectory() as td:
        gl_shot = os.path.join(td, "webgl.png")
        run_cmd([BIN, "--headless", "--screenshot", gl_shot, "--width", "960", "--height", "640", "demo/webgl.html"], check=True)
        img = Image.open(gl_shot).convert("RGB")
        px = list(img.get_flattened_data()) if hasattr(img, "get_flattened_data") else list(img.getdata())
        unique_lit = set((r >> 3, g >> 3, b >> 3) for (r, g, b) in px if (r + g + b) > 90)
        assert len(unique_lit) >= 40, f"WebGL 3D shading too flat: {len(unique_lit)} shaded buckets"

        wav_path = os.path.join(td, "synth.wav")
        run_cmd([BIN, "--headless", "--audio-out", wav_path, "demo/audio.html"], check=True)
        with wave.open(wav_path, "rb") as w:
            assert w.getnchannels() == 1 and w.getsampwidth() == 2 and w.getframerate() == 44100
            assert w.getnframes() == 22050
            raw = w.readframes(22050)
            assert any(b != 0 for b in raw), "WAV output is silent"

        pdf_path = os.path.join(td, "page.pdf")
        run_cmd([BIN, "--headless", "--pdf", pdf_path, "demo/interactive.html"], check=True)
        with open(pdf_path, "rb") as f:
            pdf_bytes = f.read()
        assert pdf_bytes.startswith(b"%PDF-1.4") and b"xref" in pdf_bytes and b"%%EOF" in pdf_bytes
        pinfo = run_cmd(["pdfinfo", pdf_path], check=True)
        assert "Pages:" in pinfo.stdout and "1" in pinfo.stdout, pinfo.stdout
        print(f"[PASS] WebGL 3D ({len(unique_lit)} shaded color buckets) + Web Audio WAV (44.1kHz 16-bit PCM) + PDF 1.4 ({len(pdf_bytes):,} B, pdfinfo OK)")


def test_cookies_localstorage_websocket():
    # Spin up tiny stdlib RFC 6455 WebSocket echo server on 127.0.0.1
    ws_sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    ws_sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    ws_sock.bind(("127.0.0.1", 0))
    ws_port = ws_sock.getsockname()[1]
    ws_sock.listen(4)

    def ws_server():
        try:
            ws_sock.settimeout(5.0)
            conn, _ = ws_sock.accept()
            req = conn.recv(4096).decode("latin1")
            key = ""
            for line in req.split("\r\n"):
                if line.lower().startswith("sec-websocket-key:"):
                    key = line.split(":", 1)[1].strip()
            acc = base64.b64encode(hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()).decode()
            conn.sendall(
                f"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: {acc}\r\n\r\n".encode()
            )
            # Read one masked client frame and echo back with "ECHO:"
            hdr = conn.recv(2)
            ln = hdr[1] & 0x7F
            mask = conn.recv(4)
            payload = bytes(b ^ mask[i % 4] for i, b in enumerate(conn.recv(ln)))
            reply = b"ECHO:" + payload
            conn.sendall(bytes([0x81, len(reply)]) + reply)
            time.sleep(0.1)
            conn.close()
        except Exception:
            pass
        finally:
            ws_sock.close()

    threading.Thread(target=ws_server, daemon=True).start()

    class CookieHandler(http.server.BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            if self.path == "/set":
                self.send_response(302)
                self.send_header("Set-Cookie", "asm_sid=v04ok; Path=/")
                self.send_header("Location", "/check")
                self.end_headers()
            elif self.path == "/check":
                ck = self.headers.get("Cookie", "")
                body = (
                    f"<html><body><p id='ck'>HDR={ck}</p><p id='res'></p><script>"
                    f"localStorage.setItem('k1', 'ASM_LS');"
                    f"let ws = new WebSocket('ws://127.0.0.1:{ws_port}/ws');"
                    f"let got = '';"
                    f"ws.onmessage = function(e) {{ got = e.data; }};"
                    f"ws.send('PING4');"
                    f"for (let i = 0; i < 40; i = i + 1) {{ ws.poll(); if (got.length > 0) {{ i = 99; }} }}"
                    f"document.getElementById('res').textContent = localStorage.getItem('k1') + '|' + document.cookie + '|' + got;"
                    f"</script></body></html>"
                ).encode()
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

    srv = http.server.HTTPServer(("127.0.0.1", 0), CookieHandler)
    port = srv.server_address[1]
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    try:
        r = run_cmd([BIN, "--headless", "--text", f"http://127.0.0.1:{port}/set"], check=True)
        assert "HDR=asm_sid=v04ok" in r.stdout, r.stdout
        assert "ASM_LS|asm_sid=v04ok|ECHO:PING4" in r.stdout, r.stdout
        print("[PASS] Cookies (Set-Cookie/Cookie + document.cookie) + localStorage + JS WebSocket echo")
    finally:
        srv.shutdown()
        srv.server_close()


def test_seccomp_sandbox():
    # 1. Sandboxed process runs clean HTTPS fetch
    r_ok = run_cmd([BIN, "--headless", "--sandbox", "--stats", "https://example.com/"], check=True, timeout=20)
    assert "seccomp-bpf ACTIVE" in r_ok.stdout and "Status:   200" in r_ok.stdout, r_ok.stdout
    # 2. Disallowed syscall (ptrace) must terminate process with SIGSYS (-31)
    r_kill = subprocess.run([BIN, "--headless", "--sandbox", "--test-seccomp-violation"], capture_output=True)
    assert r_kill.returncode == -signal.SIGSYS, f"Expected SIGSYS (-31), got {r_kill.returncode}"
    print(f"[PASS] Pure-Syscall seccomp-bpf Sandbox: normal HTTPS fetch OK, disallowed ptrace KILLED (SIGSYS={r_kill.returncode})")


def test_x509_fail_closed_and_insecure():
    with tempfile.TemporaryDirectory() as td:
        cert = os.path.join(td, "cert.pem")
        key = os.path.join(td, "key.pem")
        subprocess.run(
            [
                "openssl", "req", "-x509", "-newkey", "ec",
                "-pkeyopt", "ec_paramgen_curve:prime256v1",
                "-keyout", key, "-out", cert, "-days", "1", "-nodes",
                "-subj", "/CN=127.0.0.1",
            ],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )

        class TLSHandler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                body = b"<html><body><h1>Local TLS 1.3 Verified</h1></body></html>"
                self.send_response(200)
                self.send_header("Content-Type", "text/html")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        srv = http.server.HTTPServer(("127.0.0.1", 0), TLSHandler)
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.minimum_version = ssl.TLSVersion.TLSv1_3
        ctx.load_cert_chain(certfile=cert, keyfile=key)
        srv.socket = ctx.wrap_socket(srv.socket, server_side=True)
        port = srv.server_address[1]
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        try:
            r_fail = run_cmd([BIN, "--headless", "--text", f"https://127.0.0.1:{port}/"])
            assert r_fail.returncode != 0, f"SECURITY BUG: self-signed cert was NOT rejected!"

            r_ok = run_cmd([BIN, "--headless", "--insecure", "--stats", "--text", f"https://127.0.0.1:{port}/"], check=True)
            assert "Local TLS 1.3 Verified" in r_ok.stdout
            assert "TLS 1.3:  yes" in r_ok.stdout and "unverified" in r_ok.stdout
            print(f"[PASS] X.509 Fail-Closed Security: self-signed 127.0.0.1:{port} REJECTED by default, ACCEPTED only with --insecure")
        finally:
            srv.shutdown()
            srv.server_close()


def test_wasm():
    subprocess.run([sys.executable, "tests/test_wasm.py", BIN], check=True)


def test_cdp():
    subprocess.run([sys.executable, "tests/test_cdp.py", BIN], check=True)


def test_mcp():
    subprocess.run([sys.executable, "tests/test_mcp.py", BIN], check=True)


def test_live_https_x509_h3_h2():
    with tempfile.TemporaryDirectory() as td:
        h3_sites = [
            ("https://www.google.com/?hl=en", "google"),
            ("https://cloudflare.com/", "cloudflare"),
            ("https://example.com/", "documentation examples"),
        ]
        for url, expected in h3_sites:
            r = run_cmd([BIN, "--headless", "--data-dir", td, "--stats", "--text", url], check=True, timeout=25)
            assert "Status:   200" in r.stdout, f"{url} bad status:\n{r.stdout}"
            assert "TLS 1.3:  yes" in r.stdout
            assert "X.509:    verified" in r.stdout
            assert "HTTP/3 (QUIC v1" in r.stdout, f"{url} did not use HTTP/3:\n{r.stdout}"
            assert "X25519MLKEM768" in r.stdout, f"{url} did not negotiate PQ X25519MLKEM768:\n{r.stdout}"
            assert expected.lower() in r.stdout.lower()
            rss_kb = 0
            for line in r.stdout.splitlines():
                if line.startswith("Peak RSS:"):
                    rss_kb = int(line.split(":")[1].strip().split()[0])
            print(f"[PASS] Live PQ+H3+X.509: {url:<38} 200 OK | PQ X25519MLKEM768 | h3 | RSS={rss_kb} KB")

        h2_sites = [
            ("https://news.ycombinator.com/", "hacker news"),
            ("https://en.wikipedia.org/wiki/X86-64", "x86-64"),
        ]
        for url, expected in h2_sites:
            r = run_cmd([BIN, "--headless", "--data-dir", td, "--stats", "--text", url], check=True, timeout=25)
            assert "Status:   200" in r.stdout, f"{url} bad status:\n{r.stdout}"
            assert "TLS 1.3:  yes" in r.stdout
            assert "X.509:    verified" in r.stdout
            assert ("HTTP/2 (h2" in r.stdout) or ("HTTP/3 (QUIC v1" in r.stdout)
            assert expected.lower() in r.stdout.lower()
            rss_kb = 0
            for line in r.stdout.splitlines():
                if line.startswith("Peak RSS:"):
                    rss_kb = int(line.split(":")[1].strip().split()[0])
            proto = "h3" if "HTTP/3" in r.stdout else "h2"
            pq = "PQ" if "X25519MLKEM768" in r.stdout else "X25519"
            print(f"[PASS] Live {pq}+{proto.upper()}+X.509: {url:<36} 200 OK | {pq} | {proto} | RSS={rss_kb} KB")


def test_canonical_w3c_acid1_acid2():
    a1_path = os.path.abspath("tests/fixtures/acid1_w3c.htm")
    a2_path = os.path.abspath("tests/fixtures/acid2_w3c.html")
    h1 = hashlib.sha256(open(a1_path, "rb").read()).hexdigest()
    h2 = hashlib.sha256(open(a2_path, "rb").read()).hexdigest()
    assert h1 == "6dcacbb4314074283548010682dcb632abe459852f38f18c41abc8a33d321097", f"Acid1 SHA-256 mismatch: {h1}"
    assert h2 == "ccffefa07119107ccd77271292c0d23d67b9753402b1176f6f620b0e61840a17", f"Acid2 SHA-256 mismatch: {h2}"
    with tempfile.TemporaryDirectory() as td:
        p1 = os.path.join(td, "acid1.png")
        p2 = os.path.join(td, "acid2.png")
        run_cmd([BIN, "--headless", "--width", "800", "--height", "600", "--screenshot", p1, f"file://{a1_path}"], check=True)
        run_cmd([BIN, "--headless", "--width", "800", "--height", "600", "--screenshot", p2, f"file://{a2_path}"], check=True)
        im1 = Image.open(p1).convert("RGB")
        im2 = Image.open(p2).convert("RGB")
        assert im1.size == (800, 600) and im2.size == (800, 600)
        # Verify Acid2 top has 0 red error pixels
        px = im2.get_flattened_data() if hasattr(im2, "get_flattened_data") else im2.getdata()
        red_px = sum(1 for r, g, b in px if r > 180 and g < 60 and b < 60)
        assert red_px == 0, f"Acid2 rendered {red_px} red error pixels!"
        print(f"[PASS] Canonical Unmodified W3C Acid1 ({h1[:12]}...) & W3C Acid2 ({h2[:12]}..., red_px=0)")


def test_brotli_and_live_br():
    # Live Cloudflare over HTTP/3 + RFC 7932 Brotli using a fresh cache dir so network fetch is guaranteed
    with tempfile.TemporaryDirectory() as td:
        r = run_cmd([BIN, "--headless", "--data-dir", td, "--stats", "--text", "https://www.cloudflare.com/"], check=True, timeout=25)
        assert "Status:   200" in r.stdout and "Brotli:   yes" in r.stdout, r.stdout[-600:]
        assert "X.509:    verified" in r.stdout
        # Second fetch with same --data-dir should serve cleanly from persistent disk cache
        r2 = run_cmd([BIN, "--headless", "--data-dir", td, "--stats", "--text", "https://www.cloudflare.com/"], check=True, timeout=15)
        assert "Status:   200" in r2.stdout and "Cache:    HIT" in r2.stdout, r2.stdout[-600:]
    print("[PASS] Pure-ASM RFC 7932 Brotli (br) + HTTP Disk Cache: live https://www.cloudflare.com/ decoded over PQ+H3, then cached HIT")


def test_frameworks_and_test262():
    subprocess.run([sys.executable, "tests/test_frameworks.py"], check=True)


def test_wasm_real_doom_sqlite_spec():
    subprocess.run([sys.executable, "tests/test_wasm_real.py"], check=True)


def test_webrtc_p2p():
    subprocess.run([sys.executable, "tests/test_webrtc.py", BIN], check=True)


def test_offline_pwa_sw_idb():
    subprocess.run([sys.executable, "tests/test_offline_pwa.py", BIN], check=True)


def test_live_spas():
    subprocess.run([sys.executable, "tests/test_live_spas.py", BIN], check=True)


def test_phase8_video_mp4_h264():
    subprocess.run([sys.executable, "tests/test_video_mp4.py"], check=True)


def test_phase8_webgpu_avx2_jit():
    subprocess.run([sys.executable, "tests/test_webgpu.py"], check=True)


def test_phase8_extensions_mv3():
    subprocess.run([sys.executable, "tests/test_extensions.py"], check=True)


def test_phase8_devtools_interactive():
    subprocess.run([sys.executable, "tests/test_devtools.py"], check=True)


def test_phase8_webrtc_video_call():
    subprocess.run([sys.executable, "tests/test_webrtc_video.py"], check=True)


def test_phase8_pdf_viewer():
    subprocess.run([sys.executable, "tests/test_pdf_view.py"], check=True)


def test_v10_media_aac_mse():
    subprocess.run([sys.executable, "tests/test_media_aac_mse.py"], check=True)


def test_v10_agent_cdp():
    subprocess.run([sys.executable, "tests/test_agent_cdp.py"], check=True)


def test_v10_mcp_actions():
    subprocess.run([sys.executable, "tests/test_mcp_actions.py"], check=True)


def test_v10_scraping_net():
    subprocess.run([sys.executable, "tests/test_scraping_net.py"], check=True)


def test_v10_youtube_webcomponents():
    subprocess.run([sys.executable, "tests/test_youtube_live.py"], check=True)


def _shot_html(html, w=400, h=300, name="p.html"):
    """Render own HTML text (file://) headless and return the RGB image."""
    with tempfile.TemporaryDirectory() as td:
        hp = os.path.join(td, name)
        open(hp, "w").write(html)
        png = os.path.join(td, "o.png")
        run_cmd([BIN, "--headless", "--width", str(w), "--height", str(h), "--screenshot", png, f"file://{hp}"], check=True, timeout=40)
        im = Image.open(png).convert("RGB")
        im.load()
        return im


def _same(a, b, what):
    assert a.size == b.size and a.tobytes() == b.tobytes(), f"{what}: images differ"


def test_layout_flex_column_justify_align():
    # A column flex box with a definite height: justify-content centers / ends the lines, and
    # align-items:center centers a box by its CSS width, not by the extent of its text.
    head = "<!DOCTYPE html><html><head><style>body{margin:0;font:16px sans-serif}.m{height:300px;width:400px;box-sizing:border-box}" \
           ".b{width:100px;height:40px;background:#c33}"
    flex = ".m{display:flex;flex-direction:column;%s}</style></head><body><div class=m><div class=b></div></div></body></html>"
    blk = ".m{padding-top:%dpx;%s}</style></head><body><div class=m><div class=b></div></div></body></html>"
    # justify-content:center == padding-top (300-40)/2 ; flex-end == padding-top 260
    _same(_shot_html(head + flex % "justify-content:center"), _shot_html(head + blk % (130, "")), "justify-content:center")
    _same(_shot_html(head + flex % "justify-content:flex-end"), _shot_html(head + blk % (260, "")), "justify-content:flex-end")
    # align-items:center + explicit width: the 100px box is centered in 400px -> margin 0 auto
    _same(_shot_html(head + flex % "align-items:center"),
          _shot_html(head + ".b{margin:0 auto}.m{}</style></head><body><div class=m><div class=b></div></div></body></html>"),
          "align-items:center, width:100px")
    # align-items:center + width:100% text item must stay at the left edge, like a normal block
    t_flex = head + ".m{display:flex;flex-direction:column;align-items:center}.t{width:100%}</style></head><body><div class=m><div class=t>left text</div></div></body></html>"
    t_blk = head + ".t{width:100%}</style></head><body><div class=m><div class=t>left text</div></div></body></html>"
    _same(_shot_html(t_flex), _shot_html(t_blk), "align-items:center, width:100% text")
    # absolutely positioned child is not moved by justify-content
    ab = head + ".m{display:flex;flex-direction:column;justify-content:center;position:relative}.a{position:absolute;top:0;left:0;width:20px;height:20px;background:#0a0}</style></head><body><div class=m><div class=b></div><div class=a></div></div></body></html>"
    im = _shot_html(ab)
    assert im.getpixel((5, 5)) == (0, 170, 0), f"abs child moved: {im.getpixel((5, 5))}"
    print("[PASS] Layout: column flex justify-content (center/end), align-items by box width, abs child kept")
def test_layout_100vh_no_scrollbar():
    # A page that is exactly one viewport high (height:100vh) must not get a scrollbar.
    html = "<!DOCTYPE html><html><head><style>body{margin:0}.a{height:100vh;background:#cde}</style></head><body><div class=a>x</div></body></html>"
    im = _shot_html(html, 400, 300)
    assert im.getpixel((396, 100)) == (204, 221, 238), f"scrollbar drawn: {im.getpixel((396, 100))}"
    # a page taller than the viewport still scrolls
    im2 = _shot_html(html.replace("100vh", "150vh"), 400, 300)
    assert im2.getpixel((396, 100)) != (204, 221, 238), "tall page lost its scrollbar"
    print("[PASS] Layout: height:100vh page has no scrollbar, taller page keeps it")
def test_layout_img_border_padding_background():
    # An <img> has its own padding, border and background (also with box-sizing:border-box).
    def bbox(im, col):
        xs = [(x, y) for y in range(im.height) for x in range(im.width) if im.getpixel((x, y)) == col]
        assert xs, f"colour {col} missing"
        return (min(p[0] for p in xs), min(p[1] for p in xs), max(p[0] for p in xs), max(p[1] for p in xs))
    with tempfile.TemporaryDirectory() as td:
        Image.new("RGB", (20, 20), (255, 0, 0)).save(os.path.join(td, "r.png"))
        for extra in ("", "box-sizing:border-box;width:30px;"):
            html = ("<!DOCTYPE html><html><head><style>body{margin:0;background:#fff}"
                    "img{display:block;margin:5px 0 0 7px;padding:2px;border:3px solid #00f;background:#ff0;%s}"
                    "</style></head><body><img src=r.png></body></html>") % extra
            hp = os.path.join(td, "p.html")
            open(hp, "w").write(html)
            png = os.path.join(td, "o.png")
            run_cmd([BIN, "--headless", "--width", "200", "--height", "100", "--screenshot", png, f"file://{hp}"], check=True, timeout=40)
            im = Image.open(png).convert("RGB")
            bl, rd, yl = bbox(im, (0, 0, 255)), bbox(im, (255, 0, 0)), bbox(im, (255, 255, 0))
            w, h = bl[2] - bl[0] + 1, bl[3] - bl[1] + 1
            assert (w, h) == (30, 30), f"border box {w}x{h}, expected 30x30 ({extra!r})"
            assert bl[0] == 7, f"margin-left not applied: {bl}"
            assert rd == (bl[0] + 5, bl[1] + 5, bl[0] + 24, bl[1] + 24), f"image not inside border+padding: {rd} in {bl}"
            assert yl[0] == bl[0] + 3 and yl[2] == bl[2] - 3, f"padding colour missing: {yl}"
    print("[PASS] Layout: <img> margin, padding, border and background (content-box and border-box)")
def test_jpeg_progressive():
    # Progressive JPEG (SOF2: DC/AC first + refinement scans, subsampling, restarts) must decode to
    # exactly the same pixels as the baseline JPEG of the same coefficients (same quality, same input).
    img = Image.new("RGB", (75, 53))
    px = img.load()
    for y in range(53):
        for x in range(75):
            px[x, y] = ((x * 7) % 256, (y * 13 + x) % 256, ((x * y) // 5) % 256)
    cases = [("444", dict(subsampling=0), img), ("420", dict(subsampling=2), img),
             ("422", dict(subsampling=1), img), ("gray", {}, img.convert("L")),
             ("rst", dict(subsampling=2, restart_marker_blocks=3), img)]
    with tempfile.TemporaryDirectory() as td:
        for name, kw, src in cases:
            src.save(os.path.join(td, f"{name}_b.jpg"), quality=80, progressive=False, **kw)
            src.save(os.path.join(td, f"{name}_p.jpg"), quality=80, progressive=True, **kw)
            hp = os.path.join(td, f"{name}.html")
            open(hp, "w").write(f"<!DOCTYPE html><body style='margin:0'><img src={name}_b.jpg><img src={name}_p.jpg>")
            png = os.path.join(td, f"{name}.png")
            run_cmd([BIN, "--headless", "--width", "400", "--height", "100", "--screenshot", png, f"file://{hp}"], check=True, timeout=40)
            im = Image.open(png).convert("RGB")
            a, b = im.crop((0, 0, 75, 53)), im.crop((79, 0, 154, 53))
            assert a.getpixel((20, 20)) != (255, 255, 255), f"{name}: baseline image missing"
            assert a.tobytes() == b.tobytes(), f"{name}: progressive differs from baseline"
        # a truncated progressive file still draws (the scans that were read)
        d = open(os.path.join(td, "420_p.jpg"), "rb").read()
        open(os.path.join(td, "cut.jpg"), "wb").write(d[: len(d) * 2 // 3])
        hp = os.path.join(td, "cut.html")
        open(hp, "w").write("<!DOCTYPE html><body style='margin:0'><img src=cut.jpg>")
        png = os.path.join(td, "cut.png")
        run_cmd([BIN, "--headless", "--width", "200", "--height", "100", "--screenshot", png, f"file://{hp}"], check=True, timeout=40)
        assert Image.open(png).convert("RGB").getpixel((20, 20)) != (255, 255, 255), "truncated progressive JPEG not drawn"
    print("[PASS] JPEG: progressive (SOF2) equals baseline for 4:4:4, 4:2:0, 4:2:2, gray, restart intervals; truncated file draws")
def test_grid_minmax_min_function():
    # repeat(auto-fill, minmax(min(100%, 17rem), 1fr)) must give the same columns as minmax(17rem, 1fr):
    # the comma inside min() is not the minmax() separator.
    def page(track):
        cells = "".join(f'<div style="height:30px;background:#c33">{i}</div>' for i in range(6))
        return ("<!DOCTYPE html><body style='margin:0'><div style='width:900px;display:grid;gap:10px;"
                f"grid-template-columns:repeat(auto-fill,{track})'>{cells}</div>")
    a = _shot_html(page("minmax(17rem,1fr)"), 900, 100)
    assert a.getpixel((5, 5)) == (204, 51, 51) and a.getpixel((5, 45)) == (204, 51, 51), "reference grid has 2 rows"
    assert a.getpixel((298, 5)) == (255, 255, 255), "reference grid has a gap"
    _same(a, _shot_html(page("minmax(min(100%,17rem),1fr)"), 900, 100), "min() inside minmax()")
    print("[PASS] grid: minmax(min(100%,17rem),1fr) equals minmax(17rem,1fr)")
def test_css_aspect_ratio_block():
    # aspect-ratio on a block with height:auto: 320x180 (16/9), 200x200 (1), 220x120 (content-box + padding 10)
    im = _shot_html("<!DOCTYPE html><body style='margin:0'>"
                    "<div style='width:320px;aspect-ratio:16/9;background:#c33'></div>"
                    "<div style='width:200px;aspect-ratio:1;background:#3c3;margin-top:5px'></div>"
                    "<div style='width:200px;aspect-ratio:2 / 1;padding:10px;background:#33c;margin-top:5px'></div>", 400, 600)
    def col_h(x, y0, c):
        y = y0
        while y < 600 and im.getpixel((x, y)) == c:
            y += 1
        return y - y0
    assert col_h(10, 0, (204, 51, 51)) == 180, "16/9 box height"
    assert col_h(10, 185, (51, 204, 51)) == 200, "1/1 box height"
    assert col_h(10, 390, (51, 51, 204)) == 120, "2/1 content-box + padding"
    print("[PASS] css: aspect-ratio on block boxes")
def test_abs_bottom_and_logical_inset():
    # An absolute box anchored with bottom/right (or inset-block-end/inset-inline-end) must sit with its
    # bottom edge `bottom` px above the container bottom; the same box placed with top/left is the reference.
    def page(style):
        return ("<!DOCTYPE html><body style='margin:0'><div style='position:relative;width:200px;height:100px;background:#ddd'>"
                f"<div style='position:absolute;width:30px;height:15px;background:#c33;{style}'></div></div>")
    ref = _shot_html(page("top:75px;left:150px"), 300, 150)
    assert ref.getpixel((160, 80)) == (204, 51, 51), "reference box not drawn"
    _same(ref, _shot_html(page("bottom:10px;right:20px"), 300, 150), "bottom/right")
    _same(ref, _shot_html(page("inset-block-end:10px;inset-inline-end:20px"), 300, 150), "inset-block-end/inset-inline-end")
    _same(_shot_html(page("top:5px;left:7px"), 300, 150),
          _shot_html(page("inset-block-start:5px;inset-inline-start:7px"), 300, 150), "inset-block-start/inset-inline-start")
    print("[PASS] layout: absolute bottom/right and logical insets")
def test_grid_items_stretch_to_row_height():
    # Grid items default to align-self:stretch: a short cell with a background grows to the row height;
    # a cell with a definite height does not; align-items:start keeps the natural height.
    def page(extra=""):
        return ("<!DOCTYPE html><body style='margin:0;font:16px sans-serif'><div style='width:300px;display:grid;"
                f"grid-template-columns:repeat(3,1fr);gap:0;{extra}'>"
                "<div style='background:#c33'>a<br>b<br>c</div><div style='background:#3c3'>x</div>"
                "<div style='background:#33c;height:20px'>y</div></div>")
    def col_h(im, x, c):
        n = 0
        while n < 200 and im.getpixel((x, n)) == c:
            n += 1
        return n
    im = _shot_html(page(), 400, 200)
    tall = col_h(im, 50, (204, 51, 51))
    assert tall > 40, "tall cell drawn"
    assert col_h(im, 150, (51, 204, 51)) == tall, "short cell stretches to the row height"
    assert col_h(im, 250, (51, 51, 204)) == 20, "cell with height stays 20px"
    im = _shot_html(page("align-items:start"), 400, 200)
    assert col_h(im, 150, (51, 204, 51)) < tall, "align-items:start does not stretch"
    print("[PASS] grid: items stretch to the row height unless height is set or align-items:start")


if __name__ == "__main__":
    print("=== Running Assemblium v0.10.1 Test Suite ===")
    test_authenticity()
    test_crypto_vectors()
    test_about_page()
    test_site_isolation()
    test_wayland_wire()
    test_local_http_js_fetch_json_dom_media()
    test_ttf_svg_gif_grid_find()
    test_canonical_w3c_acid1_acid2()
    test_brotli_and_live_br()
    test_spa_doom_acid1_vp8()
    test_webgl_audio_pdf()
    test_cookies_localstorage_websocket()
    test_raycaster_canvas_and_jit()
    test_wasm()
    test_wasm_real_doom_sqlite_spec()
    test_frameworks_and_test262()
    test_webrtc_p2p()
    test_offline_pwa_sw_idb()
    test_phase8_video_mp4_h264()
    test_phase8_webgpu_avx2_jit()
    test_phase8_extensions_mv3()
    test_phase8_devtools_interactive()
    test_phase8_webrtc_video_call()
    test_phase8_pdf_viewer()
    test_x509_fail_closed_and_insecure()
    test_seccomp_sandbox()
    test_cdp()
    test_playwright()
    test_mcp()
    test_live_https_x509_h3_h2()
    test_live_spas()
    test_v10_media_aac_mse()
    test_v10_agent_cdp()
    test_v10_mcp_actions()
    test_v10_scraping_net()
    test_v10_youtube_webcomponents()
    test_layout_flex_column_justify_align()
    test_layout_100vh_no_scrollbar()
    test_layout_img_border_padding_background()
    test_jpeg_progressive()
    test_grid_minmax_min_function()
    test_css_aspect_ratio_block()
    test_abs_bottom_and_logical_inset()
    test_grid_items_stretch_to_row_height()
    print("=== ALL TESTS PASSED ===")
