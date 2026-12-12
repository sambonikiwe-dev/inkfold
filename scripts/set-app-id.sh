#!/bin/sh
set -eu

# Sets Inkfold's bundle ID and Apple team in one place for every target.
# Usage: scripts/set-app-id.sh com.yourcompany.inkfold ABCDE12345
if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <bundle-id> <team-id>" >&2
  exit 1
fi
bundle_id="$1"
team_id="$2"

if ! printf '%s' "$bundle_id" | grep -Eq '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'; then
  echo "\"$bundle_id\" isn't a bundle ID. It looks like com.yourcompany.inkfold." >&2
  exit 1
fi
if ! printf '%s' "$team_id" | grep -Eq '^[A-Z0-9]{10}$'; then
  echo "\"$team_id\" isn't a team ID. It's the 10 letters and digits under Membership at developer.apple.com." >&2
  exit 1
fi

config="$(cd "$(dirname "$0")/.." && pwd)/Config/Signing.xcconfig"
tmp="$config.tmp"
sed -e "s|^INKFOLD_BUNDLE_ID = .*|INKFOLD_BUNDLE_ID = $bundle_id|" \
    -e "s|^INKFOLD_TEAM_ID =.*|INKFOLD_TEAM_ID = $team_id|" "$config" > "$tmp"
mv "$tmp" "$config"
echo "Inkfold now uses bundle ID $bundle_id and team $team_id. Commit Config/Signing.xcconfig."
