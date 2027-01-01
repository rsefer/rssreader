CHECKS_DIR := build/checks
BRAND := npx --yes @seferdesign/brand@2026.12.32
export DEVICE_ID SIMULATOR_ID OPEN_SIMULATOR
SUMMARY_SOURCES := rssreader/UI/Detail/ArticleSummaryText.swift \
	rssreader/UI/Detail/ArticleSummaryController.swift \
	rssreader/UI/Web/WebView.swift \
	rssreader/Core/EmbeddedWebNavigationPolicy.swift \
	tests/ArticleSummaryChecks.swift

.PHONY: help dev install install-mac install-iphone send-iphone send-iphone-stop tailnet-capture tailnet-setup tailnet-start tailnet-stop tailnet-status install-simulator screenshots simulators devices build-mac build-ios assets check format test test-unit test-ios test-feed test-summary test-dev

help:
	@printf '%s\n' \
		'make install        Install macOS and iPhone side by side; attempt both even on failure' \
		'make dev            Watch edits, rebuild, and relaunch in the configured simulator' \
		'make install-mac    Build (incremental) and install the Release macOS app' \
		'make install-iphone Build, install, and launch on the configured iPhone' \
		'make send-iphone    Build the iPhone app and serve it on your tailnet: open the printed address on the iPhone and tap Install (no cable, no TestFlight)' \
		'make send-iphone-stop  Stop serving that build' \
		'make tailnet-capture PHONE=<name>  Record the phone pairing details (phone on this LAN)' \
		'make tailnet-setup  Install the Tailscale relay LaunchAgent for remote iPhone installs' \
		'make tailnet-start  Start the relay (tailnet-stop stops it, tailnet-status checks it)' \
		'make install-simulator SIMULATOR_ID=<UDID>  Build, install, and launch in a slimmed Simulator (SLIM_SIMULATOR=0 skips slimming, OPEN_SIMULATOR=0 stays off screen)' \
		'make screenshots    Capture demo-mode screenshots (iPhone, Duo, Mac; light and dark). See scripts/screenshots.sh --help' \
		'make simulators     List available simulators and their identifiers' \
		'make devices        List available devices and their identifiers' \
		'make build-mac      Build Debug for macOS without signing or installing' \
		'make build-ios      Build Debug for iOS Simulator without installing' \
		'make assets         Rebuild the Lucide icons (icons.txt) and the accent color from the brand package' \
		'make check          Check shell syntax, brand literals (no color or SF Symbol literals) and patch whitespace' \
		'make format         Format the Swift sources with swift-format (.swift-format)' \
		'make test           Run the unit tests and all standalone macOS checks' \
		'make test-unit      Run the unit-test target on macOS' \
		'make test-ios       Run the unit-test target in the configured simulator' \
		'make test-feed      Run native feed-scrolling checks' \
		'make test-summary   Run article-summary checks without real-model generation' \
		'make test-dev       Run simulator watcher checks'

