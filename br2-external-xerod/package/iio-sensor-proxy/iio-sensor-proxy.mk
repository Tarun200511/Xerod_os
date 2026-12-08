IIO_SENSOR_PROXY_VERSION = 3.5
IIO_SENSOR_PROXY_SITE = https://gitlab.freedesktop.org/hadess/iio-sensor-proxy/-/archive/$(IIO_SENSOR_PROXY_VERSION)
IIO_SENSOR_PROXY_SOURCE = iio-sensor-proxy-$(IIO_SENSOR_PROXY_VERSION).tar.bz2
IIO_SENSOR_PROXY_LICENSE = GPL-3.0+
IIO_SENSOR_PROXY_DEPENDENCIES = libglib2 libgudev udev host-pkgconf
IIO_SENSOR_PROXY_CONF_OPTS = -Dtests=false -Dgtk-doc=false

$(eval $(meson-package))

