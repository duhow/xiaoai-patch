#!/data/py/bin/python3.11
"""HA microphone-mute switch for the L09G speaker (MQTT discovery).

Mutes the mic SAFELY: it only creates/removes /tmp/.mic_muted, which mic_gate.py
honours by zero-filling the mic audio while the wyoming satellite keeps streaming.
openWakeWord therefore just hears a quiet room and the HA wake-word pipeline run
is never torn down -- unlike the built-in wyoming satellite mute, which aborts the
run and leaves D deaf. Unmute restores wake instantly, with no restart.
"""
import json, os, logging
import paho.mqtt.client as mqtt

try:
    CFG = json.load(open("/data/speaker.json"))
except Exception:
    CFG = {}
NAME = CFG.get("name") or "@NAME@"
BROKER = CFG.get("mqtt_host") or "homeassistant.local"
PORT = int(CFG.get("mqtt_port") or 1883)
UID = "l09g_@MACHEX@_micmute"
BASE = "l09g/@MACHEX@/micmute"
DISC = "homeassistant/switch/%s/config" % UID
FLAG = "/tmp/.mic_muted"

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(message)s")
log = logging.getLogger("micmute")


def state():
    return "ON" if os.path.exists(FLAG) else "OFF"


def publish_state(c):
    c.publish(BASE + "/state", state(), retain=True)


def on_connect(c, ud, flags, rc, props):
    log.info("mqtt connected: %s", rc)
    disc = {
        "name": "Microphone mute",
        "unique_id": UID,
        "object_id": "@SLUG@_mic_mute",
        "command_topic": BASE + "/set",
        "state_topic": BASE + "/state",
        "availability_topic": BASE + "/status",
        "payload_on": "ON",
        "payload_off": "OFF",
        "icon": "mdi:microphone-off",
        "device": {"identifiers": ["l09g_@MACHEX@"], "name": NAME,
                   "manufacturer": "Xiaomi", "model": "L09G (de-Googled)"},
    }
    c.publish(DISC, json.dumps(disc), retain=True)
    c.publish(BASE + "/status", "online", retain=True)
    c.subscribe(BASE + "/set")
    publish_state(c)


def on_message(c, ud, msg):
    cmd = msg.payload.decode(errors="ignore").strip().upper()
    if cmd == "ON":
        try:
            open(FLAG, "w").close()
        except OSError:
            pass
    elif cmd == "OFF":
        try:
            os.remove(FLAG)
        except OSError:
            pass
    else:
        return
    log.info("mic mute -> %s", state())
    publish_state(c)


def main():
    user, pw = open("/data/.mqtt_cred").read().split("\n")[:2]
    c = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="l09g-@MACHEX@-micmute")
    c.username_pw_set(user, pw)
    c.will_set(BASE + "/status", "offline", retain=True)
    c.on_connect = on_connect
    c.on_message = on_message
    c.reconnect_delay_set(2, 30)
    c.connect_async(BROKER, PORT, 30)
    c.loop_forever()


if __name__ == "__main__":
    main()
