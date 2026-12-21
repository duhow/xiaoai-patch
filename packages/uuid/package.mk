PACKAGE_NAME="libuuid"
PACKAGE_VERSION="2.38.1"
PACKAGE_VERSION_SHORT=${PACKAGE_VERSION::${#PACKAGE_VERSION}-2}
PACKAGE_SRC="https://mirrors.edge.kernel.org/pub/linux/utils/util-linux/v${PACKAGE_VERSION_SHORT}/util-linux-${PACKAGE_VERSION}.tar.xz"
PACKAGE_DEPENDS="glibc"

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"

	CC="${BUILD_CC}" \
	CFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
	LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	./configure \
		--prefix="${INSTALL_PREFIX}" \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}" \
		--disable-all-programs \
		--enable-libuuid
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install-strip
}