#!/system/bin/sh
# restore-stock.sh - remove the Home Assistant kit from a Xiaomi L09G and bring
# back the stock Google Cast speaker.
#
# STATUS: not yet run on a real speaker. The dry run (default) is safe; read its
# list before you use --yes.
#
# install.sh never modifies the firmware partitions. Everything it adds lives in
# the writable overlay layers (/cache/.system.overlay, /cache/.chrome.overlay)
# and in /data (= /cache/.data). Deleting those files lets the original firmware
# files show through again. Files that the stock firmware itself keeps in those
# places are left alone.
#
# Usage, from your computer (the kit's SSH runs on port 2222):
#   ssh -p 2222 root@<speaker-ip> 'cat > /tmp/restore.sh' < restore-stock.sh
#   ssh -p 2222 root@<speaker-ip> 'sh /tmp/restore.sh'         # dry run: lists what would go
#   ssh -p 2222 root@<speaker-ip> 'sh /tmp/restore.sh --yes'   # deletes, then reboots
#
# After --yes, SSH access is gone (dropbear and its boot hook are removed).
# Getting back in needs the serial console again (SERIAL-BOOTSTRAP.md).
#
# Before running: remove the speaker from Home Assistant / Music Assistant.
# Think about blocking its internet access in the router first: once the
# Google firmware is back it may install an update that closes the U-Boot root
# route, and then the kit can't be installed again.

DO=0
test "$1" = "--yes" && DO=1

SYS=/cache/.system.overlay
CHR=/cache/.chrome.overlay
DAT=/cache/.data

# Everything install.sh (payload.tgz) creates, plus what the kit's scripts
# write while running. Entries that don't exist are skipped.
OURS="
$SYS/usr/bin/start_wifi_bt.sh
$SYS/bin/zz_sshd.sh
$SYS/bin/zz_squeezelite.sh
$SYS/bin/zz_portal.sh
$SYS/bin/zz_ledd.sh
$SYS/bin/zz_voice.sh
$SYS/bin/zz_micmute.sh
$SYS/bin/zz_wakecfg.sh
$SYS/bin/zz_telnet.sh
$SYS/bin/mute_service
$SYS/bin/dropbear
$SYS/bin/dropbearkey
$SYS/bin/squeezelite
$SYS/lib/libasound.so.2
$SYS/etc/authorized_keys
$SYS/etc/dropbear_rsa_host
$SYS/etc/droproot
$SYS/etc/passwd
$SYS/etc/group
$SYS/etc/nsswitch.conf
$CHR/cast_cli
$CHR/bin/iot_audio_capture
$DAT/py
$DAT/mww
$DAT/licenses
$DAT/droproot
$DAT/ledd.py
$DAT/portal.py
$DAT/ha_time.py
$DAT/mic_gate.py
$DAT/mic_mute.py
$DAT/wake_cfg.py
$DAT/voice_duck.py
$DAT/tts_play.sh
$DAT/libspeexdsp.so.1
$DAT/mic_gain
$DAT/speaker.json
$DAT/.wake_local
$DAT/.ha_token
$DAT/.mqtt_cred
$DAT/.tts_factory
$DAT/.led_state.json
$DAT/__pycache__
$DAT/wifi/wpa_supplicant.conf.bak
$DAT/wifi/wpa_supplicant.conf.preinstall
"
# Kept on purpose (written by the stock firmware):
#   $SYS/chrome, $SYS/etc/cast_audio.json, $SYS/etc/current_firmware_version.json,
#   $SYS/etc/process_monitor.conf, $SYS/lib/libbt-vendor.so,
#   $CHR/chrome-sandbox, $CHR/dumpstate, $CHR/cache, and Google's own /data
#   folders (castauth, chrome, wifi, bt, share, logs, sntpd, widevine, ...).
# /data/wifi/wpa_supplicant.conf stays: the Google firmware uses the same file,
# so the speaker stays on your Wi-Fi. The .bak/.preinstall copies are removed
# because they can hold old Wi-Fi passwords.

# --- safety checks ---
test -d "$SYS" && test -d "$CHR" && test -d "$DAT" || { echo "ABORT: /cache overlay folders not found"; exit 1; }
for f in /system.ro/usr/bin/start_wifi_bt.sh /system.ro/bin/mute_service; do
    test -e "$f" || { echo "ABORT: stock original $f missing; deleting the overlay copy would break boot"; exit 1; }
done

echo "Files from the Home Assistant kit:"
n=0
for f in $OURS; do
    if test -e "$f" || test -L "$f"; then
        echo "  $f"; n=$((n+1))
    fi
done
echo "$n entries found."

# Anything else in the overlays is listed so you can check it by hand.
echo
echo "Other files in the overlays and /data (NOT deleted; normally stock firmware):"
for d in "$SYS" "$SYS/bin" "$SYS/etc" "$SYS/lib" "$SYS/usr/bin" "$CHR" "$CHR/bin" "$DAT"; do
    test -d "$d" || continue
    for f in "$d"/* "$d"/.[!.]*; do
        test -e "$f" || test -L "$f" || continue
        case " $(echo $OURS) " in *" $f "*) continue ;; esac
        case "$f" in "$SYS/bin"|"$SYS/etc"|"$SYS/lib"|"$SYS/usr"|"$CHR/bin") continue ;; esac
        echo "  $f"
    done
done

if test "$DO" != 1; then
    echo
    echo "DRY RUN: nothing deleted. Run again with --yes to delete the kit's files and reboot."
    exit 0
fi

echo
echo "Deleting..."
for f in $OURS; do
    if test -e "$f" || test -L "$f"; then
        rm -rf "$f" && echo "  removed $f" || echo "  FAILED  $f"
    fi
done
sync
echo "Done. Rebooting into the stock Google firmware in 3 seconds; this SSH session will drop."
echo "If the speaker doesn't come back, power-cycle it (unplug for a few seconds)."
sleep 3
sync
reboot
