PACKAGE_NAME="sendspin"
PACKAGE_VERSION="v1.0.1"
PACKAGE_SRC="https://github.com/Sendspin/sendspin-cpp-cli/archive/refs/tags/${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="glibc openssl portaudio alsa-lib"

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"

	PKG_CONFIG_DIR="" \
    PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
    PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
    cmake -B build \
    	-DCMAKE_SYSTEM_NAME=Linux \
    	-DCMAKE_SYSTEM_PROCESSOR=armv7l \
    	-DCMAKE_SYSROOT="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
    	-DCMAKE_C_COMPILER="${BUILD_CC}" \
    	-DCMAKE_CXX_COMPILER="${BUILD_CXX}" \
    	-DCMAKE_C_FLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
    	-DCMAKE_CXX_FLAGS="-Os ${BUILD_ARCH_FLAGS} -ffunction-sections -fdata-sections" \
    	-DCMAKE_EXE_LINKER_FLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
    	-DCMAKE_FIND_ROOT_PATH="${BUILD_PKG_CONFIG_SYSROOT_DIR};${STAGING_DIR}/${INSTALL_PREFIX}" \
    	-DCMAKE_FIND_ROOT_PATH_MODE_PROGRAM=NEVER \
    	-DCMAKE_FIND_ROOT_PATH_MODE_LIBRARY=ONLY \
    	-DCMAKE_FIND_ROOT_PATH_MODE_INCLUDE=ONLY \
    	-DCMAKE_FIND_ROOT_PATH_MODE_PACKAGE=ONLY \
    	-DCMAKE_IGNORE_PATH="/usr/include;/usr/local/include;/usr/lib;/usr/local/lib" \
    	-DCMAKE_INSTALL_PREFIX="${INSTALL_PREFIX}" \
    	-DSENDSPIN_CLI_BUILD_TESTS=OFF
}

make_package() {
	cmake --build build -j"${MAKE_JOBS}"
}

install_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_STRIP="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-strip"

	DESTDIR="${STAGING_DIR}" cmake --install build
	${BUILD_STRIP} --strip-unneeded "${STAGING_DIR}/${INSTALL_PREFIX}/bin/sendspin-cli" 2>/dev/null || true
}