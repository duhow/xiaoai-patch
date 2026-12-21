PACKAGE_NAME="webrtc-apm"
PACKAGE_VERSION="v2.1"
PACKAGE_SRC="https://gitlab.freedesktop.org/pulseaudio/webrtc-audio-processing/-/archive/${PACKAGE_VERSION}/webrtc-audio-processing-${PACKAGE_VERSION}.tar.gz"

PACKAGE_DEPENDS="abseil"

preconfigure_package() {
	cp -vf "${PACKAGE_DIR}/files/apm_cmdline.cc" .
	cp -vf "${PACKAGE_DIR}/files/CMakeLists.txt" .

	mkdir -p webrtc/third_party/abseil
	cp -af ../abseil*/. webrtc/third_party/abseil/
}

configure_package() {
	local sys_proc="armv7l"
	[ "${BUILD_ARCH}" = "aarch64" ] && sys_proc="aarch64"

	local opt_flags="--sysroot=${STAGING_DIR} -O2 -DNDEBUG ${BUILD_ARCH_FLAGS} -ffunction-sections -fdata-sections"

	mkdir -p build
	cmake -B build -S . \
		-DCMAKE_SYSTEM_NAME=Linux \
		-DCMAKE_SYSTEM_PROCESSOR="${sys_proc}" \
		-DCMAKE_C_COMPILER="${BUILD_CC}" \
		-DCMAKE_CXX_COMPILER="${BUILD_CXX}" \
		-DCMAKE_ASM_COMPILER="${BUILD_CC}" \
		-DCMAKE_C_FLAGS="${opt_flags}" \
		-DCMAKE_CXX_FLAGS="${opt_flags}" \
		-DCMAKE_ASM_FLAGS="${opt_flags}" \
		-DCMAKE_EXE_LINKER_FLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections -s"
}

make_package() {
	make -C build -j"${MAKE_JOBS}"
}

install_package() {
	mkdir -p "${STAGING_DIR}/${INSTALL_PREFIX}/bin"
	cp -vf build/apm_cmdline "${STAGING_DIR}/${INSTALL_PREFIX}/bin/apm_cmdline"
	chmod 755 "${STAGING_DIR}/${INSTALL_PREFIX}/bin/apm_cmdline"
}