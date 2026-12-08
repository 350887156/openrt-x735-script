#!/usr/bin/env bash
# Build luci-app-x735 ipk without the OpenWrt SDK (pure-script package).
# Works on macOS and Linux. Produces luci-app-x735_<ver>_all.ipk.

set -euo pipefail
cd "$(dirname "$0")"

PKG_NAME=luci-app-x735
VERSION=1.0.0
RELEASE=5
IPK=${PKG_NAME}_${VERSION}-${RELEASE}_all.ipk

PY=$(command -v python3 || command -v python)

# ---- 1. compile translations (.lmo) ----
mkdir -p lmo
"$PY" tools/po2lmo.py po/zh-cn/${PKG_NAME}.po lmo/${PKG_NAME}.zh-cn.lmo
echo "lmo: $(ls -l lmo/ | awk 'NR>1{print $NF, $5}')"

# ---- 2. stage the data tarball ----
ST=$(mktemp -d "${TMPDIR:-/tmp}/x735ipk.XXXXXX")
trap 'rm -rf "$ST"' EXIT

mkdir -p "$ST/data"
cp -R root/. "$ST/data/"
mkdir -p "$ST/data/www/luci-static/resources/view"
cp htdocs/luci-static/resources/view/x735.js "$ST/data/www/luci-static/resources/view/"
mkdir -p "$ST/data/usr/share/luci/i18n"
# translation catalogs: standard LuCI path AND the legacy path/naming used
# by Kwrt builds (/usr/lib/lua/luci/i18n/<shortname>.zh-cn.lmo)
mkdir -p "$ST/data/usr/lib/lua/luci/i18n"
cp lmo/luci-app-x735.zh-cn.lmo "$ST/data/usr/share/luci/i18n/"
cp lmo/luci-app-x735.zh-cn.lmo "$ST/data/usr/lib/lua/luci/i18n/"
cp lmo/luci-app-x735.zh-cn.lmo "$ST/data/usr/lib/lua/luci/i18n/x735.zh-cn.lmo"

chmod 755 "$ST/data/etc/init.d/x735" "$ST/data/etc/uci-defaults/80_x735" \
          "$ST/data/etc/x735/x735-fan.sh" "$ST/data/etc/x735/xPWR.sh" \
          "$ST/data/etc/x735/xSoft.sh" "$ST/data/usr/bin/x735off" \
          "$ST/data/usr/share/rpcd/ucode/x735.uc"

# ---- 3. control files ----
mkdir -p "$ST/control"

SIZE=$(du -sk "$ST/data" | awk '{print $1}')
cat > "$ST/control/control" <<EOF
Package: $PKG_NAME
Version: $VERSION-$RELEASE
Depends: libc, bash, gpiod-tools, coreutils-sleep, luci-base
Architecture: all
Maintainer: sclea
Section: luci
Installed-Size: $SIZE
Description: Geekworm X735 power management and PWM fan control (OpenWrt port; UCI config: x735)
EOF

echo "/etc/config/x735" > "$ST/control/conffiles"

cat > "$ST/control/postinst" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0

if [ -x /etc/uci-defaults/80_x735 ]; then
	/etc/uci-defaults/80_x735 && rm -f /etc/uci-defaults/80_x735
fi

/etc/init.d/x735 enable
/etc/init.d/x735 restart 2>/dev/null || /etc/init.d/x735 start

# reload rpcd (new ubus objects + ACL) and clear the LuCI caches
/etc/init.d/rpcd restart || true
rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache 2>/dev/null || true

exit 0
EOF

cat > "$ST/control/prerm" <<'EOF'
#!/bin/sh
[ -n "${IPKG_INSTROOT}" ] && exit 0

/etc/init.d/x735 stop 2>/dev/null || true
/etc/init.d/x735 disable 2>/dev/null || true

exit 0
EOF

chmod 755 "$ST/control/postinst" "$ST/control/prerm"

echo 2.0 > "$ST/debian-binary"

# ---- 4. tarballs + archives ----
"$PY" tools/mktar.py "$ST/data.tar.gz" "$ST/data" .
"$PY" tools/mktar.py "$ST/control.tar.gz" "$ST/control" .

rm -f "$IPK" ${PKG_NAME}_${VERSION}-${RELEASE}_all.tar.ipk
"$PY" tools/mkar.py "$IPK" "$ST/debian-binary" "$ST/control.tar.gz" "$ST/data.tar.gz"

# Kwrt feeds ship tar-gz-wrapped ipks (gzip'd POSIX tar of the three members,
# data before control); their patched opkg accepts that format.
"$PY" tools/mktar.py ${PKG_NAME}_${VERSION}-${RELEASE}_all.tar.ipk "$ST" \
	./debian-binary ./data.tar.gz ./control.tar.gz

echo "built: $IPK ($(wc -c < "$IPK" | tr -d ' ') bytes)"
echo "--- ar members:"; ar t "$IPK"
echo "--- data files:"; tar -tzf "$ST/data.tar.gz" | sort
echo "--- control files:"; tar -tzf "$ST/control.tar.gz"
