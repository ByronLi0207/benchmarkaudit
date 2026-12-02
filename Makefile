R_SCRIPT ?= Rscript
NODE ?= node
UV ?= uv
FIGURE_CACHE ?= $(CURDIR)/.build/uv-cache
PYTHON_INSTALL ?= $(CURDIR)/.build/uv-python
FIGURE_PYTHON := $(shell sed -n 's/^FIGURE_PYTHON=//p' runtime.lock)
PYTHON ?= $(UV) run --no-project --python "$(FIGURE_PYTHON)" python
UV_ENV = UV_CACHE_DIR="$(FIGURE_CACHE)" UV_PYTHON_INSTALL_DIR="$(PYTHON_INSTALL)"
# Figure text and demo labels contain non-ASCII characters (degree sign,
# middle dot). Build under a UTF-8 locale even when the calling shell uses
# the C locale, so rebuilt outputs match the committed ones.
UTF8_LOCALE := $(shell locale -a 2>/dev/null | grep -i -m1 -E '^en_US\.utf-?8$$' || locale -a 2>/dev/null | grep -i -m1 -E '^C\.utf-?8$$')
ifneq ($(UTF8_LOCALE),)
export LC_ALL := $(UTF8_LOCALE)
endif

.DEFAULT_GOAL := all
.NOTPARALLEL:
.PHONY: all runtime test validation verify-demo demo-report figures package check install archive-check browser-check release-check

all: runtime test validation demo-report figures verify-demo

runtime:
	@$(R_SCRIPT) --vanilla -e 'stopifnot(as.character(getRversion()) == sub("^R=", "", readLines("runtime.lock")[1]))'

test: runtime
	$(R_SCRIPT) --vanilla tools/test.R
	$(UV_ENV) $(PYTHON) -B data-raw/test_extract.py

validation: runtime
	$(R_SCRIPT) --vanilla analysis/run.R

verify-demo:
	$(NODE) tools/verify-demo.cjs

demo-report:
	$(NODE) tools/verify-demo.cjs --write-report

figures:
	@mkdir -p .build/matplotlib
	$(UV_ENV) UV_PROJECT_ENVIRONMENT="$(CURDIR)/.build/figure-env" \
	  MPLCONFIGDIR="$(CURDIR)/.build/matplotlib" $(UV) run --project analysis/figures --locked --python "$(FIGURE_PYTHON)" \
	  python -B analysis/figures/render.py

package:
	$(R_SCRIPT) --vanilla tools/package.R build

check:
	$(R_SCRIPT) --vanilla tools/package.R check

install:
	$(R_SCRIPT) --vanilla tools/package.R install

archive-check:
	$(R_SCRIPT) --vanilla tools/test-archive.R

browser-check:
	$(NODE) tools/test-chart.cjs

release-check: runtime
	$(R_SCRIPT) --vanilla tools/check-release.R
