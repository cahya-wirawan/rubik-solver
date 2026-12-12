# One command per build (Implementation Plan S0-01). Run `make help` for the list.

BUILD_DIR ?= build
VERSION := $(shell cat VERSION)
BUILD_NUMBER ?= 1
# Uploads need a build number higher than any earlier upload: default to the commit count.
ARCHIVE_BUILD_NUMBER ?= $(shell git rev-list --count HEAD)
ARCHIVE := $(BUILD_DIR)/RubikSolver.xcarchive
IOS_DESTINATION ?= platform=iOS Simulator,id=$(shell python3 scripts/pick_simulator.py)
XCODEBUILD := xcodebuild -project ios/RubikSolver.xcodeproj -scheme RubikSolver \
	-derivedDataPath $(BUILD_DIR)/ios CURRENT_PROJECT_VERSION=$(BUILD_NUMBER) CODE_SIGNING_ALLOWED=NO

.PHONY: release-build archive upload help all opencv opencv-size core core-sanitize oracle oracle-compare solver-corpus fixtures tokens tokens-check strings strings-check swift-test ios ios-build ios-project store-screenshots app-icon size-check privacy-check sounds recordings-check clean

help:
	@echo "make opencv         build the pinned minimal OpenCV into deps/opencv (once; later runs check it)"
	@echo "make opencv-size    size-check, plus the app with all of OpenCV force-loaded (S3-01 upper bound)"
	@echo "make core           build the C++ core and run its tests"
	@echo "make core-sanitize  same, with AddressSanitizer and UBSan"
	@echo "make oracle         run the independent move oracle's tests"
	@echo "make oracle-compare build the core and compare its moves with the oracle (200 random states)"
	@echo "make recordings-check  scan recording manifests, held-out pin and recording fixtures (docs/scan-recordings.md)"
	@echo "make solver-corpus  Release CLI: solve spec/fixtures/solver-corpus.txt, replay with the oracle, report per group"
	@echo "make fixtures       regenerate spec/fixtures/{moves,cubies,validation,solver-corpus,fix-corpus}.txt from the oracle"
	@echo "make tokens         regenerate ios/RubikSolver/Generated/Tokens.swift from spec/tokens"
	@echo "make tokens-check   validate tokens (contrast rules) and check the generated Swift is current"
	@echo "make strings        regenerate the String Catalog and Strings.swift from spec/strings"
	@echo "make sounds         regenerate ios/RubikSolver/Sounds/*.wav (synthesized turn click and solved chime)"
	@echo "make strings-check  validate strings (all languages present) and check generated files are current"
	@echo "make swift-test     build and test the Swift package (core + wrapper) on macOS"
	@echo "make ios            generate the Xcode project, build the app, run its tests on a simulator"
	@echo "make ios-build      generate the Xcode project and build the app only"
	@echo "make store-screenshots  every screen state in both themes on a 6.9-inch simulator, into build/store-screenshots"
	@echo "make app-icon       redraw the app icon from the tokens (scripts/make_app_icon.swift)"
	@echo "make size-check     Release device build, then its size against the 75 MB budget (TDD §10)"
	@echo "make privacy-check  the privacy manifest declares exactly the required-reason APIs in use"
	@echo "make release-build  build the Release configuration for devices, unsigned (compile check)"
	@echo "make archive        signed Release archive (needs ios/Config/Signing.local.xcconfig)"
	@echo "make upload         export the archive and upload it to App Store Connect"
	@echo "make all            everything above except archive and upload"
	@echo "make clean          remove build output and the generated Xcode project"

all: opencv core core-sanitize oracle oracle-compare tokens-check swift-test ios

# OpenCV for the scanner (D-017): the host build for CMake everywhere, plus the xcframework
# for the Swift package and the app on macOS. Rebuilds only when the pin or options change.
opencv:
	python3 scripts/build_opencv.py host
ifeq ($(shell uname),Darwin)
	python3 scripts/build_opencv.py apple
endif

core: opencv
	cmake -S core -B $(BUILD_DIR)/core -DCMAKE_BUILD_TYPE=Debug
	cmake --build $(BUILD_DIR)/core -j
	ctest --test-dir $(BUILD_DIR)/core --output-on-failure

core-sanitize: opencv
	cmake -S core -B $(BUILD_DIR)/core-sanitize -DCMAKE_BUILD_TYPE=Debug -DRUBIK_SANITIZE=ON
	cmake --build $(BUILD_DIR)/core-sanitize -j
	ctest --test-dir $(BUILD_DIR)/core-sanitize --output-on-failure

oracle:
	python3 -m unittest discover -s oracle

oracle-compare: core
	python3 scripts/compare_core_oracle.py $(BUILD_DIR)/core/rubik

# Scan recordings (S3-05): the committed manifests, the held-out pin and the recording fixtures
# (run through the CLI). Needs no local recordings.
recordings-check: core
	python3 scripts/scan_recordings.py check --cli $(BUILD_DIR)/core/rubik

# Desktop corpus check (S1-05); not in CI (S1-07 adds a nightly job).
solver-corpus: opencv
	cmake -S core -B $(BUILD_DIR)/core-release -DCMAKE_BUILD_TYPE=Release -DRUBIK_BUILD_TESTS=OFF
	cmake --build $(BUILD_DIR)/core-release -j --target rubik
	python3 scripts/solve_corpus.py $(BUILD_DIR)/core-release/rubik --budget-ms 2000 --max-length 21 --fallback-length 22 $(SOLVER_CORPUS_ARGS)
	$(BUILD_DIR)/core-release/rubik fix-bench < spec/fixtures/fix-corpus.txt

