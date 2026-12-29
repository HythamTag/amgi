#!/bin/bash
# Puts what the simulator has shown so far on a branch. A branch can be fetched
# without a browser login; artifacts cannot. It is called several times in one
# build, so that a build that takes too long still shows what it found.
#
#     publish_shots.sh "<how far the build is>" <result bundles that are new>...
#
# Needs TOKEN and PART, and runs on a Mac of GitHub.
set -u
STAGE=$1
shift

for part in "$@"; do
  BUNDLE="$RUNNER_TEMP/$part.xcresult"
  [ -d "$BUNDLE" ] || continue
  mkdir -p "shots/$part"
  xcrun xcresulttool export attachments --path "$BUNDLE" --output-path "shots/$part" || true
  xcrun xcresulttool get test-results summary --path "$BUNDLE" > "shots/$part/summary.json" || true
  # GitHub refuses files over 100 MB.
  find "shots/$part" -name '*.mp4' -size +40M -delete || true
  find "shots/$part" -name '*.png' -size +200k -exec sips -Z 1600 {} \; > /dev/null || true
done

# What the app was doing when it closed by itself.
for report in ~/Library/Logs/DiagnosticReports/AmgiApp-*.ips; do
  if [ -f "$report" ]; then cp "$report" "shots/crash-$(basename "$report" .ips).txt"; fi
done

OUT="$RUNNER_TEMP/out"
rm -rf "$OUT"
mkdir -p "$OUT"
cp -R shots "$OUT/" 2> /dev/null || true
for log in build.log test.log tour.log phone.log; do
  if [ -f "$log" ]; then gzip -c "$log" > "$OUT/$log.gz"; fi
done
READERS=$(python3 scripts/readers/prepare.py --check > /dev/null 2>&1 && echo there || echo missing)
echo "commit $GITHUB_SHA run $GITHUB_RUN_ID readers $READERS, part $PART, $STAGE" > "$OUT/status.txt"

# Every Mac has a branch of its own, or they would push over each other.
BRANCH=build-tests
if [ "$GITHUB_REF_NAME" = feature/pencil-next ]; then BRANCH=$BRANCH-next; fi
BRANCH=$BRANCH-$PART
cd "$OUT" || exit 1
git init -q -b "$BRANCH"
git config user.name "github-actions"
git config user.email "github-actions@users.noreply.github.com"
git add -A
git commit -q -m "Results for $GITHUB_SHA: $STAGE"
git push -q --force "https://x-access-token:$TOKEN@github.com/$GITHUB_REPOSITORY.git" "$BRANCH"
