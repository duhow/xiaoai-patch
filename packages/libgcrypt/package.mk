PACKAGE_NAME="Libgcrypt"
PACKAGE_VERSION="1.10.1"
PACKAGE_DEPENDS="libgpg-error"
PACKAGE_SRC="https://www.gnupg.org/ftp/gcrypt/libgcrypt/libgcrypt-${PACKAGE_VERSION}.tar.bz2"


configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"
	export PATH="${TOOLCHAIN_DIR}/bin:${PATH}"

	local extra_flags=""
	if [ "${BUILD_MODEL}" = "LX01" ] || [ "${BUILD_MODEL}" = "S12" ]; then
		extra_flags="--enable-random=linux"
	fi
	if [ "${BUILD_ARCH}" = "armv7" ]; then
		extra_flags="${extra_flags} --enable-neon-support"
	fi

	CC="${BUILD_CC}" \
	CXX="${BUILD_CXX}" \
	CFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
	CXXFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
	CPPFLAGS="${BUILD_CFLAGS}" \
	LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	./configure \
		--prefix="${INSTALL_PREFIX}" \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}" \
		--with-libgpg-error-prefix="${STAGING_DIR}/${INSTALL_PREFIX}" \
		--disable-doc \
		${extra_flags}
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install-strip
}

postinstall_package() {
	for FILE in dumpsexp mpicalc hmac256 ; do
		rm -vf "${STAGING_DIR}/usr/bin/${FILE}"
	done
}