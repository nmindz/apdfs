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
INSTALL ?= install
BIN     := apdfs

SWIFT       := $(NICE) swift
SWIFT_FLAGS := -j $(JOBS) --scratch-path $(SCRATCH)
RELEASE_BIN  = $(shell swift build -c release --scratch-path $(SCRATCH) --show-bin-path)/$(BIN)
# Root needs no sudo; DESTDIR staging into a tree you own can pass SUDO=.
SUDO ?= $(if $(filter 0,$(shell id -u)),,sudo)

.PHONY: help deps build release test lint parity check install uninstall clean

help: ## List targets
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-10s\033[0m %s\n",$$1,$$2}'

deps: ## Verify toolchain (no installs are performed)
	@command -v swift >/dev/null || { echo "swift missing: install Xcode or the Command Line Tools"; exit 1; }
	@command -v jq >/dev/null || echo "note: jq missing; 'parity' needs it for the JSON cases"

build: ## Debug build (default goal)
	$(SWIFT) build $(SWIFT_FLAGS)

release: ## Optimized build
	$(SWIFT) build -c release $(SWIFT_FLAGS)

test: ## Unit tests
	$(SWIFT) test $(SWIFT_FLAGS)

lint: ## Swift's clippy stand-in: any compiler warning fails the gate
	$(SWIFT) build -c release $(SWIFT_FLAGS) -Xswiftc -warnings-as-errors

parity: release ## Compare `apdfs --raw` with /bin/df on this machine
	scripts/parity.sh "$(RELEASE_BIN)"

check: lint test parity ## Every gate: lint, test, parity

# The signed system volume is read-only even as root, so system bin dirs are refused up front.
install: release ## Build as you, then sudo-copy to $(BINDIR) (PREFIX, BINDIR, DESTDIR override)
	@case "$(BINDIR)" in /bin|/sbin|/usr/bin|/usr/sbin|/bin/*|/sbin/*|/usr/bin/*|/usr/sbin/*) \
	  echo "$(BINDIR) is on the sealed, read-only system volume; use PREFIX=/usr/local (default)"; exit 1;; esac
	$(SUDO) $(INSTALL) -d -m 0755 "$(DESTDIR)$(BINDIR)"
	$(SUDO) $(INSTALL) -m 0755 $(if $(SUDO),-o root -g wheel,) "$(RELEASE_BIN)" "$(DESTDIR)$(BINDIR)/$(BIN)"
	@echo "[$(BIN)] installed $(DESTDIR)$(BINDIR)/$(BIN)"
	@case ":$$PATH:" in *":$(BINDIR):"*) ;; *) echo "[$(BIN)] note: $(BINDIR) is not on PATH" ;; esac

uninstall: ## Remove $(BINDIR)/apdfs (sudo)
	$(SUDO) rm -f "$(DESTDIR)$(BINDIR)/$(BIN)"
	@echo "[$(BIN)] removed $(DESTDIR)$(BINDIR)/$(BIN)"

clean: ## Remove the build directory
	rm -rf "$(SCRATCH)"
