include $(TOPDIR)/rules.mk

PKG_NAME:=nikki-geodata
PKG_VERSION:=@BUILD_DATE@
PKG_RELEASE:=1

include $(INCLUDE_DIR)/package.mk

# defconfig 扫描时尚未生成 geodata.mk。选包后由 preload_nikki.sh 写入。
ifneq ($(wildcard $(CURDIR)/geodata.mk),)
include $(CURDIR)/geodata.mk

GEODATA_URL:=https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/$(GEODATA_REV)
# 按内容区分 dl 缓存，同一文件跨发布提交也可复用。
GEOSITE_FILE:=nikki-geosite-$(GEOSITE_HASH).dat
METADB_FILE:=nikki-geoip-$(METADB_HASH).metadb
GEOIP_FILE:=nikki-geoip-$(GEOIP_HASH).dat

define Download/geosite
  URL:=$(GEODATA_URL)
  URL_FILE:=geosite.dat
  FILE:=$(GEOSITE_FILE)
  HASH:=$(GEOSITE_HASH)
endef

define Download/metadb
  URL:=$(GEODATA_URL)
  URL_FILE:=geoip.metadb
  FILE:=$(METADB_FILE)
  HASH:=$(METADB_HASH)
endef

define Download/geoip
  URL:=$(GEODATA_URL)
  URL_FILE:=geoip.dat
  FILE:=$(GEOIP_FILE)
  HASH:=$(GEOIP_HASH)
endef

$(foreach db,geosite metadb geoip,\
  $(eval $(call Download,$(db)))\
  $(eval $(call check_download_integrity)))
endif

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
	$(if $(GEODATA_REV),,$(error Missing geodata.mk. Run Scripts/diy_after_defconfig.sh first))
	$(INSTALL_DIR) $(1)/etc/nikki/run
	$(INSTALL_DATA) $(DL_DIR)/$(GEOSITE_FILE) $(1)/etc/nikki/run/GeoSite.dat
	$(INSTALL_DATA) $(DL_DIR)/$(METADB_FILE) $(1)/etc/nikki/run/geoip.metadb
	$(INSTALL_DATA) $(DL_DIR)/$(GEOIP_FILE) $(1)/etc/nikki/run/GeoIP.dat
endef

$(eval $(call BuildPackage,nikki-geodata))
