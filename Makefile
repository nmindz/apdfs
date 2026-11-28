# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Evandro Camargo
# apdfs entry points. `make help` lists targets.
# Builds run niced with low parallelism by default; override JOBS=N / NICE= for full speed.
# `make install` builds as you, then copies with sudo into BINDIR (/usr/local/bin, first in /etc/paths).

SHELL := /bin/bash
.DEFAULT_GOAL := build

JOBS    ?= 2
NICE    ?= nice -n 15
SCRATCH ?= .build
PREFIX  ?= /usr/local
BINDIR  ?= $(PREFIX)/bin
MANDIR  ?= $(PREFIX)/share/man
INSTALL ?= install
BIN     := apdfs

SWIFT       := $(NICE) swift
SWIFT_FLAGS := -j $(JOBS) --scratch-path $(SCRATCH)
RELEASE_BIN  = $(shell swift build -c release --scratch-path $(SCRATCH) --show-bin-path)/$(BIN)
# Generated from APDFSCommand by swift-argument-parser's generate-manual, finished by scripts/man.sh.
MAN_RAW     := $(SCRATCH)/plugins/GenerateManual/outputs/$(BIN)/$(BIN).1
MAN_PAGE    := $(SCRATCH)/man/$(BIN).1
MAN_CONFIG  ?= release
# Root needs no sudo; DESTDIR staging into a tree you own can pass SUDO=.
SUDO ?= $(if $(filter 0,$(shell id -u)),,sudo)

.PHONY: help deps build release man test parity check dist install uninstall clean

help: ## List targets
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-10s\033[0m %s\n",$$1,$$2}'

deps: ## Verify toolchain (no installs are performed)
	@command -v swift >/dev/null || { echo "swift missing: install Xcode or the Command Line Tools"; exit 1; }
	@command -v jq >/dev/null || echo "note: jq missing; 'parity' needs it for the JSON cases"

build: ## Debug build and man page (default goal)
	$(SWIFT) build $(SWIFT_FLAGS)
	@$(MAKE) --no-print-directory man MAN_CONFIG=debug

release: ## Optimized build and man page
	$(SWIFT) build -c release $(SWIFT_FLAGS)
	@$(MAKE) --no-print-directory man

man: ## Regenerate $(MAN_PAGE) from the code; fails on any mandoc warning
	@command -v mandoc >/dev/null || { echo "mandoc missing: it ships with macOS"; exit 1; }
	$(SWIFT) package --scratch-path $(SCRATCH) plugin generate-manual --configuration $(MAN_CONFIG) \
	  --authors "Evandro Camargo" --section 1 >/dev/null
	@mkdir -p "$(dir $(MAN_PAGE))"
	scripts/man.sh "$(MAN_RAW)" "$(MAN_PAGE)"
	@echo "[$(BIN)] generated $(MAN_PAGE)"

test: ## Unit tests (warnings are errors, set in Package.swift)
	$(SWIFT) test $(SWIFT_FLAGS)

parity: release ## Compare `apdfs --raw` with /bin/df on this machine
	scripts/parity.sh "$(RELEASE_BIN)"

check: test parity ## Every gate: test, parity

# Packages what `release` built; CI calls it after scripts/set-version.sh, never rebuilding.
dist: ## Release tarball + sha256 in dist/: make dist VERSION=1.2.3
	@test -n "$(VERSION)" || { echo "usage: make dist VERSION=x.y.z"; exit 2; }
	scripts/dist.sh "$(VERSION)" "$(RELEASE_BIN)" "$(MAN_PAGE)" dist

# The signed system volume is read-only even as root, so system bin dirs are refused up front.
install: release ## Build as you, then sudo-copy binary and man page (PREFIX, BINDIR, MANDIR, DESTDIR)
	@case "$(BINDIR)" in /bin|/sbin|/usr/bin|/usr/sbin|/bin/*|/sbin/*|/usr/bin/*|/usr/sbin/*) \
	  echo "$(BINDIR) is on the sealed, read-only system volume; use PREFIX=/usr/local (default)"; exit 1;; esac
	$(SUDO) $(INSTALL) -d -m 0755 "$(DESTDIR)$(BINDIR)"
	$(SUDO) $(INSTALL) -m 0755 $(if $(SUDO),-o root -g wheel,) "$(RELEASE_BIN)" "$(DESTDIR)$(BINDIR)/$(BIN)"
	$(SUDO) $(INSTALL) -d -m 0755 "$(DESTDIR)$(MANDIR)/man1"
	$(SUDO) $(INSTALL) -m 0644 $(if $(SUDO),-o root -g wheel,) "$(MAN_PAGE)" "$(DESTDIR)$(MANDIR)/man1/$(BIN).1"
	@echo "[$(BIN)] installed $(DESTDIR)$(BINDIR)/$(BIN) and $(DESTDIR)$(MANDIR)/man1/$(BIN).1"
	@case ":$$PATH:" in *":$(BINDIR):"*) ;; *) echo "[$(BIN)] note: $(BINDIR) is not on PATH" ;; esac

uninstall: ## Remove the installed binary and man page (sudo)
	$(SUDO) rm -f "$(DESTDIR)$(BINDIR)/$(BIN)" "$(DESTDIR)$(MANDIR)/man1/$(BIN).1"
	@echo "[$(BIN)] removed $(DESTDIR)$(BINDIR)/$(BIN) and $(DESTDIR)$(MANDIR)/man1/$(BIN).1"

clean: ## Remove the build directory
	rm -rf "$(SCRATCH)"
