# L09G: Home Assistant voice satellite + Squeezelite on the stock firmware

Author: @radu4u

This page documents a **manual** setup that turns an L09G (Xiaomi Mi Smart Speaker, Global,
Google Assistant) into a local Home Assistant device **without reflashing**:

- **Wyoming voice satellite** (wake word, speech-to-text and text-to-speech are done by Home Assistant / Wyoming servers on the LAN)
- **Squeezelite** media player (works with Music Assistant / LMS)
- Light bar, buttons and mic-mute switch usable from Home Assistant

> [!TIP]
> For a scripted install of all this (plus on-device wake word, echo cancellation and a setup
> portal), see the [install kit](ha-kit/).

> [!IMPORTANT]
> This is **not** a xiaoai-patch build. The xiaoai-patch tooling still does not produce an image for
> the L09G. Everything below runs on top of the original Google Cast firmware, using the writable
> overlay that the firmware already has. It is a starting point for anyone who wants to add
> proper L09G support to the build.

Tested on one unit:

| | |
|---|---|
| Firmware | `ro.build.version.incremental=1.52.56`, Cast receiver build `272222` |
| Kernel | `4.9.113 #22 SMP PREEMPT Fri Dec 3 17:00:30 CST 2021 aarch64` |
| Userspace | 32-bit ARM (armhf), glibc 2.27, busybox, SELinux off |
| Board | `axg_s420_v1_gva` (Amlogic A113X) |

