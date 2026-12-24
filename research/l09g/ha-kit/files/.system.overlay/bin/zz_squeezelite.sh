#!/system/bin/sh
# HA project: Squeezelite media player for Music Assistant (auto-restart)
# -o spkr_raw : playback-only device (avoids ALSA 'default' capture side = mic hw:0,3,
#               which the voice satellite holds exclusively)
# -C 2        : close the amp (hw:0,2) when idle, so voice TTS can use it
export LD_LIBRARY_PATH=/system/lib:/lib
sleep 8
while true; do
  # music server from /data/speaker.json (setup portal); empty = autodiscover
  MS=$(/data/py/bin/python3.11 -c 'import json;print(json.load(open("/data/speaker.json")).get("music_server",""))' 2>/dev/null)
  if test -n "$MS"; then SRV="-s $MS"; else SRV=""; fi
  NAME=$(/data/py/bin/python3.11 -c 'import json;print(json.load(open("/data/speaker.json")).get("name") or "")' 2>/dev/null)
  NAME="${NAME:-@NAME@}"
  /system/bin/squeezelite -o spkr_raw -n "$NAME" -C 2 -m @MAC@ $SRV
  sleep 5
done
