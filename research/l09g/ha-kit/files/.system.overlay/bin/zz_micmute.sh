#!/system/bin/sh
sleep 8
while true; do
  /data/py/bin/python3.11 /data/mic_mute.py >/tmp/micmute.log 2>&1
  sleep 3
done
