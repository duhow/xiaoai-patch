PACKAGE_NAME="mosquitto"
PACKAGE_VERSION="2.0.23"
PACKAGE_SRC="https://github.com/eclipse/mosquitto/archive/refs/tags/v${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="base glibc cjson"

preconfigure_package() {
	sed -i "/prefix?/c prefix?=${INSTALL_PREFIX}" config.mk
}

make_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"

	LDFLAGS="-L${STAGING_DIR}/usr/lib -Wl,--rpath-link=${STAGING_DIR}/lib -Os -Wl,--gc-sections" \
	CFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
	CXXFLAGS="-Os ${BUILD_ARCH_FLAGS} -ffunction-sections -fdata-sections" \
		make -j"${MAKE_JOBS}" CC="${BUILD_CC}" CXX="${BUILD_CXX}" WITH_DOCS=no WITH_TLS=no
}

install_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"
	BUILD_STRIP="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-strip"

	for d in lib src client; do
		LDFLAGS="-L${STAGING_DIR}/usr/lib -Wl,--rpath-link=${STAGING_DIR}/lib -Os -Wl,--gc-sections" \
		CFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
		CXXFLAGS="-Os ${BUILD_ARCH_FLAGS} -ffunction-sections -fdata-sections" \
			make -C "${d}" install \
			DESTDIR="${STAGING_DIR}" CC="${BUILD_CC}" CXX="${BUILD_CXX}" WITH_DOCS=no WITH_TLS=no
	done
	${BUILD_STRIP} --strip-unneeded "${STAGING_DIR}/${INSTALL_PREFIX}/lib/"libmosquitto*.so* 2>/dev/null || true
}