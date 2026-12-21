PACKAGE_NAME="getevent"
PACKAGE_VERSION="master"
PACKAGE_SRC="https://github.com/WangZhaosong/getevent/archive/refs/heads/master.tar.gz"
PACKAGE_DEPENDS=""

preconfigure_package() {
	cp -vf "${PACKAGE_DIR}/input.h-labels.h" "${PACKAGE_SRC_DIR}"
}

make_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	${BUILD_CC} ${BUILD_CFLAGS} -s -o "${PACKAGE_NAME}" getevent.c
}

install_package() {
	mkdir -p "${STAGING_DIR}/${INSTALL_PREFIX}/bin"
	install -v "${PACKAGE_NAME}" "${STAGING_DIR}/${INSTALL_PREFIX}/bin/"
}