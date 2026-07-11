APP_NAME = League of Legends Mouse Aid
BINARY   = LoLMouseAid
SRC      = main.swift
APP_BUNDLE = $(APP_NAME).app
APP_MACOS  = $(APP_BUNDLE)/Contents/MacOS
APP_CONT   = $(APP_BUNDLE)/Contents

.PHONY: build app clean run

build:
	swiftc -O -o $(BINARY) $(SRC) \
		-framework Cocoa \
		-framework ApplicationServices

app: build
	mkdir -p "$(APP_MACOS)"
	cp $(BINARY) "$(APP_MACOS)/$(BINARY)"
	cp Info.plist "$(APP_CONT)/Info.plist"
	@echo "✅ Built: $(APP_BUNDLE)"

run: build
	./$(BINARY)

clean:
	rm -rf $(BINARY) "$(APP_BUNDLE)"
