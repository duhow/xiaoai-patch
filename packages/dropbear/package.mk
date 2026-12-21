PACKAGE_NAME="Dropbear SSH"
PACKAGE_VERSION="2026.94"
PACKAGE_SRC="https://github.com/mkj/dropbear/archive/refs/tags/DROPBEAR_${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="base"

preconfigure_package() {
	sed -i 's/AC_PREREQ.*/AC_PREREQ([2.69])/' configure.ac
	autoreconf -vif
}

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"

	mkdir -p "${PACKAGE_SRC_DIR}/compat_inc"
	printf "typedef void *__locale_t;\ntypedef __locale_t locale_t;\n" > "${PACKAGE_SRC_DIR}/compat_inc/xlocale.h"

	CC="${BUILD_CC}" \
	CFLAGS="${BUILD_CFLAGS} -I${PACKAGE_SRC_DIR}/compat_inc -ffunction-sections -fdata-sections" \
	LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
	./configure \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}" \
		--target="${BUILD_TARGET}" \
		--prefix="${INSTALL_PREFIX}" \
		--srcdir=src \
		--disable-zlib
}

premake_package() {
	echo_notice "Patching config"
	sed -i 's!src/src!src!g' Makefile
	ln -sfn ../libtommath src/libtommath
	ln -sfn ../libtomcrypt src/libtomcrypt
}

make_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	local cflags="-Os ${BUILD_ARCH_FLAGS} -I${PACKAGE_SRC_DIR}/compat_inc -ffunction-sections -fdata-sections"

	CC="${BUILD_CC}" \
	LTM_CFLAGS="${cflags}" \
	CFLAGS="${cflags}" \
	LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
	make -j"${MAKE_JOBS}" \
		PROGRAMS="dropbear dbclient dropbearkey dropbearconvert scp" \
		MULTI=1
}

install_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_STRIP="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-strip"
	mkdir -p "${STAGING_DIR}/${INSTALL_PREFIX}/sbin"
	cp -v "${PACKAGE_SRC_DIR}/dropbearmulti" "${STAGING_DIR}/${INSTALL_PREFIX}/sbin/dropbear"
	${BUILD_STRIP} "${STAGING_DIR}/${INSTALL_PREFIX}/sbin/dropbear"
}