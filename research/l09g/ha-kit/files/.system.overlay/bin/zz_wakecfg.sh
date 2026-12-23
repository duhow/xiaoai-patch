#!/system/bin/sh
# HA project: wake word select + threshold number over MQTT (/data/wake_cfg.py)
sleep 10
while true; do
  /data/py/bin/python3.11 /data/wake_cfg.py >/tmp/wakecfg.log 2>&1
  sleep 3
done
