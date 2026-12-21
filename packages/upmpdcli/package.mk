PACKAGE_NAME="upmpdcli"
PACKAGE_VERSION="1.10.1"
PACKAGE_SRC="https://www.lesbonscomptes.com/upmpdcli/downloads/upmpdcli-${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="libmpdclient libmicrohttpd jsoncpp libnpupnp libupnpp"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

configure_package() {
	local opt_flags="-ffunction-sections -fdata-sections"
	local common_flags="--sysroot=${STAGING_DIR} -I${STAGING_DIR}/${INSTALL_PREFIX}/include/libupnpp ${BUILD_ARCH_FLAGS} ${opt_flags}"
	local link_flags="--sysroot=${STAGING_DIR} -L${STAGING_DIR}/lib -L${STAGING_DIR}/${INSTALL_PREFIX}/lib -Wl,--rpath-link=${STAGING_DIR}/lib -Wl,--rpath-link=${STAGING_DIR}/${INSTALL_PREFIX}/lib -Wl,--gc-sections -Wl,-rpath,${INSTALL_PREFIX}/${BUILD_TARGET}/lib:${INSTALL_PREFIX}/lib"

	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	meson setup "${PACKAGE_SRC_DIR}" . \
		--cross-file "${TOOLCHAIN_MESON}" \
		--prefix="${INSTALL_PREFIX}" \
		--sysconfdir=/etc \
		--libdir="${INSTALL_PREFIX}/lib" \
		--buildtype=minsize \
		-Dstrip=true \
		-Dc_args="${common_flags}" \
		-Dcpp_args="${common_flags}" \
		-Dc_link_args="${link_flags}" \
		-Dcpp_link_args="${link_flags}"
}

make_package() {
	ninja -j"${MAKE_JOBS}"
}

install_package() {
	DESTDIR="${STAGING_DIR}" ninja install
}

postinstall_package() {
	mkdir -p "${STAGING_DIR}/etc/init.d" "${STAGING_DIR}/etc/rc.d" "${STAGING_DIR}/${INSTALL_PREFIX}/share/upmpdcli"
	rm -rf "${STAGING_DIR}/${INSTALL_PREFIX}/share/upmpdcli/web"
	rm -rf "${STAGING_DIR}/${INSTALL_PREFIX}/share/upmpdcli/cdplugins/"*

	cp -vf "${PACKAGE_DIR}/config/icon.png" "${STAGING_DIR}/${INSTALL_PREFIX}/share/upmpdcli/"
	cp -vf "${PACKAGE_DIR}/config/upmpdcli.conf" "${STAGING_DIR}/etc/"
	cp -vf "${PACKAGE_DIR}/config/upmpdcli.init" "${STAGING_DIR}/etc/init.d/upmpdcli"
	chmod 755 "${STAGING_DIR}/etc/init.d/upmpdcli"
	ln -sf ../init.d/upmpdcli "${STAGING_DIR}/etc/rc.d/S98upmpdcli"
}