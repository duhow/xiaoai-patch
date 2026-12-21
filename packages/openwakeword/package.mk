PACKAGE_NAME="openwakeword"
PACKAGE_VERSION="master"
PACKAGE_SRC="https://github.com/rhasspy/openWakeWord-cpp/archive/${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="glibc alsa-utils onnxruntime"

preconfigure_package() {
	sed -i '1i #include <stdlib.h>' src/main.cpp
	sed -i 's|#include <filesystem>|#include <experimental/filesystem>|g' src/*.cpp
	sed -i 's|using namespace filesystem;|using namespace std::experimental::filesystem;|g' src/*.cpp
	sed -i 's|std::filesystem|std::experimental::filesystem|g' src/*.cpp

	sed -i 's|GetInputNameAllocated|GetInputName|g' src/*.cpp
	sed -i 's|GetOutputNameAllocated|GetOutputName|g' src/*.cpp
	sed -i 's|InputName\.get()|InputName|g' src/*.cpp
	sed -i 's|OutputName\.get()|OutputName|g' src/*.cpp
}

make_package() {
	local onnx_staging="${STAGING_DIR}${INSTALL_PREFIX}"
	local onnx_lib="${onnx_staging}/lib/libonnxruntime.so"

	if [ ! -f "${onnx_lib}" ]; then
		echo_error "ERROR: ${onnx_lib} not found. Build onnxruntime package first."
		return 1
	fi

	mkdir -p build

	# Передаём BUILD_CFLAGS и BUILD_ARCH_FLAGS (Cortex-A53 + NEON ARMv8), т.к. BUILD_CXXFLAGS в тулчейне не задан
	${BUILD_CXX} -std=c++17 -O2 -DNDEBUG ${BUILD_CFLAGS} ${BUILD_ARCH_FLAGS} \
		-ffunction-sections -fdata-sections \
		-I"${onnx_staging}/include" \
		-I"${onnx_staging}/include/core/session" \
		src/*.cpp \
		${BUILD_LDFLAGS} -Wl,--gc-sections -s \
		-L"${onnx_staging}/lib" -lonnxruntime \
		-lstdc++fs -lpthread -ldl -Wl,-rpath="${INSTALL_PREFIX}/lib" \
		-o build/openwakeword
}

install_package() {
	local oww_folder="${STAGING_DIR}${INSTALL_PREFIX}/share/openwakeword"
	mkdir -p "${oww_folder}/models" "${STAGING_DIR}${INSTALL_PREFIX}/bin"

	cp -v build/openwakeword "${STAGING_DIR}${INSTALL_PREFIX}/bin/openwakeword"
	cp -v "${PACKAGE_DIR}/config/launcher" "${STAGING_DIR}${INSTALL_PREFIX}/bin/openwakeword_launcher"

	chmod 755 "${STAGING_DIR}${INSTALL_PREFIX}/bin/openwakeword"
	chmod 755 "${STAGING_DIR}${INSTALL_PREFIX}/bin/openwakeword_launcher"

	cp -v models/melspectrogram.onnx "${oww_folder}/models/"
	cp -v models/embedding_model.onnx "${oww_folder}/models/"
	cp -v models/alexa*.onnx "${oww_folder}/models/"
}