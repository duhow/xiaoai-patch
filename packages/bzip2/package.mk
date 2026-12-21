PACKAGE_NAME="bzip2"
PACKAGE_VERSION="1.0.8"
PACKAGE_SRC="https://github.com/opencor/bzip2/archive/refs/tags/bzip2-${PACKAGE_VERSION}.tar.gz"

install_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_AR="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-ar"
	BUILD_RANLIB="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-ranlib"
	BUILD_STRIP="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-strip"

	local cflags="${BUILD_CFLAGS} -fPIC -ffunction-sections -fdata-sections"

	make -j"${MAKE_JOBS}" \
		CC="${BUILD_CC}" \
		AR="${BUILD_AR}" \
		RANLIB="${BUILD_RANLIB}" \
		CFLAGS="${cflags}" \
		LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
		libbz2.a bzip2 bzip2recover

	make PREFIX="${STAGING_DIR}/${INSTALL_PREFIX}" install
	make clean

	make -j"${MAKE_JOBS}" -f Makefile-libbz2_so \
		CC="${BUILD_CC}" \
		AR="${BUILD_AR}" \
		RANLIB="${BUILD_RANLIB}" \
		CFLAGS="${cflags}" \
		LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections"

	cp -av libbz2.so* "${STAGING_DIR}/${INSTALL_PREFIX}/lib/"
	${BUILD_STRIP} "${STAGING_DIR}/${INSTALL_PREFIX}/bin/bzip2" "${STAGING_DIR}/${INSTALL_PREFIX}/bin/bzip2recover" 2>/dev/null || true
	${BUILD_STRIP} --strip-unneeded "${STAGING_DIR}/${INSTALL_PREFIX}/lib/libbz2.so.1.0.8" 2>/dev/null || true
}

postinstall_package() {
	in_to_out "${PACKAGE_DIR}/config/bzip2.pc.in" "${STAGING_DIR}/${INSTALL_PREFIX}/lib/pkgconfig/bzip2.pc"
	ln -sf bzdiff "${STAGING_DIR}/${INSTALL_PREFIX}/bin/bzcmp"
	ln -sf bzgrep "${STAGING_DIR}/${INSTALL_PREFIX}/bin/bzegrep"
	ln -sf bzgrep "${STAGING_DIR}/${INSTALL_PREFIX}/bin/bzfgrep"
	ln -sf bzmore "${STAGING_DIR}/${INSTALL_PREFIX}/bin/bzless"
}