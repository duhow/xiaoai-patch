PACKAGE_NAME="FFmpeg"
PACKAGE_VERSION="4.4.8"
PACKAGE_SRC="https://github.com/FFmpeg/FFmpeg/archive/refs/tags/n${PACKAGE_VERSION}.tar.gz"
PACKAGE_DEPENDS="openssl libxml lame opus soxr speex libvorbis fdk-aac"
PACKAGE_USE_SEPARATE_BUILD_DIR="true"

configure_package() {
	export PKG_CONFIG_LIBDIR="${BUILD_PKG_CONFIG_LIBDIR}"
	export PKG_CONFIG_SYSROOT_DIR="${BUILD_PKG_CONFIG_SYSROOT_DIR}"

	local ff_arch="arm"
	local ff_cpu_opts="--enable-neon --enable-vfp --enable-armv6 --enable-armv6t2 --enable-vfpv3"
	case "${BUILD_MODEL}" in
		"LX06"|"L06A"|"L09A")
			ff_cpu_opts="--cpu=cortex-a53 --enable-neon --enable-vfp"
			;;
		"LX01"|"LX04"|"LX05"|"X08A")
			ff_cpu_opts="--cpu=cortex-a7 --enable-neon --enable-vfp"
			;;
	esac
	if [ "${BUILD_ARCH}" = "aarch64" ]; then
		ff_arch="aarch64"
		ff_cpu_opts="--cpu=cortex-a53 --enable-neon"
	fi

	# Включаем только аудиокодеки (все видеокодеки и видеофильтры вырезаны)
	local audio_decoders="aac,aac_latm,ac3,alac,amrnb,amrwb,ape,atrac3,atrac3p,cook,dca,dsd_lsbf,dsd_lsbf_planar,dsd_msbf,dsd_msbf_planar,eac3,flac,g722,g723_1,g726,gsm,mp1,mp1float,mp2,mp2float,mp3,mp3adu,mp3float,mp3on4,mpc7,mpc8,opus,pcm_alaw,pcm_bluray,pcm_dvd,pcm_f32be,pcm_f32le,pcm_f64be,pcm_f64le,pcm_mulaw,pcm_s16be,pcm_s16be_planar,pcm_s16le,pcm_s16le_planar,pcm_s24be,pcm_s24le,pcm_s32be,pcm_s32le,pcm_u16be,pcm_u16le,pcm_u8,ra_144,ra_288,ralf,shorten,sipr,speex,tak,truehd,tta,vorbis,wavpack,wmalossless,wmapro,wmav1,wmav2,wmavoice,libfdk_aac,libopus,libspeex,libvorbis"
	local audio_encoders="aac,ac3,alac,flac,opus,pcm_alaw,pcm_mulaw,pcm_s16be,pcm_s16le,pcm_s24be,pcm_s24le,pcm_u8,vorbis,libfdk_aac,libmp3lame,libopus,libspeex,libvorbis"
	local audio_filters="aresample,aformat,anull,anullsink,anullsrc,atempo,volume,pan,amerge,channelsplit,channelmap,loudnorm"

	"${PACKAGE_SRC_DIR}/configure" \
		--prefix="${INSTALL_PREFIX}" \
		--arch="${ff_arch}" \
		--target-os=linux \
		--cross-prefix="${BUILD_TARGET}-" \
		--cc="${BUILD_CC} -fPIC" \
		--cxx="${BUILD_CXX}" \
		--extra-cflags="${BUILD_CFLAGS} -w" \
		--extra-ldflags="${BUILD_LDFLAGS}" \
		--pkg-config="/usr/bin/pkg-config" \
		${ff_cpu_opts} \
		--enable-openssl \
		--enable-shared \
		--disable-static \
		--enable-small \
		--disable-runtime-cpudetect \
		--disable-debug \
		--enable-stripping \
		--disable-doc \
		--disable-htmlpages \
		--disable-manpages \
		--disable-podpages \
		--disable-txtpages \
		--enable-gpl \
		--enable-nonfree \
		--disable-ffprobe \
		--disable-ffplay \
		--enable-ffmpeg \
		--disable-swscale \
		--disable-postproc \
		--disable-devices \
		--disable-indevs \
		--disable-outdevs \
		--disable-decoders \
		--enable-decoder="${audio_decoders}" \
		--disable-encoders \
		--enable-encoder="${audio_encoders}" \
		--disable-filters \
		--enable-filter="${audio_filters}" \
		--disable-bsfs \
		--enable-bsf=aac_adtstoasc,extract_extradata,null \
		--enable-libfdk-aac \
		--enable-libmp3lame \
		--enable-libvorbis \
		--enable-libspeex \
		--enable-libopus \
		--enable-libsoxr
}

make_package() {
	make -j"${MAKE_JOBS}"
}

install_package() {
	make DESTDIR="${STAGING_DIR}" install
}

postinstall_package() {
	rm -rvf "${STAGING_DIR}/${INSTALL_PREFIX}/share/ffmpeg"

	if [ ! -f "${STAGING_DIR}/${INSTALL_PREFIX}/bin/ffmpeg" ]; then
		echo_error "Error: ffmpeg binary not found!"
		return 1
	fi
}