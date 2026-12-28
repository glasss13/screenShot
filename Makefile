NAME=screenShot
ARCH=$(shell uname -m)
SWIFT_BUILD=swift build -c release --arch $(ARCH)
APP=dist/$(NAME).app
STAGED=.build/package/$(ARCH)/$(NAME).app
CONTENTS=$(STAGED)/Contents
.PHONY: build package archive release run test clean
build: package
	mkdir -p dist
	ditto $(STAGED) $(APP)
	codesign --verify --deep --strict $(APP)
	rm -rf $(STAGED)
package:
	$(SWIFT_BUILD)
	rm -rf $(STAGED)
	mkdir -p $(CONTENTS)/MacOS $(CONTENTS)/Resources
	cp "$$($(SWIFT_BUILD) --show-bin-path)/$(NAME)" $(CONTENTS)/MacOS/
	lipo $(CONTENTS)/MacOS/$(NAME) -verify_arch $(ARCH)
	strip -S $(CONTENTS)/MacOS/$(NAME)
	cp Info.plist $(CONTENTS)/
	swift Tools/Icon.swift $(CONTENTS)/Resources/AppIcon.icns
	sh Tools/Sign.sh $(STAGED)
archive: package
	mkdir -p dist
	ditto -c -k --norsrc --keepParent $(STAGED) dist/$(NAME)-$(ARCH).zip
	rm -rf $(STAGED)
release:
	$(MAKE) archive ARCH=arm64
	$(MAKE) archive ARCH=x86_64
	shasum -a 256 dist/$(NAME)-arm64.zip dist/$(NAME)-x86_64.zip
run: build
	open $(APP)
test:
	mkdir -p .build
	swiftc -DSTANDALONE -parse-as-library $(filter-out Sources/$(NAME)/main.swift,$(wildcard Sources/$(NAME)/*.swift)) Tests/$(NAME)Tests/*.swift Tools/Checks.swift -o .build/checks
	.build/checks
clean:
	rm -rf .build dist
