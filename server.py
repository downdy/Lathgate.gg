import asyncio
import json
import os
import socket
import threading
import time
import urllib.parse
import uuid
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

try:
    import websockets
except ImportError:
    websockets = None

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
SHARED_DIR = os.path.join(BASE_DIR, "shared")
os.makedirs(SHARED_DIR, exist_ok=True)

FILES = {
    "token": os.path.join(BASE_DIR, "token.txt"),
    "alerts": os.path.join(BASE_DIR, "alerts.json"),
    "access": os.path.join(BASE_DIR, "access.json"),
    "gb": os.path.join(BASE_DIR, "guestbook.json"),
    "scores": os.path.join(BASE_DIR, "scores.json"),
    "ttt": os.path.join(BASE_DIR, "ttt.json"),
    "clip": os.path.join(BASE_DIR, "clip.json"),
    "err": os.path.join(BASE_DIR, "server-error.log"),
}

TTT_INIT = {"board": [""] * 9, "turn": "X", "pX": "", "pO": "", "winner": ""}
lock = threading.Lock()


def read_json(path, default):
    if not os.path.exists(path):
        write_json(path, default)
        return json.loads(json.dumps(default))
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return json.loads(json.dumps(default))


def write_json(path, data):
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, separators=(",", ":"))


if not os.path.exists(FILES["token"]):
    with open(FILES["token"], "w", encoding="utf-8") as f:
        f.write("PASTE_YOUR_DISCORD_BOT_TOKEN_HERE")

al_init = read_json(FILES["alerts"], {"cooldown": 60, "channelId": ""})
read_json(FILES["access"], {"mode": "whitelist", "allowed": []})
read_json(FILES["gb"], [])
read_json(FILES["scores"], {"snake": {"name": "--", "val": 0}, "react": {"name": "--", "val": 9999}})
read_json(FILES["ttt"], TTT_INIT)
read_json(FILES["clip"], {"text": "", "time": ""})

state = {
    "id": 0,
    "user": "",
    "type": "hydrate",
    "cooldown": int(al_init.get("cooldown", 60)),
    "channelId": str(al_init.get("channelId", "")).strip(),
    "seen": {},
}


def get_host_ips():
    ips = {"127.0.0.1", "::1"}
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ips.add(s.getsockname()[0])
        s.close()
    except Exception:
        pass
    return ips


HOST_IPS = get_host_ips()
def detect_device_label(ua):
    ua = ua or ""
    if "iPhone" in ua:
        return "iPhone"
    if "iPad" in ua:
        return "iPad"
    if "Android" in ua:
        return "Android"
    if "Mac" in ua:
        return "Mac"
    if "Windows" in ua:
        return "Windows PC"
    return "Device"


