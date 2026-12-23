#!/bin/sh
# install.sh - set up the Home Assistant voice/music stack on a Xiaomi L09G.
# Run ON THE SPEAKER, as root, after you have a root shell and /cache reachable.
# It is idempotent: safe to re-run (an existing install keeps its wake word,
# threshold, mic gain and on-device/PC choice). It changes only the writable
# overlay + /data, never the firmware. Made for firmware build 138277.
#
#   1. on your computer: ./fetch.sh            (builds payload.tgz)
#   2. get root on the unit (see SERIAL-BOOTSTRAP.md)
#   3. copy payload.tgz + install.sh + install.conf to the speaker (e.g. /tmp)
#   4. sh /tmp/install.sh /tmp/payload.tgz /tmp/install.conf
#   5. power-cycle. If no Wi-Fi is configured, the setup hotspot comes up for the rest.
set -u

PAYLOAD="${1:-./payload.tgz}"
CONF="${2:-./install.conf}"

die() { echo "ERROR: $*" >&2; exit 1; }
log() { echo "[install] $*"; }

test -f "$PAYLOAD" || die "payload not found: $PAYLOAD"
test -f "$CONF"    || die "config not found: $CONF (copy install.conf.example and fill it in)"

# --- read config (simple KEY=VALUE file; values may contain spaces, no quotes needed) ---
getcfg() { sed -n "s/^$1=//p" "$CONF" | head -1; }
SPEAKER_NAME="$(getcfg SPEAKER_NAME)"
HA_URL="$(getcfg HA_URL)"
HA_TOKEN="$(getcfg HA_TOKEN)"
MQTT_HOST="$(getcfg MQTT_HOST)"
MQTT_PORT="$(getcfg MQTT_PORT)"
MQTT_USER="$(getcfg MQTT_USER)"
MQTT_PASS="$(getcfg MQTT_PASS)"
MUSIC_SERVER="$(getcfg MUSIC_SERVER)"
WIFI_SSID="$(getcfg WIFI_SSID)"
WIFI_PSK="$(getcfg WIFI_PSK)"
WIFI_COUNTRY="$(getcfg WIFI_COUNTRY)"
SSH_KEY_LINE="$(getcfg SSH_AUTHORIZED_KEY)"
DUCK_GROUP="$(getcfg DUCK_GROUP)"
VOLUME_AUTOMATION="$(getcfg VOLUME_AUTOMATION)"
SATELLITE_ENTITY="$(getcfg SATELLITE_ENTITY)"

test -n "$SPEAKER_NAME" || die "SPEAKER_NAME is required in $CONF"
test -n "$SSH_KEY_LINE"  || die "SSH_AUTHORIZED_KEY is required in $CONF (your SSH public key)"
test -n "$HA_URL"        || die "HA_URL is required in $CONF (e.g. http://<home-assistant-ip>:8123)"
test -n "$MQTT_HOST"     || die "MQTT_HOST is required in $CONF (your MQTT broker address)"

# --- locate / mount the writable UBIFS (/cache) ---
CACHE=/cache
if test ! -d "$CACHE/.system.overlay" && test ! -d "$CACHE/.data"; then
    if mountpoint -q "$CACHE" 2>/dev/null || grep -q " $CACHE " /proc/mounts 2>/dev/null; then
        :
    else
        log "mounting $CACHE (ubi7)"
        test -c /dev/ubi_ctrl || die "/dev/ubi_ctrl missing - not on the device?"
        ubiattach /dev/ubi_ctrl -m 7 -d 7 >/dev/null 2>&1
        mdev -s 2>/dev/null
        mkdir -p "$CACHE"
        mount -t ubifs ubi7:cache "$CACHE" || die "could not mount $CACHE"
    fi
fi
test -d "$CACHE" || die "$CACHE missing"

SYS="$CACHE/.system.overlay"
CHR="$CACHE/.chrome.overlay"
DAT="$CACHE/.data"
mkdir -p "$SYS/bin" "$SYS/etc" "$SYS/lib" "$SYS/usr/bin" "$CHR/bin" "$DAT" || die "mkdir failed"

# --- derive the per-unit MAC (hardware) ---
MAC=""
for src in /sys/class/net/wlan0/address "$DAT/wifi/wifimac.txt" /data/wifi/wifimac.txt; do
    if test -r "$src"; then MAC="$(cat "$src" 2>/dev/null | tr 'A-Z' 'a-z' | tr -cd '0-9a-f:')"; fi
    test -n "$MAC" && break
