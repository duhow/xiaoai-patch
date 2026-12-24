# Build environment for mww_wake (static ARM binary).
#   docker build -t mww-wake-build tools/mww_wake
#   docker run --rm -v "$PWD/tools/mww_wake:/src" -v "$PWD/out:/out" mww-wake-build armhf
FROM debian:bookworm-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      g++-arm-linux-gnueabihf g++-aarch64-linux-gnu \
      make python3 python3-pil python3-numpy git curl ca-certificates unzip xz-utils patch file \
 && rm -rf /var/lib/apt/lists/*
ENTRYPOINT ["/bin/sh", "/src/build.sh"]
