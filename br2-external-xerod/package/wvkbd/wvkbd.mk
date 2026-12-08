WVKBD_VERSION = 0.16
WVKBD_SITE = $(call github,jjsullivan5196,wvkbd,v$(WVKBD_VERSION))
WVKBD_LICENSE = GPL-3.0+
WVKBD_DEPENDENCIES = wayland wayland-protocols cairo pango libxkbcommon host-pkgconf

define WVKBD_BUILD_CMDS
	$(TARGET_MAKE_ENV) $(MAKE) $(TARGET_CONFIGURE_OPTS) -C $(@D) LAYOUT=mobintl
endef

define WVKBD_INSTALL_TARGET_CMDS
	$(INSTALL) -D -m 0755 $(@D)/wvkbd-mobintl $(TARGET_DIR)/usr/bin/wvkbd-mobintl
endef

$(eval $(generic-package))
