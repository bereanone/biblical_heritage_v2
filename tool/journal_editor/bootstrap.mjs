import {isCompleteHtml,openOriginalHtml} from './original_html.mjs';

// Load the rich page editor only for its native fragments. Complete HTML uses
// its own DOM/CSS; parsing it into a different document model loses its design.
if(isCompleteHtml(window.JournalInitial?.html || ''))openOriginalHtml(window.JournalInitial);
else import('./editor.mjs');
