PACKAGE_NAME="webrtc-aec3"
PACKAGE_VERSION="master"
PACKAGE_SRC="https://github.com/ewan-xu/AEC3/archive/refs/heads/${PACKAGE_VERSION}.tar.gz"

preconfigure_package() {
	cp -vf "${PACKAGE_DIR}/files/aec3_cmdline.cc" .
	cp -vf "${PACKAGE_DIR}/files/CMakeLists.txt" .
	ln -sfn base/rtc_base rtc_base
	ln -sfn base/system_wrappers system_wrappers
	ln -sfn ../base/rtc_base/array_view.h api/array_view.h
}

configure_package() {
	local sys_proc="armv7l"
	[ "${BUILD_ARCH}" = "aarch64" ] && sys_proc="aarch64"

	local opt_flags="-O2 -DNDEBUG ${BUILD_ARCH_FLAGS} -ffunction-sections -fdata-sections"

	mkdir -p build
	cmake -B build -S . \
		-DCMAKE_SYSTEM_NAME=Linux \
		-DCMAKE_SYSTEM_PROCESSOR="${sys_proc}" \
		-DCMAKE_C_COMPILER="${BUILD_CC}" \
		-DCMAKE_CXX_COMPILER="${BUILD_CXX}" \
		-DCMAKE_C_FLAGS="${opt_flags}" \
		-DCMAKE_CXX_FLAGS="${opt_flags}" \
		-DCMAKE_EXE_LINKER_FLAGS="-Wl,--gc-sections -s"
}

make_package() {
	make -C build -j"${MAKE_JOBS}"
}

install_package() {
	mkdir -p "${STAGING_DIR}/${INSTALL_PREFIX}/bin"
	cp -vf build/aec3_cmdline "${STAGING_DIR}/${INSTALL_PREFIX}/bin/aec3_cmdline"
	chmod 755 "${STAGING_DIR}/${INSTALL_PREFIX}/bin/aec3_cmdline"
}