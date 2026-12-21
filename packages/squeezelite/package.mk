PACKAGE_NAME="squeezelite"
PACKAGE_VERSION="master"
PACKAGE_SRC="https://github.com/ralph-irving/squeezelite/archive/refs/heads/master.tar.gz"
PACKAGE_DEPENDS="alsa-lib openssl alac soxr faad2 opus opusfile mpg123 ffmpeg"

make_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"
	export PATH="${TOOLCHAIN_DIR}/bin:${PATH}"

	make -j"${MAKE_JOBS}" \
		CC="${BUILD_CC}" \
		CXX="${BUILD_CXX}" \
		CFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
		CXXFLAGS="${BUILD_CFLAGS} -ffunction-sections -fdata-sections" \
		LDFLAGS="${BUILD_LDFLAGS} -Wl,--gc-sections" \
		OPTS="-DFFMPEG -DNO_MAD -DALAC -DOPUS -DRESAMPLE -DDSD -DUSE_SSL -I${STAGING_DIR}${INSTALL_PREFIX}/include/opus -I${STAGING_DIR}${INSTALL_PREFIX}/include/alac"
}

preinstall_package() {
	BUILD_STRIP="${BUILD_DIR}/toolchain/bin/${BUILD_TARGET}-strip"
	${BUILD_STRIP} "./${PACKAGE_NAME}"
}

install_package() {
	mkdir -p "${STAGING_DIR}/usr/bin" "${STAGING_DIR}/etc/init.d" "${STAGING_DIR}/etc/rc.d"
	install -v squeezelite "${STAGING_DIR}/usr/bin/"
	cp -vf "${PACKAGE_DIR}/config/${PACKAGE_NAME}.conf" "${STAGING_DIR}/etc/${PACKAGE_NAME}"

	install -v "${PACKAGE_DIR}/config/${PACKAGE_NAME}.init" "${STAGING_DIR}/etc/init.d/${PACKAGE_NAME}"
	chmod 755 "${STAGING_DIR}/etc/init.d/${PACKAGE_NAME}"
	# Раскомментируй строку ниже, только если используешь Logitech Media Server (LMS)
	# ln -svf ../init.d/${PACKAGE_NAME} "${STAGING_DIR}/etc/rc.d/S99${PACKAGE_NAME}"
}