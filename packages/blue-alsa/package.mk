PACKAGE_NAME="Bluetooth Audio ALSA Backend"
PACKAGE_VERSION="5.0.0"
PACKAGE_SRC="https://github.com/Arkq/bluez-alsa/archive/refs/tags/v${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="alsa-lib bluez sbc dbus glib"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"
BUILD_CODECS=""

build_opts_extend() {
	[ -n "$1" ] && PACKAGE_DEPENDS="${PACKAGE_DEPENDS} $1"
	[ -n "$2" ] && BUILD_CODECS="${BUILD_CODECS} --enable-$2"
}

[ -z "${ENABLE_MPG123}" ] && ENABLE_MPG123=1
[ -z "${ENABLE_MP3LAME}" ] && ENABLE_MP3LAME=1
[ -z "${ENABLE_OPUS}" ] && ENABLE_OPUS=1
[ -z "${ENABLE_AAC}" ] && ENABLE_AAC=1
[ -z "${ENABLE_LDAC}" ] && ENABLE_LDAC=1
[ -z "${ENABLE_LDAC_DEC}" ] && ENABLE_LDAC_DEC=0
[ -z "${ENABLE_APTX}" ] && ENABLE_APTX=1
[ -z "${ENABLE_LC3_SWB}" ] && ENABLE_LC3_SWB=1
[ -z "${ENABLE_LC3PLUS}" ] && ENABLE_LC3PLUS=1
[ -z "${ENABLE_MSBC}" ] && ENABLE_MSBC=0
[ -z "${ENABLE_FASTSTREAM}" ] && ENABLE_FASTSTREAM=1
[ -z "${ENABLE_RFCOMM}" ] && ENABLE_RFCOMM=1
[ -z "${ENABLE_HCITOP}" ] && ENABLE_HCITOP=1

[ "${ENABLE_MPG123}" = "1" ] && build_opts_extend "mpg123" "mpg123"
[ "${ENABLE_MP3LAME}" = "1" ] && build_opts_extend "lame" "mp3lame"
[ "${ENABLE_OPUS}" = "1" ] && build_opts_extend "opus" "opus"
[ "${ENABLE_AAC}" = "1" ] && build_opts_extend "fdk-aac" "aac"
[ "${ENABLE_LDAC}" = "1" ] && build_opts_extend "libldac" "ldac"
[ "${ENABLE_LDAC_DEC}" = "1" ] && build_opts_extend "libldacdec" ""
[ "${ENABLE_APTX}" = "1" ] && build_opts_extend "openaptx" "aptx --enable-aptx-hd --with-libopenaptx"
[ "${ENABLE_LC3_SWB}" = "1" ] && build_opts_extend "lc3" "lc3-swb"
[ "${ENABLE_LC3PLUS}" = "1" ] && build_opts_extend "lc3plus" "lc3plus"
[ "${ENABLE_MSBC}" = "1" ] && build_opts_extend "spandsp" "msbc"
[ "${ENABLE_FASTSTREAM}" = "1" ] && build_opts_extend "" "faststream"
[ "${ENABLE_RFCOMM}" = "1" ] && build_opts_extend "readline" "rfcomm"
[ "${ENABLE_HCITOP}" = "1" ] && build_opts_extend "libbsd ncurses" "hcitop"

preconfigure_package() {
	cd "${PACKAGE_SRC_DIR}"
	autoreconf --install

	if [ ! -e "${BUILD_PKG_CONFIG_LIBDIR}/tinfo.pc" ] && [ -e "${BUILD_PKG_CONFIG_LIBDIR}/ncurses.pc" ]; then
		echo_info "creating tinfo.pc file"
		cp "${BUILD_PKG_CONFIG_LIBDIR}/ncurses.pc" "${BUILD_PKG_CONFIG_LIBDIR}/tinfo.pc"
		sed -i "s/ncurses/tinfo/g" "${BUILD_PKG_CONFIG_LIBDIR}/tinfo.pc"
	fi
}

configure_package() {
	local opt_flags="-Os -DNDEBUG -ffunction-sections -fdata-sections ${BUILD_ARCH_FLAGS}"
	local inc_flags="--sysroot=${STAGING_DIR}"
	local link_flags="-L${STAGING_DIR}/lib -L${STAGING_DIR}/${INSTALL_PREFIX}/lib -L${STAGING_DIR}/${INSTALL_PREFIX}/${BUILD_TARGET}/lib ${BUILD_LDFLAGS} -Wl,--gc-sections"

	PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}" \
	PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}" \
	PKG_CONFIG_PATH="${BUILD_PKG_CONFIG_LIBDIR}" \
	"${PACKAGE_SRC_DIR}/configure" \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}" \
		--prefix="${INSTALL_PREFIX}" \
		--sysconfdir=/etc \
		--localstatedir=/var \
		--enable-aplay \
		--enable-a2dpconf \
		${BUILD_CODECS} \
		--enable-ofono \
		--with-sysroot="${STAGING_DIR}" \
		CC="${BUILD_CC}" \
		CXX="${BUILD_CXX}" \
		CFLAGS="${BUILD_CFLAGS} ${opt_flags} ${inc_flags}" \
		CXXFLAGS="--sysroot=${STAGING_DIR} ${BUILD_CFLAGS} ${opt_flags} ${inc_flags}" \
		CPPFLAGS="${BUILD_CFLAGS} ${inc_flags}" \
		LDFLAGS="--sysroot=${STAGING_DIR} ${link_flags}"
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install-strip
}

postinstall_package() {
	mkdir -p "${STAGING_DIR}/etc/dbus-1/system.d" "${STAGING_DIR}/etc/alsa/conf.d"

	rm -f "${STAGING_DIR}/etc/dbus-1/system.d/org.bluealsa.conf" \
	      "${STAGING_DIR}/etc/alsa/conf.d/20-bluealsa.conf"

	cp -v "${STAGING_DIR}/${INSTALL_PREFIX}/share/dbus-1/system.d/org.bluealsa.conf" "${STAGING_DIR}/etc/dbus-1/system.d/"
	cp -v "${STAGING_DIR}/${INSTALL_PREFIX}/share/alsa/alsa.conf.d/20-bluealsa.conf" "${STAGING_DIR}/etc/alsa/conf.d/"
}