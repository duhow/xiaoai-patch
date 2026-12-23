#!/bin/sh
# fetch.sh - build payload.tgz for install.sh, on your computer.
#
# Downloads every third-party part from its original source, checks each file
# against a pinned SHA256, adds this kit's own scripts (files/) and writes
# payload.tgz. Nothing is downloaded on the speaker, so it can stay offline.
#
#   ./fetch.sh                  # needs: sh, curl, tar, python3, and Docker
#                               # (Docker builds the wake-word binary, see tools/mww_wake)
#   MWW_WAKE=/path/mww_wake-armhf ./fetch.sh   # use an already built binary instead
#   DOCKER="sudo docker" ./fetch.sh            # if docker needs sudo
#
# Output: payload.tgz (and payload.tgz.sha256) next to this script.
# Downloads are cached in downloads/ and re-used when their checksum matches.
set -eu

HERE="$(cd "$(dirname "$0")" && pwd)"
DL="${DL:-$HERE/downloads}"
BUILD="$HERE/build"
STAGE="$BUILD/stage"
OUT="${OUT:-$HERE/payload.tgz}"
DOCKER="${DOCKER:-docker}"

log() { echo "[fetch] $*"; }
die() { echo "[fetch] ERROR: $*" >&2; exit 1; }
for t in curl tar python3; do command -v "$t" >/dev/null 2>&1 || die "missing tool: $t"; done

sha256() {
    if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | cut -d' ' -f1
    else shasum -a 256 "$1" | cut -d' ' -f1; fi
}

# fetch NAME URL SHA256 -> $DL/NAME (verified)
fetch() {
    f="$DL/$1"
    if test -f "$f" && test "$(sha256 "$f")" = "$3"; then return 0; fi
    log "downloading $1"
    curl -fsSL --retry 3 --connect-timeout 20 -o "$f.part" "$2" || die "download failed: $2"
    got="$(sha256 "$f.part")"
    if test "$got" != "$3"; then rm -f "$f.part"; die "checksum mismatch for $1: got $got, want $3"; fi
    mv "$f.part" "$f"
}

# ---------------------------------------------------------------------------
# Pinned third-party parts. To update one, change URL and SHA256 together.
# ---------------------------------------------------------------------------
PBS=https://github.com/astral-sh/python-build-standalone/releases/download/20261215
PY_URL="$PBS/cpython-3.11.18%2B20261215-armv7-unknown-linux-gnueabihf-install_only_stripped.tar.gz"
PY_SHA=5e06b0814fe58e176ada96220ae17f099fc30b6761b9c979ab37d849697a77be

SQZ_URL=https://sourceforge.net/projects/lmsclients/files/squeezelite/linux/squeezelite-2.0.0.1612-armhf.tar.gz/download
SQZ_SHA=2c295fd6c70b10585329f0791444e97d7e45c778cf1daa4fe4daf6ca35f091a1

DB_URL=http://archive.debian.org/debian/pool/main/d/dropbear/dropbear-bin_2016.74-5+deb9u1_armhf.deb
DB_SHA=6578e7f230ad6eac5caf4e08b5d164b1185801a4948c69875148a30aeac8fbab

SPX_URL=http://ports.ubuntu.com/ubuntu-ports/pool/main/s/speex/libspeexdsp1_1.2~rc1.2-1ubuntu1_armhf.deb
SPX_SHA=5e7021aa5526c9ebf1f3d0936dbafdb3af62633f30276b0942d187ce7ef755f1

