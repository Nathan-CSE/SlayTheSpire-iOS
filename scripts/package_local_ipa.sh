#!/bin/sh
# macOS / Linux: package a sideloadable IPA. All options go to package_local_ipa.py (see --help).
exec python3 "$(dirname "$0")/package_local_ipa.py" "$@"
