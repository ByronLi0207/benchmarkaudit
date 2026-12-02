R_SCRIPT ?= Rscript
PYTHON ?= python3
NODE ?= node
UV ?= uv
FIGURE_CACHE ?= $(CURDIR)/.build/uv-cache
.DEFAULT_GOAL := all
.NOTPARALLEL:
.PHONY: all runtime test validation verify-demo demo-report figures package check install archive-check browser-check release-check

all: runtime test validation demo-report figures

runtime:
	@$(R_SCRIPT) --vanilla -e 'stopifnot(as.character(getRversion()) == sub("^R=", "", readLines("runtime.lock")[1]))'

test: runtime
	$(R_SCRIPT) --vanilla tools/test.R
	$(PYTHON) -B data-raw/test_extract.py

validation: runtime
	$(R_SCRIPT) --vanilla analysis/run.R

verify-demo:
	$(NODE) tools/verify-demo.cjs

demo-report:
	$(NODE) tools/verify-demo.cjs --write-report

figures:
	@mkdir -p .build/matplotlib
	UV_CACHE_DIR="$(FIGURE_CACHE)" UV_PROJECT_ENVIRONMENT="$(CURDIR)/.build/figure-env" \
	  MPLCONFIGDIR="$(CURDIR)/.build/matplotlib" $(UV) run --project analysis/figures --locked --no-python-downloads \
	  python -B analysis/figures/render.py

package: runtime
	$(R_SCRIPT) --vanilla tools/package.R build

check: runtime
	$(R_SCRIPT) --vanilla tools/package.R check

install: runtime
	$(R_SCRIPT) --vanilla tools/package.R install

archive-check: runtime
	$(R_SCRIPT) --vanilla tools/test-archive.R

browser-check:
	$(NODE) tools/test-chart.cjs

release-check: runtime
	$(R_SCRIPT) --vanilla tools/check-release.R
