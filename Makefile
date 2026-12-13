.PHONY: native-test native-app native-dmg

native-test:
	cd macos && swift test

native-app:
	./scripts/build-app.sh

native-dmg:
	./scripts/build-dmg.sh
