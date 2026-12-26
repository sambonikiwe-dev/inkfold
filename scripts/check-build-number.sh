#!/bin/sh
set -eu

# Stops unless the TestFlight build number is a whole number above zero.
# Usage: scripts/check-build-number.sh 12
number="${1-}"
case "$number" in
  ""|0*|*[!0-9]*)
    echo "::error::The build number must be a whole number above zero, such as 12, with no spaces or leading zeros."
    exit 1
    ;;
esac
if [ "${#number}" -gt 18 ]; then
  echo "::error::The build number is too long. Apple allows up to 18 digits."
  exit 1
fi
echo "Build number $number is fine."
