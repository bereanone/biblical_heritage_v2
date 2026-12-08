#!/bin/sh
# Runs on the embedded copy only, immediately before Xcode signs Runner.
set -eu
mode="${STUDYBIBLE_CONTENT_MODE:-bundled}"
case "$mode" in
  bundled) exit 0 ;;
  bridge|split) ;;
  *) echo "Unknown STUDYBIBLE_CONTENT_MODE: $mode" >&2; exit 1 ;;
esac
: "${STUDYBIBLE_CONTENT_OBJECTS:?Set the publisher object staging directory}"
: "${STUDYBIBLE_CONTENT_URL:?Set the publisher object HTTPS base URL}"
framework="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH/App.framework"
work=$(mktemp -d "$TARGET_TEMP_DIR/publisher-content.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
set -- "$BUILT_PRODUCTS_DIR/App.framework/flutter_assets" "$work/flutter_assets" "$STUDYBIBLE_CONTENT_OBJECTS" --base-url "$STUDYBIBLE_CONTENT_URL"
if [ "$mode" = bridge ]; then set -- "$@" --bridge; fi
/usr/bin/python3 "$SRCROOT/../tool/stage_publisher_content.py" "$@"
# The Flutter build product remains intact for a later full/offline build.
/usr/bin/rsync -a --delete "$work/flutter_assets/" "$framework/flutter_assets/"
if [ "${CODE_SIGNING_ALLOWED:-YES}" = YES ]; then
  /usr/bin/codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" --preserve-metadata=identifier,flags "$framework"
fi
