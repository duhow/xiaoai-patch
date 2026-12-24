# Getting root + a network foothold on a new L09G

`install.sh` runs on the speaker and needs two things that a fresh unit does not
have: a root shell, and a way to copy the ~18 MB payload (built by `fetch.sh`) onto it. This is the
one part that needs you physically, once per speaker.

## Prerequisites
- UART access to the speaker's serial console at 115200 baud (a USB-serial
  adapter, or a network serial bridge such as an ESP32 running a UART-to-TCP
  bridge).
- Optional: a smart plug you can switch remotely (e.g. Tasmota/OpenBeken,
  `http://<plug-ip>/cm?cmnd=POWER%20ON|OFF`) so power-cycle retries don't need hands.
- The firmware must still be vulnerable. A speaker on newer firmware than build
  138277 may have closed the U-Boot route. **Block the new unit's internet access
  in the router before first boot** so Google can't update it first.

## Step 1 - interrupt U-Boot and boot a ramdisk root shell
Power-cycle and interrupt U-Boot by sending keystrokes on the console right after power-on. At the `u-boot` prompt the
working sequence was (N:= no persistent change, RAM only):

    nand device 1
    setenv bootargs 'rdinit=/sbin/busybox console=ttyS0,115200 no_console_suspend earlycon=aml_uart,0xff803000 -- sh -s'
    imgread kernel ${boot_part} ${loadaddr}
    bootm ${loadaddr}

Notes that cost time last time:
- The `-- sh -s` is required: `--` forwards args to busybox so it runs the `sh`
  applet; `-s` makes sh read the console instead of treating U-Boot's appended
  `reboot_mode=cold_boot` as a script (that caused exit-2 panics).
- Only `/sbin/busybox` exists in the stock ramdisk; `/bin/sh` does not.
- Do NOT modify the boot image's embedded cmdline - it breaks signature/decrypt
  ("Bad ARM64 magic"). Setting `bootargs` at U-Boot on the UNMODIFIED image works.
- Each `bootm` consumes the session; to retry, power-cycle and re-interrupt.

You now have a PID1 busybox shell on the console: nothing mounted, no network.
Use `/sbin/busybox <applet>`.

## Step 2 - mount the writable UBIFS and lay down a temporary network shell
A new unit has no `dropbear` binary and its stored Wi-Fi creds may be stale (an
old password, or a different band/frequency than your AP), so the only reliable
way onto the network is busybox `telnetd` plus a **known-good** Wi-Fi config,
written into the overlay, then a normal reboot. In the rdinit shell.

