PACKAGE_NAME="json-c"
PACKAGE_VERSION="0.17-20230812"
PACKAGE_SRC="https://github.com/json-c/json-c/archive/json-c-${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="gcc"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	TOOLCHAIN_CMAKE="${TOOLCHAIN_DIR}/config/cmake-toolchain.txt"

	local cflags="-Os -DNDEBUG ${BUILD_ARCH_FLAGS} -ffunction-sections -fdata-sections"

	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	cmake \
		-DCMAKE_BUILD_TYPE=MinSizeRel \
		-DCMAKE_INSTALL_PREFIX="${INSTALL_PREFIX}" \
		-DCMAKE_TOOLCHAIN_FILE="${TOOLCHAIN_CMAKE}" \
		-DCMAKE_C_FLAGS="${cflags}" \
		-DCMAKE_EXE_LINKER_FLAGS="-Wl,--gc-sections -s" \
		-DCMAKE_SHARED_LINKER_FLAGS="-Wl,--gc-sections -s" \
		-DHAVE_XLOCALE_H=0 \
		-DBUILD_SHARED_LIBS=ON \
		-DBUILD_STATIC_LIBS=OFF \
		-DBUILD_TESTING=OFF \
		-DDISABLE_EXTRA_LIBS=ON \
		"${PACKAGE_SRC_DIR}"
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install/strip
}