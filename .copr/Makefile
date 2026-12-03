# COPR Makefile for automated php-curl-cffi builds
#
# This extension requires libcurl-impersonate (static library), which is not
# available as a system package. curl-impersonate 2.x builds itself and all its
# dependencies through a CMake superbuild that downloads them; COPR's RPM build
# has no network access, so this Makefile bundles everything into the SRPM:
# the curl-impersonate source plus every dependency archive (vendor-deps.sh),
# with the CMake URLs pointed at the bundled copies. The spec's %build then
# compiles it natively on each target architecture, offline.
#
# To auto-rebuild when PHP is updated, enable "Auto-rebuild" in the COPR
# project settings. This monitors BuildRequires (php-devel) for updates.

# COPR provides outdir, set default for local testing
outdir ?= .

COPR_DIR := $(dir $(abspath $(lastword $(MAKEFILE_LIST))))

# Fetch latest release versions from GitHub
EXT_VERSION := $(shell curl -s https://api.github.com/repos/DigitalCyberSoft/php-curl-cffi/releases/latest | sed -n 's/.*"tag_name": *"v\?\([^"]*\)".*/\1/p')
CURL_IMP_VERSION := $(shell curl -s https://api.github.com/repos/lexiforest/curl-impersonate/releases/latest | sed -n 's/.*"tag_name": *"v\?\([^"]*\)".*/\1/p')

EXT_URL = https://github.com/DigitalCyberSoft/php-curl-cffi/archive/refs/tags/v$(EXT_VERSION).tar.gz
RELEASE := $(shell cat $(CURDIR)/release 2>/dev/null || echo 1)

# Default target for COPR
srpm:
	@echo "=== Starting php-curl-cffi SRPM build ==="
	@echo "Extension version: $(EXT_VERSION)"
	@echo "curl-impersonate version: $(CURL_IMP_VERSION)"
	@echo "Output directory: $(outdir)"

	# Validate versions were detected
	@if [ -z "$(EXT_VERSION)" ]; then \
		echo "ERROR: Could not determine php-curl-cffi version from GitHub"; \
		echo "Ensure the DigitalCyberSoft/php-curl-cffi repo has a release"; \
		exit 1; \
	fi
	@if [ -z "$(CURL_IMP_VERSION)" ]; then \
		echo "ERROR: Could not determine curl-impersonate version from GitHub"; \
		exit 1; \
	fi
	@case "$(CURL_IMP_VERSION)" in \
		1.*) echo "ERROR: curl-impersonate $(CURL_IMP_VERSION) is 1.x; this packaging targets the 2.x CMake build"; exit 1 ;; \
	esac

	# Install SRPM build dependencies (cmake resolves the dependency URLs)
	dnf -y install git rpm-build curl cmake

	# Download PHP extension source
	@echo "=== Downloading php-curl-cffi $(EXT_VERSION) ==="
	curl -fsSL -o php-curl-cffi-$(EXT_VERSION).tar.gz $(EXT_URL) || exit 1

	# Clone curl-impersonate source (not compiled -- built during %build)
	@echo "=== Cloning curl-impersonate $(CURL_IMP_VERSION) ==="
	rm -rf curl-impersonate
	git -c advice.detachedHead=false clone -q --depth=1 --branch v$(CURL_IMP_VERSION) \
		https://github.com/lexiforest/curl-impersonate.git \
		curl-impersonate || exit 1

	# Bundle its build dependencies and point the CMake build at them
	@echo "=== Bundling curl-impersonate build dependencies ==="
	sh $(COPR_DIR)vendor-deps.sh curl-impersonate || exit 1

	# Create curl-impersonate source tarball (with bundled deps, exclude .git)
	@echo "=== Packaging curl-impersonate source ==="
	tar czf curl-impersonate-$(CURL_IMP_VERSION).tar.gz \
		--exclude='.git' \
		curl-impersonate/
	@echo "  curl-impersonate tarball: $$(du -h curl-impersonate-$(CURL_IMP_VERSION).tar.gz | cut -f1)"

	# Generate spec file from the template
	@echo "=== Generating spec file ==="
	@awk -F'|' '$$1 != "" { printf "Provides:       bundled(%s) = %s\n", tolower($$1), $$4 }' \
		curl-impersonate/vendor/deps.list | sed 's/= curl-\([0-9]*\)_\([0-9]*\)_\([0-9]*\)$$/= \1.\2.\3/' \
		> bundled-provides.txt
	@sed -e 's|@EXT_VERSION@|$(EXT_VERSION)|g' \
	    -e 's|@CURL_IMP_VERSION@|$(CURL_IMP_VERSION)|g' \
	    -e 's|@RELEASE@|$(RELEASE)|g' \
	    -e "s|@CHANGELOG_DATE@|$$(LC_ALL=C date '+%a %b %d %Y')|g" \
	    -e '/@BUNDLED_PROVIDES@/{r bundled-provides.txt' -e 'd}' \
	    $(COPR_DIR)php-curl-cffi.spec.in > php-curl-cffi.spec || exit 1
	@if grep -n '@[A-Z_]*@' php-curl-cffi.spec; then echo "ERROR: unreplaced placeholders in spec"; exit 1; fi
	@rm -f bundled-provides.txt
	@echo "Spec file generated"

	# Build SRPM
	@echo "=== Building SRPM ==="
	rpmbuild -bs \
		--define "_sourcedir $$(pwd)" \
		--define "_specdir $$(pwd)" \
		--define "_builddir $$(pwd)" \
		--define "_srcrpmdir $(outdir)" \
		--define "_rpmdir $$(pwd)" \
		php-curl-cffi.spec || exit 1

	@echo "=== SRPM build complete ==="
	ls -la $(outdir)/*.src.rpm

clean:
	@rm -f *.tar.gz *.spec *.src.rpm bundled-provides.txt
	@rm -rf curl-impersonate/ php-curl-cffi-*/

.PHONY: srpm clean
