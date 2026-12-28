NAME := Risha
SCHEME := Risha
PLATFORMS := iphoneos maccatalyst

TMP := $(TMPDIR)/$(NAME)

.PHONY: all clean $(PLATFORMS)

all: $(PLATFORMS)

clean:
	rm -rf $(TMP)
	rm -rf packages
	rm -rf Payload

$(PLATFORMS):
	rm -rf _build
	./SharedGroupsFix/build.sh
	./FilePickerFix/build.sh

	@if [ "$@" = "iphoneos" ]; then \
		DEST="generic/platform=iOS"; \
	else \
		DEST="generic/platform=macOS,variant=Mac Catalyst"; \
	fi; \
	xcodebuild \
		-project Risha.xcodeproj \
		-scheme $(SCHEME) \
		-configuration Release \
		-destination "$$DEST" \
		-derivedDataPath $(TMP)/$@ \
		-skipPackagePluginValidation \
		CODE_SIGNING_ALLOWED=NO \
		ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES=NO \
		$(XCODE_SETTINGS)

	mkdir -p _build/Payload
	cp -R _build/Applications/*.app _build/Payload/Risha.app
	chmod -R 0755 _build/Payload/Risha.app
	@if [ "$@" = "iphoneos" ]; then \
		codesign --force --sign - --timestamp=none _build/Payload/Risha.app; \
	else \
		codesign --force --sign - --timestamp=none --entitlements "Risha/Supporting Files/Risha-Catalyst.entitlements" _build/Payload/Risha.app; \
	fi;

	mkdir -p packages

	@if [ "$@" = "iphoneos" ]; then \
		ditto -c -k --sequesterRsrc --keepParent _build/Payload "packages/Risha.ipa"; \
	else \
		ditto -c -k --sequesterRsrc --keepParent _build/Payload/Risha.app "packages/Risha_Catalyst.zip"; \
	fi
