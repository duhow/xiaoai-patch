#!/bin/sh
# build.sh - build the static mww_wake binary (runs inside the Docker image).
# usage: build.sh [armhf|aarch64]   -> /out/mww_wake-<arch>
# Everything third-party is pinned (commit / SHA256).
set -eu

ARCH="${1:-armhf}"
TFLM_REPO=https://github.com/tensorflow/tflite-micro.git
TFLM_COMMIT=0afb6241d6e1e08e2f09efc4db2ba9eda538794c
PMF_URL=https://files.pythonhosted.org/packages/39/46/328092b4df890385594cf3d3e6015da72d77f63c58d3057276ac2353e891/pymicro_features-2.0.2.tar.gz
PMF_SHA256=0d0bed7843ec78b6ced82d1a2dcddeb4fe5df61b3af80a281d0868c8e279c727

case "$ARCH" in
  armhf)   PREFIX=arm-linux-gnueabihf-; CPUFLAGS="-mcpu=cortex-a53 -mfpu=neon-fp-armv8 -mfloat-abi=hard"; TARCH=armhf ;;
  aarch64) PREFIX=aarch64-linux-gnu-;  CPUFLAGS="-mcpu=cortex-a53"; TARCH=aarch64 ;;
  *) echo "unknown arch $ARCH (armhf|aarch64)"; exit 1 ;;
esac

W=/work; mkdir -p "$W" /out
cd "$W"

# --- TensorFlow Lite Micro at a pinned commit ---
if ! test -d tflm/.git; then
  git init -q tflm
  git -C tflm remote add origin "$TFLM_REPO"
fi
git -C tflm fetch -q --depth 1 origin "$TFLM_COMMIT"
git -C tflm checkout -q -f FETCH_HEAD
test "$(git -C tflm rev-parse HEAD)" = "$TFLM_COMMIT"

# --- audio frontend from pymicro-features (what microWakeWord models are trained with) ---
if ! test -f pmf.tar.gz || ! echo "$PMF_SHA256  pmf.tar.gz" | sha256sum -c - >/dev/null 2>&1; then
  curl -fsSL -o pmf.tar.gz "$PMF_URL"
fi
echo "$PMF_SHA256  pmf.tar.gz" | sha256sum -c -
rm -rf pmf && mkdir pmf && tar xzf pmf.tar.gz -C pmf --strip-components=1

# --- compiler wrappers: add CPU flags to every compile and link ---
mkdir -p "$W/bin"
for t in gcc g++; do
  printf '#!/bin/sh\nexec %s%s %s "$@"\n' "$PREFIX" "$t" "$CPUFLAGS" > "$W/bin/mww-$t"
  chmod 755 "$W/bin/mww-$t"
done
ln -sf "$(command -v ${PREFIX}ar)" "$W/bin/mww-ar"
export PATH="$W/bin:$PATH"

# --- TFLM static library, built by its own Makefile ---
MK="make --no-print-directory -C $W/tflm -f tensorflow/lite/micro/tools/make/Makefile \
  TARGET=linux TARGET_ARCH=$TARCH TARGET_TOOLCHAIN_PREFIX=mww- BUILD_TYPE=release"
$MK -j"$(nproc)" microlite >/dev/null
LIB="$(find "$W/tflm/gen" -path "*linux_${TARCH}_release*" -name libtensorflow-microlite.a | head -1)"
test -f "$LIB" || { echo "microlite library not found"; exit 1; }

# same defines/includes TFLM used, so struct layouts match the library
printf 'print-%%:\n\t@echo $($*)\n' > "$W/print.mk"
TFLM_CXXFLAGS="$($MK -f $W/print.mk print-CXXFLAGS 2>/dev/null | tail -1)"
TFLM_INCLUDES="$($MK -f $W/print.mk print-INCLUDES 2>/dev/null | tail -1)"

# --- frontend + kissfft (int16 fixed point, as in pymicro-features setup.py) ---
OBJ="$W/obj-$ARCH"; rm -rf "$OBJ"; mkdir -p "$OBJ"
FE=pmf/tensorflow/lite/experimental/microfrontend/lib
for f in kiss_fft_int16 fft fft_util filterbank filterbank_util frontend frontend_util \
         log_lut log_scale log_scale_util noise_reduction noise_reduction_util \
         pcan_gain_control pcan_gain_control_util window window_util; do
  mww-g++ -O2 -DFIXED_POINT=16 -Ipmf -Ipmf/kissfft -c "$FE/$f.cc" -o "$OBJ/fe_$f.o"
done
mww-g++ -O2 -DFIXED_POINT=16 -Ipmf -Ipmf/kissfft -c pmf/kissfft/kiss_fft.cc -o "$OBJ/kiss_fft.o"
mww-g++ -O2 -DFIXED_POINT=16 -Ipmf -Ipmf/kissfft -c pmf/kissfft/tools/kiss_fftr.cc -o "$OBJ/kiss_fftr.o"

# --- the detector, linked fully static ---
cd "$W/tflm"
# shellcheck disable=SC2086
mww-g++ $TFLM_CXXFLAGS -O2 -Wno-error -Wno-psabi -I"$W/pmf" $TFLM_INCLUDES -c /src/mww_wake.cc -o "$OBJ/mww_wake.o"
mww-g++ -static -O2 -o "/out/mww_wake-$ARCH" "$OBJ"/*.o "$LIB" -lm
${PREFIX}strip "/out/mww_wake-$ARCH"
file "/out/mww_wake-$ARCH"
ls -l "/out/mww_wake-$ARCH"
sha256sum "/out/mww_wake-$ARCH"
