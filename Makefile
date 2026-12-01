APP     := build/emdi.app
APPEX   := $(APP)/Contents/PlugIns/emdiQL.appex
DEST    := /Applications/emdi.app
LSREG   := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
VERSION := $(shell /usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
ENT     := Resources/QuickLook/emdiQL.entitlements

# Release signing. Put these in an untracked local.mk:
#   SIGN_ID        := Developer ID Application: Your Name (ABCDE12345)
#   NOTARY_PROFILE := emdi-notary    # from `xcrun notarytool store-credentials`
-include local.mk

# `make app` builds for this Mac, signed with SIGN_ID if set (else ad-hoc); `make release` overrides these.
BUILD_FLAGS := -c release
SIGN        := $(or $(SIGN_ID),-)

.PHONY: app install default release clean run

app:
	swift build $(BUILD_FLAGS)
	$(eval BIN := $(shell swift build $(BUILD_FLAGS) --show-bin-path))
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources $(APPEX)/Contents/MacOS $(APPEX)/Contents/Resources
	cp $(BIN)/emdi $(APP)/Contents/MacOS/
	cp Resources/Info.plist $(APP)/Contents/
	cp Resources/style.css Resources/highlight.min.js LICENSE THIRD_PARTY_NOTICES.md $(APP)/Contents/Resources/
	cp $(BIN)/emdiQL $(APPEX)/Contents/MacOS/
	cp Resources/QuickLook/Info.plist $(APPEX)/Contents/
	cp Resources/style.css Resources/highlight.min.js $(APPEX)/Contents/Resources/
	codesign --force --sign "$(SIGN)" $(SIGN_FLAGS) --entitlements $(ENT) $(APPEX)
	codesign --force --sign "$(SIGN)" $(SIGN_FLAGS) $(APP)

run: app
	open -a $(abspath $(APP)) $(or $(FILE),README.md)

install: app
	rm -rf $(DEST)
	cp -R $(APP) $(DEST)
	$(LSREG) -f $(DEST)
	pluginkit -a $(DEST)/Contents/PlugIns/emdiQL.appex
	qlmanage -r >/dev/null 2>&1 || true

default: install
	$(DEST)/Contents/MacOS/emdi --set-default

# Universal binary, Developer ID + hardened runtime, notarized and stapled → build/emdi-<version>.zip
release:
	@test -n "$(SIGN_ID)" || { echo "Set SIGN_ID and NOTARY_PROFILE in local.mk"; exit 1; }
	$(MAKE) app BUILD_FLAGS="-c release --arch arm64 --arch x86_64" \
	            SIGN="$(SIGN_ID)" SIGN_FLAGS="--options runtime --timestamp"
	codesign --verify --deep --strict $(APP)
	ditto -c -k --keepParent $(APP) build/notarize.zip
	xcrun notarytool submit build/notarize.zip --keychain-profile "$(NOTARY_PROFILE)" --wait
	xcrun stapler staple $(APP)
	rm build/notarize.zip
	ditto -c -k --keepParent $(APP) build/emdi-$(VERSION).zip
	spctl --assess --type execute -v $(APP)
	@echo "→ build/emdi-$(VERSION).zip"

clean:
	rm -rf .build build
