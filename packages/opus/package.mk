PACKAGE_NAME="Opus Codec"
PACKAGE_VERSION="1.5.2"
PACKAGE_SRC="https://github.com/xiph/opus/archive/refs/tags/v${PACKAGE_VERSION}.tar.gz"

preconfigure_package() {
	cd "${PACKAGE_SRC_DIR}"
	autoreconf -fi && \
	echo "PACKAGE_VERSION=${PACKAGE_VERSION}" > "${PACKAGE_SRC_DIR}/package_version"
}

configure_package() {
	local arch_opts=""
	if [ "${BUILD_ARCH}" = "armv7" ]; then
		arch_opts="--enable-intrinsics --disable-rtcd"
	fi

	CC="${BUILD_CC}" \
	CFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
	LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
	CXX="${BUILD_CXX}" \
	CXXFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
	CPPFLAGS="${BUILD_CFLAGS}" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	"${PACKAGE_SRC_DIR}/configure" \
		--prefix="${INSTALL_PREFIX}" \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}" \
		${arch_opts} \
		--disable-doc \
		--disable-extra-programs
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install-strip
}