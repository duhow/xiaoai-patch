#!/data/py/bin/python3.11
"""HA wake-word settings for the L09G speaker (MQTT discovery).

Two entities on the speaker's existing MQTT device:
  select "Wake word"            - which on-device microWakeWord model(s) to use,
                                  or "PC (Home Assistant)" = old mode, the satellite
                                  streams all audio and HA's pipeline detects the word.
  number "Wake word threshold"  - detection threshold in %, for all active words.
                                  Higher = stricter (fewer false wakes, more misses).
                                  Changing the word resets it to that model's default.

  number "Microphone gain"      - ALSA 'pdm gain' (linear digital multiplier, 1 = factory,
                                  2 = +6 dB, 8 = +18 dB). Applied live, no restart; saved in
                                  /data/mic_gain and re-applied whenever this daemon starts (boot).

Files it manages: /data/.wake_local (flag), /data/mww/words, /data/mww/cutoff, /data/mic_gain.
After a change it restarts the wyoming satellite (zz_voice.sh relaunches it ~5 s later).
"""
import glob, json, logging, os, signal, subprocess, threading
import paho.mqtt.client as mqtt

A = "/data/mww"
MODELS = A + "/app/models"
WORDS = A + "/words"
CUTOFF = A + "/cutoff"
LOCAL = "/data/.wake_local"
PC = "PC (Home Assistant)"
GAIN = "/data/mic_gain"
GAIN_MAX = 64

try:
    CFG = json.load(open("/data/speaker.json"))
except Exception:
    CFG = {}
NAME = CFG.get("name") or "L09G speaker"
BROKER = CFG.get("mqtt_host") or "homeassistant.local"
PORT = int(CFG.get("mqtt_port") or 1883)
MAC = open("/sys/class/net/wlan0/address").read().strip().replace(":", "")
DEV = {"identifiers": ["l09g_" + MAC], "name": NAME,
       "manufacturer": "Xiaomi", "model": "L09G (de-Googled)"}
BASE = "l09g/%s/wake" % MAC
AVAIL = BASE + "/status"
UID_SEL = "l09g_%s_wakeword" % MAC
UID_NUM = "l09g_%s_wakethr" % MAC
UID_GAIN = "l09g_%s_micgain" % MAC

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
log = logging.getLogger("wakecfg")
lock = threading.Lock()
timer = None


def models():
    """{label: (json_path, default_cutoff)} for every model on the speaker."""
    out = {}
    for p in sorted(glob.glob(MODELS + "/*.json")):
        try:
            j = json.load(open(p))
            out[j.get("wake_word") or os.path.basename(p)[:-5]] = (p, float(j["micro"]["probability_cutoff"]))
        except Exception as e:
            log.info("skip %s: %s", p, e)
    return out


def options():
    m = models()
    opts = list(m)
    if len(m) > 1:
        opts.append(" + ".join(m))
    return opts + [PC]


def labels_for(option):
    m = models()
    return [l.strip() for l in option.split(" + ") if l.strip() in m]


def current_word():
    if not os.path.exists(LOCAL):
        return PC
    try:
        paths = [l.strip() for l in open(WORDS) if l.strip()]
    except OSError:
        paths = []
    m = models()
    labels = [l for l, (p, _) in m.items() if p in paths] or ["Alexa"]
    if len(labels) == 1:
        return labels[0]
    return " + ".join(labels) if len(labels) == len(m) else labels[0]


def current_threshold():
    try:
        return round(float(open(CUTOFF).read().strip()) * 100)
    except (OSError, ValueError):
        pass
    m = models()
    cuts = [m[l][1] for l in labels_for(current_word()) if l in m]
    return round(min(cuts) * 100) if cuts else 90


def saved_gain():
    try:
        return max(0, min(GAIN_MAX, int(open(GAIN).read().strip())))
    except (OSError, ValueError):
        return 1


