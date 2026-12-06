include /usr/share/dpkg/pkg-info.mk

# also bump proxmox-kernel-meta if the default MAJ.MIN version changes!
KERNEL_MAJ=7
KERNEL_MIN=0
KERNEL_PATCHLEVEL=14
# increment KREL for every published package release!
# rebuild packages with new KREL and run 'make abiupdate'
KREL=33

# Use to create a separate package for the same version, like -bpoXY for backport or test-$foo.
# This way the package can be co-installed with the original, a requirement for major dist updates.
KREL_EXTRA=
# Normally empty, but allows adding a part just for the debian package revision, like ~bpoXY+Z.
# For the kernel pkg itself it wouldn't matter, but for the meta pkgs it allows major dist upgrades.
PKG_REV_EXTRA=

KERNEL_MAJMIN=$(KERNEL_MAJ).$(KERNEL_MIN)
KERNEL_VER=$(KERNEL_MAJMIN).$(KERNEL_PATCHLEVEL)

DEB_VERSION=$(KERNEL_VER)-$(KREL)$(PKG_REV_EXTRA)
EXTRAVERSION=-$(KREL)$(KREL_EXTRA)-pve
KVNAME=$(KERNEL_VER)$(EXTRAVERSION)
PACKAGE=proxmox-kernel-$(KVNAME)
HDRPACKAGE=proxmox-headers-$(KVNAME)

ARCH=$(shell dpkg-architecture -qDEB_HOST_ARCH)

SUPPORTED_ARCHS = amd64 arm64
ifeq ($(filter $(ARCH),$(SUPPORTED_ARCHS)),)
$(error Unsupported architecture: $(ARCH). Supported: $(SUPPORTED_ARCHS))
endif

# map Debian arch to kernel source arch directory name
KERNEL_ARCH_amd64 = x86
KERNEL_ARCH_arm64 = arm64
KERNEL_ARCH = $(KERNEL_ARCH_$(ARCH))

SKIPABI=0

BUILD_DIR=proxmox-kernel-$(KERNEL_VER)

KERNEL_SRC=ubuntu-kernel
KERNEL_SRC_SUBMODULE=submodules/$(KERNEL_SRC)
KERNEL_CFG_ORG=config-$(KERNEL_VER)-$(ARCH).org

ZFSONLINUX_SUBMODULE=submodules/zfsonlinux
ZFSDIR=pkg-zfs

MODULES=modules
MODULE_DIRS=$(ZFSDIR)

# exported to debian/rules via debian/rules.d/dirs.mk
DIRS=KERNEL_SRC ZFSDIR MODULES

DSC=proxmox-kernel-$(KERNEL_MAJMIN)_$(DEB_VERSION).dsc
ORIG_SRC_TAR=proxmox-kernel-$(KERNEL_MAJMIN)_$(KERNEL_VER).orig.tar.xz
DST_DEB=$(PACKAGE)_$(DEB_VERSION)_$(ARCH).deb
SIGNED_TEMPLATE_DEB=$(PACKAGE)-signed-template_$(DEB_VERSION)_$(ARCH).deb
META_DEB=proxmox-kernel-$(KERNEL_MAJMIN)_$(DEB_VERSION)_$(ARCH).deb
HDR_DEB=$(HDRPACKAGE)_$(DEB_VERSION)_$(ARCH).deb
META_HDR_DEB=proxmox-headers-$(KERNEL_MAJMIN)_$(DEB_VERSION)_$(ARCH).deb
USR_HDR_DEB=proxmox-kernel-libc-dev_$(DEB_VERSION)_$(ARCH).deb
LINUX_TOOLS_DEB=linux-tools-$(KERNEL_MAJMIN)_$(DEB_VERSION)_$(ARCH).deb
LINUX_TOOLS_DBG_DEB=linux-tools-$(KERNEL_MAJMIN)-dbgsym_$(DEB_VERSION)_$(ARCH).deb

DEBS=$(DST_DEB) $(META_DEB) $(HDR_DEB) $(META_HDR_DEB) $(LINUX_TOOLS_DEB) $(LINUX_TOOLS_DBG_DEB) $(SIGNED_TEMPLATE_DEB) # $(USR_HDR_DEB)

