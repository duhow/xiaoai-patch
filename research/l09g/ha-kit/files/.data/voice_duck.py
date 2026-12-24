#!/data/py/bin/python3.11
# Voice ducking for the L09G speakers (2026-12-18).
# At wake ("pause", run by wyoming-satellite --detection-command): if music is
# playing, save each playing speaker's volume and drop it to DUCK (10%). If the
# configured sync group ("duck_group") is playing, both members are ducked so the pair
# stays balanced. A background watcher restores the volumes once the voice
# interaction is over (HA satellite back to idle and no TTS playing).
# "resume" (called by tts_play.sh) restores immediately.
# A member whose volume was changed during the interaction (e.g. "set volume to
# 50") is NOT restored, so voice volume commands stick. Music is never paused.
import sys, os, json, time, subprocess, urllib.request

TOKEN = open("/data/.ha_token").read().strip()
ENT = "media_player.squeezeplay_@MACUND@"                       # this speaker's squeezelite player
SAT = "assist_satellite.@SLUG@"                       # this speaker's HA assist_satellite entity
GROUP = ""     # optional sync group that includes this speaker (speaker.json "duck_group")
DUCK = 0.10
VOLAUTO = ""   # optional "set volume to N" voice automation (speaker.json "volume_automation")
try:
    _CFG = json.load(open("/data/speaker.json"))
    ENT = _CFG.get("player_entity") or ENT
    SAT = _CFG.get("satellite_entity") or SAT
    GROUP = _CFG.get("duck_group") or GROUP
    VOLAUTO = _CFG.get("volume_automation") or VOLAUTO
    BASE = _CFG.get("ha_url", "").rstrip("/") or "http://homeassistant.local"
except Exception:
    BASE = "http://homeassistant.local"
FLAG = "/tmp/.voice_ducked"         # JSON {"t": duck epoch, "vols": {entity_id: saved_volume}}
LOG = "/tmp/voice_duck.log"
H = {"Authorization": "Bearer " + TOKEN, "Content-Type": "application/json"}

def log(msg):
    try:
        with open(LOG, "a") as f:
            f.write("%s %s\n" % (time.strftime("%H:%M:%S"), msg))
    except OSError:
        pass

def req(path, data=None, timeout=12):
    body = json.dumps(data).encode() if data is not None else None
    r = urllib.request.Request(BASE + path, data=body, headers=H,
                               method=("POST" if data is not None else "GET"))
    return urllib.request.urlopen(r, timeout=timeout).read()

def req_retry(path, data, tries=4, gap=1.0):
    last = None
    for i in range(tries):
        try:
            req(path, data); return True
        except Exception as e:
            last = e; time.sleep(gap)
    log("%s failed after %d tries: %s" % (path, tries, last))
    return False

def st_of(ent, timeout=8):
    try:
        return json.loads(req("/api/states/" + ent, timeout=timeout))
    except Exception:
        return {}

def vol_of(st):
    return st.get("attributes", {}).get("volume_level")

VOLFILE = "/data/.tts_factory"  # ALSA "Factory" value for TTS, matching the player volume

def save_tts_volume(vol):
    if vol is None:
        return
    db = (100.0 / 101.0) * 0.5 * (vol * 100 - 100) if vol > 0 else -58.0
    val = max(0, min(1000, round(1000 * (1 + db / 58.0))))
    try:
        if open(VOLFILE).read().strip() == str(val):
            return
    except OSError:
        pass
    with open(VOLFILE, "w") as f:
        f.write(str(val))

def set_vol(ent, v):
    return req_retry("/api/services/media_player/volume_set",
                     {"entity_id": ent, "volume_level": round(v, 3)})

def restore():
    # Claim the flag atomically so the watcher and tts_play.sh never both restore.
    claim = FLAG + ".%d" % os.getpid()
    try:
        os.rename(FLAG, claim)
    except OSError:
        return
    try:
        d = json.load(open(claim))
        saved, t = d.get("vols", {}), d.get("t", 0)
    except Exception:
        saved, t = {}, 0
    # A voice "set volume" command during this interaction wins, even if it asked
    # for the same 10% as the duck level.
    lt = (st_of(VOLAUTO) if VOLAUTO else {}).get("attributes", {}).get("last_triggered")
    if lt and t:
        try:
            from datetime import datetime
            if datetime.fromisoformat(lt).timestamp() > t - 1:
                log("restore skipped: volume command at %s" % lt)
                saved = {}
        except Exception:
            pass
    for ent, v in saved.items():
        cur = vol_of(st_of(ent))
        if cur is not None and abs(cur - DUCK) > 0.015:
            log("restore %s skipped: volume changed to %s during voice" % (ent, cur))
            continue
        ok = set_vol(ent, v)
        log("restore %s -> %s %s" % (ent, v, "ok" if ok else "FAILED"))
    try:
        os.remove(claim)
    except OSError:
        pass

def duck():
    me = st_of(ENT)
    if os.path.exists(FLAG):            # already ducked (repeat wake): keep the saved volumes
        return
    save_tts_volume(vol_of(me))         # TTS level = real music level, not the duck level
    grp = st_of(GROUP) if GROUP else {}
    if grp.get("state") == "playing" and ENT in (grp.get("attributes", {}).get("group_members") or []):
        targets = [m for m in grp["attributes"]["group_members"] if m != GROUP]
    elif me.get("state") == "playing":
        targets = [ENT]
    else:
        return
    saved = {}
    for m in targets:
        v = vol_of(me) if m == ENT else vol_of(st_of(m))
        if v is not None and v > DUCK + 0.005:
            saved[m] = v
    if not saved:
        return
    with open(FLAG, "w") as f:
        json.dump({"t": time.time(), "vols": saved}, f)
    for m in saved:
        set_vol(m, DUCK)
    log("ducked %s" % saved)

def watch():
    # Wait for the interaction to finish, then restore. Max ~45 s.
    t0 = time.monotonic(); seen_busy = False; idle_since = None
    while time.monotonic() - t0 < 45:
        if not os.path.exists(FLAG):
            return                      # already restored by tts_play.sh
        s = st_of(SAT, timeout=4).get("state")
        busy = (s not in (None, "idle", "unavailable")) or os.path.exists("/tmp/.tts_playing")
        if busy:
            seen_busy = True; idle_since = None
        else:
            idle_since = idle_since or time.monotonic()
            # idle for 1.5 s after the interaction, or never got busy within 8 s
            if (seen_busy and time.monotonic() - idle_since > 1.5) or \
               (not seen_busy and time.monotonic() - t0 > 8):
                break
        time.sleep(0.5)
    restore()

cmd = sys.argv[1] if len(sys.argv) > 1 else ""
try:
    if cmd == "pause":
        # Return at once so the satellite isn't held up; the real work runs detached.
        subprocess.Popen([sys.executable, os.path.abspath(__file__), "duckd"],
                         stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, start_new_session=True)
    elif cmd == "duckd":
        duck()
        if os.path.exists(FLAG):
            watch()
    elif cmd == "resume":
        restore()
    elif cmd == "state":
        print(st_of(ENT).get("state"))
except Exception as e:
    log("%s error: %s" % (cmd, e))
