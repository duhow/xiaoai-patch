#!/system/bin/sh
# On-device microWakeWord for wyoming-satellite --wake-command.
# Runs the static mww_wake binary (TensorFlow Lite Micro, see tools/mww_wake).
# Wake word models are listed in /data/mww/words (one manifest path per line);
# default: alexa. Optional /data/mww/cutoff (e.g. 0.90) overrides every model's
# threshold. Both files are managed from HA by /data/wake_cfg.py. Logs: /tmp/mww.log
A=/data/mww
W=$(cat $A/words 2>/dev/null); test -n "$W" || W="$A/app/models/alexa.json"
C=$(cat $A/cutoff 2>/dev/null)
if test -n "$C"; then set -- --cutoff "all=$C"; else set --; fi
exec $A/mww_wake $W "$@" 2>>/tmp/mww.log