PYPI=https://files.pythonhosted.org/packages
WHEELS="
wyoming-1.5.4-py3-none-any.whl $PYPI/01/21/c94a9d78cdc296905c8895bbda7ed63adfb853b506d2d7c7ec43d5b44557/wyoming-1.5.4-py3-none-any.whl cb044b8d9e0f625907efb1bde32cc38eaef67fdd495075f6127d98d3b12c0683
paho_mqtt-2.2.0-py3-none-any.whl $PYPI/bf/af/fea4b0ee14cee6149f18d180430a14be0963b9a4fbc7875421a7de75f831/paho_mqtt-2.2.0-py3-none-any.whl 3243630f7c2b05f71d1de8c6f59865eb04d3a59ae8c866e92377faed6753db4d
ifaddr-0.2.0-py3-none-any.whl $PYPI/9c/1f/19ebc343cc71a7ffa78f17018535adc5cbdd87afb31d7c34874680148b32/ifaddr-0.2.0-py3-none-any.whl 085e0305cfe6f16ab12d72e2024030f5d52674afad6911bb1eee207177b8a748
pyring_buffer-1.0.0-py3-none-any.whl $PYPI/cd/3e/09b108df06309ecb8eeb012f6206aae7c0d5bc596e8e51fcbe7486c7e30e/pyring_buffer-1.0.0-py3-none-any.whl 7f63e05307a0412e9dabfa1dad8e7223462153c96f5a1e2759a7316d3aaeeb6e
websockets-17.4-cp311-armv7l.whl $PYPI/34/7e/4710475f46afbfe5390b4139556aa4fa0692d3d31878a25a1b26e8a6d78a/websockets-17.4-cp311-cp311-manylinux2014_armv7l.manylinux_2_17_armv7l.manylinux_2_31_armv7l.whl b529ad6c81ad21db2f4e3d6e33db78ce3b9f272066b438b5d673361f9282898d
"
ZC_URL=$PYPI/b0/12/f7b493ac07f231d1cd57d2c04e0f03d69249bfd1c4a9caff29ab3bb5e873/zeroconf-0.88.0.tar.gz
ZC_SHA=9512aeeef9e4726f9566c9512b783970952e6a1a7904c0854b8ad3b9817fec6d

# wyoming-satellite 1.4.1 is only on GitHub (PyPI stops at 1.0.0, which re-fires
# the wake word right after each answer).
WSAT_URL=https://github.com/rhasspy/wyoming-satellite/archive/refs/tags/v1.4.1.tar.gz
WSAT_SHA=a539789b30f6b4d957cc75bf54549536a8e9b8508e99dda1e2d4cfd62eaffb6b

# Wake word models (microWakeWord v2)
ESPM=https://raw.githubusercontent.com/esphome/micro-wake-word-models/40ff33f57f8fc6ad71a75ef085abbf742495b225/models/v2
HB=https://raw.githubusercontent.com/sadam6752-tech/esphome-waveshare-esp32-s3-audio-va/ad921b40a44bd2279054f190e426f326b7eaf9e6/wakewords
MODELS="
alexa.json $ESPM/alexa.json 1d999798b35b1fe2606465b75ab840be51c1811d2909d5e620cefb6e96f8abd0
alexa.tflite $ESPM/alexa.tflite 9011a8155b04de858c48038529235cbc0e42e9fca05a55bf588cb80a653a723b
hey_bro.json $HB/hey_bro.json 1efbe8bd65c55838917d62213ccdb23d02bc813a4cfb7324e0795914837383f2
hey_bro.tflite $HB/hey_bro.tflite 51f4c2a1ca4c9ae614d58b9fdd34b601ac666d280ae2f7a411c756e03da8b4ad
"
HEY_BRO_CUTOFF=0.97   # published default is 0.90; 0.97 avoided false wakes on L09G

# ---------------------------------------------------------------------------
mkdir -p "$DL"
log "fetching pinned downloads into $DL"
fetch python.tar.gz "$PY_URL" "$PY_SHA"
fetch squeezelite.tar.gz "$SQZ_URL" "$SQZ_SHA"
fetch dropbear-bin.deb "$DB_URL" "$DB_SHA"
fetch libspeexdsp1.deb "$SPX_URL" "$SPX_SHA"
fetch zeroconf.tar.gz "$ZC_URL" "$ZC_SHA"
fetch wyoming-satellite.tar.gz "$WSAT_URL" "$WSAT_SHA"
echo "$WHEELS" | while read -r n u s; do if test -n "$n"; then fetch "$n" "$u" "$s"; fi; done
echo "$MODELS" | while read -r n u s; do if test -n "$n"; then fetch "$n" "$u" "$s"; fi; done

