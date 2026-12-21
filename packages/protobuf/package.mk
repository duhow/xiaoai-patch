PACKAGE_NAME="protobuf"
PACKAGE_VERSION="3.17.3"
PACKAGE_SRC="https://github.com/protocolbuffers/protobuf/archive/v${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="zlib gcc"

preconfigure_package() {
	./autogen.sh
}

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"
	export PATH="${TOOLCHAIN_DIR}/bin:${PATH}"

	mkdir -p "${PACKAGE_SRC_DIR}/compat_inc"
	printf "typedef void *__locale_t;\ntypedef __locale_t locale_t;\n" > "${PACKAGE_SRC_DIR}/compat_inc/xlocale.h"

	local inc_flags="-I${PACKAGE_SRC_DIR}/compat_inc -idirafter ${STAGING_DIR}/${INSTALL_PREFIX}/${BUILD_TARGET}/include -idirafter ${STAGING_DIR}/${INSTALL_PREFIX}/include -Os ${BUILD_ARCH_FLAGS} -ffunction-sections -fdata-sections"

	CC="${BUILD_CC}" \
	CXX="${BUILD_CXX}" \
	CFLAGS="${inc_flags}" \
	CXXFLAGS="${inc_flags}" \
	CPPFLAGS="${inc_flags}" \
	LDFLAGS="${BUILD_LDFLAGS} -lm -Wl,--gc-sections" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	./configure \
		--prefix="${INSTALL_PREFIX}" \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}"
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install-strip
}