# L09G Home Assistant install kit

Scripted version of the [manual setup](../stock-firmware-home-assistant.md). It turns a Xiaomi
Mi Smart Speaker **L09G** (Global / Google Assistant, Amlogic A113X) into a local Home Assistant
voice satellite and Music Assistant player. It **needs root over UART**
([`SERIAL-BOOTSTRAP.md`](SERIAL-BOOTSTRAP.md)), **but no reflashing**: the firmware partitions are
never written. Everything goes into the firmware's own writable overlay and `/data`, so it can be
removed again ([`restore-stock.sh`](#going-back-to-the-google-firmware)).

Made for stock firmware `1.52.56` (`firmware_build_number` **138277**). Developed on two units.

> [!WARNING]
> This needs a root shell over UART ([`SERIAL-BOOTSTRAP.md`](SERIAL-BOOTSTRAP.md)) and you can
> brick the speaker. **Dump every MTD partition first** and keep verified copies off the speaker
> ([how](SERIAL-BOOTSTRAP.md#step-3---back-up-the-flash-then-run-the-installer)). Do **not** try
> to read or back up the button microcontroller on I2C `1-000a` (MSP430): a wrong BSL password
> mass-erases it, and there is no image to restore it from.

## What's included

| Part | What it does |
|---|---|
| **Voice satellite** | [wyoming-satellite](https://github.com/rhasspy/wyoming-satellite) 1.4.1 on Python 3.11. Home Assistant (or Wyoming servers on your LAN) does speech-to-text and text-to-speech; HA finds the satellite by zeroconf on port 10700. |
| **On-device wake word** | [microWakeWord](https://github.com/kahrendt/microWakeWord) models run on the speaker by `mww_wake`, a small static C++ program (TensorFlow Lite Micro, [`tools/mww_wake`](tools/mww_wake)). It uses about **3 % of one core** and audio leaves the speaker only after the wake word. Comes with **Alexa** (default) and **Hey Bro**. Any microWakeWord v2 model (`.json` + `.tflite`) works. |
| **Echo cancellation** | speex AEC with the speaker's own playback as the reference. It lowers the speaker's own sound in the microphone; it can't cancel other speakers (for example the other half of a stereo pair), so waking it over loud music is not reliable. While it speaks a reply the microphone is muted. |
| **Music ducking** | When the wake word is heard, music playing on the speaker (or its sync group) drops to 10 % and comes back afterwards. |
| **Squeezelite** | Music player for [Music Assistant](https://music-assistant.io/) / Lyrion (LMS). Shows up on its own; its MAC is derived from the speaker's. |
| **Setup portal** (web interface) | If Wi-Fi is missing or down for 2 minutes (or you hold Vol+ and Vol- for 5 s), the speaker opens a hotspot `Speaker-Setup-XXXX` with a sign-in page at `http://192.168.4.1/`. It sets the speaker name, Wi-Fi, HA URL and token, MQTT broker and login, and the music server. The same page is always at `http://<speaker-ip>/` on your LAN. |
| **Light bar and buttons** | The 24 RGB LEDs are an MQTT light in HA and show listening / thinking / speaking / mute. The four buttons work. |
| **MQTT controls** | On the speaker's own HA device: microphone mute (it sends silence, so wake detection keeps running), wake word (each model, all of them, or "PC (Home Assistant)" to stream audio and let HA detect the word), wake threshold (50-99 %), microphone gain (x1-x64, default x6). |
| **Time and DNS** | Clock synced from Home Assistant; local DNS only. The Google / Cast stack is turned off. |
| **SSH** | Dropbear, key-only, port **2222**. |

## How it works

```
your computer                                 speaker (root shell)
-------------                                 --------------------
fetch.sh  -> downloads from upstream,          install.sh payload.tgz install.conf
             checks SHA256, builds mww_wake       -> extracts into /cache/.system.overlay,
          -> payload.tgz (~18 MB)                    /cache/.chrome.overlay and /data
                                                  -> fills in per-unit values (from the MAC)
                                                  -> writes settings, secrets, SSH keys
```

The speaker never downloads anything. `fetch.sh` pins every third-party file to an exact URL and
SHA256 ([sources](#sources)), so two people running it get the same parts.

Per unit, `install.sh` derives the Squeezelite MAC, the Music Assistant player, MQTT ids and topics,
and the hotspot name from the speaker's MAC, and the HA `assist_satellite.<slug>` entity from the
speaker name. It generates a fresh SSH host key on the speaker.

## Files

| File | Purpose |
|---|---|
| `fetch.sh` | **run on your computer**: downloads, verifies and assembles `payload.tgz` |
| `install.sh` | **run on the speaker**: installs the payload and configures the unit |
| `install.conf.example` | copy to `install.conf` and fill in |
| `restore-stock.sh` | removes the kit and returns to the Google firmware |
| `SERIAL-BOOTSTRAP.md` | getting root and a network foothold on a fresh unit (UART, once per speaker) |
| `files/` | the kit's own scripts and config files, as they land on the speaker |
| `tools/mww_wake/` | source and Docker build of the wake-word program |

## Quick start

1. **Build the payload** on Linux or macOS with `curl`, `tar`, `python3` and Docker:

       cd research/l09g/ha-kit
       ./fetch.sh                          # writes payload.tgz

   Docker is only needed to compile `mww_wake` (a few minutes the first time). If you already have
   the binary, run `MWW_WAKE=/path/to/mww_wake-armhf ./fetch.sh` instead.
2. **Root the unit and get it on your LAN**: [`SERIAL-BOOTSTRAP.md`](SERIAL-BOOTSTRAP.md). Block
   its internet access in your router first, so it can't auto-update.
3. `cp install.conf.example install.conf` and fill it in: speaker name, HA URL, MQTT broker, your
   SSH public key. Everything else can be set later in the setup portal.
4. Copy `payload.tgz`, `install.sh` and `install.conf` to `/tmp` on the speaker, then run
   (detached, so a dropped shell can't stop it halfway):

       cd /tmp && nohup sh install.sh payload.tgz install.conf > install.log 2>&1 &
       # wait until install.log ends with DONE

5. **Power-cycle** the speaker (`reboot` from a normal-boot shell doesn't restart it). If you left
   Wi-Fi blank, join the `Speaker-Setup-XXXX` hotspot and open `http://192.168.4.1/`.
6. In Home Assistant:
   - add the **Wyoming** satellite (auto-discovered, or host = speaker IP, port 10700; delete any
     duplicate). The Music Assistant player and the MQTT entities appear on their own.
   - set the satellite's assistant (`select.<name>_assistant`) to a working voice pipeline; the
     default "preferred" may point at a missing wake-word provider.
   - set the satellite's "Mic volume" low (x1-2): the speaker already applies x6 gain.

Re-running `install.sh` (for example with a newer payload) updates files in place and keeps the
unit's wake word, threshold, mic gain and on-device/PC choice.

## Wake word details

`/data/mww/run.sh` is wyoming-satellite's `--wake-command`. It starts
`mww_wake /data/mww/app/models/<word>.json ...`, which reads raw 16 kHz 16-bit mono audio on stdin
and prints the model name on stdout when a wake word is heard.

- Audio features are computed with the TFLite Micro audio frontend, using the same settings as
  microWakeWord/ESPHome (30 ms window, 10 ms step, 40 channels, PCAN, noise reduction).
- Checked against the Python reference (`pymicro-wakeword` 2.5.0 + `pymicro-features` 2.0.2) on a
  47 s test recording: 3099 of 3131 probability steps bit-identical, largest difference 0.009, same
  detections (alexa 0.991, hey_bro 0.984), no false wakes on speech.
- On the L09G: 2.8 % of one core with two models loaded (a Python version needed about 9 %),
  593 KB on disk.
- Thresholds: Alexa uses the model's 0.90; Hey Bro is set to 0.97 (stricter than its published
  0.90). The threshold control in HA overrides both.
- To add a word: put `<name>.json` and `<name>.tflite` in `/data/mww/app/models/`. It appears in
  the HA wake-word list once `wake_cfg.py` restarts: kill that process (its loop starts it again
  within seconds) or reboot.
- `mww_wake --trace` logs every probability to stderr (`/tmp/mww.log`), useful for tuning.
- `mww_wake` never exits on its own: wyoming-satellite treats an ended wake program as endless
  detections.
- Two speakers in one room with the **same** wake word can make one of them stop responding. Give
  them different words.

## Going back to the Google firmware

```sh
ssh -p 2222 root@<speaker-ip> 'cat > /tmp/restore.sh' < restore-stock.sh
ssh -p 2222 root@<speaker-ip> 'sh /tmp/restore.sh'          # dry run: lists what would go
ssh -p 2222 root@<speaker-ip> 'sh /tmp/restore.sh --yes'    # deletes, then reboots
```

It deletes only the files the kit created and leaves the firmware's own overlay files, and your
Wi-Fi settings, in place. It also lists every other file it found, so you can check them. Remove
the speaker from Home Assistant / Music Assistant first. After `--yes` SSH is gone; getting back in
needs the serial console. The dry run has been checked on a speaker; `--yes` has not been run yet.

## Security notes

- Your filled-in `install.conf` holds your HA token, MQTT login and maybe your Wi-Fi password.
  Keep it private and don't serve it over HTTP. `SERIAL-BOOTSTRAP.md` shows how to send it over
  the shell instead.
- On the speaker the HA token and MQTT login are in `/data/.ha_token` and `/data/.mqtt_cred`
  (mode 600).
- The setup page has **no password**: anyone on your LAN, or on the setup hotspot while it is up,
  can change the speaker's settings. It never shows the saved token or passwords.
- SSH accepts only your key.

## Sources

`fetch.sh` downloads these and checks each SHA256:

| Part | Version | Source | License |
|---|---|---|---|
| Python | CPython 3.11.18, armv7 gnueabihf | [python-build-standalone](https://github.com/astral-sh/python-build-standalone) 20261215 | PSF |
| wyoming-satellite | 1.4.1 | GitHub tag | MIT |
| wyoming | 1.5.4 (+ one-line fix from 1.12.0, see below) | PyPI | MIT |
| zeroconf | 0.88.0 (pure Python) | PyPI | LGPL-2.1 |
| websockets, paho-mqtt, ifaddr, pyring-buffer | 17.4, 2.2.0, 0.2.0, 1.0.0 | PyPI | BSD / EPL-2.0 / MIT / Apache-2.0 |
| Squeezelite | 2.0.0-1612, armhf | [lmsclients](https://sourceforge.net/projects/lmsclients/) on SourceForge | GPL-3.0 |
| Dropbear | 2016.74 | Debian 9 `dropbear-bin` armhf | MIT |
| speexdsp | 1.2~rc1.2 | Ubuntu 18.04 `libspeexdsp1` armhf | BSD-3-Clause |
| TensorFlow Lite Micro | commit `0afb624` | GitHub (built into `mww_wake`) | Apache-2.0 |
| microfrontend | from `pymicro-features` 2.0.2 | PyPI (built into `mww_wake`) | Apache-2.0 |
| Alexa model | microWakeWord v2 | [esphome/micro-wake-word-models](https://github.com/esphome/micro-wake-word-models) | Apache-2.0 |
| Hey Bro model | microWakeWord v2 | [sadam6752-tech/esphome-waveshare-esp32-s3-audio-va](https://github.com/sadam6752-tech/esphome-waveshare-esp32-s3-audio-va) | MIT |

The license texts that come with these packages are copied to `/data/licenses` on the speaker.

The Dropbear and speexdsp builds are old on purpose: they link against the firmware's glibc 2.27.
`libasound.so.2` comes from the firmware itself: `install.sh` links it to `/system/lib/libasound.so`.

The wyoming fix: from 1.12.0, `AsyncEventHandler.run()` closes its socket when a client goes away.
Without it every short HA connection leaves a socket in `CLOSE_WAIT` (about 10 an hour), and after
about 4 days the satellite hits the 1024 file limit and stops working.

## Other firmware builds

The overlaid `start_wifi_bt.sh` and `mute_service` replace firmware files from build 138277.
Compare them with your build's `/system.ro` copies before you use the kit on another build.