The bare rdinit shell has nothing mounted: mount `/proc` and `/sys` first, or
`ubiattach`/`mdev` cannot see the device ("UBI is not present", "/sys/class: No
such file or directory"). And create the `/cache` mountpoint before mounting:

    /sbin/busybox mount -t proc proc /proc
    /sbin/busybox mount -t sysfs sysfs /sys
    /sbin/busybox mdev -s
    /sbin/busybox ubiattach /dev/ubi_ctrl -m 7 -d 7
    /sbin/busybox mdev -s
    /sbin/busybox mkdir -p /cache
    /sbin/busybox mount -t ubifs ubi7:cache /cache

    # temp root shell over telnet (busybox built-in; no binary needed)
    /sbin/busybox mkdir -p /cache/.system.overlay/bin /cache/.system.overlay/usr/bin /cache/.data/wifi
    printf '#!/system/bin/sh\nexec /sbin/busybox telnetd -F -l /system/bin/sh -p 2323\n' > /cache/.system.overlay/bin/zz_telnet.sh
    /sbin/busybox chmod 755 /cache/.system.overlay/bin/zz_telnet.sh

    # overlay the init-run boot hook so it joins Wi-Fi and starts telnet
    printf '#!/bin/sh\nstart wpa_supplicant\nstart net_mgr\nstart bluetoothtbd\n/system/bin/zz_telnet.sh &\n' > /cache/.system.overlay/usr/bin/start_wifi_bt.sh
    /sbin/busybox chmod 755 /cache/.system.overlay/usr/bin/start_wifi_bt.sh

    # Known-good Wi-Fi so the unit comes up on the LAN (replace SSID/PSK).
    # NOTE: the L09G uses ctrl_interface=/data/wifi (NOT /var/run/wpa_supplicant),
    # and do NOT pin `frequency=` - a wrong pin stops association; let it scan.
    # Overwrite any existing file: a unit's factory config is often stale.
    printf 'ctrl_interface=/data/wifi\nupdate_config=1\ncountry=US\nnetwork={\n    ssid="YOUR_SSID"\n    scan_ssid=1\n    psk="YOUR_PASS"\n    key_mgmt=WPA-PSK\n}\n' > /cache/.data/wifi/wpa_supplicant.conf
    /sbin/busybox chown 1008:1008 /cache/.data/wifi/wpa_supplicant.conf   # wifi user
    /sbin/busybox chmod 600 /cache/.data/wifi/wpa_supplicant.conf

    /sbin/busybox sync
    /sbin/busybox reboot -f   # from the rdinit shell, reboot -f works

## Step 3 - back up the flash, then run the installer
The unit boots normally, joins your Wi-Fi, and listens on `telnet <ip> 2323`
(root).

**Back up every MTD partition first.** The kit never writes them, but a backup is
what you restore from if anything else goes wrong. Keep it on your workstation:
a copy on the speaker's own flash is not a backup. Total size is about 250 MB:

    mtd0 bootloader 2M | mtd1 tpl 8M | mtd2 recovery 10M | mtd3 boot 12M
    mtd4 system 16M | mtd5 chrome 68M | mtd6 factory 4M | mtd7 data 130M

`/tmp` is too small, so stream each one over the network. One partition at a time:

    # (workstation) start a listener, then run the unit side
    nc -l 9000 > mtd0.bin
    # (unit via telnet) the nodes are under /dev/mtd/ in a normal boot
    /sbin/busybox nanddump -f - /dev/mtd/mtd0 | /sbin/busybox nc <ws> 9000   # <ws> = workstation IP
    /sbin/busybox nanddump -f - /dev/mtd/mtd0 | /sbin/busybox sha256sum
    # (workstation) must print the same hash as the unit, and the file size must
    # match /proc/mtd; if not, dump that partition again
    sha256sum mtd0.bin

Repeat for `mtd1` to `mtd7`, then write the hashes to a `SHA256SUMS` file next to
the images. Check them again (`sha256sum -c SHA256SUMS`) on any copy before you
rely on it. `mtd7` (data) is mounted while you dump it, so its image is only a
best-effort copy; the others are not written during normal use.

`mtd6` (factory) and `mtd7` (data) hold the unit's serial numbers, device-specific data and your
Wi-Fi password. Keep the images private.

Then from your workstation:

    # push the kit (telnet has no file transfer). Serve payload.tgz (from ./fetch.sh) + install.sh
    # over HTTP from your workstation and wget them on the unit; push the secret-
    # bearing install.conf through the telnet channel (base64) so it never hits HTTP:
    #   (workstation) cd kit-serve && python3 -m http.server 8000   # serve-dir WITHOUT install.conf
    #   (unit via telnet) cd /tmp/kit && /sbin/busybox wget http://<ws>:8000/payload.tgz -O payload.tgz \
    #        && /sbin/busybox wget http://<ws>:8000/install.sh -O install.sh
    #   (unit) echo <base64 of install.conf> | /sbin/busybox base64 -d > /tmp/kit/install.conf
    # The extract is silent and the uncompressed tar is ~45 MB (too big for /tmp's
    # 32 MB tmpfs) - install.sh streams gzip|tar straight into /cache. Run it
    # DETACHED so a telnet idle-timeout cannot kill it mid-extract:
    cd /tmp/kit && /sbin/busybox nohup sh install.sh payload.tgz install.conf > install.log 2>&1 &
    # then poll install.log until it prints "DONE" or "ERROR".

`install.sh` installs real key-only `dropbear` and overwrites the boot hook with
the full HA one (no telnet). **Remove the temporary telnet shell** to be sure:

    rm -f /cache/.system.overlay/bin/zz_telnet.sh

Then **power-cycle** the unit (do NOT rely on `reboot` from the telnet shell - in
normal boot it does not restart the device; and modifying the overlay upper dir
under the live mount leaves a stale view until a clean boot). Use the smart plug
(OFF, wait 3 s, ON). The unit then runs the full HA stack with SSH-key access on
2222 and, if you left Wi-Fi blank in install.conf, the setup hotspot.

## Step 4 - adopt in Home Assistant
The Squeezelite player (Music Assistant) and the MQTT light bar appear on their
own. The Wyoming satellite must be added: HA may auto-discover it (zeroconf) -
accept that and DELETE any duplicate - or add it by host:port (the unit's IP,
port 10700). Then set the satellite's assistant to your working pipeline:
`select.<name>_assistant` defaults to "preferred"; set it to the same pipeline
your working voice pipeline uses, or the satellite streams to a pipeline whose
wake-word provider may be missing and nothing responds.