class LathgateHandler(BaseHTTPRequestHandler):
    def log_message(self, format, *args):
        pass

    def _client_ip(self):
        ip = self.client_address[0].split("%")[0]
        return ip[7:] if ip.startswith("::ffff:") else ip

    def _read_body(self):
        length = int(self.headers.get("Content-Length", 0))
        if length <= 0:
            return None
        raw = self.rfile.read(length).decode("utf-8", errors="replace")
        try:
            return json.loads(raw)
        except Exception:
            return None

    def _send_json(self, obj, status=200):
        out = json.dumps(obj, separators=(",", ":")).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    def _track_client(self):
        ip = self._client_ip()
        label = detect_device_label(self.headers.get("User-Agent", ""))
        now_str = datetime.now().strftime("%I:%M %p").lstrip("0")
        with lock:
            state["seen"][ip] = {"ip": ip, "label": label, "last": now_str}
        return ip

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, PUT, DELETE, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, X-File-Name")
        self.end_headers()

    def do_GET(self):
        self._handle_request("GET")

    def do_POST(self):
        self._handle_request("POST")

    def do_PUT(self):
        self._handle_request("PUT")

    def do_DELETE(self):
        self._handle_request("DELETE")

    def _handle_request(self, method):
        try:
            ip = self._track_client()
            path = urllib.parse.urlparse(self.path).path.lstrip("/")

            if path == "api/water":
                if method == "POST":
                    data = self._read_body() or {}
                    with lock:
                        if "cooldown" in data or "channelId" in data:
                            if "cooldown" in data:
                                state["cooldown"] = int(data["cooldown"])
                            if "channelId" in data:
                                state["channelId"] = str(data["channelId"]).strip()
                            write_json(FILES["alerts"], {"cooldown": state["cooldown"], "channelId": state["channelId"]})
                        else:
                            state["user"] = str(data.get("user") or "Stream Host").strip()[:24]
                            state["type"] = str(data.get("type") or "hydrate").strip()[:16]
                            state["id"] += 1
                with lock:
                    resp = {
                        "id": state["id"],
                        "user": state["user"],
                        "type": state["type"],
                        "cooldown": state["cooldown"],
                        "channelId": state["channelId"],
                    }
                return self._send_json(resp)

            if path == "api/access":
                is_host = ip in HOST_IPS
                with lock:
                    acc = read_json(FILES["access"], {"mode": "whitelist", "allowed": []})
                    if method == "POST" and is_host:
                        data = self._read_body() or {}
                        if data.get("mode"):
                            acc["mode"] = str(data["mode"])
                        if data.get("addIp"):
                            target = str(data["addIp"]).strip()
                            if target and target not in acc["allowed"]:
                                acc["allowed"].append(target)
                        if data.get("removeIp"):
                            target = str(data["removeIp"]).strip()
                            acc["allowed"] = [x for x in acc["allowed"] if x != target]
                        write_json(FILES["access"], acc)
                    can_dev = is_host or acc["mode"] == "all" or (acc["mode"] == "whitelist" and ip in acc["allowed"])
                    recent = [v for k, v in state["seen"].items() if k not in HOST_IPS]
                return self._send_json({
                    "yourIp": ip,
                    "isHost": is_host,
                    "canDev": can_dev,
                    "mode": acc["mode"],
                    "allowed": acc["allowed"],
                    "recent": recent,
                })

            if path == "api/guestbook":
                with lock:
                    notes = read_json(FILES["gb"], [])
                    if method in ("POST", "PUT", "DELETE"):
                        data = self._read_body() or {}
                        now_str = datetime.now().strftime("%b %d, %I:%M %p").replace(" 0", " ")
                        if method == "POST":
                            name = (str(data.get("name") or "Anonymous").strip())[:24] or "Anonymous"
                            msg = (str(data.get("msg") or "").strip())[:280]
                            if msg:
                                notes.insert(0, {"id": uuid.uuid4().hex[:8], "name": name, "msg": msg, "time": now_str})
                                notes = notes[:50]
                        elif method == "PUT":
                            tid = data.get("id")
                            msg = (str(data.get("msg") or "").strip())[:280]
                            if msg:
                                for item in notes:
                                    if item.get("id") == tid:
                                        item["msg"] = msg
                                        item["time"] = now_str + " (edited)"
                        elif method == "DELETE":
                            tid = data.get("id")
                            notes = [x for x in notes if x.get("id") != tid]
                        write_json(FILES["gb"], notes)
                return self._send_json(notes)

            if path == "api/scores":
                with lock:
                    sc = read_json(FILES["scores"], {"snake": {"name": "--", "val": 0}, "react": {"name": "--", "val": 9999}})
                    if method == "POST":
                        data = self._read_body() or {}
                        player = (str(data.get("name") or "Anonymous").strip())[:24] or "Anonymous"
                        val = int(data.get("val", 0))
                        if data.get("game") == "snake" and val > int(sc["snake"]["val"]):
                            sc["snake"] = {"name": player, "val": val}
                        elif data.get("game") == "react" and 0 < val < int(sc["react"]["val"]):
                            sc["react"] = {"name": player, "val": val}
                        write_json(FILES["scores"], sc)
                return self._send_json(sc)

            if path == "api/ttt":
                with lock:
                    st = read_json(FILES["ttt"], TTT_INIT)
                    if method == "POST":
                        data = self._read_body() or {}
                        act = data.get("action")
                        pname = (str(data.get("name") or "Player").strip())[:20] or "Player"
                        if act == "reset":
                            st = json.loads(json.dumps(TTT_INIT))
                        elif act == "join":
                            if data.get("side") == "X":
                                st["pX"] = pname
                            elif data.get("side") == "O":
                                st["pO"] = pname
                        elif act == "move" and not st["winner"]:
                            idx = int(data.get("idx", -1))
                            side = str(data.get("side", ""))
                            if 0 <= idx <= 8 and st["turn"] == side and st["board"][idx] == "":
                                st["board"][idx] = side
                                wins = [(0,1,2),(3,4,5),(6,7,8),(0,3,6),(1,4,7),(2,5,8),(0,4,8),(2,4,6)]
                                for a, b, c in wins:
                                    if st["board"][a] and st["board"][a] == st["board"][b] == st["board"][c]:
                                        st["winner"] = st["board"][a]
                                if not st["winner"] and "" not in st["board"]:
                                    st["winner"] = "Draw"
                                if not st["winner"]:
                                    st["turn"] = "O" if side == "X" else "X"
                        write_json(FILES["ttt"], st)
                if path == "api/clip":
                with lock:
                    clip = read_json(FILES["clip"], {"text": "", "time": ""})
                    if method == "POST":
                        data = self._read_body() or {}
                        txt = str(data.get("text", ""))[:4000]
                        now_str = datetime.now().strftime("%b %d, %I:%M %p").replace(" 0", " ")
                        clip = {"text": txt, "time": now_str}
                        write_json(FILES["clip"], clip)
                return self._send_json(clip)

            if path == "api/files":
                if method == "POST":
                    raw_name = self.headers.get("X-File-Name", "")
                    safe_name = os.path.basename(urllib.parse.unquote(raw_name))
                    length = int(self.headers.get("Content-Length", 0))
                    if safe_name and length > 0:
                        target = os.path.join(SHARED_DIR, safe_name)
                        with open(target, "wb") as f:
                            remaining = length
                            while remaining > 0:
                                chunk = self.rfile.read(min(65536, remaining))
                                if not chunk:
                                    break
                                f.write(chunk)
                                remaining -= len(chunk)
                elif method == "DELETE":
                    data = self._read_body() or {}
                    safe_name = os.path.basename(str(data.get("name", "")))
                    target = os.path.join(SHARED_DIR, safe_name)
                    if safe_name and os.path.isfile(target):
                        os.remove(target)

                items = []
                for fn in sorted(os.listdir(SHARED_DIR), key=lambda x: os.path.getmtime(os.path.join(SHARED_DIR, x)), reverse=True):
                    fp = os.path.join(SHARED_DIR, fn)
                    if os.path.isfile(fp):
                        items.append({"name": fn, "size": round(os.path.getsize(fp) / 1024.0, 1)})
                return self._send_json(items)

            if not path or path == "/":
                path = "lathgategg.htm"
            elif path == "overlay":
                path = "overlay.html"
            elif path == "favicon.ico":
                path = "fox.png"

            decoded = urllib.parse.unquote(path).lstrip("/\\")
            full_path = os.path.normpath(os.path.join(BASE_DIR, decoded))
            if not full_path.startswith(BASE_DIR) or not os.path.isfile(full_path):
                self.send_response(404)
                self.end_headers()
                return

            ext = os.path.splitext(full_path)[1].lower()
            ctype = {
                ".htm": "text/html; charset=utf-8",
                ".html": "text/html; charset=utf-8",
                ".png": "image/png",
                ".jpg": "image/jpeg",
                ".jpeg": "image/jpeg",
                ".ico": "image/x-icon",
                ".mp3": "audio/mpeg",
                ".wav": "audio/wav",
            }.get(ext, "application/octet-stream")

            with open(full_path, "rb") as f:
                body_bytes = f.read()

            self.send_response(200)
            self.send_header("Content-Type", ctype)
            if decoded.startswith("shared/") or decoded.startswith("shared\\"):
                fn = os.path.basename(full_path)
                self.send_header("Content-Disposition", f'attachment; filename="{fn}"')
            self.send_header("Content-Length", str(len(body_bytes)))
            self.end_headers()
            self.wfile.write(body_bytes)
        except Exception as exc:
            try:
                with open(FILES["err"], "a", encoding="utf-8") as ef:
                    ef.write(f"{datetime.now()}: {exc}\n")
            except Exception:
                pass


