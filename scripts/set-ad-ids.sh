#!/bin/sh
set -eu

# Swaps Google's test AdMob IDs for Inkfold's real ones from the AdMob console.
# Usage: scripts/set-ad-ids.sh ca-app-pub-1234567890123456~1234567890 ca-app-pub-1234567890123456/1234567890
if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <admob-app-id> <banner-ad-unit-id>" >&2
  exit 1
fi
app_id="$1"
banner_id="$2"

if ! printf '%s' "$app_id" | grep -Eq '^ca-app-pub-[0-9]{16}~[0-9]{10}$'; then
  echo "\"$app_id\" isn't an AdMob app ID. It looks like ca-app-pub-1234567890123456~1234567890." >&2
  exit 1
fi
if ! printf '%s' "$banner_id" | grep -Eq '^ca-app-pub-[0-9]{16}/[0-9]{10}$'; then
  echo "\"$banner_id\" isn't an ad unit ID. It looks like ca-app-pub-1234567890123456/1234567890." >&2
  exit 1
fi

config="$(cd "$(dirname "$0")/.." && pwd)/Config/Signing.xcconfig"
tmp="$config.tmp"
sed -e "s|^INKFOLD_ADMOB_APP_ID = .*|INKFOLD_ADMOB_APP_ID = $app_id|" \
    -e "s|^INKFOLD_ADMOB_BANNER_ID = .*|INKFOLD_ADMOB_BANNER_ID = $banner_id|" "$config" > "$tmp"
mv "$tmp" "$config"
echo "Inkfold now shows real ads from app $app_id. Commit Config/Signing.xcconfig."