# --- wake word binary: build with Docker unless one is given ---
MWW_BIN="$BUILD/mww_wake-armhf"
mkdir -p "$BUILD"
if test -n "${MWW_WAKE:-}"; then
    test -f "$MWW_WAKE" || die "MWW_WAKE=$MWW_WAKE not found"
    cp "$MWW_WAKE" "$MWW_BIN"
else
    command -v "${DOCKER%% *}" >/dev/null 2>&1 || die "Docker is needed to build mww_wake (or set MWW_WAKE=/path/to/mww_wake-armhf)"
    log "building mww_wake with Docker (first run takes a few minutes)"
    $DOCKER build -q -t l09g-mww-wake-build "$HERE/tools/mww_wake" >/dev/null
    mkdir -p "$BUILD/mww-work" "$BUILD/mww-out"
    $DOCKER run --rm -v "$HERE/tools/mww_wake:/src:ro" -v "$BUILD/mww-work:/work" \
        -v "$BUILD/mww-out:/out" l09g-mww-wake-build armhf >/dev/null
    cp "$BUILD/mww-out/mww_wake-armhf" "$MWW_BIN"
fi

# --- assemble the payload tree ---
log "assembling payload"
rm -rf "$STAGE"
mkdir -p "$STAGE"
python3 -I - "$HERE" "$DL" "$STAGE" "$MWW_BIN" "$HEY_BRO_CUTOFF" <<'PYEOF'
import io, json, os, shutil, stat, sys, tarfile, zipfile

here, dl, stage, mww_bin, hb_cutoff = sys.argv[1:6]
SYS = os.path.join(stage, ".system.overlay")
CHR = os.path.join(stage, ".chrome.overlay")
DAT = os.path.join(stage, ".data")
PY = os.path.join(DAT, "py")
SP = os.path.join(PY, "lib", "python3.11", "site-packages")
LIC = os.path.join(DAT, "licenses")

def mkdirs(p):
    os.makedirs(p, exist_ok=True)

def write(path, data, mode=0o644):
    mkdirs(os.path.dirname(path))
    with open(path, "wb") as f:
        f.write(data)
    os.chmod(path, mode)

def deb_member(deb, wanted):
    """Return {path: bytes} for files in a .deb's data.tar.* (no 'ar' tool needed)."""
    raw = open(deb, "rb").read()
    assert raw[:8] == b"!<arch>\n", deb
    pos, data = 8, None
    while pos < len(raw):
        name = raw[pos:pos + 16].decode().strip().rstrip("/")
        size = int(raw[pos + 48:pos + 58].decode().strip())
        body = raw[pos + 60:pos + 60 + size]
        if name.startswith("data.tar"):
            data = body
        pos += 60 + size + (size & 1)
    out = {}
    with tarfile.open(fileobj=io.BytesIO(data)) as t:
        for m in t.getmembers():
            n = m.name.lstrip("./")
            if n in wanted:
                if m.issym():
                    out[n] = ("link", m.linkname)
                else:
                    out[n] = ("file", t.extractfile(m).read())
    return out

# 1. this kit's own files (scripts, configs, stubs)
src = os.path.join(here, "files")
for root, dirs, files in os.walk(src):
    for fn in files:
        s = os.path.join(root, fn)
        d = os.path.join(stage, os.path.relpath(s, src))
        mkdirs(os.path.dirname(d))
        shutil.copy2(s, d)

# 2. Python 3.11 runtime (python-build-standalone), trimmed to what runs here
with tarfile.open(os.path.join(dl, "python.tar.gz")) as t:
    kw = {"filter": "tar"} if hasattr(tarfile, "data_filter") else {}
    t.extractall(os.path.join(stage, "_py"), **kw)