done
case "$MAC" in
    ??:??:??:??:??:??) : ;;
    *) die "could not read a valid MAC (got '$MAC'); set it manually and re-run" ;;
esac
MACHEX="$(echo "$MAC" | tr -d ':')"            # 021122334455
MACUND="$(echo "$MAC" | tr ':' '_')"           # 02_11_22_33_44_55
SLUG="$(echo "$SPEAKER_NAME" | tr 'A-Z' 'a-z' | tr -c 'a-z0-9' '_' | sed 's/_*$//;s/^_*//')"
log "MAC $MAC   name \"$SPEAKER_NAME\"   slug $SLUG"

# --- keep this unit's own HA-set choices on a re-run (wake word, threshold, mic gain) ---
KEEP=/tmp/.l09g_keep; rm -rf "$KEEP"; mkdir -p "$KEEP"
if test -f "$DAT/wake_cfg.py"; then
    log "existing install: keeping wake word / threshold / mic gain settings"
    for k in mww/words mww/cutoff mic_gain; do
        test -f "$DAT/$k" && cp "$DAT/$k" "$KEEP/$(echo $k | tr / _)"
    done
    test -f "$DAT/.wake_local" && : > "$KEEP/wake_local"
    : > "$KEEP/upgrade"
fi

# --- extract payload into the overlays ---
# Stream gzip -> tar: the uncompressed tar (tens of MB) must never be staged, since
# /tmp is a 32 MB tmpfs. busybox/toybox tar reads the archive from stdin ("-").
log "extracting payload (streaming)"
gzip -d < "$PAYLOAD" | ( cd "$CACHE" && tar xf - ) || die "extract failed"
# payload stores paths as .system.overlay/... .chrome.overlay/... .data/... under /cache
test -f "$SYS/usr/bin/start_wifi_bt.sh" || die "payload did not land where expected"

# --- clean up files from older kit versions ---
# The wake word used to run in a bundled 64-bit Python runtime (~17 MB); it is
# now the single static mww_wake binary. Extracting does not delete old files.
rm -rf "$DAT/mww/bin" "$DAT/mww/lib" "$DAT/mww/app/mww_wake.py" \
       "$DAT/mww/app/libtensorflowlite_c.so" "$DAT/mww/app/micro_features_cpp.abi3.so" \
       "$DAT/mww/app/__pycache__"

# Squeezelite links against libasound.so.2; the firmware ships the same library
# only as /system/lib/libasound.so. A relative link in the overlay resolves to it.
rm -f "$SYS/lib/libasound.so.2"
ln -s libasound.so "$SYS/lib/libasound.so.2" || die "could not link libasound.so.2"
if test -f "$KEEP/upgrade"; then
    for k in mww/words mww/cutoff mic_gain; do
        kk="$KEEP/$(echo $k | tr / _)"
        if test -f "$kk"; then cp "$kk" "$DAT/$k"; else rm -f "$DAT/$k"; fi
    done
    if test -f "$KEEP/wake_local"; then : > "$DAT/.wake_local"; else rm -f "$DAT/.wake_local"; fi
fi
rm -rf "$KEEP"

# --- fill the per-unit placeholders ---
log "templating per-unit values"
TPL_FILES="$DAT/ledd.py $DAT/voice_duck.py $DAT/mic_mute.py $SYS/bin/zz_squeezelite.sh $SYS/bin/zz_voice.sh"
for f in $TPL_FILES; do
    test -f "$f" || die "expected templated file missing: $f"
    sed -i \
        -e "s/@MACHEX@/$MACHEX/g" \
        -e "s/@MACUND@/$MACUND/g" \
        -e "s/@MAC@/$MAC/g" \
        -e "s/@SLUG@/$SLUG/g" \
        -e "s/@NAME@/$SPEAKER_NAME/g" \
        "$f"
done
if grep -l '@MAC@\|@MACHEX@\|@MACUND@\|@NAME@\|@SLUG@' $TPL_FILES >/dev/null 2>&1; then
    die "placeholders remain after templating"
fi

# --- settings file (speaker.json) ---
log "writing /data settings"
: "${MQTT_PORT:=1883}"
cat > "$DAT/speaker.json" <<JSON
{"name":"${SPEAKER_NAME}","ha_url":"${HA_URL}","mqtt_host":"${MQTT_HOST}","mqtt_port":${MQTT_PORT},"music_server":"${MUSIC_SERVER:-}","duck_group":"${DUCK_GROUP:-}","volume_automation":"${VOLUME_AUTOMATION:-}","satellite_entity":"${SATELLITE_ENTITY:-}"}
JSON
chmod 664 "$DAT/speaker.json"

