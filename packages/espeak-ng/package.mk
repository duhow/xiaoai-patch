PACKAGE_NAME="espeak-ng"
PACKAGE_VERSION="1.52.0"
PACKAGE_SRC="https://github.com/espeak-ng/espeak-ng/archive/refs/tags/${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="base glibc"
LANGUAGES_TO_INSTALL="es en ca"

preconfigure_package() {
	./autogen.sh
}

configure_package() {
	CC=gcc CXX=g++ CFLAGS="-Os" \
		./configure --with-speechplayer=no --with-sonic=no
}

premake_package() {
	# build voice data local
	make -j${MAKE_JOBS} src/espeak-ng src/speak-ng
	make
}

make_package() {
	make clean || true
	CC="${BUILD_CC}" CXX="${BUILD_CXX}" \
	CFLAGS="${BUILD_CFLAGS}" CXXFLAGS="${BUILD_CFLAGS}" \
	LDFLAGS="${BUILD_LDFLAGS}" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
		./configure --prefix=${INSTALL_PREFIX} --build=${MACHTYPE} --host=${BUILD_TARGET} \
		--with-speechplayer=no --with-sonic=no

	make -j${MAKE_JOBS} src/espeak-ng src/speak-ng
}

preinstall_package() {
	echo_info "Deleting unused languages"
	cd ${PACKAGE_SRC_DIR}/espeak-ng-data
	mkdir -p keep
	for LANG in ${LANGUAGES_TO_INSTALL}; do
		mv ${LANG}_dict keep
	done
	rm -f *_dict
	mv keep/* .
	cd ${PACKAGE_SRC_DIR}
}

install_package() {
	mkdir -p ${STAGING_DIR}/${INSTALL_PREFIX}/share ${STAGING_DIR}/${INSTALL_PREFIX}/bin
	cp -ra ${PACKAGE_SRC_DIR}/espeak-ng-data ${STAGING_DIR}/${INSTALL_PREFIX}/share/espeak-ng-data
	cp ${PACKAGE_SRC_DIR}/src/speak-ng ${STAGING_DIR}/${INSTALL_PREFIX}/bin
	[ -e ${STAGING_DIR}/${INSTALL_PREFIX}/bin/espeak ] || ln -s speak-ng ${STAGING_DIR}/${INSTALL_PREFIX}/bin/espeak
}