shutil.move(os.path.join(stage, "_py", "python"), PY)
os.rmdir(os.path.join(stage, "_py"))
lib = os.path.join(PY, "lib")
for rel in ["include", "share", "lib/pkgconfig",
            "lib/python3.11/ensurepip", "lib/python3.11/idlelib", "lib/python3.11/lib2to3",
            "lib/python3.11/pydoc_data", "lib/python3.11/tkinter", "lib/python3.11/turtledemo",
            "lib/python3.11/test"]:
    shutil.rmtree(os.path.join(PY, rel), ignore_errors=True)
for fn in os.listdir(lib):  # Tcl/Tk (GUI toolkit) libraries
    if fn.startswith(("tcl", "tk", "itcl", "thread", "libtcl", "libtk", "tdbc")):
        p = os.path.join(lib, fn)
        shutil.rmtree(p) if os.path.isdir(p) else os.remove(p)
dyn = os.path.join(lib, "python3.11", "lib-dynload")
for fn in os.listdir(dyn):
    if fn.startswith("_tkinter"):
        os.remove(os.path.join(dyn, fn))
for fn in os.listdir(os.path.join(PY, "bin")):
    if not fn.startswith("python"):
        os.remove(os.path.join(PY, "bin", fn))
    elif fn.endswith("-config"):
        os.remove(os.path.join(PY, "bin", fn))
shutil.rmtree(SP)
mkdirs(SP)
mkdirs(LIC)
shutil.copy2(os.path.join(lib, "python3.11", "LICENSE.txt"), os.path.join(LIC, "python.txt"))

# 3. Python packages (wheels are zip files: unpacking them is installing them)
for fn in sorted(os.listdir(dl)):
    if fn.endswith(".whl"):
        zipfile.ZipFile(os.path.join(dl, fn)).extractall(SP)

def tar_dir(archive, prefix, dest):
    with tarfile.open(archive) as t:
        for m in t.getmembers():
            if not m.name.startswith(prefix) or not m.isfile():
                continue
            rel = m.name[len(prefix):]
            write(os.path.join(dest, rel), t.extractfile(m).read())

def dist_info(name, version):
    d = os.path.join(SP, "%s-%s.dist-info" % (name.replace("-", "_"), version))
    write(os.path.join(d, "METADATA"), ("Metadata-Version: 2.1\nName: %s\nVersion: %s\n" % (name, version)).encode())
    write(os.path.join(d, "INSTALLER"), b"l09g-ha-kit\n")

# zeroconf: pure-Python mode (its compiled speedups are optional)
tar_dir(os.path.join(dl, "zeroconf.tar.gz"), "zeroconf-0.88.0/src/zeroconf/", os.path.join(SP, "zeroconf"))
dist_info("zeroconf", "0.88.0")
# wyoming-satellite from the release tarball (the full package incl. utils/)
tar_dir(os.path.join(dl, "wyoming-satellite.tar.gz"), "wyoming-satellite-1.4.1/wyoming_satellite/",
        os.path.join(SP, "wyoming_satellite"))
dist_info("wyoming-satellite", "1.4.1")
# backport from wyoming 1.12.0: close the writer, else every short HA
# connection leaves a socket in CLOSE_WAIT and the satellite dies after ~4 days
srv = os.path.join(SP, "wyoming", "server.py")
s = open(srv).read()
old = "        finally:\n            await self.disconnect()\n"
assert s.count(old) == 1, "wyoming/server.py changed - review the CLOSE_WAIT backport"
s = s.replace(old, old + "            self.writer.close()  # backport from wyoming 1.12.0 (CLOSE_WAIT leak)\n")
open(srv, "w").write(s)

# 4. Squeezelite (Music Assistant / LMS player)
with tarfile.open(os.path.join(dl, "squeezelite.tar.gz")) as t:
    write(os.path.join(SYS, "bin", "squeezelite"), t.extractfile("squeezelite").read(), 0o755)
    write(os.path.join(LIC, "squeezelite.txt"), t.extractfile("LICENSE.txt").read())

# 5. Dropbear SSH (Debian 9 build; links against the firmware's glibc 2.27)
m = deb_member(os.path.join(dl, "dropbear-bin.deb"),
               {"usr/sbin/dropbear", "usr/bin/dropbearkey", "usr/share/doc/dropbear-bin/copyright"})
