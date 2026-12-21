PACKAGE_NAME="GCC"
PACKAGE_VERSION="13.3.0"
PACKAGE_SRC="https://ftp.gnu.org/gnu/gcc/gcc-${PACKAGE_VERSION}/gcc-${PACKAGE_VERSION}.tar.xz"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

configure_package() {
	mkdir -p "${PACKAGE_BUILD_DIR}"
	cd "${PACKAGE_BUILD_DIR}"

	CC="gcc" \
	CXX="g++" \
	CFLAGS="-O2" \
	CXXFLAGS="-O2" \
	"${PACKAGE_SRC_DIR}/configure" \
		--prefix="${INSTALL_PREFIX}" \
		--build="${MACHTYPE}" \
		--host="${MACHTYPE}" \
		--target="${BUILD_TARGET}" \
		--with-build-sysroot="${STAGING_DIR}" \
		--with-native-system-header-dir=/usr/include \
		--with-gmp=/usr \
		--with-mpfr=/usr \
		--with-mpc=/usr \
		--enable-languages=c,c++ \
		--enable-shared \
		--disable-static \
		--disable-multilib \
		--disable-nls \
		--disable-libstdcxx-pch \
		--disable-bootstrap \
		--with-gxx-include-dir="${INSTALL_PREFIX}/include/c++/${PACKAGE_VERSION}"
}

make_package() {
	cd "${PACKAGE_BUILD_DIR}"

	make -j"${MAKE_JOBS}" all-target-libgcc \
		CFLAGS_FOR_TARGET="-Os -fcommon ${BUILD_ARCH_FLAGS} --sysroot=${STAGING_DIR} -isystem ${STAGING_DIR}/usr/include" \
		CXXFLAGS_FOR_TARGET="-Os ${BUILD_ARCH_FLAGS} --sysroot=${STAGING_DIR} -isystem ${STAGING_DIR}/usr/include" || return 1

	make -j"${MAKE_JOBS}" all-target-libstdc++-v3 \
		CFLAGS_FOR_TARGET="-Os -fcommon ${BUILD_ARCH_FLAGS} --sysroot=${STAGING_DIR} -isystem ${STAGING_DIR}/usr/include" \
		CXXFLAGS_FOR_TARGET="-Os ${BUILD_ARCH_FLAGS} --sysroot=${STAGING_DIR} -isystem ${STAGING_DIR}/usr/include" || return 1

	local ATOMIC_FLAGS=$(echo "${BUILD_ARCH_FLAGS}" | sed 's/-mcpu=[^ ]*//g')
	make -j"${MAKE_JOBS}" all-target-libatomic \
		CFLAGS_FOR_TARGET="-Os -fcommon ${ATOMIC_FLAGS} --sysroot=${STAGING_DIR} -isystem ${STAGING_DIR}/usr/include" \
		CXXFLAGS_FOR_TARGET="-Os ${ATOMIC_FLAGS} --sysroot=${STAGING_DIR} -isystem ${STAGING_DIR}/usr/include" || return 1
}

install_package() {
	cd "${PACKAGE_BUILD_DIR}"

	make DESTDIR="${STAGING_DIR}" install-target-libgcc || return 1
	make DESTDIR="${STAGING_DIR}" install-target-libstdc++-v3 || return 1
	make DESTDIR="${STAGING_DIR}" install-target-libatomic || return 1

	mkdir -p "${STAGING_DIR}/lib" "${STAGING_DIR}/${INSTALL_PREFIX}/lib"

	# libgcc_s.so.1 — копируем явно из gcc-build
	cp -af "${PACKAGE_BUILD_DIR}/gcc/libgcc_s.so.1" "${STAGING_DIR}/lib/libgcc_s.so.1"
	ln -sf libgcc_s.so.1 "${STAGING_DIR}/lib/libgcc_s.so"

	# libstdc++ — явно копируем из gcc-build в staging/usr/lib (install кладёт её в usr/arm-none-linux-gnueabihf/lib)
	LIBSTDCXX_SRC="${PACKAGE_BUILD_DIR}/arm-none-linux-gnueabihf/libstdc++-v3/src/.libs"
	if [ -f "${LIBSTDCXX_SRC}/libstdc++.so.6.0.32" ]; then
		cp -af "${LIBSTDCXX_SRC}/libstdc++.so"* "${STAGING_DIR}/${INSTALL_PREFIX}/lib/"
	fi

	# libatomic — GCC кладёт её в usr/arm-none-linux-gnueabihf/lib, копируем в usr/lib
	LIBATOMIC_SRC="${STAGING_DIR}/usr/${BUILD_TARGET}/lib"
	if [ -f "${LIBATOMIC_SRC}/libatomic.so.1" ]; then
		cp -af "${LIBATOMIC_SRC}/libatomic.so"* "${STAGING_DIR}/${INSTALL_PREFIX}/lib/"
	fi

	# Копируем нашу libstdc++ и libgcc_s в тулчейн, чтобы линкер брал их
	TOOLCHAIN_LIB="${BUILD_DIR}/toolchain/${BUILD_TARGET}/lib"
	if [ -d "${TOOLCHAIN_LIB}" ]; then
		cp -af "${STAGING_DIR}/${INSTALL_PREFIX}/lib/libstdc++.so"* "${TOOLCHAIN_LIB}/"
		cp -af "${STAGING_DIR}/lib/libgcc_s.so"* "${TOOLCHAIN_LIB}/"
	fi

	[ -s "${STAGING_DIR}/lib/libgcc_s.so.1" ] || return 1
	[ -f "${STAGING_DIR}/${INSTALL_PREFIX}/lib/libatomic.so.1" ] || return 1
	[ -f "${STAGING_DIR}/${INSTALL_PREFIX}/lib/libstdc++.so.6" ] || return 1
}
