PACKAGE_NAME="Snapcast"
PACKAGE_VERSION="0.35.0"
PACKAGE_SRC="https://github.com/badaix/snapcast/archive/v${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="alsa-lib libvorbis opus flac soxr avahi expat boost"
BUILD_TARGETS="server client"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

configure_package() {
	local opt_server="ON"
	local opt_client="ON"
	if [ "${BUILD_MODEL}" = "LX01" ]; then
		opt_server="OFF"
	fi

	local opt_flags="-Os -DNDEBUG -ffunction-sections -fdata-sections ${BUILD_ARCH_FLAGS}"
	local link_flags="-L${STAGING_DIR}/lib -L${STAGING_DIR}/${INSTALL_PREFIX}/lib -Wl,--rpath-link=${STAGING_DIR}/lib -Wl,--rpath-link=${STAGING_DIR}/${INSTALL_PREFIX}/lib -Wl,--gc-sections -Wl,-rpath,${INSTALL_PREFIX}/${BUILD_TARGET}/lib:${INSTALL_PREFIX}/lib"

	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	PKG_CONFIG_PATH="${BUILD_PKG_CONFIG_LIBDIR}" \
	cmake "${PACKAGE_SRC_DIR}" \
		-DCMAKE_TOOLCHAIN_FILE="${TOOLCHAIN_DIR}/config/cmake-toolchain-sysroot.txt" \
		-DCMAKE_INSTALL_PREFIX="${INSTALL_PREFIX}" \
		-DCMAKE_BUILD_TYPE=MinSizeRel \
		-DCMAKE_C_FLAGS_MINSIZEREL="${opt_flags}" \
		-DCMAKE_CXX_FLAGS_MINSIZEREL="${opt_flags}" \
		-DCMAKE_EXE_LINKER_FLAGS_MINSIZEREL="${link_flags}" \
		-DCMAKE_CXX_STANDARD_LIBRARIES="-latomic" \
		-DBUILD_SERVER=${opt_server} \
		-DBUILD_CLIENT=${opt_client} \
		-DBUILD_WITH_PULSE=OFF \
		-DBUILD_WITH_EXPAT=ON \
		-DBUILD_WITH_AVAHI=ON \
		-DBUILD_TESTS=OFF
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install/strip
}

postinstall_package() {
	mkdir -p "${STAGING_DIR}/etc/init.d" "${STAGING_DIR}/etc/rc.d"

	cp -v "${PACKAGE_DIR}/config/snapclient.init" "${STAGING_DIR}/etc/init.d/snapclient"
	chmod 755 "${STAGING_DIR}/etc/init.d/snapclient"
	ln -sf ../init.d/snapclient "${STAGING_DIR}/etc/rc.d/S95snapclient"

	if [ "${BUILD_MODEL}" != "LX01" ]; then
		cp -v "${PACKAGE_DIR}/config/snapserver.init" "${STAGING_DIR}/etc/init.d/snapserver"
		chmod 755 "${STAGING_DIR}/etc/init.d/snapserver"
		cp -v "${PACKAGE_DIR}/config/snapserver.conf" "${STAGING_DIR}/etc/snapserver.conf"

		mkdir -p "${STAGING_DIR}/${INSTALL_PREFIX}/share/snapserver/snapweb"
		cp -rvf "${PACKAGE_SRC_DIR}/server/etc/snapweb" "${STAGING_DIR}/${INSTALL_PREFIX}/share/snapserver/"
	fi
}