# --- secrets (mode 600) ---
if test -n "$HA_TOKEN"; then printf '%s' "$HA_TOKEN" > "$DAT/.ha_token"; chmod 600 "$DAT/.ha_token";
else log "NOTE: HA_TOKEN blank - voice ducking + light status need it; set it later in the portal"; fi
if test -n "$MQTT_USER"; then printf '%s\n%s\n' "$MQTT_USER" "$MQTT_PASS" > "$DAT/.mqtt_cred"; chmod 600 "$DAT/.mqtt_cred";
else log "NOTE: MQTT_USER blank - light bar, mic mute and wake-word controls need it; set it later in the portal"; fi

# --- SSH: authorized key + a fresh host key unique to THIS unit ---
log "configuring SSH (key-only, port 2222)"
printf '%s\n' "$SSH_KEY_LINE" > "$SYS/etc/authorized_keys"
chmod 644 "$SYS/etc/authorized_keys"
mkdir -p "$SYS/etc/droproot/.ssh"
printf '%s\n' "$SSH_KEY_LINE" > "$SYS/etc/droproot/.ssh/authorized_keys"
chmod 600 "$SYS/etc/droproot/.ssh/authorized_keys"
if test ! -s "$SYS/etc/dropbear_rsa_host"; then
    "$SYS/bin/dropbearkey" -t rsa -f "$SYS/etc/dropbear_rsa_host" >/dev/null 2>&1 \
        || log "WARN: could not pre-generate host key; zz_sshd will make one at boot"
    chmod 600 "$SYS/etc/dropbear_rsa_host" 2>/dev/null
fi

# --- Wi-Fi: only if given; otherwise the setup portal handles it on first boot ---
if test -n "$WIFI_SSID"; then
    log "writing Wi-Fi network \"$WIFI_SSID\""
    WDIR="$DAT/wifi"; mkdir -p "$WDIR"
    CONF_WPA="$WDIR/wpa_supplicant.conf"
    test -f "$CONF_WPA" && cp "$CONF_WPA" "$CONF_WPA.preinstall"
    # L09G uses ctrl_interface=/data/wifi (NOT /var/run/wpa_supplicant), and the
    # wpa file must be owned by the wifi user (1008). Do NOT pin frequency.
    {
        echo "ctrl_interface=/data/wifi"
        echo "update_config=1"
        echo "country=${WIFI_COUNTRY:-US}"
        echo "network={"
        echo "    ssid=\"$WIFI_SSID\""
        echo "    scan_ssid=1"
        if test -n "$WIFI_PSK"; then echo "    psk=\"$WIFI_PSK\""; echo "    key_mgmt=WPA-PSK"; else echo "    key_mgmt=NONE"; fi
        echo "}"
    } > "$CONF_WPA"
    chown 1008:1008 "$CONF_WPA" 2>/dev/null
    chmod 600 "$CONF_WPA"
fi

# --- permissions on scripts ---
chmod 755 "$SYS/usr/bin/start_wifi_bt.sh" "$SYS"/bin/zz_*.sh "$SYS/bin/mute_service" \
          "$SYS/bin/dropbear" "$SYS/bin/dropbearkey" "$SYS/bin/squeezelite" \
          "$CHR/cast_cli" "$CHR/bin/iot_audio_capture" 2>/dev/null
chmod 755 "$DAT"/*.py "$DAT"/*.sh 2>/dev/null
chmod 755 "$DAT/py/bin/python3.11" 2>/dev/null
chmod 755 "$DAT/mww/run.sh" "$DAT/mww/mww_wake" 2>/dev/null

sync
log "DONE. Reboot the speaker to start the HA stack."
HOT4="$(echo "$MACHEX" | sed 's/.*\(....\)$/\1/' | tr 'a-z' 'A-Z')"
log "After boot: SSH root@<ip> -p 2222 (your key)."
if ! grep -q "ssid=" "$DAT/wifi/wpa_supplicant.conf" 2>/dev/null; then
    log "No Wi-Fi configured: join the setup hotspot \"Speaker-Setup-${HOT4}\" and open http://192.168.4.1/"
fi
