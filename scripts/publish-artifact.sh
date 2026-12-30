#!/usr/bin/env bash
set -euo pipefail

# Temporary publisher for an already-built Actions artifact. The token is
# supplied through the workflow's UNIXNU_UNIQUE_CHIP_ID secret for this run.
REPO="EvonFeng/UniXNU-sheng"
ARTIFACT_ID="18199608414"
TOTAL=14045813569
CHUNK=1800000000
TAG="artifact-52646872131-macos15"

: "${UNIXNU_UNIQUE_CHIP_ID:?UNIXNU_UNIQUE_CHIP_ID must contain the publisher token}"
export GH_TOKEN="$UNIXNU_UNIQUE_CHIP_ID"
GH_TOKEN="$UNIXNU_UNIQUE_CHIP_ID"

command -v gh >/dev/null || { echo "gh is not installed on the runner" >&2; exit 1; }
command -v curl >/dev/null || { echo "curl is not installed on the runner" >&2; exit 1; }

WORK=$(mktemp -d)
cd "$WORK"
echo "publisher workspace: $WORK"
echo "runner: $(uname -m)"

if ! gh release view "$TAG" --repo "$REPO" >/dev/null 2>&1; then
  gh release create "$TAG" --repo "$REPO" \
    --title "UniXNU-sheng macOS artifact 52646872131" \
    --notes "Raw Actions artifact sheng-macos-27-16k split into 1.8 GB parts for faster download. Reassemble with part-00..part-07 and verify manifest.txt." \
    --latest=false
fi

: > manifest.txt
offset=0
index=0
while [ "$offset" -lt "$TOTAL" ]; do
  end=$((offset + CHUNK - 1))
  if [ "$end" -ge "$TOTAL" ]; then end=$((TOTAL - 1)); fi
  part=$(printf "part-%02d" "$index")
  expected=$((end - offset + 1))
  echo "downloading $part: bytes $offset-$end ($expected bytes)"

  success=0
  for attempt in 1 2 3 4 5; do
    signed_url=$(curl -sS -o /dev/null -w '%{redirect_url}' \
      -H "Authorization: Bearer $GH_TOKEN" \
      -H 'Accept: application/vnd.github+json' \
      "https://api.github.com/repos/$REPO/actions/artifacts/$ARTIFACT_ID/zip")
    if [ -z "$signed_url" ]; then
      echo "no signed URL (attempt $attempt)"
      sleep 5
      continue
    fi
    if curl -fL --retry 3 --retry-delay 5 --connect-timeout 20 \
      -r "${offset}-${end}" -o "$part" "$signed_url"; then
      success=1
      break
    fi
    rm -f "$part"
    sleep 5
  done
  if [ "$success" -ne 1 ]; then
    echo "failed to download $part" >&2
    exit 1
  fi

  actual=$(stat -f%z "$part" 2>/dev/null || stat -c%s "$part")
  if [ "$actual" -ne "$expected" ]; then
    echo "size mismatch for $part: got $actual, expected $expected" >&2
    exit 1
  fi

  shasum -a 256 "$part" | awk '{print $1 "  " $2}' >> manifest.txt
  gh release upload "$TAG" "$part" --repo "$REPO" --clobber
  rm -f "$part"

  offset=$((end + 1))
  index=$((index + 1))
done

printf 'TOTAL %s\n' "$TOTAL" >> manifest.txt
gh release upload "$TAG" manifest.txt --repo "$REPO" --clobber
echo "PUBLISH_DONE tag=$TAG parts=$index"
