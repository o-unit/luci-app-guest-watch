include $(TOPDIR)/rules.mk

PKG_NAME:=luci-app-guest-watch
PKG_VERSION:=$(shell git describe --tags --dirty 2>/dev/null | sed 's/^v//')
PKG_RELEASE:=1

PKG_LICENSE:=MIT
PKG_MAINTAINER:=t-kuge

LUCI_TITLE:=LuCI support for Guest Device Presence Notification
LUCI_DEPENDS:=+luci-base +arping +msmtp +ca-bundle
LUCI_PKGARCH:=all

define Package/$(PKG_NAME)/conffiles
/etc/config/guest_watch
endef

define Package/$(PKG_NAME)/postinst
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0

mkdir -p /tmp/guest_state
chmod 777 /tmp/guest_state

if ! grep -q "/usr/bin/guest_watch.sh" /etc/crontabs/root 2>/dev/null; then
	cat << 'EOF' >> /etc/crontabs/root
* 7-21 * * * /usr/bin/guest_watch.sh
0,5,10 22-23,0-6 * * * /usr/bin/guest_watch.sh --no-notify
EOF
	/etc/init.d/cron restart
fi

rm -rf /tmp/luci-indexcache /tmp/luci-modulecache/*
exit 0
endef

define Package/$(PKG_NAME)/prerm
#!/bin/sh
[ -n "$${IPKG_INSTROOT}" ] && exit 0

sed -i '/\/usr\/bin\/guest_watch\.sh/d' /etc/crontabs/root 2>/dev/null
/etc/init.d/cron restart
rm -rf /tmp/guest_state
exit 0
endef

include $(TOPDIR)/feeds/luci/luci.mk

# call BuildPackage - OpenWrt buildroot signature
