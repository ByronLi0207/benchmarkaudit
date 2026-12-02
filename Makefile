R_SCRIPT ?= Rscript
NODE ?= node
.DEFAULT_GOAL := all
.NOTPARALLEL:
.PHONY: all runtime test validation verify-demo package check install

all: runtime test validation verify-demo

runtime:
	@$(R_SCRIPT) --vanilla -e 'stopifnot(as.character(getRversion()) == sub("^R=", "", readLines("runtime.lock")[1]))'

test: runtime
	$(R_SCRIPT) --vanilla tools/test.R

validation: runtime
	$(R_SCRIPT) --vanilla analysis/run.R

verify-demo: validation
	$(NODE) tools/verify-demo.cjs

package: runtime
	$(R_SCRIPT) --vanilla tools/package.R build

check: runtime
	$(R_SCRIPT) --vanilla tools/package.R check

install: runtime
	$(R_SCRIPT) --vanilla tools/package.R install
