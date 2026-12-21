PACKAGE_NAME="MPD"
PACKAGE_VERSION="0.24.20"
PACKAGE_DEPENDS="curl alsa-lib flac opus libvorbis libogg faad2 libsndfile lame libid3tag soxr libao libshout chromaprint boost avahi libnfs yajl pcre sqlite3 sndio libupnp ffmpeg zziplib bzip2 libmpdclient"
PACKAGE_SRC="https://github.com/MusicPlayerDaemon/MPD/archive/refs/tags/v${PACKAGE_VERSION}.tar.gz"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

PACKAGE_USE_SEPARATE_BUILD_DIR="true"

preconfigure_package() {
	# GCC 9.4.0 в контейнере не поддерживает C++20 constinit
	sed -i 's/\bconstinit\b/constexpr/g' "${PACKAGE_SRC_DIR}/src/tag/Names.cxx"

	# MPD 0.23+ использует только header-only библиотеки Boost
	sed -i "s|dependency('boost'.*)|declare_dependency(include_directories: include_directories('${STAGING_DIR}/usr/include'))|g" \
		"${PACKAGE_SRC_DIR}/meson.build"

	# Фикс пути к заголовкам yajl
	sed -i 's|<yajl_parse.h>|<yajl/yajl_parse.h>|g; s|<yajl_gen.h>|<yajl/yajl_gen.h>|g; s|<yajl_tree.h>|<yajl/yajl_tree.h>|g' \
		"${PACKAGE_SRC_DIR}/src/lib/yajl/"*.hxx "${PACKAGE_SRC_DIR}/src/lib/yajl/"*.cxx

	# На старых ядрах LX01 отсутствует SO_REUSEPORT
	if [ "${BUILD_MODEL}" = "LX01" ]; then
		sed -i "s/SO_REUSEPORT/SO_REUSEADDR/g" "${PACKAGE_SRC_DIR}/src/net/SocketDescriptor.cxx"
	fi
}

configure_package() {
	mkdir -p "${PACKAGE_BUILD_DIR}/compat_inc"
	ln -sf "${STAGING_DIR}/usr/include/locale.h" "${PACKAGE_BUILD_DIR}/compat_inc/xlocale.h"

	printf "[binaries]\nc = '/usr/bin/gcc'\ncpp = '/usr/bin/g++'\nar = '/usr/bin/ar'\nstrip = '/usr/bin/strip'\n" > "${PACKAGE_BUILD_DIR}/native-file.ini"

	local opt_flags="-ffunction-sections -fdata-sections"
	local common_flags="--sysroot=${STAGING_DIR} -I${PACKAGE_BUILD_DIR}/compat_inc -isystem ${STAGING_DIR}/usr/include ${BUILD_ARCH_FLAGS} ${opt_flags}"
	local link_flags="--sysroot=${STAGING_DIR} -L${STAGING_DIR}/lib -L${STAGING_DIR}/usr/lib -Wl,--rpath-link=${STAGING_DIR}/lib -Wl,--rpath-link=${STAGING_DIR}/usr/lib -Wl,--gc-sections -Wl,-rpath,${INSTALL_PREFIX}/${BUILD_TARGET}/lib:${INSTALL_PREFIX}/lib"

	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	meson setup "${PACKAGE_SRC_DIR}" . \
		--cross-file "${TOOLCHAIN_MESON}" \
		--native-file "${PACKAGE_BUILD_DIR}/native-file.ini" \
		--prefix="${INSTALL_PREFIX}" \
		--libdir="${INSTALL_PREFIX}/lib" \
		--buildtype=minsize \
		-Dstrip=true \
		-Ddocumentation=disabled \
		-Dtest=false \
		-Dffmpeg=disabled \
		-Dhost:c_args="${common_flags}" \
		-Dhost:cpp_args="${common_flags}" \
		-Dhost:c_link_args="${link_flags}" \
		-Dhost:cpp_link_args="${link_flags}"
}



make_package() {
	ninja -j"${MAKE_JOBS}"
}

install_package() {
	DESTDIR="${STAGING_DIR}" ninja install
}

postinstall_package() {
	mkdir -p "${STAGING_DIR}/etc/init.d" \
	         "${STAGING_DIR}/etc/rc.d" \
	         "${STAGING_DIR}/etc/avahi/services"

	cp "${PACKAGE_DIR}/config/mpd.conf" "${STAGING_DIR}/etc/"

	cp "${PACKAGE_DIR}/config/mpd.init" "${STAGING_DIR}/etc/init.d/mpd"
	chmod +x "${STAGING_DIR}/etc/init.d/mpd"
	ln -sf /etc/init.d/mpd "${STAGING_DIR}/etc/rc.d/S93mpd"

	cp "${PACKAGE_DIR}/config/mpd.service" "${STAGING_DIR}/etc/avahi/services/"
}