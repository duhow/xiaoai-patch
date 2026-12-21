PACKAGE_NAME="sendspin-service"
PACKAGE_VERSION="1.0"
PACKAGE_DEPENDS="sendspin"

install_package() {
	mkdir -p "${STAGING_DIR}/etc/init.d" "${STAGING_DIR}/etc/rc.d"

	cp -vf "${PACKAGE_DIR}/config/sendspin-cli.conf" "${STAGING_DIR}/etc/sendspin-cli.conf"
	cp -vf "${PACKAGE_DIR}/config/sendspin.init" "${STAGING_DIR}/etc/init.d/sendspin"
	chmod 755 "${STAGING_DIR}/etc/init.d/sendspin"
	ln -svf ../init.d/sendspin "${STAGING_DIR}/etc/rc.d/S96sendspin"
}