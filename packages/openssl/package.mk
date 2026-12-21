PACKAGE_NAME="OpenSSL"
PACKAGE_VERSION="1_1_1w"
PACKAGE_SRC="https://github.com/openssl/openssl/archive/refs/tags/OpenSSL_${PACKAGE_VERSION}.tar.gz"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

configure_package() {
	local ssl_target="linux-armv4"
	if [ "${BUILD_ARCH}" = "aarch64" ]; then
		ssl_target="linux-aarch64"
	fi

	# Убираем -O* из BUILD_CFLAGS при передаче в Configure, т.к. OpenSSL сам добавляет оптимальные флаги к CFLAGS
	CFLAGS="${BUILD_CFLAGS}" \
	LDFLAGS="${BUILD_LDFLAGS}" \
	CXXFLAGS="${BUILD_CFLAGS}" \
	CPPFLAGS="${BUILD_CFLAGS}" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	"${PACKAGE_SRC_DIR}/Configure" "${ssl_target}" \
		--prefix="${INSTALL_PREFIX}" \
		--openssldir="/etc/ssl" \
		--cross-compile-prefix="${BUILD_TARGET}-" \
		shared \
		no-ssl3 \
		no-comp \
		no-idea \
		no-mdc2 \
		no-rc5 \
		no-tests \
		-DOPENSSL_SMALL_FOOTPRINT
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install_sw install_ssldirs
	${BUILD_STRIP} --strip-unneeded "${STAGING_DIR}/${INSTALL_PREFIX}/lib/"libcrypto.so.* "${STAGING_DIR}/${INSTALL_PREFIX}/lib/"libssl.so.*
	${BUILD_STRIP} "${STAGING_DIR}/${INSTALL_PREFIX}/bin/openssl"
}

postinstall_package() {
	for FILE in c_rehash ; do
		rm -vf "${STAGING_DIR}/${INSTALL_PREFIX}/bin/${FILE}"
	done
}