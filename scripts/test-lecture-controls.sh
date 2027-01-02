#!/usr/bin/env bash
set -euo pipefail
derived="$1"
SIMULATOR_INFO="$(xcrun simctl list devices available -j | python3 -c '
import json, sys
devices = json.load(sys.stdin)["devices"]
ipads = [item for runtime in devices.values() for item in runtime if item["name"].startswith("iPad")]
if ipads:
    device = next((item for item in ipads if item["name"].startswith("iPad Pro") and "13-inch" in item["name"]), ipads[0])
    print(device["udid"], device["state"])
')"
if [ -z "$SIMULATOR_INFO" ]; then
  echo "iPad simulator not found" >&2
  exit 1
fi
read -r SIMULATOR_ID SIMULATOR_STATE <<< "$SIMULATOR_INFO"
if [ "$SIMULATOR_STATE" != "Booted" ]; then
  xcrun simctl boot "$SIMULATOR_ID"
fi
xcrun simctl bootstatus "$SIMULATOR_ID" -b
APP="$derived/Build/Products/Debug-iphonesimulator/AmgiApp.app"
xcrun simctl install "$SIMULATOR_ID" "$APP"
DATA="$(xcrun simctl get_app_container "$SIMULATOR_ID" com.amgiapp.AmgiApp data)"
PROFILE="$DATA/Library/Application Support/AnkiCollection/default"
LECTURES="$DATA/Documents/Subjects/Reinforcement Learning/Lectures"
mkdir -p "$PROFILE" "$LECTURES" test-results
cp AmgiApp/Tests/Fixtures/demo.anki2 "$PROFILE/collection.anki2"
cp "AmgiApp/Tests/Fixtures/Policy Gradients."* "$LECTURES/"
RESULT_BUNDLE="$TMPDIR/AmgiLectureControls-$$.xcresult"
keep_result() {
  xcrun simctl shutdown "$SIMULATOR_ID" || true
  if [ -d "$RESULT_BUNDLE" ]; then
    ditto -c -k --keepParent "$RESULT_BUNDLE" test-results/AmgiLectureControls.zip
  fi
}
trap keep_result EXIT
tests=(
  AmgiAppTests/PickTests/aTapPicksJustTheOutlineAroundOneEquation
  AmgiAppTests/PickTests/narrowFramesKeepTheirOwnHitAreaAfterResizing
  AmgiAppTests/PickTests/nestedFramesAndCrossingInkHaveSeparateTargets
  AmgiAppTests/PickTests/fourSidesResizeTogetherWithoutTakingTheWriting
  AmgiAppTests/PickTests/resizingAnOutlineLeavesTheFormulaAndNeighbourAlone
  AmgiAppTests/PickTests/aBoxTakesWhatItEncloses
  AmgiAppTests/PickTests/aLoopTakesOnlyWhatIsInIt
  AmgiAppTests/PickTests/aWordLiftsAlone
  AmgiAppTests/PickTests/aFormulaLiftsWhole
  AmgiAppTests/PickTests/writingGuideStraightensAWholeLine
  AmgiAppTests/PickTests/autoAlignmentJoinsAngledLettersWhileKeepingTheOtherRow
  AmgiAppTests/PickTests/writingHelpTogglesActWhenThePenLifts
  AmgiAppTests/PickTests/smoothingPreservesEndpointsAndReducesJitter
  AmgiAppTests/AskPlaceTests
  AmgiAppTests/VideoPlaceTests
  AmgiAppTests/VideoDockTests
  AmgiAppTests/AskModelTests
  AmgiAppTests/PenRestTests/repeatedReadingGroupsTheSameInkIntoTheSameRows
  AmgiAppTests/PenRestTests/twoColumnsAreNotOneRow
  AmgiAppTests/AssistantTests
  AmgiAppTests/WritingPreviewTests
  AmgiAppTests/OwnWritingTests/itWorksWhenNewWritingStaysAsItIs
  AmgiAppTests/VideoTests/anOpenVideoRefreshesItsSubtitlesWithoutReplacingThePlayerItem
  AmgiAppUITests/ScreenTourUITests/testLectureFullscreenAndRightTranscript
  AmgiAppUITests/ScreenTourUITests/testAskPanelBesideVideo
)
options=()
suites=()
for test in "${tests[@]}"; do
  options+=("-only-testing:$test")
  suite="${test#*/}"
  suites+=("${test%%/*}/${suite%%/*}")
done
xcodebuild test-without-building \
  -workspace AmgiApp/AmgiApp.xcworkspace \
  -scheme AmgiApp \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
  -derivedDataPath "$derived" \
  -resultBundlePath "$RESULT_BUNDLE" \
  -parallel-testing-enabled NO \
  -test-timeouts-enabled YES \
  -maximum-test-execution-time-allowance 180 \
  "${options[@]}"
python3 scripts/check-test-result.py "$RESULT_BUNDLE" "${suites[@]}"
