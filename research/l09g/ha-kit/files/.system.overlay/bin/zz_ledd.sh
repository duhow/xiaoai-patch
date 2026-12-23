#!/system/bin/sh
sleep 6
while true; do
  /data/py/bin/python3.11 /data/ledd.py >/tmp/ledd.log 2>&1
  sleep 3
done
