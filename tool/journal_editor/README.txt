Journal editor (local, offline)

Build: npm ci --ignore-scripts && npm run build
Tests: npm test
The generated assets/journal/editor.js and its license files are bundled by Flutter.
No network service, CDN, localStorage or browser database is used at runtime.
The existing JournalRepository remains the sole persistence owner.

Uses the same pinned Tiptap extensions as the user's Fold&Print editor. The
paragraph spacing/indentation and find/replace approach was adapted from that
project. Fold&Print files were read only; booklet templates are not included.

Bridge: JournalInitial contains HTML and selection/scroll state. Journal channel
reports ready, paste requests, or {html,position}. journalSnapshot returns a
synchronous snapshot; pasteJournalText inserts literal text; insertJournalLink
adds a citation. Opening a document preserves its original serialized HTML until
an editing transaction occurs. Older text-offset positions are accepted; new
positions use the editor's document offsets. On Mac the editor's context menu
uses the same clipboard commands as the toolbar. Other platforms use their
native editing menu. HTML passes through DOMPurify plus a style allowlist.

Toolbar: primary writing controls plus a collapsible More section. Every button
has an accessible name and an in-page hover/focus description; touch controls
are at least 44px. Phone Write/Sources and desktop split layout are owned by
JournalScreen, not this module. No Promises, quarterly, library or tag data is
modified here.

Release validation still requires installed Mac visual testing and physical
phone/tablet keyboard, long-press, selection and layout checks. jsdom tests do
not establish native WebView interaction or printing fidelity.
