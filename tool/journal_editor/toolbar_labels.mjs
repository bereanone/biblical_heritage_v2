// Compact Journal toolbar. One permanent row holds the icon tools plus a few
// labeled family buttons (Text, Paragraph, Insert, Table, Tags). A family's
// tools pop up as a floating strip over the top of the page, so they take no
// permanent space; the strip closes when typing starts, when its button is
// tapped again, or on Escape. Rows slide side to side instead of wrapping.

export const familyLabel={text:'Text',paragraph:'Paragraph',insert:'Insert',table:'Table',tags:'Tags'};

export function familyButtonMarkup(id,label,iconMarkup){
  const name=familyLabel[id] || label;
  return `<button type="button" class="primary-tool-icon family-toggle" id="${id}-tools-toggle" `+
    `aria-expanded="false" aria-controls="${id}-tools" aria-label="${label} tools">`+
    `${iconMarkup}<span class="family-label" aria-hidden="true">${name}</span></button>`;
}

export const toolbarLabelCSS=`
#tools button{-webkit-touch-callout:none}
body #tools,body.journal-typing #tools{max-height:none;overflow:visible}
#tools :is(#primary-tools,.family-panel>.row){flex-wrap:nowrap;overflow-x:auto;overflow-y:hidden;
  overscroll-behavior-x:contain;-webkit-overflow-scrolling:touch;scrollbar-width:thin}
#tools :is(#primary-tools,.family-panel>.row,.group)>*{flex:none}
#tools .group{flex-wrap:nowrap}
/* Any row wider than the screen shows a shift button at the edge that still
   hides tools; pressing it moves the row and the opposite button appears, so
   nothing has to be dragged. */
#tools .scroll-hint:not([hidden]){display:flex;flex:none;min-width:30px;min-height:0;color:var(--accent)}
#tools .scroll-hint.scroll-left{order:-2}#tools .scroll-hint.scroll-right{order:99}
#primary-tools .family-toggle{display:inline-flex;align-items:center;gap:4px;width:auto;padding:3px 8px;white-space:nowrap}
#primary-tools .family-toggle svg{flex:none}
.family-label{font:600 12px system-ui,-apple-system,sans-serif}
@media(max-width:519px){#primary-tools .family-toggle{padding:3px 6px}.family-label{font-size:11px}}
/* The open family floats over the page instead of pushing it down. */
#tools .family-panel{position:absolute;left:0;right:0;top:100%;margin:0;padding:5px 6px;
  background:var(--toolbar);border-bottom:1px solid var(--outline);box-shadow:0 6px 14px rgba(0,0,0,.18);
  z-index:6;max-height:min(40vh,260px);max-height:min(40dvh,260px);overflow-y:auto;overscroll-behavior:contain}
#tools .family-panel>.row+.row{margin-top:5px}
/* Cursor-arrow buttons help place the caret by touch. With a mouse or
   trackpad (Mac) the keyboard's arrow keys do the same, so hide them there. */
@media(hover:hover) and (pointer:fine){#primary-tools .group:has(#caret-left){display:none}}
/* Bold, Italic and Underline lead the Text strip where it has to slide. */
@media(max-width:519px){#text-tools>.row>.group:has(#bold){order:-1}}
`;

// Typing in the page or pressing Escape puts the open family strip away.
export function enableFamilyAutoClose({editorDom,isOpen,close}){
  editorDom.addEventListener('keydown',event=>{
    if(!isOpen() || event.metaKey || event.ctrlKey || event.altKey)return;
    if(event.key.length===1 || event.key==='Enter' || event.key==='Backspace')close();
  });
  document.addEventListener('keydown',event=>{
    if(event.key==='Escape' && isOpen() && !event.defaultPrevented)close();
  });
}
