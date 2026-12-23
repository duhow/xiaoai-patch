#!/data/py/bin/python3.11
"""L09G light bar daemon.

- Owns the AW20072 24-LED RGB bar (/sys/bus/i2c/devices/1-003b/led_rgb).
- Home Assistant light via MQTT discovery (on/off, brightness, RGB).
- Voice status from wyoming-satellite --event-uri (tcp://127.0.0.1:10500):
    detection -> listening (solid blue), transcript -> thinking (spinner),
    synthesize -> speaking (breathing) until /tmp/.tts_playing goes away.
- Physical mute switch (msp430 mute_status) -> solid red.
- Otherwise shows the HA-set light state.
"""
import asyncio, json, math, os, struct, threading, time, logging, urllib.request
from functools import partial

import paho.mqtt.client as mqtt
from wyoming.server import AsyncServer, AsyncEventHandler

N = 24
LED = "/sys/bus/i2c/devices/1-003b/led_rgb"
MUTE = "/sys/bus/i2c/devices/1-000a/mute_status"
TTS_FLAG = "/tmp/.tts_playing"
STATE_FILE = "/data/.led_state.json"
try:
    CFG = json.load(open("/data/speaker.json"))  # editable in the setup portal
except Exception:
    CFG = {}
NAME = CFG.get("name") or "@NAME@"
BROKER = CFG.get("mqtt_host") or "homeassistant.local"
MQTT_PORT = int(CFG.get("mqtt_port") or 1883)
UID = "l09g_@MACHEX@_lightbar"
BASE = "l09g/@MACHEX@/lightbar"
DISC = "homeassistant/light/%s/config" % UID
KEYS = "/dev/input/event1"  # keys-mil09g (msp430)
HA_URL = (CFG.get("ha_url") or "http://homeassistant.local").rstrip("/")
PLAYER = CFG.get("player_entity") or "media_player.squeezeplay_@MACUND@"
VOL_STEP = 0.05
PORTAL_FLAG = "/tmp/.portal_active"      # set by portal.py while the setup hotspot is up
PORTAL_REQUEST = "/tmp/.portal_request"  # we create it on Vol+ & Vol- held 5 s
HOLD_SECONDS = 5
PORTAL_RESULT = "/tmp/.portal_result"    # "ok"/"fail" after a Wi-Fi attempt -> 3 s flash


def portal_result_age():
    try:
        return time.time() - os.stat(PORTAL_RESULT).st_mtime
    except OSError:
        return 1e9

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
log = logging.getLogger("ledd")

lock = threading.Lock()
ha = {"state": "OFF", "brightness": 128, "color": {"r": 255, "g": 160, "b": 60}}
try:
    ha.update(json.load(open(STATE_FILE)))
except Exception:
    pass
ha["state"] = "OFF"  # always start dark after boot; keep last color/brightness
voice = {"mode": "idle", "since": time.monotonic(), "saw_tts": False}
overlay = {"vol": None, "until": 0.0}  # volume meter shown after button press


def set_voice(mode):
    with lock:
        voice.update(mode=mode, since=time.monotonic(), saw_tts=False)
    log.info("voice -> %s", mode)


# ---------------- LED output ----------------
_last = [None] * N


def show(frame):
    """frame: list of N (r,g,b) tuples, 0-255. Writes only changed LEDs."""
    try:
        with open(LED, "w") as f:
            for i, (r, g, b) in enumerate(frame):
                v = (int(r) << 16) | (int(g) << 8) | int(b)
                if _last[i] != v:
                    f.write("%d 0x%06x" % (i, v))
                    f.flush()
                    _last[i] = v
    except OSError as e:
        log.warning("led write failed: %s", e)


def solid(rgb, k=1.0):
    r, g, b = rgb
    return [(r * k, g * k, b * k)] * N


def muted():
    try:
        return open(MUTE).read().strip() not in ("0", "")
    except OSError:
        return False


