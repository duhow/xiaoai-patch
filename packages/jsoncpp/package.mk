PACKAGE_NAME="jsoncpp"
PACKAGE_VERSION="1.9.5"
PACKAGE_SRC="https://github.com/open-source-parsers/jsoncpp/archive/${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="glibc"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	TOOLCHAIN_MESON="${TOOLCHAIN_DIR}/config/meson-cross-file.txt"

	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	meson setup \
		--buildtype=minsize \
		-Dstrip=true \
		-Dtests=false \
		--default-library=shared \
		--cross-file "${TOOLCHAIN_MESON}" \
		--prefix="${INSTALL_PREFIX}" \
		-Dcpp_args="${BUILD_ARCH_FLAGS} -ffunction-sections -fdata-sections" \
		-Dcpp_link_args="${BUILD_LDFLAGS} -Wl,--gc-sections" \
		"${PACKAGE_SRC_DIR}" \
		output/release
}

make_package() {
	ninja -j"${MAKE_JOBS}" -C output/release
}

install_package() {
	DESTDIR="${STAGING_DIR}" ninja -C output/release install
}