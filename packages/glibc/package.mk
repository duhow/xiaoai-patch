PACKAGE_NAME="GNU C Library"
PACKAGE_VERSION="2.27"

[ "${BUILD_MODEL}" = "S12" ] && PACKAGE_VERSION="2.19"

PACKAGE_SRC="https://github.com/bminor/glibc/archive/refs/tags/glibc-${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="toolchain kernel-headers"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

configure_package() {
	local fpu_opts=""
	if [ "${BUILD_ARCH}" = "armv7" ]; then
		fpu_opts="--with-fpu=vfp --with-float=hard"
	fi

	# glibc требует строго -O2 без -Os и без переопределения -mfpu в CFLAGS
	CC="${BUILD_CC}" \
	CXX="${BUILD_CXX}" \
	CFLAGS="-O2 -fcommon -fno-strict-aliasing -fno-aggressive-loop-optimizations -fwrapv ${BUILD_ARCH_FLAGS}" \
    CXXFLAGS="-O2 -fno-strict-aliasing -fwrapv" \
	LDFLAGS="" \
	"${PACKAGE_SRC_DIR}/configure" \
		--prefix="${INSTALL_PREFIX}" \
		--build="${MACHTYPE}" \
		--host="${BUILD_TARGET}" \
		${fpu_opts} \
		--with-headers="${STAGING_DIR}/${INSTALL_PREFIX}/include:${TOOLCHAIN_DIR}/${BUILD_TARGET}/libc/usr/include" \
		--disable-werror
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install
}

postinstall_package() {
	for FILE in sotruss catchsegv mtrace tzselect ; do
		rm -vf "${STAGING_DIR}/${INSTALL_PREFIX}/bin/${FILE}"
	done
	if [ -d "${STAGING_DIR}${INSTALL_PREFIX}/lib" ]; then
		cd "${STAGING_DIR}${INSTALL_PREFIX}/lib"
		for f in *.so; do
			[ -L "$f" ] || continue
			target=$(readlink "$f")
			case "$target" in
				/lib/*) ln -sf "../../lib/${target#/lib/}" "$f" ;;
			esac
		done
	fi

	local floatn="${STAGING_DIR}/${INSTALL_PREFIX}/include/bits/floatn-common.h"
	if [ -f "${floatn}" ]; then
		sed -i 's/typedef float _Float32;/#if !defined(__cplusplus) || __GNUC__ < 13\ntypedef float _Float32;\n#endif/' "${floatn}"
		sed -i 's/typedef long double _Float64;/#if !defined(__cplusplus) || __GNUC__ < 13\ntypedef long double _Float64;\n#endif/' "${floatn}"
		sed -i 's/typedef double _Float64;/#if !defined(__cplusplus) || __GNUC__ < 13\ntypedef double _Float64;\n#endif/' "${floatn}"
		sed -i 's/typedef double _Float32x;/#if !defined(__cplusplus) || __GNUC__ < 13\ntypedef double _Float32x;\n#endif/' "${floatn}"
		sed -i 's/typedef long double _Float64x;/#if !defined(__cplusplus) || __GNUC__ < 13\ntypedef long double _Float64x;\n#endif/' "${floatn}"
	fi
}
