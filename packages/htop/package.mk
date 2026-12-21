PACKAGE_NAME="htop"
PACKAGE_VERSION="3.3.0"
PACKAGE_SRC="https://github.com/htop-dev/htop/archive/${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="glibc ncurses"

configure_package() {
	./autogen.sh
	local sysroot_flags="--sysroot=${STAGING_DIR} -isystem ${STAGING_DIR}/usr/include"
	local link_flags="--sysroot=${STAGING_DIR} -L${STAGING_DIR}/lib -L${STAGING_DIR}/usr/lib -Wl,--rpath-link=${STAGING_DIR}/lib -Wl,--rpath-link=${STAGING_DIR}/usr/lib"

	ac_cv_file__proc_stat=yes \
	ac_cv_file__proc_meminfo=yes \
	ac_cv_file__proc_uptime=yes \
	ac_cv_func_clock_gettime=yes \
	ac_cv_search_clock_gettime="none required" \
	CC="${BUILD_CC}" \
	CPPFLAGS="${sysroot_flags}" \
	CFLAGS="${sysroot_flags} ${BUILD_ARCH_FLAGS} -O2 -fno-tree-vectorize -fno-strict-aliasing" \
	LDFLAGS="${link_flags} ${BUILD_ARCH_FLAGS}" \
	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
		./configure \
			--prefix="${INSTALL_PREFIX}" \
			--build="${MACHTYPE}" \
			--host="${BUILD_TARGET}" \
			--disable-unicode \
			--disable-sensors \
			--disable-capabilities
}

make_package() {
	CC=${BUILD_CC} make -j${MAKE_JOBS}
}

install_package() {
	CC=${BUILD_CC} make DESTDIR=${STAGING_DIR} install
}