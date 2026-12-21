PACKAGE_NAME="Boost C++ libraries"
PACKAGE_VERSION="1.84.0"
#PACKAGE_SRC="https://boostorg.jfrog.io/artifactory/main/release/${PACKAGE_VERSION}/source/boost_${PACKAGE_VERSION//./_}.tar.gz"
PACKAGE_SRC="https://sourceforge.net/projects/boost/files/boost/${PACKAGE_VERSION}/boost_${PACKAGE_VERSION//./_}.tar.gz/download"

configure_package() {
	B2_CXX="g++" ./bootstrap.sh --with-toolset=gcc
	echo "using gcc : arm : ${BUILD_CXX} : <compileflags>\"--sysroot=${STAGING_DIR} -I${STAGING_DIR}/${INSTALL_PREFIX}/${BUILD_TARGET}/include ${BUILD_CFLAGS}\" <linkflags>\"--sysroot=${STAGING_DIR} ${BUILD_LDFLAGS}\" ;" > ./tools/build/src/user-config.jam
}

install_package() {
	./b2 install toolset=gcc-arm \
		architecture=arm \
		abi=aapcs \
		address-model=32 \
		binary-format=elf \
		target-os=linux \
		--without-python \
		--without-context \
		--without-coroutine \
		--without-fiber \
		--without-cobalt \
		--without-stacktrace \
		--variant=release \
		--prefix=${STAGING_DIR}/${INSTALL_PREFIX} \
		-j${MAKE_JOBS}
}

postinstall_package() {
	rm -rvf ${STAGING_DIR}/${INSTALL_PREFIX}/lib/libboost_*
}