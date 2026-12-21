PACKAGE_NAME="libnpupnp"
PACKAGE_VERSION="6.3.0"
PACKAGE_SRC="https://www.lesbonscomptes.com/upmpdcli/downloads/libnpupnp-${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="glibc curl libmicrohttpd expat"

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	TOOLCHAIN_MESON="${TOOLCHAIN_DIR}/config/meson-cross-file.txt"

	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	meson setup --cross-file "${TOOLCHAIN_MESON}" . build \
		--prefix="${INSTALL_PREFIX}" \
		--sysconfdir=/etc \
		--libdir="${INSTALL_PREFIX}/lib" \
		--buildtype=minsize \
		-Dstrip=true \
		-Dcpp_args="--sysroot=${STAGING_DIR} ${BUILD_ARCH_FLAGS} -ffunction-sections -fdata-sections" \
		-Dcpp_link_args="${BUILD_LDFLAGS} -Wl,--gc-sections"
}

make_package() {
	ninja -j"${MAKE_JOBS}" -C build
}

install_package() {
	DESTDIR="${STAGING_DIR}" ninja -C build install
}

postinstall_package() {
	sed -i "s!prefix=.*!prefix=${INSTALL_PREFIX}!" "${STAGING_DIR}/${INSTALL_PREFIX}/lib/pkgconfig/libnpupnp.pc"
}