PACKAGE_NAME="python3"
PACKAGE_VERSION="3.9.18"
PACKAGE_SRC="https://www.python.org/ftp/python/${PACKAGE_VERSION}/Python-${PACKAGE_VERSION}.tar.xz"
PACKAGE_DEPENDS="glibc ncurses expat"

preconfigure_package() {
	mkdir -p build-host
	cp -a * build-host/
	cd build-host
	./configure
	make -j"${MAKE_JOBS}" python Parser/pgen
	ln -sf python python3.9
	cd ..

	# Запрещаем setup.py тащить системные заголовки из встроенного sysroot тулчейна (GLIBC 2.38+)
	sed -i 's/self\.add_cross_compiling_paths()/pass/g' setup.py
}

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"
	BUILD_AR="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-ar"
	BUILD_RANLIB="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-ranlib"
	export PATH="${PACKAGE_SRC_DIR}/build-host:${TOOLCHAIN_DIR}/bin:${PATH}"

	local sysroot_flags="--sysroot=${STAGING_DIR} -I${STAGING_DIR}/usr/include"
	local common_flags="${sysroot_flags} ${BUILD_ARCH_FLAGS} -Os -ffunction-sections -fdata-sections"
	local link_flags="--sysroot=${STAGING_DIR} -L${STAGING_DIR}/lib -L${STAGING_DIR}/usr/lib -Wl,--rpath-link=${STAGING_DIR}/lib -Wl,--rpath-link=${STAGING_DIR}/usr/lib ${BUILD_ARCH_FLAGS} -Wl,--gc-sections"

	CC="${BUILD_CC}" \
	CXX="${BUILD_CXX}" \
	AR="${BUILD_AR}" \
	RANLIB="${BUILD_RANLIB}" \
	READELF="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-readelf" \
	CFLAGS="${common_flags}" \
	CXXFLAGS="${common_flags}" \
	CPPFLAGS="${sysroot_flags}" \
	LDFLAGS="${link_flags}" \
	LDSHARED="${BUILD_CC} -shared ${link_flags}" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	./configure \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}" \
		--target="${BUILD_TARGET}" \
		--prefix="${INSTALL_PREFIX}" \
		ac_cv_file__dev_ptmx=no \
		ac_cv_file__dev_ptc=no \
		ac_cv_have_long_long_format=yes \
		--enable-shared \
		--disable-ipv6 \
		--without-doc-strings \
		--without-ensurepip \
		--with-system-expat \
		--with-system-ffi \
		--with-openssl="${STAGING_DIR}/${INSTALL_PREFIX}"
}

make_package() {
	make -j"${MAKE_JOBS}" \
		HOSTPYTHON="${PACKAGE_SRC_DIR}/build-host/python" \
		HOSTPGEN="${PACKAGE_SRC_DIR}/build-host/Parser/pgen" \
		CROSS_COMPILE_TARGET=yes \
		LINKFORSHARED=" "
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install
}

postinstall_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_STRIP="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-strip"
	STAGING_PYTHON=$(find "${STAGING_DIR}/usr/lib" -maxdepth 1 -type d -name 'python3.*' -print -quit)
	echo_notice "Python dir: ${STAGING_PYTHON}"

	# Стрипаем сам python3, libpython3.9.so и все модули в lib-dynload
	${BUILD_STRIP} "${STAGING_DIR}/${INSTALL_PREFIX}/bin/python3.9" 2>/dev/null || true
	${BUILD_STRIP} --strip-unneeded "${STAGING_DIR}/${INSTALL_PREFIX}/lib/"libpython*.so* 2>/dev/null || true
	find "${STAGING_PYTHON}" -type f -name "*.so*" -exec "${BUILD_STRIP}" --strip-unneeded {} + 2>/dev/null || true

	# Вырезаем весь тестовый, отладочный и десктопный мусор
	for NAME in pydoc_data ensurepip 'asyncio/windows_*.py' _osx_support.py test unittest tkinter idlelib turtledemo lib2to3 distutils/command/*.exe __pycache__ ; do
		rm -rf "${STAGING_PYTHON}/${NAME}"
	done

	find "${STAGING_PYTHON}" -type d -name '__pycache__' -exec rm -rf {} +

	for NAME in test idle_test tests ; do
		find "${STAGING_PYTHON}" -mindepth 2 -type d -name "${NAME}" -exec rm -rf {} +
	done

	return 0
}