# The Mac and iPhone builds use separate derived-data folders, so they run side by side. Each runs to the end even if the
# other fails; output goes to build/logs, and the tail of a failed log is printed.
install:
	@mkdir -p build/logs; status=0; \
		$(MAKE) --no-print-directory install-mac > build/logs/install-mac.log 2>&1 & mac=$$!; \
		$(MAKE) --no-print-directory install-iphone > build/logs/install-iphone.log 2>&1 & ios=$$!; \
		for job in mac:$$mac iphone:$$ios; do \
			name=$${job%%:*}; \
			if wait $${job##*:}; then echo "install-$$name: ok"; \
			else echo "install-$$name: FAILED (build/logs/install-$$name.log)" >&2; tail -n 20 build/logs/install-$$name.log >&2; status=1; fi; \
		done; \
		exit $$status

install-mac:
	./scripts/install_mac.sh

install-iphone:
	./scripts/install_iphone.sh

send-iphone:
	bash ./scripts/ota.sh publish

send-iphone-stop:
	bash ./scripts/ota.sh stop

tailnet-capture:
	./scripts/tailnet.sh capture "$(PHONE)"

tailnet-setup:
	./scripts/tailnet.sh setup

tailnet-start:
	./scripts/tailnet.sh start

tailnet-stop:
	./scripts/tailnet.sh stop

tailnet-status:
	./scripts/tailnet.sh status

screenshots:
	./scripts/screenshots.sh $(ARGS)

install-simulator:
	bash ./scripts/install_simulator.sh

dev:
	python3 ./scripts/dev_simulator.py

simulators:
	xcrun simctl list devices available

devices:
	xcrun devicectl list devices

build-mac:
	xcodebuild -project rssreader.xcodeproj -scheme rssreader -configuration Debug \
		-destination 'platform=macOS' -derivedDataPath build/macos \
		CODE_SIGNING_ALLOWED=NO build

build-ios:
	xcodebuild -project rssreader.xcodeproj -scheme rssreader -configuration Debug \
		-destination 'generic/platform=iOS Simulator' -derivedDataPath build/ios-simulator \
		CODE_SIGNING_ALLOWED=NO build

assets:
	$(BRAND) lucide icons.txt --out rssreader/Lucide.xcassets
	$(BRAND) accent reader --out rssreader/Assets.xcassets

check:
	bash -n scripts/install_mac.sh
	bash -n scripts/install_iphone.sh
	bash -n scripts/ota.sh
	bash -n scripts/install_simulator.sh
	bash -n scripts/load_env.sh
	bash -n scripts/quiet.sh
	bash -n scripts/version.sh
	bash -n scripts/quit_mac.sh
	bash -n scripts/worktree-setup.sh
	bash -n scripts/screenshots.sh
	bash -n scripts/tailnet.sh
	bash -n scripts/tailnet/relay.sh
	python3 -c "import ast, sys; ast.parse(open(sys.argv[1]).read())" scripts/tailnet/tunnel_relay.py
	python3 -c "import ast, sys; ast.parse(open(sys.argv[1]).read())" scripts/dev_simulator.py
	python3 -c "import json; json.load(open('t3.json'))"
	$(BRAND) literals . --kind apple
	git diff --check

format:
	xcrun swift-format format --in-place --configuration .swift-format $$(git ls-files '*.swift')

test: test-unit test-feed test-summary test-dev

test-unit:
	xcodebuild test -project rssreader.xcodeproj -scheme rssreader -configuration Debug \
		-destination 'platform=macOS' -derivedDataPath build/macos CODE_SIGNING_ALLOWED=NO

test-ios:
	@set -e; [ -f .env ] && . ./.env; \
		test -n "$$SIMULATOR_ID" || { echo 'Set SIMULATOR_ID in .env (see make simulators)'; exit 1; }; \
		xcodebuild test -project rssreader.xcodeproj -scheme rssreader -configuration Debug \
			-destination "platform=iOS Simulator,id=$$SIMULATOR_ID" -derivedDataPath build/ios-simulator CODE_SIGNING_ALLOWED=NO

test-dev:
	python3 -m unittest discover -s tests -p '*Checks.py'

test-feed: $(CHECKS_DIR)/feed-scroll-checks
	./$(CHECKS_DIR)/feed-scroll-checks

test-summary: $(CHECKS_DIR)/article-summary-checks
	./$(CHECKS_DIR)/article-summary-checks

$(CHECKS_DIR):
	mkdir -p "$@"

$(CHECKS_DIR)/feed-scroll-checks: rssreader/UI/Feed/FeedSkipTracking.swift tests/FeedScrollChecks.swift | $(CHECKS_DIR)
	swiftc -parse-as-library $^ -o "$@"

$(CHECKS_DIR)/article-summary-checks: $(SUMMARY_SOURCES) rssreader/Resources/Readability.js | $(CHECKS_DIR)
	cp rssreader/Resources/Readability.js $(CHECKS_DIR)/
	swiftc -parse-as-library $(SUMMARY_SOURCES) -o "$@"
