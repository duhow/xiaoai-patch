#!/system/bin/sh
# HA voice satellite (wyoming-satellite) for L09G "@NAME@"
# Wake word: if /data/.wake_local exists, detect ON DEVICE with microWakeWord
# (/data/mww/run.sh, words in /data/mww/words) and stream to HA only after a
# detection. Otherwise HA decides: the satellite always streams to HA and HA's
# pipeline wake stage (oww on the PC) detects it. Switch = create/delete the
# flag file, then kill the wyoming_satellite process (the loop restarts it).
sleep 14
export PATH=/system/bin:/bin:/usr/bin:/sbin:/usr/sbin

cleanup_audio() {
  ps 2>/dev/null | grep -E "arecord|aplay|mic_gate" | grep -v grep | while read u pid r; do
    kill -9 "$pid" 2>/dev/null
  done
}

while true; do
  cleanup_audio
  NAME=$(/data/py/bin/python3.11 -c 'import json;print(json.load(open("/data/speaker.json")).get("name") or "")' 2>/dev/null)
  NAME="${NAME:-@NAME@}"
  if test -f /data/.wake_local; then
    set -- --wake-command /data/mww/run.sh --wake-refractory-seconds 3
  else
    set --
  fi
  /data/py/bin/python3.11 -m wyoming_satellite \
    --name "$NAME" \
    --uri tcp://0.0.0.0:10700 \
    --mic-command "/data/py/bin/python3.11 /data/mic_gate.py" \
    --snd-command "/data/tts_play.sh" --snd-command-rate 22050 \
    --detection-command "/data/py/bin/python3.11 /data/voice_duck.py pause" \
    --event-uri tcp://127.0.0.1:10500 \
    "$@" \
    >/tmp/wyoming.log 2>&1
  cleanup_audio
  sleep 5
done
