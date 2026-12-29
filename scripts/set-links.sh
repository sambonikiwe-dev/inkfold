#!/bin/sh
set -eu

# Sets the privacy policy page and support email that the Library menu opens.
# Usage: scripts/set-links.sh https://yourcompany.com/inkfold/privacy support@yourcompany.com
if [ "$#" -ne 2 ]; then
  echo "Usage: $0 <privacy-policy-page> <support-email>" >&2
  exit 1
fi
page="${1#https://}"
email="$2"

if ! printf '%s' "$page" | grep -Eq '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+(/[A-Za-z0-9._/-]*)?$'; then
  echo "\"$1\" isn't a page Inkfold can open. It looks like https://yourcompany.com/inkfold/privacy." >&2
  exit 1
fi
case "$page" in
  *//*)
    echo "\"$1\" has a double slash in it, which the settings file can't hold." >&2
    exit 1
    ;;
esac
if ! printf '%s' "$email" | grep -Eq '^[A-Za-z0-9._+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'; then
  echo "\"$email\" isn't an email address. It looks like support@yourcompany.com." >&2
  exit 1
fi

config="$(cd "$(dirname "$0")/.." && pwd)/Config/Signing.xcconfig"
tmp="$config.tmp"
sed -e "s|^INKFOLD_PRIVACY_PAGE =.*|INKFOLD_PRIVACY_PAGE = $page|" \
    -e "s|^INKFOLD_SUPPORT_EMAIL =.*|INKFOLD_SUPPORT_EMAIL = $email|" "$config" > "$tmp"
mv "$tmp" "$config"
echo "The Library menu now opens https://$page and writes to $email. Commit Config/Signing.xcconfig."
