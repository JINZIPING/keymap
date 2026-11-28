# Local, untracked overrides (e.g. SIGN_IDENTITY). See config.mk.example.
-include config.mk

PREFIX ?= $(HOME)/.local
BINDIR ?= $(PREFIX)/bin

# Code-signing identity for the installed binary (name or SHA-1 from
# `security find-identity -v -p codesigning`). "-" means ad-hoc: it works, but macOS
# then forgets the Accessibility permission every time the binary is rebuilt.
SIGN_IDENTITY ?= -

# Single sources of truth live in the Swift code.
VERSION := $(shell sed -n 's/.*static let string = "\(.*\)"/\1/p' Sources/keymap/Support.swift)
BUNDLE_ID := $(shell sed -n 's/.*static let label = "\(.*\)"/\1/p' Sources/keymap/LaunchAgent.swift)

UNIVERSAL := --arch arm64 --arch x86_64
SIGN = codesign --force --options runtime --identifier "$(BUNDLE_ID)" --sign

.PHONY: build test bin install uninstall dist version clean

build:
	swift build -c release

test:
	swift test

bin: build
	install -d "$(BINDIR)"
	install -m 755 "$$(swift build -c release --show-bin-path)/keymap" "$(BINDIR)/keymap"
	$(SIGN) "$(SIGN_IDENTITY)" "$(BINDIR)/keymap"

install: bin
	"$(BINDIR)/keymap" install

# Falls back to plain launchctl when the binary is already gone.
uninstall:
	@if [ -x "$(BINDIR)/keymap" ]; then \
		"$(BINDIR)/keymap" uninstall; \
	else \
		launchctl bootout "gui/$$(id -u)/$(BUNDLE_ID)" 2>/dev/null || true; \
		rm -f "$(HOME)/Library/LaunchAgents/$(BUNDLE_ID).plist"; \
	fi
	rm -f "$(BINDIR)/keymap"

# Universal (arm64 + x86_64), ad-hoc signed release tarball in dist/.
dist:
	swift build -c release $(UNIVERSAL)
	mkdir -p dist
	cp "$$(swift build -c release $(UNIVERSAL) --show-bin-path)/keymap" dist/keymap
	$(SIGN) - dist/keymap
	tar -C dist -czf dist/keymap-$(VERSION)-macos-universal.tar.gz keymap
	rm dist/keymap
	@echo "dist/keymap-$(VERSION)-macos-universal.tar.gz"

version:
	@echo $(VERSION)

clean:
	rm -rf .build dist