> [!WARNING]
> You need UART access (see [#49](https://github.com/duhow/xiaoai-patch/issues/49)) and you can
> brick the speaker. **Dump every MTD partition first** (`bootloader`, `tpl`, `recovery`, `boot`,
> `system`, `chrome`, `factory`, `data`) and keep checksums.

## Partitions and the writable overlay

```
mtd0 bootloader  2 MiB
mtd1 tpl         8 MiB
mtd2 recovery   10 MiB
mtd3 boot       12 MiB   (kernel + ramdisk, signed and encrypted)
mtd4 system     16 MiB   (squashfs, read-only)
mtd5 chrome     68 MiB   (squashfs, read-only: Cast stack)
mtd6 factory     4 MiB   (UBIFS)
mtd7 data      130 MiB   (UBIFS, mounted at /cache)
```

The firmware already mounts `/system` and `/chrome` as **overlayfs**, with the upper layers on the
writable UBIFS partition:

| Mount | Lower (read-only) | Upper (writable, persistent) |
|---|---|---|
| `/system` | `mtd4` squashfs | `/cache/.system.overlay` |
| `/chrome` | `mtd5` squashfs | `/cache/.chrome.overlay` |
| `/data` | | bind mount of `/cache/.data` |

So any file written to `/system` or `/chrome` survives reboots and can be undone by deleting the
copy in the overlay upper directory. About 110 MiB of space is shared by all three. After
everything on this page is installed, about 63 MiB is still free.

## Getting a root shell (first time only)

The `boot` image is signed and encrypted, so its embedded kernel command line cannot be edited
(the image then fails to decrypt: `Bad ARM64 magic`). However, `bootargs` set from the U-Boot
console **do** reach the kernel of the unmodified image.

This kernel boots from a ramfs root, so it starts PID 1 with **`rdinit=`** and **ignores
`init=`**. That is why `init=/bin/sh` tricks do nothing on this model. Also, `/bin/sh` does not
exist in the ramdisk; only `/sbin/busybox` does.

Interrupt U-Boot over UART, then:

```
nand device 1
setenv bootargs 'rdinit=/sbin/busybox console=ttyS0,115200 no_console_suspend earlycon=aml_uart,0xff803000 -- sh -s'
imgread kernel ${boot_part} ${loadaddr}
bootm ${loadaddr}
```

- `--` passes the following words to busybox, so it runs the `sh` applet.
- `-s` makes `sh` read commands from the console. Without it, `sh` tries to run U-Boot's
  automatically appended `reboot_mode=cold_boot` as a script file, exits, and the kernel panics.
- The `bootargs` change lives only in RAM, so the next power cycle boots normally again.

You get a bare PID 1 shell: nothing is mounted, there are no applet symlinks, so call
`/sbin/busybox <applet>`. To reach the writable partition:

```sh
/sbin/busybox mdev -s
/sbin/ubiattach /dev/ubi_ctrl -m 7 -d 7
/sbin/busybox mount -t ubifs ubi7:cache /cache
# the system squashfs, read-only:  mount -t squashfs /dev/mtdblock4 /mnt
```

## A boot hook

`/system/etc/process_monitor.conf` only **monitors** processes; it does not start anything.

A hook that does work: `init.rc` runs `/system/usr/bin/start_wifi_bt.sh` on every boot. Put a copy
in the overlay (`/cache/.system.overlay/usr/bin/start_wifi_bt.sh`), keep the original lines and
append your own, for example `/system/bin/zz_sshd.sh &`. With that in place, a first temporary
`busybox telnetd` in the hook gives network access, which you then replace with SSH.

## SSH

The firmware's own dropbear (`/usr/bin/sshd`) refuses to run ("disabled on stable-channel").
A Debian armhf `dropbear-bin` binary (from stretch: needs only glibc ≤ 2.15) works; copy it
and `dropbearkey` into `/system/bin`.

Quirk: glibc's `getpwnam("root")` on this firmware reports the home directory as `/` no matter
what `/etc/passwd` says. So `authorized_keys` must be at `/.ssh/authorized_keys`. `/` is the
ramdisk and is reset on every boot, so keep the key in `/system/etc/` and copy it at boot:

```sh
#!/system/bin/sh
# /system/bin/zz_sshd.sh
mkdir -p /.ssh && cp /system/etc/authorized_keys /.ssh/authorized_keys && chmod 600 /.ssh/authorized_keys
while true; do
  /system/bin/dropbear -F -s -p 2222 -r /system/etc/dropbear_rsa_host
  sleep 5
done
```

dropbear 2016.74 only offers `ssh-rsa` (SHA-1), so recent OpenSSH clients need
`-o PubkeyAcceptedAlgorithms=+ssh-rsa -o HostKeyAlgorithms=+ssh-rsa`.

## Removing the Google stack

| What | How | Effect |
|---|---|---|
| Cast / Assistant | overwrite `/chrome/cast_cli` with `#!/system/bin/sh` + `exit 0` | `cast_shell` never starts; RAM use drops from ~290 MB to ~100 MB, audio device freed |
| Mic holder | overwrite `/chrome/bin/iot_audio_capture` with a stub (below) | frees the microphone |
| Mute daemon | overwrite `/system/bin/mute_service` with a stub (below) | frees the microphone |

`mute_service` is respawned by `init`, so the stub must **not exit**, or `init` restarts it in a loop:

```sh
#!/system/bin/sh
exec sleep 2147483647
```

No watchdog reboots were observed. Keep the originals; to undo, delete the files from the overlay
upper directories.

## Audio

ALSA card `AMLAUGESOUND`:

| Device | Use | Format |
|---|---|---|
| `hw:0,3` | PDM microphone | 16 kHz mono S16 works directly |
| `hw:0,2` | TAS5805 amplifier | 48 kHz stereo S32; **exclusive** (one opener, no dmix) |

Useful PCMs from `/etc/asound.conf`:

- `default` → `master`: an *asymmetric* device whose **capture side is the microphone**.
  Do not use it for playback while something else records from the mic; it wedges audio.
- `spkr_raw`: playback only, `plug` → softvol `factory_volume` (control **`Factory`**, −58…0 dB) →
  `hw:0,2`. **Use this for all playback.** Raw `hw:0,2` rejects 22050 Hz mono S16.

The amplifier is **muted after boot** once Google's software is gone. Unmute it from the boot hook:

```sh
amixer -c 0 sset "SPK unmute" on
amixer -c 0 cset numid=5 100        # Master Volume
amixer -c 0 sset Factory 1000       # softvol used by spkr_raw
```

## Squeezelite

The upstream armhf build from SourceForge `lmsclients`, `squeezelite-2.0.0.1612-armhf` (no ffmpeg),
only needs glibc ≤ 2.25 and libasound.

- The firmware ships `libasound.so` without the `.so.2` name: `cp /system/lib/libasound.so /system/lib/libasound.so.2`
  (busybox `ln -s` did not work for this).
- Set `LD_LIBRARY_PATH=/system/lib:/lib`, or it cannot find `libasound.so.2` when started from the hook.
- Output to `spkr_raw`, and use `-C 2` so the amplifier is released 2 s after pausing (the voice
  answer needs it).

```sh
#!/system/bin/sh
# /system/bin/zz_squeezelite.sh
export LD_LIBRARY_PATH=/system/lib:/lib
sleep 8
while true; do
  /system/bin/squeezelite -o spkr_raw -n "Speaker" -C 2 -m <wlan0 MAC> -s <server IP>
  sleep 5
done
```

## Voice satellite (wyoming-satellite)

### Python

The firmware has no Python and **no compiler**. The `armv7-unknown-linux-gnueabihf` "install only"
build of CPython 3.11 from
[python-build-standalone](https://github.com/astral-sh/python-build-standalone) runs as-is (it needs
glibc ≤ 2.17 and includes OpenSSL). Unpacked and trimmed it is about 60 MB; put it in `/data/py`.
busybox `tar -z` needs an external gzip, so unpack with `gzip -dc file.tar.gz | tar -xf -`.

Only pure-Python packages can be installed with its `pip` (there is no compiler on the device).

### wyoming-satellite version

> [!WARNING]
> PyPI only has **wyoming-satellite 1.0.0**. That version does not reset the wake-word server
> after a detection, so the wake word fires again on the stale audio ~50 ms after each answer:
> you get an endless chain of "Sorry, I couldn't understand that".
> Install **v1.4.1 from GitHub** instead. Its source tarball installs **without** the
> `wyoming_satellite/utils` package (module not found at start), so copy the whole
> `wyoming_satellite/` folder from the tarball into `site-packages` afterwards.

```sh
/data/py/bin/python3.11 -m pip install https://github.com/rhasspy/wyoming-satellite/archive/refs/tags/v1.4.1.tar.gz
# then copy wyoming-satellite-1.4.1/wyoming_satellite/ over site-packages/wyoming_satellite/
```

### Supervisor

```sh
#!/system/bin/sh
# /system/bin/zz_voice.sh
sleep 14
export PATH=/system/bin:/bin:/usr/bin:/sbin:/usr/sbin
cleanup_audio() {   # orphaned arecord/aplay keep the devices busy after a crash
  ps | grep -E "arecord|aplay|mic_gate" | grep -v grep | while read u pid r; do kill -9 "$pid"; done
}
while true; do
  cleanup_audio
  /data/py/bin/python3.11 -m wyoming_satellite \
    --name "Speaker" --uri tcp://0.0.0.0:10700 \
    --mic-command "/data/py/bin/python3.11 /data/mic_gate.py" \
    --snd-command "/data/tts_play.sh" --snd-command-rate 22050 \
    --detection-command "/data/py/bin/python3.11 /data/voice_duck.py pause" \
    >/tmp/wyoming.log 2>&1
  cleanup_audio
  sleep 5
done
```

Add it in Home Assistant with the **Wyoming** integration (`<speaker IP>:10700`).

Without `--wake-uri`, the satellite streams audio to Home Assistant all the time and **HA runs the wake
word** from the assigned Assist pipeline, so you change the wake word in HA. Alternatively, pass
`--wake-uri tcp://<openwakeword host>:10400 --wake-word-name okay_nabu` to choose the word on the
speaker; HA's pipeline wake word is then ignored. Either way the detection itself runs on a server
(openWakeWord / microWakeWord); see "On-device wake word" below.

### Speaking over music

The amplifier can only be opened once, so the music must stop before the answer plays. These
helpers handle it:

- **`voice_duck.py pause`** (run on wake detection): if the Squeezelite `media_player` in HA is
  playing, call `media_player.media_pause` through the HA REST API (long-lived token stored with mode
  600) and leave a flag file. It also saves the player's volume (see below).
- **`tts_play.sh`** (the `--snd-command`): waits until the amplifier is free
  (`/proc/asound/card0/pcm2p/sub0/status` reads `closed`, at most 3 s), plays the answer through
  `spkr_raw`, then resumes the music. The resume must happen **here**, after `aplay` exits. The
  satellite's own `--tts-stop-command` fires as soon as the audio has been *sent*, while it is still
  playing, and the resumed music then cuts off the answer.
- **Lead-in silence:** `tts_play.sh` sends about 1 s of silence before the answer so the amplifier is
  fully on.

```sh
#!/system/bin/sh
# /data/tts_play.sh  (stdin: raw 22050 Hz mono S16 from the satellite)
export LD_LIBRARY_PATH=/system/lib:/lib
touch /tmp/.tts_playing
n=0; while ! grep -q closed /proc/asound/card0/pcm2p/sub0/status && test $n -lt 30; do sleep 0.1; n=$((n+1)); done
v=$(cat /data/.tts_factory 2>/dev/null); test -n "$v" || v=1000
amixer -c 0 sset Factory "$v" >/dev/null
{ dd if=/dev/zero bs=44100 count=1 2>/dev/null; cat; } | aplay -D spkr_raw -r 22050 -c 1 -f S16_LE -t raw
amixer -c 0 sset Factory 1000 >/dev/null
rm -f /tmp/.tts_playing
/data/py/bin/python3.11 /data/voice_duck.py resume
```

**Answer volume.** Squeezelite scales the music itself, so the answer would otherwise play at full
volume. Music Assistant / LMS use the Squeezebox volume curve, which is linear in dB:
`dB = 0.495 × (percent − 100)`, so 16 % ≈ −42 dB. `voice_duck.py` converts the player's
`volume_level` to the `Factory` softvol range (−58…0 dB over 0…1000):
`Factory = 1000 × (1 + dB / 58)`. `tts_play.sh` applies it for the answer and restores 1000 afterwards.

### Mic gate (no echo cancellation in this setup)

The microphone hears the speaker. Without a gate, the speaker can wake itself or transcribe its own
answer. `--mic-command` is therefore a small Python filter around
`arecord -D hw:0,3 -r 16000 -c 1 -f S16_LE -t raw` that outputs **silence**:

- while `/tmp/.tts_playing` exists, and for 0.8 s after it disappears
- while the mute switch is on (see below)

### Gotchas

- busybox `ps` truncates command lines: look in `/proc/*/cmdline` to find processes. The satellite
  shows up as `python3.11`.
- A kill loop matching `*squeezelite*` or `*wyoming_satellite*` also matches your own SSH shell
  (its command line contains the pattern), so you kill yourself. Match a prefix instead, for example
  `/system/bin/squeezelite*`.
- busybox `tail -f` exits immediately on this firmware, and `head -c` is not supported.
- Very long command lines over SSH can drop the connection; copy files with `ssh ... 'cat > file' < file`.
- Custom openWakeWord models can fire partway through the word. The rest of the word then lands in
  the command recording, and if you pause after the wake word, HA's speech detector ends the
  recording on that fragment (Whisper hears "Why?" / "Wow."). Built-in models do not show this.

## Light bar

The light bar is an **Awinic AW20072** (`xiaomi,leds-aw20072`, I²C `1-003b`) driving **24 RGB LEDs**:

```sh
echo "<led 0-23> 0xRRGGBB" > /sys/bus/i2c/devices/1-003b/led_rgb
```

`led_hwen` always reads back `0`, even while the LEDs are lit; it can be ignored. The device tree
holds Xiaomi's defaults: background `#201010`, foreground `#ff0000`. Writing only the LEDs that
changed is fast enough for 20 fps animations.

It can be published to Home Assistant as an MQTT `light` (JSON schema, RGB + brightness) and driven
from the satellite's `--event-uri` events (`detection`, `transcript`, `synthesize`, `error`) for
listening / thinking / speaking states.

## Buttons and mute switch

On this unit the buttons are **`/dev/input/event1`**, named `keys-mil09g` (read through the MSP430 at
I²C `1-000a`). `event0` is `aml_keypad`. The existing [system.md](./system.md) lists `event0`, so
the number may differ between units or firmware versions; check `/proc/bus/input/devices`.

| Key code | Button | Events |
|---|---|---|
| 115 `KEY_VOLUMEUP` | Volume + | press + release |
| 114 `KEY_VOLUMEDOWN` | Volume − | press + release |
| 139 `KEY_MENU` | Play / pause | press + release |
| 116 `KEY_POWER` | Mic mute | **toggle**: a press event only |

The current mute state is in `/sys/bus/i2c/devices/1-000a/mute_status` (`0` = microphone on,
`1` = muted). It is more reliable than counting key events. `/bin/input_service` (Google) keeps
running and does no harm. Structures are 16 bytes from a 32-bit process
(`struct.unpack("llHHi", ...)`).

## On-device wake word

The microWakeWord TFLite library published for armv7 (`pymicro-wakeword`) needs **glibc 2.34** and
**GLIBCXX 3.4.30**. The firmware has glibc 2.27 and no compiler, and `pymicro-features` / `numpy`
have no matching armv7 builds.

The [install kit](ha-kit/) solves this with `mww_wake`, a small static C++ program built from
TensorFlow Lite Micro and the same audio frontend (source and Docker build in
[`ha-kit/tools/mww_wake`](ha-kit/tools/mww_wake)). It is used as wyoming-satellite's
`--wake-command`, needs about 3 % of one core, and gives the same detections as the Python
reference. Without it, wake word detection runs on a server and the microphone streams to it
continuously (16 kHz mono S16 ≈ 32 KB/s).

## Install kit

[`ha-kit/`](ha-kit/) scripts everything on this page, plus on-device wake word, echo
cancellation, music ducking, a setup portal (Wi-Fi hotspot with a web page for Wi-Fi, Home
Assistant and MQTT settings) and Home Assistant controls over MQTT. A script on your computer
downloads the parts from upstream, checks them, and builds the payload; `install.sh` sets up the
speaker, and `restore-stock.sh` removes it again.