write(os.path.join(SYS, "bin", "dropbear"), m["usr/sbin/dropbear"][1], 0o755)
write(os.path.join(SYS, "bin", "dropbearkey"), m["usr/bin/dropbearkey"][1], 0o755)
write(os.path.join(LIC, "dropbear.txt"), m["usr/share/doc/dropbear-bin/copyright"][1])

# 6. speexdsp (echo cancellation), Ubuntu 18.04 build
m = deb_member(os.path.join(dl, "libspeexdsp1.deb"),
               {"usr/lib/arm-linux-gnueabihf/libspeexdsp.so.1.5.0", "usr/share/doc/libspeexdsp1/copyright"})
write(os.path.join(DAT, "libspeexdsp.so.1"), m["usr/lib/arm-linux-gnueabihf/libspeexdsp.so.1.5.0"][1])
if "usr/share/doc/libspeexdsp1/copyright" in m:
    write(os.path.join(LIC, "speexdsp.txt"), m["usr/share/doc/libspeexdsp1/copyright"][1])

# 7. wake word: static binary + models
write(os.path.join(DAT, "mww", "mww_wake"), open(mww_bin, "rb").read(), 0o755)
md = os.path.join(DAT, "mww", "app", "models")
for fn in ("alexa.json", "alexa.tflite", "hey_bro.json", "hey_bro.tflite"):
    write(os.path.join(md, fn), open(os.path.join(dl, fn), "rb").read())
hb = os.path.join(md, "hey_bro.json")
j = json.load(open(hb))
j["micro"]["probability_cutoff"] = float(hb_cutoff)
open(hb, "w").write(json.dumps(j, indent=2) + "\n")
write(os.path.join(LIC, "README.txt"),
      b"Licenses of the third-party parts in this payload. mww_wake is built from\n"
      b"TensorFlow Lite Micro and the TFLite Micro audio frontend (Apache-2.0).\n"
      b"Wake word models: alexa (ESPHome micro-wake-word-models), hey_bro\n"
      b"(sadam6752-tech/esphome-waveshare-esp32-s3-audio-va, MIT).\n")

# 8. executable bits for scripts
for root, dirs, files in os.walk(stage):
    for fn in files:
        p = os.path.join(root, fn)
        if os.path.islink(p):
            continue
        with open(p, "rb") as f:
            if f.read(2) == b"#!":
                os.chmod(p, os.stat(p).st_mode | 0o755)
PYEOF

# --- write payload.tgz (GNU tar format: old busybox tar on the speaker reads it) ---
python3 -I - "$STAGE" "$OUT" <<'PYEOF'
import os, sys, tarfile
stage, out = sys.argv[1:3]
def norm(ti):
    ti.uid = ti.gid = 0
    ti.uname = ti.gname = "root"
    ti.mtime = 1767225600  # fixed date: same inputs give the same archive contents
    return ti
with tarfile.open(out, "w:gz", format=tarfile.GNU_FORMAT, compresslevel=9) as t:
    for top in (".system.overlay", ".chrome.overlay", ".data"):
        for root, dirs, files in os.walk(os.path.join(stage, top)):
            dirs.sort()
            rel = os.path.relpath(root, stage)
            t.add(root, arcname=rel, recursive=False, filter=norm)
            for d in dirs:  # symlinks to directories are listed but not walked
                p = os.path.join(root, d)
                if os.path.islink(p):
                    t.add(p, arcname=os.path.join(rel, d), recursive=False, filter=norm)
            for fn in sorted(files):
                p = os.path.join(root, fn)
                t.add(p, arcname=os.path.join(rel, fn), recursive=False, filter=norm)
PYEOF
sha256 "$OUT" > "$OUT.sha256"
log "wrote $OUT ($(du -h "$OUT" | cut -f1)), sha256 $(cut -c1-16 "$OUT.sha256")..."
log "next: copy payload.tgz, install.sh and your install.conf to the speaker (see README.md)"