async def discord_bot_loop():
    if websockets is None:
        print("[DiscordBot] 'websockets' not installed. Run: pip install websockets")
        return

    last_trigger = {"hydrate": 0.0, "stretch": 0.0}

    while True:
        try:
            with open(FILES["token"], "r", encoding="utf-8") as f:
                token = f.read().strip()
        except Exception:
            token = ""

        if not token or token == "PASTE_YOUR_DISCORD_BOT_TOKEN_HERE":
            await asyncio.sleep(5)
            continue

        try:
            async with websockets.connect("wss://gateway.discord.gg/?v=10&encoding=json") as ws:
                hello = json.loads(await ws.recv())
                hb_interval = hello["d"]["heartbeat_interval"] / 1000.0

                await ws.send(json.dumps({
                    "op": 2,
                    "d": {
                        "token": token,
                        "intents": 33280,
                        "properties": {"os": "windows", "browser": "python", "device": "python"},
                    },
                }))

                async def heartbeat():
                    while True:
                        await asyncio.sleep(hb_interval)
                        await ws.send(json.dumps({"op": 1, "d": None}))

                hb_task = asyncio.create_task(heartbeat())
                try:
                    async for raw_msg in ws:
                        payload = json.loads(raw_msg)
                        if payload.get("op") == 0 and payload.get("t") == "MESSAGE_CREATE":
                            d = payload.get("d", {})
                            author = d.get("author", {})
                            if author.get("bot"):
                                continue
                            content = str(d.get("content", "")).strip().lower()
                            msg_ch = str(d.get("channel_id", ""))
                            with lock:
                                allowed_ch = state["channelId"]
                                cd = state["cooldown"]
                            if (allowed_ch == "" or msg_ch == allowed_ch) and content in ("!hydrate", "!stretch"):
                                cmd = content.lstrip("!")
                                now = time.time()
                                if now - last_trigger[cmd] >= cd:
                                    last_trigger[cmd] = now
                                    with lock:
                                        state["user"] = author.get("username", "Viewer")
                                        state["type"] = cmd
                                        state["id"] += 1
                finally:
                    hb_task.cancel()
        except Exception as exc:
            try:
                with open(FILES["err"], "a", encoding="utf-8") as ef:
                    ef.write(f"{datetime.now()} [DiscordBot]: {exc}\n")
            except Exception:
                pass
            await asyncio.sleep(5)


def run_bot_thread():
    loop = asyncio.new_event_loop()
    asyncio.set_event_loop(loop)
    loop.run_until_complete(discord_bot_loop())


if __name__ == "__main__":
    threading.Thread(target=run_bot_thread, daemon=True).start()
    lan_ip = next(iter(HOST_IPS - {"127.0.0.1", "::1"}), "127.0.0.1")
    print(f"Lathgate.gg Python server running on:")
    print(f"  Local: http://lathgate.local:8080")
    print(f"  LAN:   http://{lan_ip}:8080/")
    server = ThreadingHTTPServer(("0.0.0.0", 8080), LathgateHandler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        server.shutdown()
            return self._send_json(st)
