PACKAGE_NAME="portaudio"
PACKAGE_VERSION="v19.7.0"
PACKAGE_SRC="https://github.com/PortAudio/portaudio/archive/refs/tags/${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="alsa-lib"

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"

	CC="${BUILD_CC}" \
	CXX="${BUILD_CXX}" \
	CFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
	CXXFLAGS="-Os ${BUILD_ARCH_FLAGS} -ffunction-sections -fdata-sections" \
	LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	./configure \
		--prefix="${INSTALL_PREFIX}" \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}" \
		--with-alsa \
		--without-jack \
		--without-oss
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_STRIP="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-strip"

	make DESTDIR="${STAGING_DIR}" install
	${BUILD_STRIP} --strip-unneeded "${STAGING_DIR}/${INSTALL_PREFIX}/lib/"libportaudio*.so* 2>/dev/null || true
}
