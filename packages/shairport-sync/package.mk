PACKAGE_NAME="shairport-sync"
PACKAGE_VERSION="5.6.3"
PACKAGE_SRC="https://github.com/mikebrady/shairport-sync/archive/${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="glibc openssl avahi alsa-lib popt libconfig soxr ffmpeg"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

[ -z "${ENABLE_AIRPLAY_2}" ] && ENABLE_AIRPLAY_2="1"

if [ "${ENABLE_AIRPLAY_2}" = "1" ]; then
	PACKAGE_DEPENDS="${PACKAGE_DEPENDS} nqptp libplist libsodium libgcrypt uuid"
fi

preconfigure_package() {
	cd "${PACKAGE_SRC_DIR}"
	autoreconf -fi
}

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"
	export PATH="${TOOLCHAIN_DIR}/bin:${PATH}"

	local extra_flags=""
	if [ "${ENABLE_AIRPLAY_2}" = "1" ]; then
		extra_flags="--with-airplay-2"
	fi

	# Локальная заглушка xlocale.h вместо модификации файлов тулчейна
	mkdir -p "${PACKAGE_BUILD_DIR}/compat_inc"
	ln -sf "${STAGING_DIR}/usr/include/locale.h" "${PACKAGE_BUILD_DIR}/compat_inc/xlocale.h"

	local opt_flags="-Os -DNDEBUG -ffunction-sections -fdata-sections ${BUILD_ARCH_FLAGS}"
	local inc_flags="-I${PACKAGE_BUILD_DIR}/compat_inc -I${STAGING_DIR}/${INSTALL_PREFIX}/include/uuid -idirafter ${STAGING_DIR}/${INSTALL_PREFIX}/${BUILD_TARGET}/include -idirafter ${STAGING_DIR}/${INSTALL_PREFIX}/include"
	local link_flags="-L${STAGING_DIR}/lib -L${STAGING_DIR}/${INSTALL_PREFIX}/lib -L${STAGING_DIR}/${INSTALL_PREFIX}/${BUILD_TARGET}/lib -Wl,--rpath-link=${STAGING_DIR}/lib -Wl,--rpath-link=${STAGING_DIR}/${INSTALL_PREFIX}/lib ${BUILD_LDFLAGS} -Wl,--gc-sections"

	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	LIBS="-ldbus-1 -luuid" \
	"${PACKAGE_SRC_DIR}/configure" \
		--prefix="${INSTALL_PREFIX}" \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}" \
		--sysconfdir=/etc \
		--with-alsa \
		--with-avahi \
		--with-external-mdns \
		--with-ssl=openssl \
		--with-soxr \
		--with-piddir=/var \
		--with-metadata \
		--with-dbus-interface \
		--with-mpris-interface \
		${extra_flags} \
		CC="${BUILD_CC}" \
		CXX="${BUILD_CXX}" \
		CFLAGS="${BUILD_CFLAGS} ${opt_flags} ${inc_flags}" \
		CXXFLAGS="${BUILD_CFLAGS} ${opt_flags} ${inc_flags}" \
		CPPFLAGS="${BUILD_CFLAGS} ${inc_flags}" \
		LDFLAGS="${link_flags}"
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install-strip
}

postinstall_package() {
	mkdir -p "${STAGING_DIR}/etc/init.d" "${STAGING_DIR}/etc/rc.d"

	cp -vf "${PACKAGE_DIR}/config/shairport-sync.conf" "${STAGING_DIR}/etc/shairport-sync.conf"
	cp -vf "${PACKAGE_DIR}/config/shairport.init" "${STAGING_DIR}/etc/init.d/shairport-sync"
	chmod 755 "${STAGING_DIR}/etc/init.d/shairport-sync"
	ln -svf ../init.d/shairport-sync "${STAGING_DIR}/etc/rc.d/S98shairport-sync"
}