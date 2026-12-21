PACKAGE_NAME="Perl Compatible Regular Expressions"
PACKAGE_VERSION="8.44"
PACKAGE_SRC="https://sourceforge.net/projects/pcre/files/pcre/${PACKAGE_VERSION}/pcre-${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="zlib bzip2"

configure_package() {
	LIBRARY_PATH="${STAGING_DIR}/usr/lib:${STAGING_DIR}/lib:${LIBRARY_PATH}" \
	CC="${BUILD_CC}" \
	CFLAGS="--sysroot=${STAGING_DIR} -I${STAGING_DIR}/${INSTALL_PREFIX}/${BUILD_TARGET}/include ${BUILD_CFLAGS}" \
	LDFLAGS="-L${STAGING_DIR}/usr/lib -L${STAGING_DIR}/lib ${BUILD_LDFLAGS}" \
	CXX="${BUILD_CXX}" \
	CXXFLAGS="--sysroot=${STAGING_DIR} -I${STAGING_DIR}/${INSTALL_PREFIX}/${BUILD_TARGET}/include ${BUILD_CFLAGS}" \
	CPPFLAGS="${BUILD_CFLAGS}" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	./configure \
		--prefix=${INSTALL_PREFIX} \
		--build=${MACHTYPE} \
		--host=${BUILD_TARGET} \
		--enable-utf \
		--enable-pcregrep-libz \
		--enable-pcregrep-libbz2 \
		--with-sysroot=${STAGING_DIR}
}

make_package() {
	LIBRARY_PATH="${STAGING_DIR}/usr/lib:${STAGING_DIR}/lib:${LIBRARY_PATH}" \
	make -j${MAKE_JOBS}
}

install_package() {
	make DESTDIR=${STAGING_DIR} install
}

postinstall_package() {
	for NAME in pcregrep pcretest; do
		rm -vf ${STAGING_DIR}/usr/bin/${NAME}
	done
}