def apply_gain(g):
    r = subprocess.run(["amixer", "-c", "0", "cset", "name=pdm gain", str(g)],
                       stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    log.info("mic gain -> %d (amixer rc %d %s)", g, r.returncode, r.stderr.decode(errors="ignore").strip())


def write(path, text):
    tmp = path + ".tmp"
    with open(tmp, "w") as f:
        f.write(text)
    os.rename(tmp, path)


def restart_satellite():
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            cmd = open("/proc/%s/cmdline" % pid, "rb").read().split(b"\0")
        except OSError:
            continue
        if b"wyoming_satellite" in cmd and b"-m" in cmd:
            log.info("restarting satellite pid %s", pid)
            try:
                os.kill(int(pid), signal.SIGTERM)
            except OSError:
                pass


def schedule_restart():
    global timer
    with lock:
        if timer:
            timer.cancel()
        timer = threading.Timer(2.0, restart_satellite)
        timer.daemon = True
        timer.start()


def publish_state(c):
    c.publish(BASE + "/word/state", current_word(), retain=True)
    c.publish(BASE + "/thr/state", str(current_threshold()), retain=True)
    c.publish(BASE + "/gain/state", str(saved_gain()), retain=True)


def on_connect(c, ud, flags, rc, props):
    log.info("mqtt connected: %s", rc)
    sel = {"name": "Wake word", "unique_id": UID_SEL, "icon": "mdi:account-voice",
           "command_topic": BASE + "/word/set", "state_topic": BASE + "/word/state",
           "options": options(), "availability_topic": AVAIL, "entity_category": "config",
           "device": DEV}
    num = {"name": "Wake word threshold", "unique_id": UID_NUM, "icon": "mdi:tune-vertical",
           "command_topic": BASE + "/thr/set", "state_topic": BASE + "/thr/state",
           "min": 50, "max": 99, "step": 1, "unit_of_measurement": "%", "mode": "slider",
           "availability_topic": AVAIL, "entity_category": "config", "device": DEV}
    gain = {"name": "Microphone gain", "unique_id": UID_GAIN, "icon": "mdi:microphone-plus",
            "command_topic": BASE + "/gain/set", "state_topic": BASE + "/gain/state",
            "min": 0, "max": GAIN_MAX, "step": 1, "unit_of_measurement": "x", "mode": "slider",
            "availability_topic": AVAIL, "entity_category": "config", "device": DEV}
    c.publish("homeassistant/number/%s/config" % UID_GAIN, json.dumps(gain), retain=True)
    c.publish("homeassistant/select/%s/config" % UID_SEL, json.dumps(sel), retain=True)
    c.publish("homeassistant/number/%s/config" % UID_NUM, json.dumps(num), retain=True)
    c.publish(AVAIL, "online", retain=True)
    c.subscribe([(BASE + "/word/set", 0), (BASE + "/thr/set", 0), (BASE + "/gain/set", 0)])
    publish_state(c)


def on_message(c, ud, msg):
    val = msg.payload.decode(errors="ignore").strip()
    try:
        if msg.topic.endswith("/word/set"):
            if val == current_word():
                return
            if val == PC:
                if os.path.exists(LOCAL):
                    os.remove(LOCAL)
            else:
                labels = labels_for(val)
                if not labels:
                    log.info("unknown wake word option %r", val)
                    return
                m = models()
                write(WORDS, "".join(m[l][0] + "\n" for l in labels))
                if os.path.exists(CUTOFF):
                    os.remove(CUTOFF)  # new word -> its own default threshold
                open(LOCAL, "w").close()
            log.info("wake word -> %s", current_word())
            schedule_restart()
        elif msg.topic.endswith("/gain/set"):
            g = max(0, min(GAIN_MAX, round(float(val))))
            write(GAIN, "%d\n" % g)
            apply_gain(g)
        elif msg.topic.endswith("/thr/set"):
            pct = max(50, min(99, round(float(val))))
            if pct == current_threshold() and os.path.exists(CUTOFF):
                return
            write(CUTOFF, "%.2f\n" % (pct / 100))
            log.info("threshold -> %d%%", pct)
            if os.path.exists(LOCAL):
                schedule_restart()
    except Exception as e:
        log.info("error handling %s=%r: %s", msg.topic, val, e)
    publish_state(c)


def main():
    apply_gain(saved_gain())
    user, pw = open("/data/.mqtt_cred").read().split("\n")[:2]
    c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="l09g-%s-wakecfg" % MAC)
    c.username_pw_set(user, pw)
    c.will_set(AVAIL, "offline", retain=True)
    c.on_connect = on_connect
    c.on_message = on_message
    c.reconnect_delay_set(2, 30)
    c.connect_async(BROKER, PORT, 30)
    c.loop_forever()


if __name__ == "__main__":
    main()
