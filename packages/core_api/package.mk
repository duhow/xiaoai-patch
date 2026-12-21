PACKAGE_NAME="core_api"
PACKAGE_VERSION="1.0.0"
PACKAGE_DEPENDS="python3"

STAGING_PYTHON=$(find "${STAGING_DIR}/usr/lib" -maxdepth 1 -type d -name 'python3.*' -print -quit)

configure_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_CC="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-gcc"
	BUILD_CXX="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-g++"
	export PATH="${TOOLCHAIN_DIR}/bin:${PATH}"

	local py_ver=$(basename "${STAGING_PYTHON}" | sed 's/python//')
	local py_inc="${STAGING_DIR}/usr/include/python${py_ver}"

	# Устанавливаем пакеты; charset-normalizer собираем из исходников под ARMv7 Cortex-A53
	CC="${BUILD_CC}" \
	CXX="${BUILD_CXX}" \
	LDSHARED="${BUILD_CC} -shared" \
	CFLAGS="${BUILD_CFLAGS} -I${py_inc}" \
	CXXFLAGS="${BUILD_CFLAGS} -I${py_inc}" \
	LDFLAGS="${BUILD_LDFLAGS}" \
	pip3 install --no-cache-dir --upgrade \
		--no-binary charset-normalizer \
		--target="${STAGING_PYTHON}/site-packages" \
		-r "${WORKSPACE_DIR}/../api/requirements.txt"
}

install_package() {
	rm -rf "${STAGING_DIR}/usr/share/api"
	cp -rvf "${WORKSPACE_DIR}/../api" "${STAGING_DIR}/usr/share/api"

	mkdir -p "${STAGING_DIR}/etc/init.d" "${STAGING_DIR}/etc/rc.d"
	cp -v "${PACKAGE_DIR}/config/api.init" "${STAGING_DIR}/etc/init.d/api"
	chmod 755 "${STAGING_DIR}/etc/init.d/api"
	ln -sf ../init.d/api "${STAGING_DIR}/etc/rc.d/S98api"
}

postinstall_package() {
	TOOLCHAIN_DIR="${BUILD_DIR}/toolchain"
	BUILD_STRIP="${TOOLCHAIN_DIR}/bin/${BUILD_TARGET}-strip"

	# Удаляем ЛЮБЫЕ чужие x86/x86_64 бинарники по реальному ELF-заголовку, независимо от имени файла
	if [ "${BUILD_ARCH}" = "armv7" ]; then
		find "${STAGING_PYTHON}/site-packages" -type f -name "*.so*" | while read -r so_file; do
			if file "${so_file}" | grep -qiE "x86-64|x86_64|Intel 80386"; then
				echo_warning "Removing incompatible x86 binary: ${so_file}"
				rm -vf "${so_file}"
			fi
		done
	fi

	# Стрипаем все валидные ARM .so модули в site-packages
	find "${STAGING_PYTHON}/site-packages" -type f -name "*.so*" -exec "${BUILD_STRIP}" --strip-unneeded {} + 2>/dev/null || true

	# Вырезаем тестовый и отладочный мусор Python
	for NAME in pydoc_data ensurepip 'asyncio/windows_*.py' _osx_support.py test unittest __pycache__ ; do
		rm -rf "${STAGING_PYTHON}/${NAME}"
	done

	find "${STAGING_PYTHON}" -type d -name '__pycache__' -exec rm -rf {} +

	for NAME in test idle_test tests ; do
		find "${STAGING_PYTHON}" -mindepth 2 -type d -name "${NAME}" -exec rm -rf {} +
	done

	return 0
}