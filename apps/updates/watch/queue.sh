#!/bin/sh
# Diun runs this for each new release. The file's "seen" time starts the 7 days.
set -eu
id=$(printf '%s' "$DIUN_ENTRY_IMAGE@$DIUN_ENTRY_DIGEST" | tr -c 'A-Za-z0-9._-' '_')
[ ! -e "/queue/$id.json" ] || exit 0
printf '{"image": "%s", "digest": "%s", "created": "%s", "seen": %s}\n' \
  "$DIUN_ENTRY_IMAGE" "$DIUN_ENTRY_DIGEST" "$DIUN_ENTRY_CREATED" "$(date +%s)" > "/queue/$id.tmp"
mv "/queue/$id.tmp" "/queue/$id.json"
