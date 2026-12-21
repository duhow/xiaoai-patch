PACKAGE_NAME="openaptX"
PACKAGE_VERSION="0.2.1"
PACKAGE_SRC="https://github.com/pali/libopenaptx/archive/refs/tags/${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="libsndfile ffmpeg"

make_package() {
	make -j"${MAKE_JOBS}" \
		CC="${BUILD_CC}" \
		CFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
		LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
		PREFIX="${INSTALL_PREFIX}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" PREFIX="${INSTALL_PREFIX}" install
	${BUILD_STRIP} --strip-unneeded "${STAGING_DIR}/${INSTALL_PREFIX}/lib/"libopenaptx.so*
	${BUILD_STRIP} "${STAGING_DIR}/${INSTALL_PREFIX}/bin/"openaptx* 2>/dev/null || true
}