def animator():
    t0 = time.monotonic()
    while True:
        t = time.monotonic() - t0
        with lock:
            mode, since, saw = voice["mode"], voice["since"], voice["saw_tts"]
            h = dict(ha, color=dict(ha["color"]))
        age = time.monotonic() - since
        # speaking ends when the TTS wrapper's flag has come and gone
        if mode == "speaking":
            playing = os.path.exists(TTS_FLAG)
            if playing and not saw:
                with lock:
                    voice["saw_tts"] = True
            elif (saw and not playing) or age > 30:
                set_voice("idle")
                continue
        elif mode in ("listening", "thinking") and age > 15:
            set_voice("idle")  # pipeline gave up / no answer
            continue
        elif mode == "error" and age > 1.5:
            set_voice("idle")
            continue

        with lock:
            ov_vol, ov_until = overlay["vol"], overlay["until"]
        if ov_vol is not None and time.monotonic() < ov_until and mode == "idle":
            lit = ov_vol * N
            frame = [(255, 255, 255) if i < int(lit) else
                     ((255 * (lit - int(lit)),) * 3 if i == int(lit) else (0, 0, 0))
                     for i in range(N)]
            frame = [(r * 0.5, g * 0.5, b * 0.5) for r, g, b in frame]
        elif muted():
            frame = solid((180, 0, 0))
        elif mode == "listening":
            frame = solid((0, 60, 255))
        elif mode == "thinking":
            pos = (t * 18) % N
            frame = []
            for i in range(N):
                d = min(abs(i - pos), N - abs(i - pos))
                k = max(0.0, 1 - d / 4)
                frame.append((0, 40 * k + 4, 255 * k + 10))
        elif mode == "speaking":
            k = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * 6))
            frame = solid((40, 255, 120), k)
        elif mode == "error":
            frame = solid((255, 60, 0), 0.6 if int(t * 6) % 2 else 0.1)
        elif portal_result_age() < 3:
            ok = open(PORTAL_RESULT).read().strip() == "ok"
            on = int(t * 4) % 2 == 0
            frame = solid((0, 255, 60) if ok else (255, 0, 0), 0.8 if on else 0.0)
        elif os.path.exists(PORTAL_FLAG):
            k = 0.25 + 0.75 * (0.5 + 0.5 * math.sin(t * 2))
            frame = solid((150, 0, 255), k)  # setup hotspot active
        elif h["state"] == "ON":
            c = h["color"]
            frame = solid((c["r"], c["g"], c["b"]), h["brightness"] / 255)
        else:
            frame = solid((0, 0, 0))
        show(frame)
        time.sleep(0.05)


# ---------------- MQTT / Home Assistant ----------------
def publish_state(c):
    with lock:
        payload = {"state": ha["state"], "brightness": ha["brightness"],
                   "color_mode": "rgb", "color": ha["color"]}
    c.publish(BASE + "/state", json.dumps(payload), retain=True)


def on_connect(c, ud, flags, rc, props):
    log.info("mqtt connected: %s", rc)
    disc = {
        "name": "Light bar",
        "unique_id": UID,
        "object_id": "@SLUG@_light_bar",
        "schema": "json",
        "command_topic": BASE + "/set",
        "state_topic": BASE + "/state",
        "availability_topic": BASE + "/status",
        "brightness": True,
        "supported_color_modes": ["rgb"],
        "device": {"identifiers": ["l09g_@MACHEX@"], "name": NAME,
                   "manufacturer": "Xiaomi", "model": "L09G (de-Googled)"},
    }
    c.publish(DISC, json.dumps(disc), retain=True)
    c.publish(BASE + "/status", "online", retain=True)
    c.subscribe(BASE + "/set")
    publish_state(c)


def on_message(c, ud, msg):
    try:
        cmd = json.loads(msg.payload)
    except ValueError:
        return
    with lock:
        if "state" in cmd:
            ha["state"] = "ON" if cmd["state"] == "ON" else "OFF"
        if "brightness" in cmd:
            ha["brightness"] = max(1, min(255, int(cmd["brightness"])))
        if "color" in cmd:
            for k in ("r", "g", "b"):
                if k in cmd["color"]:
                    ha["color"][k] = max(0, min(255, int(cmd["color"][k])))
        snapshot = json.dumps(ha)
    try:
        with open(STATE_FILE, "w") as f:
            f.write(snapshot)
    except OSError:
        pass
    publish_state(c)


