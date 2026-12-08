# PDF page spacing repair

Unmodified pdfium_flutter 0.1.9 package sources (MIT, LICENSE retained), with only the Apple framework download URL and SHA-256 advanced to the official chromium/7811 build. Keep the existing Dart bindings and SDK requirements. Do not commit generated framework binaries. CocoaPods downloads and verifies the pinned archive.

The previous chromium/7520 framework rebuilds TJ text as Tj and drops original character spacing on *every untouched text object in a changed stream*. This makes deleting a footer corrupt title spacing. Upstream fix: https://pdfium.googlesource.com/pdfium/+/05e4858256a8b18e3c3a550d1b8b1a293f5232a2

Official archive: https://github.com/espresso3389/pdfium-xcframework/releases/tag/v144.0.7811.0-20260502-190206
SHA-256: 948d9257f53f01cbed74b81bb8adc8758e52ac9390751772de7889026d32d5a1

Native regression: delete both footer objects, delete two interior date digits, save/reopen, verify untouched text/font/bounds, Undo and Redo byte checks, stale selection rejection. Partial deletions unsupported by an embedded font fail and discard the private working revision. Mac verified; mobile installation remains unverified. PDF content editing is currently enabled only on Mac.
