PACKAGE_NAME="GNU Toolchain for the A-profile Architecture"
PACKAGE_VERSION="13.3.rel1"
BUILD_TARGET="arm-none-linux-gnueabihf"

if [ "${BUILD_ARCH}" = "aarch64" ] || [ "${MODEL}" = "S12" ]; then
	BUILD_TARGET="aarch64-none-linux-gnu"
fi

PACKAGE_SRC="https://repo.huaweicloud.com/harmonyos/compiler/arm-linux-gnueabihf-gcc/arm-gnu-toolchain-${PACKAGE_VERSION}-x86_64-arm/arm-gnu-toolchain-${PACKAGE_VERSION}-${HOST_ARCH}-${BUILD_TARGET}.tar.xz"

on_exit_build() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_ARCH_FLAGS=""
	local dyn_linker=""

	case ${BUILD_ARCH} in
	"armv7")
		LIBPATH="lib"
		dyn_linker="/lib/ld-linux-armhf.so.3"

		case "${BUILD_MODEL}" in
			"LX06"|"L06A"|"L09A")
				BUILD_ARCH_FLAGS="-mcpu=cortex-a53 -mfpu=neon-fp-armv8 -mfloat-abi=hard -ftree-vectorize"
				;;
			"LX01"|"LX04"|"LX05"|"X08A")
				BUILD_ARCH_FLAGS="-mcpu=cortex-a7 -mfpu=neon-vfpv4 -mfloat-abi=hard -ftree-vectorize"
				;;
			*)
				BUILD_ARCH_FLAGS="-mfpu=neon -mfloat-abi=hard -ftree-vectorize"
				;;
		esac
		;;
	"aarch64")
		LIBPATH="lib64"
		BUILD_ARCH_FLAGS="-mcpu=cortex-a53 -ftree-vectorize"
		dyn_linker="/lib/ld-linux-aarch64.so.1"
		;;
	*)
		echo_error "Error: Unknown target '${BUILD_ARCH}'. Toolchain setup failed."
		return 1
		;;
	esac

	BUILD_LDFLAGS="--sysroot=${STAGING_DIR} -L${STAGING_DIR}/lib -L${STAGING_DIR}/${INSTALL_PREFIX}/lib -Wl,--rpath-link=${STAGING_DIR}/lib -Wl,--rpath-link=${STAGING_DIR}/${INSTALL_PREFIX}/lib -Wl,--rpath-link=${STAGING_DIR}/${INSTALL_PREFIX}/lib/pulseaudio -Wl,--rpath-link=${STAGING_DIR}/${INSTALL_PREFIX}/lib/private -Wl,--rpath=${INSTALL_PREFIX}/${BUILD_TARGET}/lib -Wl,--rpath=${INSTALL_PREFIX}/lib -Wl,--dynamic-linker=${dyn_linker} -Os"

	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"
	BUILD_CFLAGS="--sysroot=${STAGING_DIR} -I${STAGING_DIR}/${INSTALL_PREFIX}/include -Os -fcommon ${BUILD_ARCH_FLAGS}"
	BUILD_AR="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-ar"
	BUILD_RANLIB="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-ranlib"
	BUILD_OBJCOPY="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-objcopy"
	BUILD_STRIP="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-strip"
	BUILD_PKG_CONFIG_LIBDIR="${STAGING_DIR}/${INSTALL_PREFIX}/lib/pkgconfig"
	BUILD_PKG_CONFIG_SYSROOT_DIR="${STAGING_DIR}"
	export PATH="${TOOLCHAIN_DIR}/bin:${PATH}"

	TOOLCHAIN_CMAKE="${TOOLCHAIN_DIR}/config/cmake-toolchain.txt"
	TOOLCHAIN_SYSROOT_CMAKE="${TOOLCHAIN_DIR}/config/cmake-toolchain-sysroot.txt"
	TOOLCHAIN_MESON="${TOOLCHAIN_DIR}/config/meson-cross-file.txt"
	mkdir -p "${TOOLCHAIN_DIR}/config"

	in_to_out "${PACKAGE_DIR}/config/cmake-toolchain.txt.in" "${TOOLCHAIN_CMAKE}"
	in_to_out "${PACKAGE_DIR}/config/cmake-toolchain-sysroot.txt.in" "${TOOLCHAIN_SYSROOT_CMAKE}"
	in_to_out "${PACKAGE_DIR}/config/meson-cross-file.in" "${TOOLCHAIN_MESON}"

	mkdir -p "${STAGING_DIR}/${LIBPATH}" "${STAGING_DIR}/usr/${LIBPATH}"
	for STUB in libc_nonshared.a libpthread_nonshared.a; do
		if [ ! -e "${STAGING_DIR}/usr/${LIBPATH}/${STUB}" ] && [ -e "${TOOLCHAIN_DIR}/${BUILD_TARGET}/libc/usr/lib/${STUB}" ]; then
			cp -f "${TOOLCHAIN_DIR}/${BUILD_TARGET}/libc/usr/lib/${STUB}" "${STAGING_DIR}/usr/${LIBPATH}/${STUB}"
		fi
		ln -sf "${STAGING_DIR}/usr/${LIBPATH}/${STUB}" "/usr/${LIBPATH}/${STUB}" || true
	done

	mkdir -p "${STAGING_DIR}/${INSTALL_PREFIX}/include"
	for KDIR in linux asm asm-generic mtd; do
		if [ ! -d "${STAGING_DIR}/${INSTALL_PREFIX}/include/${KDIR}" ] && [ -d "${TOOLCHAIN_DIR}/${BUILD_TARGET}/libc/usr/include/${KDIR}" ]; then
			cp -a "${TOOLCHAIN_DIR}/${BUILD_TARGET}/libc/usr/include/${KDIR}" "${STAGING_DIR}/${INSTALL_PREFIX}/include/"
		fi
	done

	rm -f "${TOOLCHAIN_DIR}/lib/gcc/${BUILD_TARGET}/"*/include-fixed/pthread.h

	find "${TOOLCHAIN_DIR}" -name "c++config.h" -exec \
    		sed -i -e 's/#define _GLIBCXX_USE_PTHREAD_COND_CLOCKWAIT 1/\/* #undef _GLIBCXX_USE_PTHREAD_COND_CLOCKWAIT *\//' \
    		       -e 's/#define _GLIBCXX_USE_PTHREAD_MUTEX_CLOCKLOCK 1/\/* #undef _GLIBCXX_USE_PTHREAD_MUTEX_CLOCKLOCK *\//' {} +

	for FILE in /${LIBPATH}/libc.so.6 /${LIBPATH}/ld-linux-armhf.so.3 /${LIBPATH}/ld-linux-aarch64.so.1 /lib/ld-linux-aarch64.so.1 /${LIBPATH}/libpthread.so.0 ; do
		if [ ! -e "${FILE}" ] && [ ! -L "${FILE}" ]; then
			ln -sf "${STAGING_DIR}${FILE}" "${FILE}" || true
		fi
	done

	printf '%*s\n' "${COLUMNS:-$(tput cols)}" '' | tr ' ' -
	echo "TOOLCHAIN_DIR=\"${TOOLCHAIN_DIR}\""
	echo "BUILD_TARGET=\"${BUILD_TARGET}\""
	echo "BUILD_MODEL=\"${BUILD_MODEL}\""
	echo "BUILD_ARCH_FLAGS=\"${BUILD_ARCH_FLAGS}\""
	echo "BUILD_CC=\"${BUILD_CC}\""
	echo "BUILD_CXX=\"${BUILD_CXX}\""
	echo "BUILD_CFLAGS=\"${BUILD_CFLAGS}\""
	echo "BUILD_LDFLAGS=\"${BUILD_LDFLAGS}\""
	printf '%*s\n' "${COLUMNS:-$(tput cols)}" '' | tr ' ' -
	return 0
}