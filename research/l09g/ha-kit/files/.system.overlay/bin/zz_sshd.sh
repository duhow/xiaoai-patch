#!/system/bin/sh
# HA project: key-only SSH (dropbear) on 2222
mkdir -p /.ssh
cp /system/etc/authorized_keys /.ssh/authorized_keys
chmod 700 /.ssh
chmod 600 /.ssh/authorized_keys
chown 0:0 /.ssh /.ssh/authorized_keys
while true; do
  /system/bin/dropbear -r /system/etc/dropbear_rsa_host -p 2222 -s -F -E 2>/dev/null
  sleep 5
done
