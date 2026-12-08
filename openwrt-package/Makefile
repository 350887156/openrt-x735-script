#
# Copyright (C) 2026 sclea
#
# This is free software, licensed under GPL-2.0-or-later.
#

include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-x735
PKG_VERSION:=1.0.0
PKG_RELEASE:=1
PKG_LICENSE:=GPL-2.0-or-later
PKG_MAINTAINER:=sclea

PKGARCH:=all

include $(INCLUDE_DIR)/package.mk

define Package/luci-app-x735
  SECTION:=luci
  CATEGORY:=LuCI
  SUBMENU:=3. Applications
  TITLE:=Geekworm X735 power and fan management
  DEPENDS:=+luci-base +bash +gpiod-tools +coreutils-sleep
  PKGARCH:=all
endef

define Package/luci-app-x735/description
  Geekworm X735 safe-shutdown button daemon, software poweroff and
  temperature-controlled PWM fan, configurable via LuCI (UCI: x735).
  Run ./build-ipk.sh once to (re)generate the .lmo files in ./lmo/
  before building this package in the SDK / buildroot.
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
endef

define Build/Compile
endef

define Package/luci-app-x735/install
	$(INSTALL_DIR) $(1)/etc/x735 \
		$(1)/etc/init.d $(1)/etc/config $(1)/etc/uci-defaults \
		$(1)/usr/bin \
		$(1)/usr/share/luci/menu.d \
		$(1)/usr/share/rpcd/acl.d $(1)/usr/share/rpcd/ucode \
		$(1)/usr/share/luci/i18n \
		$(1)/www/luci-static/resources/view
	$(INSTALL_BIN) ./root/etc/x735/x735-fan.sh ./root/etc/x735/xPWR.sh ./root/etc/x735/xSoft.sh $(1)/etc/x735/
	$(INSTALL_BIN) ./root/etc/init.d/x735 $(1)/etc/init.d/x735
	$(INSTALL_BIN) ./root/etc/uci-defaults/80_x735 $(1)/etc/uci-defaults/80_x735
	$(INSTALL_DATA) ./root/etc/config/x735 $(1)/etc/config/x735
	$(INSTALL_BIN) ./root/usr/bin/x735off $(1)/usr/bin/x735off
	$(INSTALL_DATA) ./root/usr/share/luci/menu.d/luci-app-x735.json $(1)/usr/share/luci/menu.d/
	$(INSTALL_DATA) ./root/usr/share/rpcd/acl.d/luci-app-x735.json $(1)/usr/share/rpcd/acl.d/
	$(INSTALL_DATA) ./root/usr/share/rpcd/ucode/x735.uc $(1)/usr/share/rpcd/ucode/
	$(INSTALL_DATA) ./htdocs/luci-static/resources/view/x735.js $(1)/www/luci-static/resources/view/
	if [ -d ./lmo ]; then \
		$(CP) ./lmo/luci-app-x735.zh-cn.lmo $(1)/usr/share/luci/i18n/; \
		$(CP) ./lmo/luci-app-x735.zh-cn.lmo $(1)/usr/lib/lua/luci/i18n/; \
		$(CP) ./lmo/luci-app-x735.zh-cn.lmo $(1)/usr/lib/lua/luci/i18n/x735.zh-cn.lmo; \
	fi
endef

$(eval $(call BuildPackage,luci-app-x735))
