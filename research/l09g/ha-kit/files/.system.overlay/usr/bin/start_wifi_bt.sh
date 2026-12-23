#!/bin/sh
# --- HA project: DNS only from your network (Google DNS off; Google built this switch into dhcpcd hooks) ---
setprop disable_google_dns true
start wpa_supplicant
start net_mgr
start bluetoothtbd
# --- HA project: key-only SSH ---
/system/bin/zz_sshd.sh &
# --- HA project: Squeezelite media player ---
/system/bin/zz_squeezelite.sh &
# --- HA project: Wyoming voice satellite ---
/system/bin/zz_portal.sh &
/system/bin/zz_ledd.sh &
/system/bin/zz_micmute.sh &
/system/bin/zz_wakecfg.sh &
/system/bin/zz_voice.sh &
# --- HA project: unmute amp (replaces neutered mute_service) ---
amixer -c 0 sset "SPK unmute" on
amixer -c 0 cset numid=5 100
amixer -c 0 sset Factory 1000
# --- HA project: time sync from Home Assistant (sntpd has time.google.com built in; init.rc recreates /etc/hosts) ---
/data/py/bin/python3.11 /data/ha_time.py  # maps time.google.com to the HA host from /data/speaker.json