all: deb
deb: $(DEBS)
	lintian $(DST_DEB)
	#lintian $(HDR_DEB)
	lintian $(LINUX_TOOLS_DEB)

$(META_DEB) $(META_HDR_DEB) $(LINUX_TOOLS_DEB) $(HDR_DEB) $(DST_DEB) &: $(BUILD_DIR).prepared
	cd $(BUILD_DIR); dpkg-buildpackage --jobs=auto -b -uc -us

.PHONY: dsc
dsc:
	rm -rf $(BUILD_DIR) *.prepared $(DSC) proxmox-kernel-$(KERNEL_MAJMIN)_$(KERNEL_VER).orig.tar.* proxmox-kernel-$(KERNEL_MAJMIN)_$(DEB_VERSION).debian.tar.*
	$(MAKE) $(DSC)
	lintian $(DSC)

$(ORIG_SRC_TAR): $(BUILD_DIR).prepared
	@if test -e $(BUILD_DIR)/.config_mark -o -e $(BUILD_DIR)/$(KERNEL_SRC)_tmp -o -e $(BUILD_DIR)/$(KERNEL_SRC)/.config.old; then \
	  echo "ERROR: $(BUILD_DIR) already used for a build, run 'make clean' or 'make dsc' first!" >&2; \
	  exit 1; \
	fi
	tar --sort=name -I 'xz -T0' --exclude='$(BUILD_DIR)/debian' -cf $@.tmp $(BUILD_DIR)
	mv $@.tmp $@

$(DSC): $(ORIG_SRC_TAR) $(BUILD_DIR).prepared
	cd $(BUILD_DIR); dpkg-buildpackage -S -uc -us -d

sbuild: $(DSC)
	sbuild $(DSC)

$(BUILD_DIR).prepared: $(addsuffix .prepared,$(KERNEL_SRC) $(MODULES) debian)
	test -f fwlist-previous-$(ARCH) && cp -a fwlist-previous-$(ARCH) $(BUILD_DIR)/ || touch $(BUILD_DIR)/fwlist-previous-$(ARCH)
	cp -a abi-prev-*-$(ARCH) $(BUILD_DIR)/ 2>/dev/null || true
	cp -a abi-blacklist $(BUILD_DIR)/
	touch $@

.PHONY: build-dir-fresh
build-dir-fresh:
	$(MAKE) clean
	$(MAKE) $(BUILD_DIR).prepared
	echo "created build-directory: $(BUILD_DIR).prepared/"

debian.prepared: debian
	rm -rf $(BUILD_DIR)/debian
	mkdir -p $(BUILD_DIR)
	cp -a debian $(BUILD_DIR)/debian
	echo "git clone git://git.proxmox.com/git/pve-kernel.git\\ngit checkout $(shell git rev-parse HEAD)" \
	    >$(BUILD_DIR)/debian/SOURCE
	@$(foreach dir, $(DIRS),echo "$(dir)=$($(dir))" >> $(BUILD_DIR)/debian/rules.d/env.mk;)
	echo "KVNAME=$(KVNAME)" >> $(BUILD_DIR)/debian/rules.d/env.mk
	echo "KERNEL_MAJMIN=$(KERNEL_MAJMIN)" >> $(BUILD_DIR)/debian/rules.d/env.mk
	cd $(BUILD_DIR); debian/rules debian/control
	touch $@

