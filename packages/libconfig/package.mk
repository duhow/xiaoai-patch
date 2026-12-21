PACKAGE_NAME="libconfig"
PACKAGE_VERSION="v1.7.3"
PACKAGE_SRC="https://github.com/hyperrealm/libconfig/archive/${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="gcc"

preconfigure_package() {
	autoreconf -fi
}

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"
	export PATH="${TOOLCHAIN_DIR}/bin:${PATH}"

	mkdir -p "${PACKAGE_SRC_DIR}/compat_inc"
	printf "typedef void *__locale_t;\ntypedef __locale_t locale_t;\n" > "${PACKAGE_SRC_DIR}/compat_inc/xlocale.h"

	local cflags="-Os ${BUILD_ARCH_FLAGS} -I${PACKAGE_SRC_DIR}/compat_inc -idirafter ${STAGING_DIR}/${INSTALL_PREFIX}/include -ffunction-sections -fdata-sections"

	CC="${BUILD_CC}" \
	CXX="${BUILD_CXX}" \
	CFLAGS="${cflags}" \
	CXXFLAGS="${cflags}" \
	CPPFLAGS="${cflags}" \
	LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	./configure \
		--prefix="${INSTALL_PREFIX}" \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}" \
		--disable-cxx \
		--disable-doc \
		--disable-examples
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install-strip
}