fixtures:
	python3 oracle/rubik_oracle.py fixtures > spec/fixtures/moves.txt
	python3 oracle/rubik_oracle.py cubie-fixtures > spec/fixtures/cubies.txt
	python3 oracle/rubik_oracle.py validation-fixtures > spec/fixtures/validation.txt
	python3 oracle/rubik_oracle.py corpus > spec/fixtures/solver-corpus.txt
	python3 oracle/rubik_oracle.py fix-corpus > spec/fixtures/fix-corpus.txt

tokens:
	python3 scripts/generate_tokens.py

sounds:
	python3 scripts/make_sounds.py

tokens-check:
	python3 -m unittest discover -s scripts

strings:
	python3 scripts/generate_strings.py

strings-check: tokens-check

swift-test: opencv
	swift test

# MARKETING_VERSION comes from VERSION (docs/VERSIONING.md); the xcconfig is generated.
ios/Config/Version.xcconfig: VERSION
	@mkdir -p ios/Config
	@printf '// Generated from VERSION by make. Do not edit.\nMARKETING_VERSION = %s\n' "$(VERSION)" > $@

ios-project: ios/Config/Version.xcconfig opencv
	cd ios && xcodegen generate --quiet

ios-build: ios-project
	$(XCODEBUILD) -destination 'generic/platform=iOS Simulator' build

# RESULT_BUNDLE=path keeps the result bundle (screenshots of ScreenStatesUITests); CI uploads it.
# TEST_RETRIES=1 runs a failed test once more (CI only: its simulator's accessibility audits
# time out and its runner occasionally dies); a test that fails twice still fails the run.
ios: ios-project
	$(if $(RESULT_BUNDLE),rm -rf $(RESULT_BUNDLE))
	$(XCODEBUILD) -destination '$(IOS_DESTINATION)' $(if $(RESULT_BUNDLE),-resultBundlePath $(RESULT_BUNDLE)) \
		$(if $(TEST_RETRIES),-retry-tests-on-failure -test-iterations $(shell echo $$(($(TEST_RETRIES)+1)))) test

# App Store screenshots: the screen-state UI test on the largest iPhone simulator. Pick the
# ones to upload from build/store-screenshots (6.9-inch, 1320x2868).
STORE_DEVICE ?= iPhone 17 Pro Max
store-screenshots: ios-project
	rm -rf $(BUILD_DIR)/store-screenshots
	TEST_RUNNER_SCREENSHOTS_DIR=$(abspath $(BUILD_DIR))/store-screenshots \
		$(XCODEBUILD) -destination 'platform=iOS Simulator,name=$(STORE_DEVICE)' test \
		-only-testing:RubikSolverUITests/ScreenStatesUITests
	@ls $(BUILD_DIR)/store-screenshots | wc -l

app-icon:
	swift scripts/make_app_icon.swift ios/RubikSolver/Assets.xcassets/AppIcon.appiconset/AppIcon.png

size-check: release-build
	python3 scripts/size_check.py $(BUILD_DIR)/ios-release/Build/Products/Release-iphoneos/RubikSolver.app

# Upper bound for the scanner's OpenCV cost (S3-01): link every object of the iOS slice, so
# dead stripping cannot hide code that S3-02 will start to use (dead stripping is off, so the
# app code is not stripped either: this overstates the cost).
OPENCV_IOS_LIB := $(abspath deps/opencv/OpenCV.xcframework/ios-arm64/libopencv.a)
opencv-size: size-check
	xcodebuild -project ios/RubikSolver.xcodeproj -scheme RubikSolver -configuration Release \
		-derivedDataPath $(BUILD_DIR)/ios-release-opencv -destination 'generic/platform=iOS' \
		CODE_SIGNING_ALLOWED=NO DEAD_CODE_STRIPPING=NO \
		'OTHER_LDFLAGS=$$(inherited) -Wl,-force_load,$(OPENCV_IOS_LIB)' build
	python3 scripts/size_check.py $(BUILD_DIR)/ios-release-opencv/Build/Products/Release-iphoneos/RubikSolver.app

privacy-check:
	python3 scripts/check_privacy_manifest.py

release-build: ios-project
	xcodebuild -project ios/RubikSolver.xcodeproj -scheme RubikSolver -configuration Release \
		-derivedDataPath $(BUILD_DIR)/ios-release -destination 'generic/platform=iOS' \
		CODE_SIGNING_ALLOWED=NO build

archive: ios-project
	@test -f ios/Config/Signing.local.xcconfig || \
		(echo "error: create ios/Config/Signing.local.xcconfig first (docs/apple-setup.md)" && exit 1)
	xcodebuild -project ios/RubikSolver.xcodeproj -scheme RubikSolver -configuration Release \
		-destination 'generic/platform=iOS' -archivePath $(ARCHIVE) \
		CURRENT_PROJECT_VERSION=$(ARCHIVE_BUILD_NUMBER) -allowProvisioningUpdates archive

upload:
	@test -d $(ARCHIVE) || (echo "error: run make archive first" && exit 1)
	xcodebuild -exportArchive -archivePath $(ARCHIVE) -exportOptionsPlist ios/ExportOptions.plist \
		-exportPath $(BUILD_DIR)/export -allowProvisioningUpdates

clean:
	rm -rf $(BUILD_DIR) .build ios/RubikSolver.xcodeproj ios/Config/Version.xcconfig
