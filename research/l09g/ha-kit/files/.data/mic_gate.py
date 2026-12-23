#!/data/py/bin/python3.11
# Mic gate + AEC for wyoming-satellite on L09G (v2, non-blocking reference).
# near = mic hw:0,3 (16k mono, always flowing, paces the loop).
# far  = amp playback monitor plughw:0,2 (16k mono) read in a BACKGROUND thread;
#        it only produces samples while the amp is active (music/TTS), so the
#        main loop never blocks on it. When the reference is flowing, speex
#        cancels the speaker's own sound from the mic; when idle, the mic passes
#        through unchanged. Keeps TTS-mute + mute-button behaviour.
import os, sys, time, ctypes, signal, subprocess, threading
LIBP="/data/libspeexdsp.so.1"
RATE=16000; FRAME=128; TAIL=1024; NFR=8
FBYTES=FRAME*2; CBYTES=FBYTES*NFR; MAXBUF=CBYTES*4
FLAG="/tmp/.tts_playing"; TAIL_S=0.8
MUTE="/sys/bus/i2c/devices/1-000a/mute_status"
SOFT="/tmp/.mic_muted"   # HA soft mute: zero-fill mic but keep streaming (wake run stays alive)

L=ctypes.CDLL(LIBP); i16p=ctypes.POINTER(ctypes.c_int16)
L.speex_echo_state_init.restype=ctypes.c_void_p
L.speex_echo_state_init.argtypes=[ctypes.c_int,ctypes.c_int]
L.speex_echo_cancellation.argtypes=[ctypes.c_void_p,i16p,i16p,i16p]
L.speex_echo_ctl.argtypes=[ctypes.c_void_p,ctypes.c_int,ctypes.c_void_p]
st=L.speex_echo_state_init(FRAME,TAIL)
rr=ctypes.c_int(RATE); L.speex_echo_ctl(st,24,ctypes.byref(rr))

far_buf=bytearray(); lock=threading.Lock(); stop=False
def far_reader():
    while not stop:
        try:
            fp=subprocess.Popen(["arecord","-D","aux_in","-r",str(RATE),"-c","1",
                                 "-f","S16_LE","-t","raw"],
                                stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
        except Exception:
            time.sleep(1); continue
        while not stop:
            c=fp.stdout.read(CBYTES)
            if not c: break
            with lock:
                far_buf.extend(c)
                if len(far_buf)>MAXBUF: del far_buf[:len(far_buf)-MAXBUF]
        try: fp.kill()
        except Exception: pass
        time.sleep(0.3)   # amp went idle / xrun -> reopen
threading.Thread(target=far_reader,daemon=True).start()

near=subprocess.Popen(["arecord","-D","hw:0,3","-r",str(RATE),"-c","1","-f","S16_LE",
                       "-t","raw"],stdout=subprocess.PIPE,stderr=subprocess.DEVNULL)
def cleanup(*a):
    global stop; stop=True
    try: near.kill()
    except Exception: pass
    os._exit(0)
signal.signal(signal.SIGTERM,cleanup); signal.signal(signal.SIGINT,cleanup)

def readexact(p,n):
    b=b""
    while len(b)<n:
        c=p.stdout.read(n-len(b))
        if not c: return None
        b+=c
    return b

out=sys.stdout.buffer; outfr=(ctypes.c_int16*FRAME)()
mute_checked=0.0; is_muted=False; last=-100.0
try:
    while True:
        nb=readexact(near,CBYTES)
        if nb is None: break
        with lock:
            fb=bytes(far_buf[:CBYTES]) if len(far_buf)>=CBYTES else None
            if fb is not None: del far_buf[:CBYTES]
        now=time.monotonic()
        if os.path.exists(FLAG): last=now
        if now-mute_checked>0.25:
            mute_checked=now
            try: is_muted=open(MUTE).read().strip() not in ("0","")
            except OSError: is_muted=False
            if os.path.exists(SOFT): is_muted=True
        muted = is_muted or (now-last)<TAIL_S
        if fb is not None:
            res=bytearray()
            for k in range(NFR):
                o=k*FBYTES
                na=(ctypes.c_int16*FRAME).from_buffer_copy(nb[o:o+FBYTES])
                fa=(ctypes.c_int16*FRAME).from_buffer_copy(fb[o:o+FBYTES])
                L.speex_echo_cancellation(st,na,fa,outfr)
                res+=bytes(outfr)
            data=bytes(res)
        else:
            data=nb
        if muted: data=bytes(len(data))
        out.write(data); out.flush()
finally:
    cleanup()
