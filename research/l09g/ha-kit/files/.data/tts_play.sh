#!/system/bin/sh
# TTS playback for the voice satellite.
# Prepends ~1s of silence to warm the tas5805 amp out of standby, then streams
# the TTS audio (raw 22050 Hz mono S16) from stdin. Resumes paused music only
# AFTER playback actually finishes (the satellite's own tts-stop fires too early,
# while aplay is still draining, which let Squeezelite grab the amp back and
# cut off the reply).
export LD_LIBRARY_PATH=/system/lib:/lib
echo "$(date) tts START" >> /tmp/tts.log
touch /tmp/.tts_playing
# wait (max 3s) for Squeezelite to release the amp after a pause
n=0; while ! grep -q closed /proc/asound/card0/pcm2p/sub0/status 2>/dev/null && test $n -lt 30; do sleep 0.1; n=$((n+1)); done
echo "$(date) amp wait ${n}x100ms" >> /tmp/tts.log
# Single-amp device: if music is still actively playing (e.g. a "play music"
# command just started it, or music is running during another command), do NOT
# fight Squeezelite for the amp - that cuts the music off. Drain stdin so the
# satellite doesn't get a broken pipe, then exit quietly, leaving music playing.
if ! grep -q closed /proc/asound/card0/pcm2p/sub0/status 2>/dev/null; then
  echo "$(date) music active - skipping TTS reply" >> /tmp/tts.log
  rm -f /tmp/.tts_playing                                 # unmute mic immediately
  cat >/dev/null                                          # drain TTS so satellite gets no broken pipe
  /data/py/bin/python3.11 /data/voice_duck.py resume &    # un-duck; backgrounded so retries never block
  exit 0
fi
# play the answer at the music player's volume (saved by voice_duck.py at wake)
v=$(cat /data/.tts_factory 2>/dev/null); test -n "$v" || v=1000
amixer -c 0 sset Factory "$v" >/dev/null 2>&1
echo "$(date) tts volume Factory=$v" >> /tmp/tts.log
{ dd if=/dev/zero bs=44100 count=1 2>/dev/null; cat; } | \
  aplay -D spkr_raw -r 22050 -c 1 -f S16_LE -t raw 2>>/tmp/tts.log
rc=$?
amixer -c 0 sset Factory 1000 >/dev/null 2>&1  # music path stays at full; squeezelite scales itself
rm -f /tmp/.tts_playing
echo "$(date) tts END rc=$rc - resuming music" >> /tmp/tts.log
/data/py/bin/python3.11 /data/voice_duck.py resume &    # backgrounded so slow HA retries don't linger