$(KERNEL_SRC).prepared: $(KERNEL_SRC_SUBMODULE) | submodule
	rm -rf $(BUILD_DIR)/$(KERNEL_SRC) $@
	mkdir -p $(BUILD_DIR)/$(KERNEL_SRC)
	git -C $(KERNEL_SRC_SUBMODULE) archive HEAD | tar -xf - -C $(BUILD_DIR)/$(KERNEL_SRC)
	cd $(BUILD_DIR)/$(KERNEL_SRC); python3 debian/scripts/misc/annotations --arch $(ARCH) --export >../../$(KERNEL_CFG_ORG)
	cp $(KERNEL_CFG_ORG) $(BUILD_DIR)/$(KERNEL_SRC)/.config
	sed -i $(BUILD_DIR)/$(KERNEL_SRC)/Makefile -e 's/^EXTRAVERSION.*$$/EXTRAVERSION=$(EXTRAVERSION)/'
	rm -rf $(BUILD_DIR)/$(KERNEL_SRC)/debian $(BUILD_DIR)/$(KERNEL_SRC)/debian.master
	set -e; cd $(BUILD_DIR)/$(KERNEL_SRC); \
	  for patch in ../../patches/kernel/*.patch; do \
	    echo "applying patch '$$patch'"; \
	    patch --batch -p1 < "$${patch}"; \
	  done
	touch $@

$(MODULES).prepared: $(addsuffix .prepared,$(MODULE_DIRS))
	touch $@

$(ZFSDIR).prepared: $(ZFSONLINUX_SUBMODULE) | submodule
	rm -rf $(BUILD_DIR)/$(MODULES)/$(ZFSDIR) $(BUILD_DIR)/$(MODULES)/tmp $(BUILD_DIR)/$(MODULES)/zfs-linux_*.orig.tar.* $@
	mkdir -p $(BUILD_DIR)/$(MODULES)/tmp/upstream
	git -C $(ZFSONLINUX_SUBMODULE) archive HEAD | tar -xf - -C $(BUILD_DIR)/$(MODULES)/tmp
	git -C $(ZFSONLINUX_SUBMODULE)/upstream archive HEAD | tar -xf - -C $(BUILD_DIR)/$(MODULES)/tmp/upstream
	cd $(BUILD_DIR)/$(MODULES)/tmp; make kernel
	rm -rf $(BUILD_DIR)/$(MODULES)/tmp $(BUILD_DIR)/$(MODULES)/zfs-linux_*.orig.tar.*
	touch $(ZFSDIR).prepared

.PHONY: upload
upload: UPLOAD_DIST ?= $(DEB_DISTRIBUTION)
upload: $(DEBS)
	tar cf - $(DEBS)|ssh -X repoman@repo.proxmox.com -- upload --product pve,pmg,pbs,pdm --dist $(UPLOAD_DIST) --arch $(ARCH)

.PHONY: distclean
distclean: clean
	git submodule deinit --all

# upgrade to current master
.PHONY: update_modules
update_modules: submodule
	git submodule foreach 'git pull --ff-only origin master'
	cd $(ZFSONLINUX_SUBMODULE); git pull --ff-only origin master

# make sure submodules were initialized
.PHONY: submodule
submodule:
	test -f "$(KERNEL_SRC_SUBMODULE)/README" || git submodule update --init $(KERNEL_SRC_SUBMODULE)
	test -f "$(ZFSONLINUX_SUBMODULE)/upstream/README.md" || git submodule update --init --recursive $(ZFSONLINUX_SUBMODULE)

# call after ABI bump with header deb in working directory
.PHONY: abiupdate
abiupdate: abi-prev-$(KVNAME)-$(ARCH)
abi-prev-$(KVNAME)-$(ARCH): abi-tmp-$(KVNAME)-$(ARCH)
ifneq ($(strip $(shell git status --untracked-files=no --porcelain -z)),)
	@echo "working directory unclean, aborting!"
	@false
else
	git rm "abi-prev-*-$(ARCH)"
	mv $< $@
	git add $@
	git commit -s -m "update ABI file for $(KVNAME) ($(ARCH))" -m "(generated with debian/scripts/abi-generate)"
	@echo "update abi-prev-$(KVNAME)-$(ARCH) committed!"
endif

abi-tmp-$(KVNAME)-$(ARCH):
	@ test -e $(HDR_DEB) || (echo "need $(HDR_DEB) to extract ABI data!" && false)
	debian/scripts/abi-generate $(HDR_DEB) $@ $(KVNAME) 1

.PHONY: clean
clean:
	rm -rf *~ proxmox-kernel-[0-9]*/ *.prepared $(KERNEL_CFG_ORG)
	rm -f *.deb *.dsc *.changes *.buildinfo *.build proxmox-kernel*.tar.*
