PACKAGE_NAME="GLib"
PACKAGE_VERSION="2.68.2"
PACKAGE_SRC="https://github.com/GNOME/glib/archive/refs/tags/${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="libffi zlib"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	TOOLCHAIN_MESON="${TOOLCHAIN_DIR}/config/meson-cross-file.txt"

	mkdir -p "${PACKAGE_BUILD_DIR}/compat_inc"
    printf "#include <locale.h>\n" > "${PACKAGE_BUILD_DIR}/compat_inc/xlocale.h"


	local opt_flags="-ffunction-sections -fdata-sections"
	local common_flags="--sysroot=${STAGING_DIR} -I${PACKAGE_BUILD_DIR}/compat_inc -isystem ${STAGING_DIR}/usr/include ${BUILD_ARCH_FLAGS} ${opt_flags}"
	local link_flags="--sysroot=${STAGING_DIR} -L${STAGING_DIR}/lib -L${STAGING_DIR}/usr/lib -Wl,--rpath-link=${STAGING_DIR}/lib -Wl,--rpath-link=${STAGING_DIR}/usr/lib -Wl,--gc-sections -Wl,-rpath,${INSTALL_PREFIX}/${BUILD_TARGET}/lib:${INSTALL_PREFIX}/lib"


	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	meson setup --cross-file "${TOOLCHAIN_MESON}" "${PACKAGE_SRC_DIR}" \
		_build \
		--prefix="${INSTALL_PREFIX}" \
		--buildtype=minsize \
		-Dstrip=true \
		-Dlibmount=disabled \
		-Dinstalled_tests=false \
		-Dtests=false \
		-Dc_args="${common_flags}" \
		-Dcpp_args="${common_flags}" \
		-Dc_link_args="${link_flags}" \
		-Dcpp_link_args="${link_flags}"
}

make_package() {
	ninja -j"${MAKE_JOBS}" -C _build
}

install_package() {
	DESTDIR="${STAGING_DIR}" ninja -C _build install
}

postinstall_package() {
	rm -rvf "${STAGING_DIR}/usr/share/gdb"
	rm -rvf "${STAGING_DIR}/usr/share/glib-2.0/codegen"

	for FILE in gio gio-querymodules gobject-query gresource gsettings gtester gtester-report gapplication ; do
		rm -vf "${STAGING_DIR}/usr/bin/${FILE}"
	done
}