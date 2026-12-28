include $(TOPDIR)/rules.mk

PKG_NAME:=nikki-geodata
PKG_VERSION:=@BUILD_DATE@
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

define Package/nikki-geodata
  SECTION:=net
  CATEGORY:=Network
  TITLE:=GeoSite and GeoIP databases for Nikki
  PKGARCH:=all
  URL:=https://github.com/MetaCubeX/meta-rules-dat
  DEPENDS:=nikki
endef

define Build/Compile
endef

define Package/nikki-geodata/install
	$(INSTALL_DIR) $(1)/etc/nikki/run
	$(INSTALL_DATA) $(CURDIR)/files/GeoSite.dat $(1)/etc/nikki/run/
	$(INSTALL_DATA) $(CURDIR)/files/geoip.metadb $(1)/etc/nikki/run/
	$(INSTALL_DATA) $(CURDIR)/files/GeoIP.dat $(1)/etc/nikki/run/
endef

$(eval $(call BuildPackage,nikki-geodata))