def start_mqtt():
    user, pw = open("/data/.mqtt_cred").read().split("\n")[:2]
    c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="l09g-@MACHEX@-lightbar")
    c.username_pw_set(user, pw)
    c.will_set(BASE + "/status", "offline", retain=True)
    c.on_connect = on_connect
    c.on_message = on_message
    c.reconnect_delay_set(2, 30)
    c.connect_async(BROKER, MQTT_PORT, 30)
    c.loop_start()


# ---------------- Physical buttons ----------------
def ha_call(path, data=None):
    tok = open("/data/.ha_token").read().strip()
    body = json.dumps(data).encode() if data is not None else None
    r = urllib.request.Request(HA_URL + path, data=body, method="POST" if body else "GET",
                               headers={"Authorization": "Bearer " + tok,
                                        "Content-Type": "application/json"})
    return json.loads(urllib.request.urlopen(r, timeout=5).read() or b"null")


def on_key(code):
    try:
        if code in (114, 115):
            st = ha_call("/api/states/" + PLAYER)
            vol = st.get("attributes", {}).get("volume_level")
            if vol is None:
                vol = 0.3
            vol = round(max(0.0, min(1.0, vol + (VOL_STEP if code == 115 else -VOL_STEP))), 2)
            with lock:
                overlay.update(vol=vol, until=time.monotonic() + 1.5)
            ha_call("/api/services/media_player/volume_set",
                    {"entity_id": PLAYER, "volume_level": vol})
            log.info("button volume -> %.2f", vol)
        elif code == 139:
            ha_call("/api/services/media_player/media_play_pause", {"entity_id": PLAYER})
            log.info("button play/pause")
        elif code == 116:
            log.info("button mute (status now %s)", muted())
    except Exception as e:
        log.warning("button %s action failed: %s", code, e)


held = {}  # key code -> time pressed (for the setup-hotspot combo)


def combo_watch():
    """Vol+ and Vol- held together (or KEY_RIGHT, which the MSP430 may send for both) for 5 s
    -> ask portal.py to start the setup hotspot."""
    fired = False
    while True:
        now = time.monotonic()
        with lock:
            both = (114 in held and 115 in held and
                    now - max(held[114], held[115]) >= HOLD_SECONDS)
            right = 106 in held and now - held[106] >= HOLD_SECONDS
        if (both or right) and not fired:
            fired = True
            open(PORTAL_REQUEST, "w").close()
            log.info("button combo: setup hotspot requested")
            with lock:
                overlay.update(vol=1.0, until=time.monotonic() + 0.6)  # white flash
        elif not (both or right):
            fired = False
        time.sleep(0.2)


def buttons():
    threading.Thread(target=combo_watch, daemon=True).start()
    while True:
        try:
            with open(KEYS, "rb", buffering=0) as f:
                while True:
                    ev = f.read(16)  # 32-bit userspace: struct input_event = 16 bytes
                    if len(ev) < 16:
                        break
                    _, _, typ, code, val = struct.unpack("llHHi", ev)
                    if typ != 1:
                        continue
                    with lock:
                        if val == 1:
                            held[code] = time.monotonic()
                        elif val == 0:
                            held.pop(code, None)
                    if val == 1 and code in (114, 115, 139, 116):
                        threading.Thread(target=on_key, args=(code,), daemon=True).start()
        except OSError as e:
            log.warning("keys read failed: %s", e)
        time.sleep(2)


# ---------------- Wyoming satellite events ----------------
class EventHandler(AsyncEventHandler):
    async def handle_event(self, event):
        t = event.type
        if t == "detection":
            set_voice("listening")
        elif t == "transcript":
            set_voice("thinking")
        elif t == "synthesize":
            set_voice("speaking")
        elif t == "error":
            set_voice("error")
        return True


async def main():
    threading.Thread(target=animator, daemon=True).start()
    threading.Thread(target=buttons, daemon=True).start()
    start_mqtt()
    server = AsyncServer.from_uri("tcp://127.0.0.1:10500")
    log.info("event server on 127.0.0.1:10500")
    await server.run(partial(EventHandler))


if __name__ == "__main__":
    asyncio.run(main())
