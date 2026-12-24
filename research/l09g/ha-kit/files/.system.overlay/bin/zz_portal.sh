#!/system/bin/sh
# HA project: Wi-Fi setup hotspot / captive portal (auto when Wi-Fi is down, or Vol+ & Vol- 5 s)
sleep 10
while true; do
  /data/py/bin/python3.11 /data/portal.py >/tmp/portal.log 2>&1
  sleep 5
done
