import {installParagraphSpacing} from './paragraph_spacing.mjs';
import {applySavedStyle,captureSavedStyle,currentSavedStyle,readSavedStyles,styleName} from './saved_styles.mjs';
import {shapeSettings,shapePicture,shapeDimensions} from './shape_picture.mjs';
import {getHTMLFromFragment} from '@tiptap/core';
import {DOMParser as ModelParser} from '@tiptap/pm/model';
import {pageLayer,tableAppearanceCss,tableWrappingStyles,textBoxAppearance,textGap,wrappingStyles} from './picture_wrap.mjs';
import {pictureControls} from './picture_controls.mjs';
import {enableJournalNavigation,journalNavigationCSS} from './journal_navigation.mjs';
import {tagEntryCSS,toggleTagEntryStart} from './tag_entries.mjs';
import {createFindPanel,findPanelCSS,findSpecialMenu} from './find_panel.mjs';
import {findClipboardCode,insertFindCode} from './find_special.mjs';
import {removeDropCaps} from './drop_cap_formatting.mjs';
import {availableGroupId,groupMembers,hasSubgroups,pageObjects} from './page_groups.mjs';
import {enablePageGroupSelection} from './page_group_selection.mjs';
import {enableTextBoxDrawing} from './page_text_box.mjs';
import {createColorSampler,eyedropperPath} from './color_sampler.mjs';
import {enablePagedTextSelection} from './paged_text_selection.mjs';
import {contentsAttribute,noteSelector,outlineLevel,outlineRoles,emptyPrintedContentsRange} from './document_references.mjs';
import {validAnchor} from './picture_pages.mjs';
import {browserCaret} from './inline_picture.mjs';
import {caretAtTableEdge,enableTableGestures} from './table_gestures.mjs';
import {enableTableImageGestures} from './table_image_gestures.mjs';
import {getMarkRange} from '@tiptap/core';
import {closeHistory} from '@tiptap/pm/history';
import {NodeSelection,TextSelection} from '@tiptap/pm/state';
import {CellSelection} from '@tiptap/pm/tables';
import {familyButtonMarkup,toolbarLabelCSS,enableFamilyAutoClose} from './toolbar_labels.mjs';
import {enableTouchTips} from './touch_tips.mjs';
import {enableFileShortcuts} from './file_shortcuts.mjs';
import {createEditor,isJournalBold,indent,safeLink,pastePlainText,cleanHTML,alignCellContents,currentCellAlignment,setTableBorders,changeCase,parseLineSpacing,setDictationPreview,commitDictation,dropCapTarget,applyDropCap} from './core.mjs';
const $=id=>document.getElementById(id);
const button=(id,label,title=label)=>`<button type="button" id="${id}" aria-label="${title}">${label}</button>`;
const icon=(path)=>`<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${path}"/></svg>`;
const iconButton=(id,path,label)=>button(id,icon(path),label).replace('<button ', '<button class="icon" ');
const eyedropper=eyedropperPath;
const magnifier='<svg viewBox="0 0 24 24" width="20" height="20" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" aria-hidden="true"><circle cx="10" cy="10" r="5.5"/><path d="M14 14l5.5 5.5"/></svg>';
const families=[['text','Text'],['paragraph','Paragraph'],['insert','Insert'],['table','Table'],['tags','# Tags']];
const familyIcons={
  text:'M4 19L10 5l6 14M6 14h8M17 8h4M19 6v8',
  paragraph:'M19 4H9a5 5 0 0 0 0 10h2M13 4v16M17 4v16',
  insert:'M12 4v16M4 12h16',
  table:'M3 4h18v16H3zM3 10h18M10 4v16',
  tags:'M4 11l7-7h9v9l-7 7zM16 8h.01',
};
const familyButton=(id,label)=>familyButtonMarkup(id,label,icon(familyIcons[id]));
const familyPanel=(id,label,contents)=>`<div class="family-panel" id="${id}-tools" role="group" aria-label="${label} tools" hidden>${contents}</div>`;
const fonts=[['','Default'],['Georgia','Georgia'],['Times New Roman','Times New Roman'],['Arial','Arial'],['Helvetica','Helvetica'],['Verdana','Verdana'],['Courier New','Courier New'],['Explora','Explora'],['Almendra Display','Almendra Display']];
const sizes=[5,5.5,6.5,7.5,8,9,10,10.5,11,12,14,16,18,20,22,24,26,28,36,48,72];
const fontSizeIcons={
  increase:'M3 19l6-14 6 14M5 15h8M16 8l3-3 3 3',
  decrease:'M3 19l6-14 6 14M5 15h8M16 5l3 3 3-3',
};
const outlineLabel=role=>role[0].toUpperCase()+role.slice(1);
const outlineAttrs=role=>({level:outlineLevel(role),outlineRole:role});
const styles=[['p','Paragraph'],...outlineRoles.map(role=>[role,outlineLabel(role)+' title']),
  ...Array.from({length:6},(_,i)=>['h'+(i+1),'Heading '+(i+1)])];
const lineSpacing=[['','Default'],['1','Single (1)'],['1.15','1.15'],['1.5','1½ lines'],['2','Double (2)'],['3','Triple (3)'],['custom','Custom…']];
const dottedBorder='M5 4h.1M12 4h.1M19 4h.1M5 12h.1M12 12h.1M19 12h.1M5 20h.1M12 20h.1M19 20h.1';
const borderOptions=[
  ['all','All Borders','M4 4h16v16H4zM12 4v16M4 12h16'],
  ['none','No Borders',dottedBorder],
  ['outside','Outside Borders','M4 4h16v16H4zM12 5v.1M12 12v.1M12 19v.1M5 12h.1M19 12h.1'],
  ['inside','Inside Borders',dottedBorder+'M12 4v16M4 12h16'],
  ['top','Top Border',dottedBorder+'M4 4h16'],
  ['bottom','Bottom Border',dottedBorder+'M4 20h16'],
  ['left','Left Border',dottedBorder+'M4 4v16'],
  ['right','Right Border',dottedBorder+'M20 4v16'],
];
const alignment={
  left:'M4 5h16M4 10h10M4 15h16M4 20h10',
  center:'M4 5h16M7 10h10M4 15h16M7 20h10',
  right:'M4 5h16M10 10h10M4 15h16M10 20h10',
  justify:'M4 5h16M4 10h16M4 15h16M4 20h16',
};
// The icon locates two lines of text (or a small picture) inside a cell or page.
function alignmentGrid(picture){
  const positions=[];
  for(const [r,row] of ['top','middle','bottom'].entries()){
    for(const [c,column] of ['left','center','right'].entries()){
      const x=5+3*c,y=5+5*r,shortX=x+2*c;
      const mark=picture ? `M${x} ${y}h8v5h-8z` : `M${x} ${y}h8M${shortX} ${y+3}h4`;
      positions.push([row+' '+column,(picture?'Position picture on page':'Align cell contents')+' — '+row+' '+column,'M2 2h20v20H2z'+mark]);
    }
  }
  return positions;
}
const cellPositions=alignmentGrid(false),pagePositions=alignmentGrid(true);
const tablePositions=pagePositions.map(([id,,path])=>[id,'Position table on page — '+id,path]);
const spacingOptions=[['tight','Tight'],['standard','Standard'],['roomy','Roomy']];
const groupIcon='M3 3h12v12H3zM15 9h6v12H9v-6';
const ungroupIcon='M3 3h7v7H3zM14 14h7v7h-7zM14 5h5v5M19 5l-5 5M10 14l-5 5M5 14v5h5';
const alignButton=(id,label,caption='Align')=>button(id,icon(cellPositions[4][2])+' '+caption+' ▾',label);
const style=document.createElement('style');style.textContent=`
:root{color-scheme:light;--paper:#fbf8f0;--toolbar:#eee9df;--text:#28251f;--outline:#8a8174;--hover:#e9ddc5;--active:#dec48c;--accent:#805a10}
*{box-sizing:border-box}body{margin:0;background:var(--paper);color:var(--text);font:18px Georgia,serif;height:100dvh;display:flex;flex-direction:column}
#tools{flex:none;background:var(--toolbar);border-bottom:1px solid var(--outline);padding:6px;padding-right:max(6px,env(safe-area-inset-right));font:13px system-ui;z-index:2;position:relative;max-height:48vh;overflow:auto}
.row{display:flex;flex-wrap:wrap;align-items:center;gap:4px}.row+.row{margin-top:5px}.family-panel{margin-top:6px;padding-top:6px;border-top:1px solid var(--outline)}.group{display:flex;align-items:center;gap:3px;border-right:1px solid var(--outline);padding-right:5px;margin-right:1px;flex-wrap:wrap}
.color-picker-row{display:flex;align-items:center;gap:6px}.color-picker-row .icon{width:30px}
.icon{display:inline-grid;place-items:center;width:30px;padding:0}.icon svg{display:block}.size-control{display:inline-flex}.size-control input{width:42px;text-align:center;border-radius:5px 0 0 5px}.size-control button{border-left:0;border-radius:0 5px 5px 0;padding:0 5px}.font-button{width:106px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}#choice-menu{position:fixed;z-index:6;overflow:auto;min-width:82px;padding:4px;display:grid;gap:2px;color:var(--text);background:var(--toolbar);border:1px solid var(--outline);border-radius:6px}#choice-menu button{text-align:left;width:100%}#choice-menu .menu-with-icon{display:flex;align-items:center;gap:7px}#choice-menu .menu-with-icon svg{flex:none}.color{gap:2px}#text-tools :is(#bold,#italic,#underline,#strike){width:30px;padding:0}
#choice-menu[data-wrap-styles]{width:min(320px,96vw);padding:6px;gap:4px}
#choice-menu[data-wrap-styles] button{gap:5px;min-height:62px;text-align:center;font:12px system-ui}
#choice-menu[data-wrap-styles] svg{width:25px;height:25px}
#choice-menu button[aria-checked=true]{border:2px solid var(--accent);background:var(--active)}
#context-align,#cell-align{display:inline-flex;align-items:center;gap:4px}
/* Reserve the toolbar slot so selecting a picture cannot shift a drag target. */
/* The toolbar must not change height underneath a table as it becomes anchored. */
#picture-pages[hidden]{display:inline-block!important;visibility:hidden}
#choice-menu[data-placement] button{width:40px;height:38px}
#choice-menu[data-placement] svg{width:24px;height:24px}
@media(pointer:coarse){#choice-menu[data-placement] button{width:44px;height:44px}}
#block{width:95px;padding-inline:4px;white-space:nowrap}#choice-menu[data-icons]{grid-template-columns:repeat(3,minmax(34px,1fr))}#choice-menu[data-icons] button{display:grid;place-items:center;padding-inline:4px}
button,select,input{font:inherit;color:var(--text);border:1px solid var(--outline);border-radius:5px;background:var(--paper);min-height:32px;max-width:100%}button{padding:5px 9px;cursor:pointer}input{padding:5px;width:110px}select{padding:4px;max-width:145px}button:hover{background:var(--hover)}button[aria-pressed=true],#primary-tools button[aria-expanded=true]{background:var(--active);border-color:var(--accent)}button:disabled{opacity:.4;cursor:default}button:focus-visible,select:focus-visible,input:focus-visible{outline:2px solid var(--accent);outline-offset:1px}.choice{display:flex;align-items:center;gap:4px;font-size:12px}.color input{width:32px;padding:3px}.hint{font:12px system-ui;color:var(--text)} [hidden]{display:none!important}
#save-style-form fieldset{display:flex;flex-wrap:wrap;gap:5px;margin:0;padding:2px 6px 5px;border:1px solid var(--outline);border-radius:5px;font-size:12px}
#save-style-form fieldset:disabled{opacity:.5}#save-style-form fieldset legend{padding:0 3px}
#save-style-form fieldset input[type=radio]{width:auto;min-height:0;margin:0;padding:0;accent-color:var(--accent)}
#save-style-form input[type=checkbox]{width:auto;min-height:0;margin:0;accent-color:var(--accent)}
#save-style-form fieldset label{display:inline-flex;align-items:center;gap:3px;white-space:nowrap}
#save-style-form:not([hidden]){position:fixed;top:54px;right:8px;z-index:7;display:grid;grid-template-columns:repeat(2,minmax(0,1fr));align-items:start;gap:8px;width:min(460px,calc(100vw - 16px));max-height:calc(100dvh - 68px);overflow:auto;padding:12px;background:var(--toolbar);border:1px solid var(--outline);border-radius:8px;box-shadow:0 8px 24px #0005}
#save-style-form .style-form-wide{grid-column:1/-1}#save-style-form h3{margin:0;font:600 15px system-ui}
#save-style-form .style-field{display:grid;gap:3px;font:12px system-ui}#save-style-form .style-field input{width:100%}
#save-style-form .style-form-actions{display:flex;align-items:center;gap:7px}
@media(max-width:390px){#save-style-form:not([hidden]){grid-template-columns:1fr}#save-style-form .style-form-wide{grid-column:1}}
#table-tools .icon{width:36px;min-height:36px}#table-tools .icon svg{width:22px;height:22px;stroke-width:2.2}#table-tools .icon:not(:disabled){color:var(--accent);border-color:var(--accent);border-width:1.5px;background:var(--toolbar)}#table-tools .icon:disabled{opacity:1;color:var(--text);border-color:var(--outline);background:var(--toolbar)}#table-tools .icon:disabled svg{opacity:.72}
#table-frame{position:fixed;inset:0;z-index:4;pointer-events:none}
#table-frame>button{z-index:1;position:absolute;transform:translate(-50%,-50%);display:grid;place-items:center;width:26px;height:26px;min-width:0;min-height:0;padding:0;pointer-events:auto;touch-action:none;user-select:none;background:var(--paper);color:var(--text);border-color:var(--outline)}
#table-frame #select-text-box{width:auto;min-width:84px;padding:3px 7px;font:12px system-ui}
.tiptap table[data-journal-text-box].ProseMirror-selectednode,#picture-sheets table[data-box-selected]{outline:2px solid #0769c8;outline-offset:2px}
#move-table{cursor:grab}#resize-table{cursor:nwse-resize}
.table-selectors button{position:absolute;pointer-events:auto;display:grid;place-items:center;min-width:0;min-height:0;padding:0;border:0;background:transparent;color:var(--accent)}
.table-selectors button:is(:hover,:focus-visible){background:var(--hover);outline:1px solid var(--outline)}
.table-selectors button:is(:hover,:focus-visible)::after{content:'';width:8px;height:8px;background:currentColor;clip-path:polygon(0 0,100% 0,50% 100%)}
.table-selectors [data-axis=row]::after{transform:rotate(-90deg)}
@media(hover:none) and (pointer:coarse){.table-selectors{display:none}}
body.selecting-cells{user-select:none;-webkit-user-select:none}
#picture-sheets .selectedCell{position:relative}
#picture-sheets .selectedCell::after{content:'';position:absolute;inset:0;background:var(--accent);opacity:.23;pointer-events:none}
${tableAppearanceCss}
#picture-sheets table[data-journal-text-box]:is(:hover,:has([data-page-placeholder])){outline:1px dashed var(--outline)}
body[data-drawing-text-box] #picture-sheets .journal-sheet,
body[data-drawing-text-box] #picture-sheets .journal-sheet *{cursor:crosshair;user-select:none;-webkit-user-select:none;touch-action:none}
body[data-drawing-text-box] :is(#picture-frame,#table-frame){visibility:hidden}
.journal-sheet>.text-box-drawing-guide{position:absolute;z-index:5;pointer-events:none;outline:2px dashed var(--accent)}
#table-size-panel,#shape-format,#reference-editor{position:fixed;z-index:9;inset:50% auto auto 50%;transform:translate(-50%,-50%);width:min(265px,94vw);max-height:92vh;overflow:auto;background:var(--toolbar);border:1px solid var(--outline);border-radius:8px;padding:12px;display:grid;gap:8px;font:14px system-ui}
#reference-editor{width:min(480px,94vw)}
#reference-editor textarea{width:100%;min-height:7em;resize:vertical;padding:8px;background:var(--paper);color:var(--text);border:1px solid var(--outline);font:inherit}
#reference-editor[data-chapter] textarea{min-height:2.5em}
#shape-format label{display:flex;align-items:center;justify-content:space-between;gap:8px}
#shape-format input[type=color]{width:48px;padding:3px}#shape-format input[type=checkbox]{width:16px;min-height:0}
#shape-format input[type=number]{width:76px}
#document-view{position:relative}
#page-group-select{position:absolute;z-index:7;top:8px;left:50%;transform:translateX(-50%);display:flex;align-items:center;gap:6px;
  max-width:calc(100% - 24px);padding:6px;background:var(--toolbar);color:var(--text);border:1px solid var(--outline);border-radius:8px;box-shadow:0 4px 12px #0003;font:13px system-ui}
#page-group-select button{min-height:36px;white-space:nowrap}
:is(#group-pick-apply,#group-pick-ungroup){display:inline-flex;gap:6px;align-items:center}
:is(#group-pick-apply,#group-pick-ungroup):not(:disabled){color:var(--accent)}
@media(pointer:coarse){#page-group-select button{min-height:44px}}
#picture-sheets [data-group-picked]{outline:2px solid var(--accent);outline-offset:3px}
body[data-picking-group] #picture-sheets{user-select:none;-webkit-user-select:none}
body[data-picking-group] :is(#picture-frame,#table-frame){visibility:hidden}
body[data-picking-group] #picture-sheets img[data-object-pos]{touch-action:pan-x pan-y}
#picture-sheets :is(img[data-object-pos],table[data-block-pos])[data-journal-anchor]{-webkit-touch-callout:none}
#table-size-panel label{display:flex;align-items:center;justify-content:space-between;gap:8px}#table-size-panel input{width:76px}#table-size-error:empty{display:none}
#table-insert-grid{display:grid;grid-template-columns:repeat(6,1fr);gap:4px}#table-insert-grid button{min-width:0;min-height:24px;padding:0;background:var(--paper)}#table-insert-grid button[data-highlight]{background:var(--active);border-color:var(--accent)}
#table-drop-guide{position:fixed;z-index:4;pointer-events:none;outline:2px solid var(--accent);box-shadow:0 0 0 1px var(--paper)}
@media(pointer:coarse){#table-frame>button{width:44px;height:44px}}
@media print{#table-frame,#table-drop-guide{display:none!important}}
.tiptap .tableWrapper{overflow-x:auto}.tiptap .column-resize-handle{position:absolute;right:-4px;top:0;bottom:0;width:8px;background:var(--accent);pointer-events:none}.tiptap.resize-cursor{cursor:col-resize}
.tiptap img{max-width:100%;height:auto;vertical-align:baseline;cursor:pointer}
.tiptap :is(td,th) img[src]{touch-action:none;-webkit-touch-callout:none;-webkit-user-drag:none;user-select:none;cursor:grab}
.tiptap .journal-image-drop-cell{outline:3px solid var(--accent);outline-offset:-3px}
.journal-image-drag-preview{position:fixed;left:0;top:0;width:82px;height:60px;object-fit:contain;z-index:20;pointer-events:none;background:var(--paper);border:2px solid var(--accent);border-radius:4px;opacity:.92}
.tiptap img.ProseMirror-selectednode{outline:2px solid var(--accent);outline-offset:2px}
.writing-surface{min-height:100%;display:flex;flex-direction:column}
#document-view{flex:1;min-height:0;display:flex;overflow:hidden}#canvas,#picture-sheets{min-width:0}
#journal-horizontal-scroll{flex:none;display:block;appearance:none;-webkit-appearance:none;min-height:0;height:16px;margin:0;padding:0 2px;border:0;border-radius:0;background:var(--toolbar);cursor:grab}
#journal-horizontal-scroll::-webkit-slider-runnable-track{height:10px;border-radius:8px;background:var(--paper)}
#journal-horizontal-scroll::-webkit-slider-thumb{appearance:none;-webkit-appearance:none;width:var(--journal-scroll-thumb);height:10px;border-radius:8px;background:var(--outline)}
#journal-horizontal-scroll::-moz-range-track{height:10px;border-radius:8px;background:var(--paper)}
#journal-horizontal-scroll::-moz-range-thumb{width:var(--journal-scroll-thumb);height:10px;border:0;border-radius:8px;background:var(--outline)}
#journal-horizontal-scroll:focus-visible{outline:2px solid var(--accent);outline-offset:-2px}
#journal-horizontal-scroll:active{cursor:grabbing}
@media(pointer:coarse){#journal-horizontal-scroll{height:24px}}
@media print{#journal-horizontal-scroll{display:none!important}}
.ruler-track{position:relative;flex:none;overflow:hidden;touch-action:none;user-select:none;background:var(--toolbar)}
.ruler-track.horizontal{height:32px;width:100%;border-bottom:1px solid var(--outline);cursor:crosshair}
.ruler-track.vertical{width:24px;height:100%;border-right:1px solid var(--outline)}
.ruler-track canvas{display:block;height:100%;width:100%}.ruler-handles{position:absolute;inset:0;pointer-events:none}
.ruler-handles button{position:absolute;pointer-events:auto;touch-action:none;min-width:0;min-height:0;background:transparent;border:0;margin:0;padding:0;color:var(--text);border-radius:0}
.horizontal .ruler-handles button{left:var(--at);width:16px;transform:translateX(-50%);cursor:ew-resize}
.vertical .ruler-handles button{top:var(--at);height:24px;width:100%;transform:translateY(-50%);cursor:ns-resize}
.horizontal .ruler-handles :is([data-kind=left],[data-kind=right]){top:0;bottom:0;width:32px}
.ruler-handles button::before{content:'';position:absolute;background:currentColor}
.horizontal .ruler-handles :is([data-kind=left],[data-kind=right])::before{top:0;bottom:0;left:50%;width:1px;opacity:.48}
.vertical .ruler-handles button::before{left:0;right:0;top:50%;height:1px;opacity:.48}
.ruler-handles button:is(:hover,:focus-visible){color:var(--accent);outline:none}
.horizontal .ruler-handles :is([data-kind=left],[data-kind=right]):is(:hover,:focus-visible)::before{width:2px;opacity:1}
.vertical .ruler-handles button:is(:hover,:focus-visible)::before{height:2px;opacity:1}
.horizontal .ruler-handles [data-kind=first]{top:2px;height:10px}
.horizontal .ruler-handles :is([data-kind=hanging],[data-kind=end]){bottom:7px;height:11px}
.horizontal .ruler-handles [data-kind=indent]{bottom:0;height:7px}
.ruler-handles svg{display:block;width:12px;height:100%;margin:auto;fill:var(--ruler-handle,#faf9f6);stroke:var(--ruler-ink,#59554e);stroke-width:1;stroke-linejoin:round;pointer-events:none}
.ruler-handles button:is(:hover,:focus-visible) svg{fill:var(--active);stroke:var(--text);stroke-width:1.6}
.ruler-handles [data-kind=tab]{height:12px;bottom:0}
.ruler-handles [data-kind=tab]::before{left:50%;bottom:1px;width:8px;height:8px;clip-path:polygon(0 0,25% 0,25% 75%,100% 75%,100% 100%,0 100%)}
@media(pointer:coarse){.ruler-track.horizontal{height:44px}.ruler-track.vertical{width:32px}.horizontal .ruler-handles [data-kind=first]{top:2px;height:16px}.horizontal .ruler-handles :is([data-kind=hanging],[data-kind=end]){bottom:10px;height:15px}.horizontal .ruler-handles [data-kind=indent]{height:10px}.ruler-handles svg{width:15px}}
.ruler-guide{position:fixed;z-index:8;pointer-events:none;color:var(--text)}
.ruler-guide.horizontal{border-left:1px dashed var(--accent);bottom:0}.ruler-guide.vertical{border-top:1px dashed var(--accent);right:0}
.writing-surface>.tiptap{padding-left:var(--margin-left);padding-right:var(--margin-right);min-width:calc(var(--margin-left) + var(--margin-right) + 60px)}
.writing-surface>.tiptap{padding-top:var(--margin-top);padding-bottom:var(--margin-bottom)}
@media print{.ruler-track,.ruler-guide{display:none!important}}
#status{align-items:center;flex-wrap:wrap;background:var(--paper)}#status-actions,#zoom-tools{display:flex;align-items:center;gap:3px}#status-actions{margin-left:auto}#status button{min-width:25px;min-height:25px;padding:2px 4px;border-color:transparent;display:grid;place-items:center}
#status-info{flex:1 1 0;min-width:0;display:grid;align-items:center;line-height:1.25}
#status-info>*{grid-area:1/1;min-width:0}
#status-summary{display:flex;align-items:center;flex-wrap:wrap;column-gap:10px}
#ruler-measure{font-weight:500;overflow-wrap:anywhere;pointer-events:none}
#ruler-measure:not([hidden])~#status-summary{visibility:hidden}
@media(min-width:960px){#status-info{grid-template-columns:auto 1fr;column-gap:16px}#status-info #ruler-measure{grid-column:2}#ruler-measure:not([hidden])~#status-summary{visibility:visible}}
#paint-format{touch-action:none;user-select:none}
#tip{position:fixed;z-index:10;pointer-events:none;max-width:min(280px,calc(100vw - 16px));overflow-wrap:anywhere;padding:6px 10px;border-radius:5px;background:var(--text);color:var(--paper);box-shadow:0 1px 4px #0003;font:500 13px/1.25 system-ui}
#status :is(#write-view,#pages-view){display:flex;align-items:center;gap:4px}
body[data-page-positions] #status #write-view{display:none}
#status button:hover,#status button[aria-pressed=true]{border-color:var(--outline);background:var(--active)}
#status #view-options{display:flex;align-items:center;gap:4px}#view-modes{display:flex;gap:6px;flex-wrap:wrap}#status #zoom-value{min-width:43px;font-variant-numeric:tabular-nums}#status input[type=range]{width:86px;min-height:22px;border:0;padding:0;accent-color:var(--accent)}
#status #notice:empty{display:none}#status #notice:not(:empty){order:2;width:100%}#word-count,#page-count{white-space:nowrap}
#status-panel{position:fixed;bottom:38px;right:8px;z-index:9;width:min(330px,95vw);max-height:70vh;overflow:auto;border:1px solid var(--outline);border-radius:6px;background:var(--toolbar);color:var(--text);padding:10px;font:14px/1.4 system-ui;box-shadow:0 4px 16px #0003}
#compact-options{display:none}@media(max-width:519px){#compact-options{display:grid;gap:7px}}
#status-panel-head{display:flex;align-items:center;justify-content:space-between;margin-bottom:6px}#view-settings,#view-settings fieldset,#access-results{display:grid;gap:7px}#view-settings fieldset{border:1px solid var(--outline)}#view-settings label{display:flex;align-items:center;gap:6px}#view-settings input{width:auto;min-height:0}#access-results p{margin:3px 0}#access-results button{text-align:left}
.journal-focus #tools{display:none}
@media(max-width:519px){#status-actions>:not(#view-options){display:none}body.journal-focus #focus-view{display:grid}#status{gap:5px}#status #view-options{min-height:32px;min-width:32px}}
@media print{#horizontal-ruler,#vertical-ruler,#status-panel{display:none!important}#document-view{display:block;overflow:visible}.writing-surface{zoom:1!important}}
#canvas{flex:1;min-height:0;overflow:auto;overscroll-behavior:contain}.tiptap{flex:1 0 auto;outline:none;padding:24px clamp(18px,5vw,60px) 100px;line-height:1.65;overflow-wrap:anywhere;white-space:pre-wrap}.tiptap p{margin:.6em 0}.tiptap h1{font-size:2em}.tiptap h2{font-size:1.5em}.tiptap h3{font-size:1.2em}.tiptap :is(h1,h2,h3){font-weight:bold}.tiptap :is(h1,h2,h3,h4,h5,h6)[data-journal-style]{font-size:1em;font-weight:normal;margin:.6em 0}.tiptap a{color:var(--accent);text-decoration:underline}.tiptap blockquote{border-left:3px solid var(--outline);padding-left:18px;margin-left:0}.tiptap table{border-collapse:collapse;width:100%;table-layout:fixed}.tiptap td,.tiptap th{border:1px solid var(--outline);vertical-align:top;padding:7px;position:relative;min-width:30px}.tiptap .selectedCell:after{background:#caa45340;content:'';position:absolute;inset:0;pointer-events:none}.tiptap pre{white-space:pre-wrap}#status{padding:3px 10px;border-top:1px solid var(--outline);font:12px system-ui;color:var(--text);display:flex;justify-content:space-between;gap:10px}.find{padding-top:6px}.find input{flex:1;min-width:90px}.find .choice input{flex:none;min-width:0;width:auto}
.tiptap::selection,.tiptap ::selection{background-color:var(--accent);color:var(--toolbar)}
.journal-held-selection{background-color:var(--active);border-radius:2px;box-shadow:0 0 0 1px var(--outline)}
/* A solid inline highlight needs ink chosen for its own background, in both themes. */
:is(mark,span[style*="--journal-highlight-ink"]){color:var(--journal-highlight-ink,#171717)!important}
:is(mark,span[style*="--journal-highlight-ink"]) *{color:inherit!important}

@media(pointer:coarse){button,select,input{min-height:44px}button{min-width:44px}.tiptap{-webkit-user-select:text;user-select:text;-webkit-touch-callout:default}#tools{max-height:45vh}}
@media(min-width:960px) and (pointer:fine){#primary-tools{gap:3px}#primary-tools .group{gap:2px;padding-right:4px;margin:0}#tools .choice-label{display:none}#primary-tools button,#primary-tools select,#primary-tools input{min-height:29px}#primary-tools .icon,#text-tools :is(#bold,#italic,#underline,#strike){width:28px}#primary-tools .size-control input{width:37px}#primary-tools .color input{width:25px}}
@media(max-width:420px){#tools{font-size:12px}.choice{font-size:11px}.group{padding-right:3px}button{padding:5px 7px}select{max-width:110px}}
body.journal-typing #tools{max-height:48vh;max-height:48dvh}
body.journal-typing :is(#primary-tools,.family-panel>.row){flex-wrap:nowrap;overflow-x:auto;overscroll-behavior-x:contain}
body.journal-typing #primary-tools>.group{order:1}
body.journal-typing #tools .group{flex-wrap:nowrap}
body.journal-typing :is(#primary-tools,.family-panel>.row,.group)>*{flex:none}
body.journal-typing #tools :is(button,select,input){min-height:44px}
body.journal-typing #tools button{min-width:44px}
.scroll-hint{display:none;position:sticky;align-self:stretch;z-index:1;background:var(--toolbar);border:0;padding:0;align-items:center;justify-content:center}
.scroll-hint.scroll-left{left:0;border-right:1px solid var(--outline)}
.scroll-hint.scroll-right{right:0;border-left:1px solid var(--outline)}
body.journal-typing .scroll-hint:not([hidden]){display:flex}
body.journal-typing #picture-pages[hidden]{display:none!important}
body.journal-typing:not(.journal-focus) #status{display:contents}
body.journal-typing:not(.journal-focus) :is(#status-info,#status-actions){display:none}
body.journal-typing:not(.journal-focus) #status #notice:not(:empty){padding:3px 8px;font:12px system-ui}
.journal-dictation-preview{text-decoration:underline dotted var(--accent);text-underline-offset:.2em;pointer-events:none;-webkit-user-select:none;user-select:none}
@media print{#tools,#status,#tip,#choice-menu,.journal-dictation-preview{display:none!important}body,#canvas{height:auto;overflow:visible}.tiptap{padding:0}}
p[data-journal-drop-cap="2"]{display:flow-root}
p[data-journal-drop-cap="2"]::first-letter{float:left;font-size:3em;line-height:.9;margin-inline-end:.14em}
@supports ((initial-letter:2) or (-webkit-initial-letter:2)){
  p[data-journal-drop-cap="2"]::first-letter{float:none;font-size:inherit;line-height:inherit;-webkit-initial-letter:2;initial-letter:2}
}
p[data-journal-drop-cap-font="Explora"]::first-letter{font-family:Explora,Georgia,serif;font-style:normal;font-weight:normal}
p[data-journal-drop-cap-font="Almendra Display"]::first-letter{font-family:"Almendra Display",Georgia,serif;font-style:normal;font-weight:normal}
:is(p,h1,h2,h3,h4,h5,h6):has(> [data-journal-drop-cap-text="start"]){display:flow-root}
span[data-journal-drop-cap-text]{font-size:3em;line-height:.9}
span[data-journal-drop-cap-text="start"]{float:inline-start;max-width:100%;margin-inline-end:.14em}
/* Keep a sized cap run at the top of the float, rather than on its larger baseline. */
span[data-journal-drop-cap-text="start"]>span:only-child{vertical-align:top}
@supports (text-box:trim-start cap alphabetic){
  @property --journal-cap-top{syntax:"<length>";inherits:true;initial-value:0px}
  @property --journal-cap-depth{syntax:"<length>";inherits:true;initial-value:0px}
  :is(p,h1,h2,h3,h4,h5,h6):has(> [data-journal-drop-cap-text="start"]){
    --journal-cap-top:calc((1lh - 1em)/2 + .1em);
    --journal-cap-depth:1.7lh;
  }
  span[data-journal-drop-cap-text="start"]{min-block-size:var(--journal-cap-depth)}
  span[data-journal-drop-cap-text="start"]:not(:has(>*)),
  span[data-journal-drop-cap-text="start"]>span:only-child{
    text-box:trim-start cap alphabetic;
    padding-block-start:var(--journal-cap-top);
  }
  span[data-journal-drop-cap-text="start"]>span:only-child{display:inline-block;max-inline-size:100%}
}
span[data-journal-drop-cap-text="inline"]{display:inline-block;vertical-align:text-top;max-width:100%}
span[data-journal-drop-cap-font="Explora"],span[data-journal-drop-cap-font="Explora"] *{font-family:Explora,Georgia,serif!important;font-style:normal;font-weight:normal}
span[data-journal-drop-cap-font="Almendra Display"],span[data-journal-drop-cap-font="Almendra Display"] *{font-family:"Almendra Display",Georgia,serif!important;font-style:normal;font-weight:normal}
#custom-spacing{padding-top:5px}#custom-spacing input{width:70px}#spacing-error{color:var(--text)}
${['top','right','bottom','left'].map(edge=>`.tiptap [data-journal-borders~="${edge}"]{border-${edge}-style:hidden}`).join('')}
`;style.textContent+=journalNavigationCSS+toolbarLabelCSS+tagEntryCSS+findPanelCSS;document.head.append(style);
const tools=document.createElement('div');tools.id='tools';tools.setAttribute('role','toolbar');tools.setAttribute('aria-label','Journal formatting');
tools.innerHTML=`<div class="row" id="primary-tools">
<div class="group">
${iconButton('paste','M8 5H5v16h14V5h-3M9 3h6v5H9zM8 13h8M8 17h8','Paste')}
${iconButton('dictate','M12 3a3 3 0 0 0-3 3v5a3 3 0 0 0 6 0V6a3 3 0 0 0-3-3ZM5 10v1a7 7 0 0 0 14 0v-1M12 18v3M9 21h6','Dictate')}
${iconButton('cut','M9 8L20 20M9 16L20 4M5 4a3 3 0 1 0 0 6 3 3 0 1 0 0-6M5 14a3 3 0 1 0 0 6 3 3 0 1 0 0-6','Cut')}
${iconButton('copy','M8 8h12v13H8zM16 5V3H4v14h2','Copy')}
${iconButton('paint-format','M9 13l9-9a2 2 0 0 1 3 3l-9 9m-3-3c-3-1-5 1-5 3s-1 3-2 4c4 1 9 0 10-4z','Format Painter. Select text in a source paragraph or place the cursor there, click the brush, then click a target paragraph to copy its complete format, including line spacing. Drag to paint only a text range.')}
${button('undo','↶','Undo (Command or Control Z)')}${button('redo','↷','Redo (Shift Command or Control Z)')}</div>
${families.map(([id,label])=>familyButton(id,label)).join('')}
${alignButton('context-align','Object options','Object')}
${iconButton('picture-pages','M4 3h16v18H4zM7 7h10M7 11h10M7 15h6','Switch to page view')}
${button('find',magnifier,'Find / Replace').replace('<button ', '<button class="icon" ')}
${iconButton('keyboard-toggle','M3 6h18v12H3zM6 9.01h.01M9 9.01h.01M12 9.01h.01M15 9.01h.01M18 9.01h.01M6 13h.01M18 13h.01M9 13h6','Hide keyboard')}
<div class="group">
${iconButton('caret-left','M20 12H4M10 6l-6 6 6 6','Move cursor left')}
${iconButton('caret-right','M4 12h16M14 6l6 6-6 6','Move cursor right')}
${iconButton('caret-up','M12 20V4M6 10l6-6 6 6','Move cursor up a line')}
${iconButton('caret-down','M12 4v16M6 14l6 6 6-6','Move cursor down a line')}
</div>
</div>
${familyPanel('text','Text',`<div class="row">
${button('clear','Clear Formatting','Clear formatting from selected text')}
<div class="group">
<span class="choice"><span class="choice-label">Font</span> ${button('font','Default ▾','Font family').replace('<button ', '<button class="font-button" ')}</span>
<span class="size-control"><input id="size" aria-label="Font size in points" inputmode="decimal" placeholder="pt">${button('size-menu','▾','Choose font size')}</span>
${iconButton('increase-size',fontSizeIcons.increase,'Increase Font Size')}
${iconButton('decrease-size',fontSizeIcons.decrease,'Decrease Font Size')}
</div><div class="group">
${button('bold','<b>B</b>','Bold')}${button('italic','<i>I</i>','Italic')}${button('underline','<u>U</u>','Underline')}${button('strike','<s>S</s>','Strikethrough')}
${button('letter-case','Aa ▾','Change case')}
<span class="color-picker-row"><label class="choice color">A<input id="color" type="color" value="#28251f" aria-label="Text color"></label>${iconButton('sample-text-color',eyedropper,'Pick text color from another item')}</span>
<span class="color-picker-row"><label class="choice color">${icon('M4 18h16M8 14l9-9 3 3-9 9H8z')}<input id="highlight-color" type="color" value="#fff19b" aria-label="Highlight color"></label>${iconButton('sample-highlight-color',eyedropper,'Pick highlight color from another item')}</span>
</div>
${button('highlight','Highlight','Toggle highlight')}${button('subscript','x₂','Subscript')}${button('superscript','x²','Superscript')}
</div>`)}
${familyPanel('paragraph','Paragraph',`<div class="row">
${button('block','Paragraph ▾','Paragraph style')}
${button('saved-styles','Styles ▾','Saved paragraph styles')}
<div class="group">${Object.entries(alignment).map(([id,path])=>iconButton(id,path,id==='justify'?'Justify':'Align '+id)).join('')}</div>
<div class="group">
${iconButton('bulletList','M4 5h1m-1 7h1m-1 7h1M9 5h11M9 12h11M9 19h11','Bulleted list')}
${iconButton('orderedList','M4 6h1V3M4 10c3-1 3 1 0 4h3M4 17h2l-1 2c3-1 3 2-1 2M10 5h10M10 12h10M10 19h10','Numbered list')}
${iconButton('outdent','M9 5h11M9 12h11M9 19h11M7 9l-4 3 4 3','Decrease indent')}
${iconButton('indent','M9 5h11M9 12h11M9 19h11M3 9l4 3-4 3','Increase indent')}
</div>
<div class="group">${iconButton('blockquote','M5 6h5v6H5zM7 12c0 3-1 5-3 6M15 6h5v6h-5zM17 12c0 3-1 5-3 6','Block quote')}
${iconButton('drop-cap','M2 18l5-13 5 13M4 14h6M15 7h7M15 12h7M15 17h7M2 22h20','Drop Cap')}
${button('spacing',icon('M9 5h12M9 12h12M9 19h12M4 4v16M1 7l3-3 3 3M1 17l3 3 3-3')+' ▾','Line spacing')}${button('before',icon('M4 4h16M4 15h16M4 20h16M12 6v5M9 8l3 3 3-3')+' ▾','Space before paragraph')}${button('after',icon('M4 4h16M4 9h16M4 20h16M12 12v5M9 15l3 3 3-3')+' ▾','Space after paragraph')}</div></div>
<form id="custom-spacing" class="row" hidden>
<label class="choice">Lines <input id="custom-lines" type="text" inputmode="decimal" aria-describedby="spacing-error"></label>
<button type="submit">Apply</button>${button('cancel-spacing','Cancel')}
<span id="spacing-error" class="hint" aria-live="polite"></span>
</form>
<form id="save-style-form" class="row" hidden>
<h3 id="style-form-title" class="style-form-wide">Save paragraph style</h3>
<label class="style-field">Style name <input id="style-name" maxlength="40" aria-describedby="style-error"></label>
<label class="style-field">Body font <input id="style-body-font" maxlength="80" placeholder="Document default"></label>
<label class="style-field">Body size (pt) <input id="style-body-size" inputmode="decimal" placeholder="Document default"></label>
<label class="style-field">Line spacing <input id="style-line-spacing" inputmode="decimal" placeholder="Document default"></label>
<label class="style-field">Space before (pt) <input id="style-before" inputmode="decimal" placeholder="Document default"></label>
<label class="style-field">Space after (pt) <input id="style-after" inputmode="decimal" placeholder="Document default"></label>
<fieldset class="style-form-wide"><legend>Alignment</legend>${[['','As document'],['left','Left'],['center','Center'],['right','Right'],['justify','Justify']].map(([value,label])=>`<label><input type="radio" name="style-align" value="${value}"${value===''?' checked':''}>${label}</label>`).join('')}</fieldset>
<label class="choice style-form-wide"><input id="style-drop-cap" type="checkbox">Drop cap</label>
<fieldset id="style-drop-scope-group" class="style-form-wide"><legend>Drop cap covers</legend><label><input type="radio" name="style-drop-scope" value="character" checked>First character</label><label><input type="radio" name="style-drop-scope" value="word">First word</label></fieldset>
<fieldset id="style-drop-font-group" class="style-form-wide"><legend>Drop cap font</legend><label><input type="radio" name="style-drop-font" value="" checked>Default</label><label><input type="radio" name="style-drop-font" value="Explora">Explora</label><label><input type="radio" name="style-drop-font" value="Almendra Display">Almendra Display</label></fieldset>
<label class="style-field">Drop cap size (pt) <input id="style-drop-size" inputmode="decimal" placeholder="Automatic"></label>
<label class="choice"><input id="style-toc" type="checkbox">Include in table of contents</label>
<fieldset id="style-toc-level-group" class="style-form-wide"><legend>Contents level</legend>${Array.from({length:6},(_,i)=>`<label><input type="radio" name="style-toc-level" value="${i+1}"${i===0?' checked':''}>${i+1}</label>`).join('')}</fieldset>
<div class="style-form-actions style-form-wide"><button id="style-submit" type="submit">Save style</button>${button('cancel-save-style','Cancel')}</div>
<span id="style-error" class="hint style-form-wide" aria-live="polite"></span>
</form>
<form id="custom-paragraph-spacing" class="row" hidden>
<label class="choice"><span id="paragraph-spacing-label">Space before paragraph (pt)</span> <input id="paragraph-points" type="text" inputmode="decimal" aria-describedby="paragraph-spacing-error"></label>
<button type="submit">Apply</button>${button('cancel-paragraph-spacing','Cancel')}
<span id="paragraph-spacing-error" class="hint" aria-live="polite"></span>
</form>`)}
${familyPanel('insert','Insert',`<div class="row">
${button('insert-table','Table…','Insert Table')}
${button('insert-image','Image Library…','Insert Image from Library')}
${button('insert-file-image','Picture from Files…','Insert a picture from Files')}
${button('insert-shape','Shapes ▾','Insert Shapes and Text Box')}
${button('insert-text-box','Text Box','Insert Text Box')}
${button('insert-contents','Table of Contents','Insert or go to the Table of Contents')}
${button('insert-reference','References ▾','Footnotes, Chapter Endnotes, Table of Contents, and Notes Index')}
${button('insert-page-text','Header &amp; Footer ▾','Header and Footer')}
${button('insert-page-break','Page Break','Insert Page Break')}
${button('image-size','Picture ▾','Picture size and position')}
${button('expand-reference','Expand Reference')}
${button('link','Link','Insert or edit a link')}${button('unlink','Unlink','Remove selected link')}${button('rule','Divider','Insert horizontal divider')}
</div>`)}
${familyPanel('table','Table',`<div class="row">
${iconButton('table','M4 4h16v16H4zM4 10h16M10 4v16','Insert table')}
<div class="group">${button('select-row','Select Row')}${button('select-column','Select Column')}</div>
<div class="group">${iconButton('row','M4 3h16v10H4zM4 8h16M12 16v6M9 19h6','Insert row below')}${iconButton('column','M3 4h10v16H3zM8 4v16M16 12h6M19 9v6','Insert column right')}${iconButton('remove-row','M4 3h16v10H4zM4 8h16M9 19h6','Delete row')}${iconButton('remove-column','M3 4h10v16H3zM8 4v16M16 12h6','Delete column')}</div>
<div class="group">${iconButton('merge-cells','M4 4h16v16H4zM12 4v3M12 17v3M6 12h4M8 10l2 2-2 2M18 12h-4M16 10l-2 2 2 2','Merge Cells')}${iconButton('split-cell','M4 4h16v16H4zM12 4v16M10 12H6M8 10l-2 2 2 2M14 12h4M16 10l2 2-2 2','Split Cell')}</div>
${iconButton('header-row','M4 4h16v16H4zM4 10h16M4 15h16M10 10v10M7 7h10','Toggle header row')}
${alignButton('cell-align','Align cell contents')}
${button('table-layout','Table Layout ▾','Table Layout')}
${iconButton('inline-table','M4 3h16M4 8h12v8H4zM10 8v8M4 12h12M4 21h16','Return table to text flow')}
${iconButton('borders','M4 4h16v16H4zM12 4v16M4 12h16','Table borders')}${iconButton('remove-table','M4 4h16v16H4zM4 10h16M10 4v16M4 4l16 16M20 4L4 20','Delete table')}
</div>`)}
${familyPanel('tags','# Tags',`<div class="row">
${button('import-tag-list','Import #tag list…')}
</div>`)}
<div id="find-panel" class="find" hidden><div class="row"><input id="query" placeholder="Find in this note" aria-label="Find in this note"><input id="replacement" placeholder="Replace with" aria-label="Replace with"><label class="choice"><input type="checkbox" id="match-case">Match case</label><label class="choice"><input type="checkbox" id="whole-word">Whole word</label>${findSpecialMenu()}</div><div class="row">${button('previous','Previous')}${button('next','Next')}${button('replace','Replace')}${button('replace-all','Replace all')}${button('close-find','Close')}<span id="matches" class="hint" aria-live="polite"></span></div></div>`;
document.body.append(tools);
// Compact typing mode makes each tool row horizontally scrollable, but a
// swipe is easy to miss and some input methods (trackpad, simulator mouse)
// have no obvious way to reveal a button past the edge of the screen. Add an
// explicit, tappable affordance at whichever edge still has hidden content.
function addScrollHint(row,dir){
  const btn=document.createElement('button');
  btn.type='button';
  btn.className=`scroll-hint scroll-${dir}`;
  btn.setAttribute('aria-label',dir==='left'?'Scroll tools left':'Scroll tools right');
  btn.innerHTML=icon(dir==='left'?'M15 5l-7 7 7 7':'M9 5l7 7-7 7');
  btn.hidden=true;
  // Keep the editor (and its keyboard) focused; a plain click would blur it.
  btn.addEventListener('mousedown',e=>e.preventDefault());
  btn.addEventListener('click',()=>row.scrollBy({left:(dir==='left'?-1:1)*row.clientWidth*0.6,behavior:'smooth'}));
  row[dir==='left'?'prepend':'append'](btn);
  return btn;
}
function enableScrollHints(row){
  const left=addScrollHint(row,'left'),right=addScrollHint(row,'right');
  const update=()=>{
    const scrollable=row.scrollWidth>row.clientWidth+1;
    left.hidden=!scrollable || row.scrollLeft<=0;
    right.hidden=!scrollable || row.scrollLeft>=row.scrollWidth-row.clientWidth-1;
  };
  row.addEventListener('scroll',update,{passive:true});
  if(typeof ResizeObserver!=='undefined')new ResizeObserver(update).observe(row);
  update();
}
for(const row of [$('primary-tools'),...document.querySelectorAll('.family-panel>.row')])enableScrollHints(row);
const canvas=document.createElement('main');canvas.id='canvas';const mount=document.createElement('div');mount.className='writing-surface';
canvas.append(mount);const view=document.createElement('div');view.id='document-view';view.append(canvas);document.body.append(view);
const status=document.createElement('div');status.id='status';
status.innerHTML='<div id="status-info"><span id="ruler-measure" hidden></span><div id="status-summary"><span id="page-count" hidden></span><span id="journal-counts"><span id="selection-count"></span><span id="word-count"></span></span></div></div><span id="notice" aria-live="polite"></span>';
document.body.append(status);
const tip=document.createElement('div');tip.id='tip';tip.hidden=true;tip.setAttribute('role','tooltip');
document.body.append(tip);
const colorSampler=createColorSampler({surfaces:()=>[canvas,$('picture-sheets')],notice:$('notice')});
const choiceMenu=document.createElement('div');choiceMenu.id='choice-menu';choiceMenu.setAttribute('role','menu');choiceMenu.hidden=true;document.body.append(choiceMenu);
const initial=window.JournalInitial||{html:'<p></p>',position:'{}'};
let savedStyles=[];
try{savedStyles=readSavedStyles(JSON.parse(initial.position||'{}').styles);}catch(_){/* Older notes have no style gallery. */}
window.setJournalTheme = (colors = {}) => {
  const root = document.documentElement.style;
  if (colors.scheme) {
    root.colorScheme = colors.scheme;
    root.setProperty('--ruler-handle',colors.scheme==='dark'?'#dedbd5':'#faf9f6');
    root.setProperty('--ruler-ink',colors.scheme==='dark'?'#494640':'#59554e');
  }
  for (const key of ['paper', 'toolbar', 'text', 'outline', 'hover', 'active', 'accent']) {
    if (colors[key]) root.setProperty('--' + key, colors[key]);
  }
  if (colors.text) $('color').value = colors.text;
  window.dispatchEvent(new window.Event('journal-theme'));
};
window.setJournalTheme(initial.colors);
let dirty=false,editor,ready=false,scrollTimer,pendingCut,cutId=0,choiceAnchor,painter;
let dictationSelection;
let dictationPhase='idle';
let selectionPointer=null;
let pendingReference, referenceId=0;
let pendingTagImport, tagImportId=0;
let pendingImage, imageId=0;
const post=value=>window.Journal?.postMessage(JSON.stringify(value));
enableFileShortcuts(post);
const editorInteraction=()=>post({editorInteraction:true});
for(const surface of [tools,canvas]){
  surface.addEventListener('pointerdown',editorInteraction,true);
}
canvas.addEventListener('focusin',editorInteraction);
canvas.addEventListener('paste',editorInteraction,true);
function snapshot(){return {html:dirty?editor.getHTML():initial.html,position:{version:2,from:editor.state.selection.from,to:editor.state.selection.to,scroll:canvas.scrollTop,view:pictures.preferences(),...(savedStyles.length?{styles:savedStyles}:{})}};}
function report(){if(ready && selectionPointer===null)post(snapshot());}
function schedulePosition(){
  clearTimeout(scrollTimer);
  if(selectionPointer===null)scrollTimer=setTimeout(report,150);
}
let toolbarObjectSelection=null;
function sync(refreshSize=false){
  if(!editor || selectionPointer!==null)return;
  for(const name of ['italic','underline','strike','highlight','superscript','subscript','bulletList','orderedList','blockquote'])$(name).setAttribute('aria-pressed',String(editor.isActive(name)));
  $('bold').setAttribute('aria-pressed',String(isJournalBold(editor.state)));
  const block=editor.getAttributes(editor.isActive('heading')?'heading':'paragraph');
  const header=editor.isActive('tableHeader');
  const cell=editor.getAttributes(header?'tableHeader':'tableCell');
  const effectiveAlign=block.textAlign || cell['text-align'] || (header?'center':'left');
  for(const name of ['left','center','right','justify'])$(name).setAttribute('aria-pressed',String(name===effectiveAlign));
  $('image-size').disabled=selectedImage()===null;
  $('undo').disabled=!editor.can().undo();$('redo').disabled=!editor.can().redo();$('unlink').disabled=!editor.isActive('link');
  const attrs=editor.isActive('heading')?editor.getAttributes('heading'):editor.getAttributes('paragraph');
  const cap=dropCapTarget(editor);
  $('drop-cap').disabled=!cap;
  $('drop-cap').setAttribute('aria-pressed',String(Boolean(cap?.active)));
  const ts=editor.getAttributes('textStyle');
  $('block').textContent=(editor.isActive('heading')?
    (attrs.outlineRole?outlineLabel(attrs.outlineRole)+' title':'Heading '+attrs.level):'Paragraph')+' ▾';
  $('saved-styles').textContent=(currentSavedStyle(editor)||'Styles')+' ▾';
  const appearance=selectionTypeface(editor.state.selection);
  const font=ts.fontFamily || appearance.family;
  $('font').textContent=`${font || 'Default'} ▾`;
  $('font').style.fontFamily=font || '';
  const capRange=dropCapSizeRange(editor.state.selection);
  const size=capRange ? dropCapFontSize(capRange) : fontPoints(ts.fontSize) || appearance.size;
  if(refreshSize || document.activeElement!==$('size')){
    $('size').value=size ? Number(size.toFixed(2)) : '';
  }
  for(const id of ['cut','copy'])$(id).disabled=editor.state.selection.empty && !capturedToolbarObject();
  $('letter-case').disabled=editor.state.selection.empty;
  const inTable=editor.isActive('table');
  const inTextBox=inTable && editor.isActive('table',{textBox:true});
  syncAlignControl(inTable);
  $('table').disabled=$('insert-table').disabled=inTable;
  $('table-layout').textContent=inTextBox?'Text Box ▾':'Table Layout ▾';
  $('merge-cells').disabled=!inTable || !editor.can().mergeCells();
  $('split-cell').disabled=!inTable || !editor.can().splitCell();
  for(const id of ['select-row','select-column','row','column','remove-row','remove-column','header-row','borders','cell-align','table-layout','remove-table']){
    $(id).disabled=!inTable;
  }
  const text=editor.getText().trim();
  const selection=editor.state.selection;
  const selected=selection.empty?'':selection.ranges.map(
    ({$from,$to})=>editor.state.doc.textBetween($from.pos,$to.pos,' ').trim(),
  ).filter(Boolean).join(' ');
  $('selection-count').textContent=selected?selected.split(/\s+/u).length+' of ':'';
  $('word-count').textContent=`${text?text.split(/\s+/u).length:0} words · ${text.length} characters`;
}
editor=createEditor(mount,initial.html,{onUpdate(){dirty=true;sync();report();},onSelectionUpdate(){sync();schedulePosition();},onTransaction({transaction}){if(transaction.storedMarksSet)sync();},onFocus(){updateKeyboardToggle();},onBlur(){report();updateKeyboardToggle();}});
function focusEditor(){
  if(pictures.isPreview())pictures.focusPage();
  else editor.view.focus();
}
// A short/wide keyboard-up viewport (an unfolded Duo in landscape, say) can
// leave almost no room to see what's being typed. The selection itself
// survives a blur (see HeldSelectionHighlight), so hiding and re-showing the
// keyboard is just a DOM blur/focus — it never touches document content.
function updateKeyboardToggle(){
  const btn=$('keyboard-toggle');
  const hidden=!editor.isFocused;
  btn.setAttribute('aria-pressed',String(!hidden));
  btn.setAttribute('aria-label',hidden?'Show keyboard':'Hide keyboard');
}
updateKeyboardToggle();
const run=fn=>{
  const chain=editor.chain();
  if(pictures.isPreview()){fn(chain);focusEditor();}
  else fn(chain.focus());
  sync();
};
tools.addEventListener('pointerdown',()=>{
  const {selection,doc}=editor.state;
  toolbarObjectSelection=selection instanceof NodeSelection
    ? {doc,from:selection.from,node:selection.node}:null;
},true);
function capturedToolbarObject(){
  const item=toolbarObjectSelection,doc=editor.state.doc;
  return item?.doc===doc && doc.nodeAt(item.from)===item.node
    ? NodeSelection.create(doc,item.from):null;
}
const act=(id,fn)=>{
  $(id).addEventListener('mousedown',e=>e.preventDefault());
  $(id).onclick=event=>{
    dismissTip();
    if(!(editor.state.selection instanceof NodeSelection) && !capturedToolbarObject())
      pictures.syncPageSelection();
    fn(event);
  };
};
act('keyboard-toggle',()=>{
  if(editor.isFocused)editor.view.dom.blur();
  else focusEditor();
  updateKeyboardToggle();
});
// The stock iOS keyboard has no arrow keys, and placing a caret precisely by
// touch is fiddly. Left/right step by document position, not screen geometry
// — the drop cap's oversized, specially laid-out first letter can otherwise
// leave the native Selection.modify() unable to find its way back out,
// trapping the caret right where these buttons are most useful.
function moveCaretHorizontal(dir){
  focusEditor();
  const {state,view}=editor;
  const target=Math.max(0,Math.min(state.doc.content.size,state.selection.head+dir));
  const selection=TextSelection.near(state.doc.resolve(target),dir);
  view.dispatch(state.tr.setSelection(selection).scrollIntoView());
}
// Up/down still need real line geometry, but asking ProseMirror's own
// coordinate maps (rather than the DOM's native Selection.modify) keeps that
// lookup consistent with the document model instead of the raw render tree.
function moveCaretVertical(dir){
  focusEditor();
  const {state,view}=editor;
  const coords=view.coordsAtPos(state.selection.head);
  const result=view.posAtCoords({
    left:coords.left,
    top:dir<0?coords.top-10:coords.bottom+10,
  });
  if(!result)return;
  const selection=TextSelection.near(state.doc.resolve(result.pos),dir);
  view.dispatch(state.tr.setSelection(selection).scrollIntoView());
}
act('caret-left',()=>moveCaretHorizontal(-1));
act('caret-right',()=>moveCaretHorizontal(1));
act('caret-up',()=>moveCaretVertical(-1));
act('caret-down',()=>moveCaretVertical(1));
$('dictate').hidden=!initial.dictationAvailable;
$('dictate').setAttribute('aria-pressed','false');
act('dictate',()=>{
  if(dictationPhase==='idle'){
    const {doc,selection:{from,to}}=editor.state;
    dictationSelection={doc,from,to};
    window.setJournalDictationStatus('starting','Preparing microphone…');
  }
  post({dictation:'toggle'});
});
window.setJournalDictationStatus=(phase,message)=>{
  dictationPhase=phase;
  if(phase==='idle')clearDictation();
  const mic=$('dictate');
  mic.disabled=phase==='finishing';
  mic.setAttribute('aria-pressed',String(phase!=='idle'));
  mic.setAttribute('aria-label',phase==='listening'?'Stop dictation':phase==='starting'?'Cancel dictation':'Dictate');
  $('notice').textContent=message;
};
function clearDictation(){
  dictationSelection=undefined;
  setDictationPreview(editor);
}
function dictationInsertion(transcript){
  const saved=dictationSelection;
  let text=transcript.trim();
  if(!saved||!text)return null;
  const {doc,selection}=editor.state;
  const {from,to}=saved.doc===doc ? saved : {from:selection.head,to:selection.head};
  const before=from>0 ? doc.textBetween(from-1,from) : '';
  const after=to<doc.content.size ? doc.textBetween(to,to+1) : '';
  const wordOrClosingPunctuation=/[\p{L}\p{N}\p{M}\p{Pe}\p{Pf}.,;:!?]$/u;
  if(wordOrClosingPunctuation.test(before)&&/^[\p{L}\p{N}]/u.test(text))text=' '+text;
  if(wordOrClosingPunctuation.test(text)&&/^[\p{L}\p{N}]/u.test(after))text+=' ';
  return {text,from,to};
}
window.previewJournalDictation=transcript=>{
  const insertion=dictationInsertion(transcript);
  if(!insertion)return;
  setDictationPreview(editor,insertion.text,insertion.to);
  // Follow the newest words as the preview wraps within the writing pane.
  const preview=mount.querySelector('.journal-dictation-preview');
  if(!preview)return;
  const end=document.createRange();
  end.selectNodeContents(preview);
  end.collapse(false);
  const line=end.getBoundingClientRect?.();
  const visible=canvas.getBoundingClientRect();
  if(line?.height && line.bottom>visible.bottom-12 && preview.getBoundingClientRect().top<visible.bottom){
    canvas.scrollTop+=line.bottom-visible.bottom+12;
  }
};
window.insertJournalDictation=transcript=>{
  const insertion=dictationInsertion(transcript);
  if(!insertion)return false;
  dictationSelection=undefined;
  commitDictation(editor,insertion.text,insertion);
  focusEditor();
  return true;
};
for(const name of ['bold','italic','underline','strike','bulletList','orderedList','blockquote'])act(name,()=>run(c=>c['toggle'+name[0].toUpperCase()+name.slice(1)]().run()));
for(const name of ['left','center','right','justify'])act(name,()=>run(c=>c.setTextAlign(name).run()));
for(const name of ['undo','redo'])act(name,()=>{
  if(pictures.isPreview())editor.commands[name]();
  else run(c=>c[name]().run());
});
let activeFamily=null;
const findButton=$('find'), findPanel=$('find-panel');
findButton.setAttribute('aria-controls',findPanel.id);
function setFindPanelOpen(open){
  findPanel.hidden=!open;
  findButton.setAttribute('aria-expanded',String(open));
}
setFindPanelOpen(false);

function syncAlignControl(inTable=editor.isActive('table')){
  const image=selectedImage(),inCell=inTable && !image?.node.attrs.anchor;
  const control=$('context-align');
  control.hidden=inCell || !image;
}
function showFamily(next){
  closeChoices();
  if(activeFamily==='paragraph')$('custom-spacing').hidden=true;
  if(activeFamily){
    $(activeFamily+'-tools').hidden=true;
    $(activeFamily+'-tools-toggle').setAttribute('aria-expanded','false');
  }
  activeFamily=next;
  if(activeFamily){
    setFindPanelOpen(false);
    $(activeFamily+'-tools').hidden=false;
    $(activeFamily+'-tools-toggle').setAttribute('aria-expanded','true');
  }
  syncAlignControl();
  tableTools.refresh();
}
for(const [id] of families){
  act(id+'-tools-toggle',()=>showFamily(activeFamily===id?null:id));
}
for(const id of ['block','saved-styles','font','size-menu','letter-case','borders','spacing','after','image-size','insert-shape','insert-reference','insert-page-text','context-align','cell-align','table-layout']){
  $(id).setAttribute('aria-haspopup','menu');$(id).setAttribute('aria-expanded','false');
}
function closeChoices(restoreFocus=false){
  if(shownTool && choiceMenu.contains(shownTool))dismissTip();
  choiceMenu.hidden=true;
  choiceAnchor?.setAttribute('aria-expanded','false');
  if(restoreFocus)choiceAnchor?.focus();
  choiceAnchor=null;
}
function choices(target,options,selectValue,{previewFonts=false,iconGrid=false,point=null,wrapping=null,placement=null,checked=null,menuLabel='Choices'}={}){
  const anchor=typeof target==='string'?$(target):target;
  dismissTip();
  if(!point && choiceAnchor===anchor)return closeChoices(true);
  closeChoices();
  choiceAnchor=anchor;
  anchor.setAttribute('aria-expanded','true');
  choiceMenu.toggleAttribute('data-icons',iconGrid);
  choiceMenu.toggleAttribute('data-wrap-styles',wrapping!==null);
  choiceMenu.toggleAttribute('data-placement',placement!==null);
  choiceMenu.setAttribute('aria-label',placement || (wrapping!==null?'Text wrapping':menuLabel));
  choiceMenu.replaceChildren(...options.map(([value,label,path])=>{
    const option=document.createElement('button');
    option.type='button';option.textContent=label;option.setAttribute('role','menuitem');
    option.setAttribute('aria-label',label);
    if(path){
      option.innerHTML=icon(path);
      if(!iconGrid){
        option.classList.add('menu-with-icon');
        option.append(document.createTextNode(label));
      }
      if(wrapping!==null){
        option.append(document.createTextNode(label));
        option.setAttribute('role','menuitemradio');option.setAttribute('aria-checked',String(value===wrapping));
      }
    }
    if(placement!==null || (checked!==null && wrapping===null)){
      option.setAttribute('role','menuitemradio');option.setAttribute('aria-checked',String(value===checked));
    }
    if(previewFonts)option.style.fontFamily=value;
    option.onclick=()=>{closeChoices();selectValue(value);};
    return option;
  }));
  choiceMenu.hidden=false;
  const rect=anchor.getBoundingClientRect();
  // The status bar sits above the viewport edge. Keep the whole menu clickable
  // instead of letting its last options show through beneath the bar.
  const statusRect=status.getBoundingClientRect();
  const bottom=statusRect.height>0 && !status.contains(anchor)
    ? Math.min(window.innerHeight-8,statusRect.top-4) : window.innerHeight-8;
  const availableHeight=point?bottom-4:bottom-rect.bottom-4;
  choiceMenu.style.maxHeight=`${Math.max(50,availableHeight)}px`;
  const top=point?Math.min(point.y,bottom-choiceMenu.offsetHeight):rect.bottom+4;
  choiceMenu.style.top=`${Math.max(4,top)}px`;
  choiceMenu.style.left=`${Math.max(4,Math.min(point?.x ?? rect.left,window.innerWidth-choiceMenu.offsetWidth-4))}px`;
  (choiceMenu.querySelector('[aria-checked=true]') || choiceMenu.firstElementChild)?.focus();
}
document.addEventListener('pointerdown',event=>{
  if(toolbarObjectSelection && !tools.contains(event.target) && !choiceMenu.contains(event.target)){
    toolbarObjectSelection=null;
    sync();
  }
  if(choiceAnchor && !choiceMenu.contains(event.target) &&
      (choiceAnchor===editor.view.dom || !choiceAnchor.contains(event.target)))closeChoices();
});
choiceMenu.addEventListener('keydown',event=>{
  if(event.key==='Escape'){event.preventDefault();event.stopPropagation();closeChoices(true);return;}
  if(event.key==='Tab'){closeChoices();return;}
  const options=[...choiceMenu.children];
  const index=options.indexOf(document.activeElement);
  const columns=choiceMenu.hasAttribute('data-icons')?3:1;
  const next={ArrowDown:(index+columns)%options.length,ArrowUp:(index-columns+options.length)%options.length,ArrowLeft:(index-1+options.length)%options.length,ArrowRight:(index+1)%options.length,Home:0,End:options.length-1}[event.key];
  if(next!==undefined){event.preventDefault();options[next]?.focus();}
});
act('block',()=>choices('block',styles,value=>run(c=>{
  if(value==='p')return c.setParagraph().run();
  return c.setHeading(outlineLevel(value)?outlineAttrs(value):{level:Number(value.slice(1))}).run();
})));
let editingStyleIndex=-1;
function setStyleRadio(name,value){
  document.querySelectorAll(`input[name="${name}"]`).forEach(choice=>{
    choice.checked=choice.value===String(value);
  });
}
function styleRadio(name){return document.querySelector(`input[name="${name}"]:checked`)?.value||'';}
function openStyleForm(source,index=-1){
  if(!source)return;
  editingStyleIndex=index;
  $('style-form-title').textContent=index<0?'Save paragraph style':'Edit saved style';
  $('style-submit').textContent=index<0?'Save style':'Update style';
  $('style-name').value=index<0?'':source.name;
  const textStyle=source.marks.find(mark=>mark.type==='textStyle')?.attrs||{};
  $('style-body-font').value=textStyle.fontFamily||'';
  $('style-body-size').value=fontPoints(textStyle.fontSize)||'';
  $('style-line-spacing').value=source.attrs.lineSpacing??'';
  $('style-before').value=source.attrs.spaceBefore??'';
  $('style-after').value=source.attrs.spaceAfter??'';
  setStyleRadio('style-align',source.attrs.textAlign||'');
  $('style-drop-cap').checked=Boolean(source.dropCap);
  setStyleRadio('style-drop-scope',source.dropCap?.scope||'character');
  setStyleRadio('style-drop-font',source.dropCap?.font||'');
  $('style-drop-size').value=fontPoints(source.dropCap?.fontSize)||'';
  $('style-drop-scope-group').disabled=$('style-drop-font-group').disabled=
    $('style-drop-size').disabled=!$('style-drop-cap').checked;
  $('style-toc').checked=Boolean(source.tocLevel);
  setStyleRadio('style-toc-level',source.tocLevel||1);
  $('style-toc-level-group').disabled=!$('style-toc').checked;
  $('style-error').textContent=index<0?'Save the current paragraph as a reusable style.':
    'Changes update every paragraph using this style.';
  $('save-style-form').hidden=false;
  $('style-name').focus();
}
act('saved-styles',()=>{
  const current=currentSavedStyle(editor);
  choices('saved-styles',[
    ...savedStyles.map(style=>[style.name,style.name]),
    ...(current && savedStyles.some(style=>style.name===current)
      ? [['__edit_current',`Edit “${current}”…`]]:[]),
    ...(savedStyles.length?[['__edit','Edit saved style…']]:[]),
    ['__save','Save current paragraph as new style…'],
  ],value=>{
    if(value==='__save'){
      openStyleForm(captureSavedStyle(editor,'New style'));return;
    }
    if(value==='__edit'){
      choices('saved-styles',savedStyles.map((style,index)=>[String(index),style.name]),selected=>{
        openStyleForm(savedStyles[Number(selected)],Number(selected));
      },{menuLabel:'Choose a style to edit'});
      return;
    }
    if(value==='__edit_current'){
      const index=savedStyles.findIndex(style=>style.name===current);
      openStyleForm(savedStyles[index],index);return;
    }
    const style=savedStyles.find(item=>item.name===value);
    if(style){
      const count=applySavedStyle(editor,style);
      if(count)$('notice').textContent=`Applied ${style.name} to ${count} paragraph${count===1?'':'s'}.`;
      focusEditor();sync();
    }
  },{menuLabel:'Saved paragraph styles'});
});
function stylePoints(id,min,max,label){
  const raw=$(id).value.trim().replace(',','.');
  if(!raw)return null;
  if(!/^(?:\d+(?:\.\d+)?|\.\d+)$/.test(raw) || Number(raw)<min || Number(raw)>max){
    $('style-error').textContent=`${label} must be between ${min} and ${max}.`;
    return undefined;
  }
  return Number(raw);
}
$('save-style-form').addEventListener('submit',event=>{
  event.preventDefault();
  const name=styleName($('style-name').value);
  const old=editingStyleIndex>=0?savedStyles[editingStyleIndex]:null;
  const source=old||captureSavedStyle(editor,name);
  if(!name || !source){$('style-error').textContent='Select a paragraph and enter a name up to 40 characters.';return;}
  if(savedStyles.some((item,index)=>index!==editingStyleIndex &&
      item.name.toLocaleLowerCase()===name.toLocaleLowerCase())){
    $('style-error').textContent='That style name already exists. Choose Edit saved style instead.';return;
  }
  if(!old && savedStyles.length>=24){$('style-error').textContent='A document can have up to 24 saved styles.';return;}
  const bodySize=stylePoints('style-body-size',5,144,'Body size');
  const capSize=stylePoints('style-drop-size',5,144,'Drop cap size');
  const lines=stylePoints('style-line-spacing',.5,5,'Line spacing');
  const before=stylePoints('style-before',0,72,'Space before');
  const after=stylePoints('style-after',0,72,'Space after');
  if([bodySize,capSize,lines,before,after].includes(undefined))return;
  const bodyFont=$('style-body-font').value.trim();
  if(/[\x00-\x1f\x7f]/.test(bodyFont)){$('style-error').textContent='Enter a valid body font name.';return;}
  const style={...source,name,attrs:{...source.attrs,textAlign:styleRadio('style-align')||null,
    lineSpacing:lines,spaceBefore:before,spaceAfter:after},marks:source.marks.filter(mark=>mark.type!=='textStyle')};
  const textAttrs={...(source.marks.find(mark=>mark.type==='textStyle')?.attrs||{}),
    fontFamily:bodyFont,fontSize:bodySize===null?'':bodySize+'pt'};
  if(Object.values(textAttrs).some(value=>value!=='' && value!==null)){
    style.marks.push({type:'textStyle',attrs:textAttrs});
  }
  style.dropCap=$('style-drop-cap').checked
    ? {font:styleRadio('style-drop-font')||null,
      fontSize:capSize===null?null:capSize+'pt',scope:styleRadio('style-drop-scope')||'character'}:null;
  style.tocLevel=$('style-toc').checked?Number(styleRadio('style-toc-level')||1):0;
  style.kind=style.tocLevel?'heading':'paragraph';
  if(old)savedStyles[editingStyleIndex]=style;
  else savedStyles.push(style);
  const count=applySavedStyle(editor,style,old
    ? {allLinked:true,linkedName:old.name,includeSelection:false}:{});
  $('save-style-form').hidden=true;
  $('notice').textContent=old?`Updated ${style.name} on ${count} paragraph${count===1?'':'s'}.`:
    `Saved ${style.name} for this document.`;
  editingStyleIndex=-1;
  focusEditor();sync();report();
});
act('cancel-save-style',()=>{$('save-style-form').hidden=true;editingStyleIndex=-1;focusEditor();});
$('style-drop-cap').addEventListener('change',()=>{
  const disabled=!$('style-drop-cap').checked;
  $('style-drop-scope-group').disabled=$('style-drop-font-group').disabled=$('style-drop-size').disabled=disabled;
});
$('style-toc').addEventListener('change',()=>{$('style-toc-level-group').disabled=!$('style-toc').checked;});
act('font',()=>choices('font',fonts,value=>{
  const capRange=dropCapSizeRange(liveEditorSelection());
  if(capRange){
    editor.commands.setTextSelection({from:capRange.from,to:capRange.to});
    applyDropCap(editor,dropCapTarget(editor),['Explora','Almendra Display'].includes(value)?value:'');
    if(!value)run(c=>c.unsetFontFamily().run());
    else if(!['Explora','Almendra Display'].includes(value))run(c=>c.setFontFamily(value).run());
    else{focusEditor();sync();}
    return;
  }
  run(c=>value?c.setFontFamily(value).run():c.unsetFontFamily().run());
},{previewFonts:true}));
function dropCapSizeRange(selection){
  if(!(selection instanceof TextSelection) || !selection.$from.sameParent(selection.$to))return null;
  const range=getMarkRange(selection.$from,editor.schema.marks.dropCapText);
  return range && selection.to<=range.to ? range : null;
}
function selectionTypeface(selection){
  let position=selection.from;
  if(!selection.empty){
    let found=false;
    editor.state.doc.nodesBetween(selection.from,selection.to,(node,pos)=>{
      if(node.isText && !found){position=Math.max(selection.from,pos);found=true;}
    });
  }
  const at=editor.view.domAtPos(position,1);
  const node=at.node.nodeType===Node.TEXT_NODE?at.node:
    at.node.childNodes[at.offset] || at.node;
  const element=node.nodeType===Node.ELEMENT_NODE?node:node.parentElement;
  if(!element)return {family:'',size:null};
  const style=getComputedStyle(element);
  return {family:style.fontFamily.split(',')[0].trim().replace(/^['"]|['"]$/g,''),size:fontPoints(style.fontSize)};
}
function fontPoints(size){
  const value=Number.parseFloat(size);
  return Number.isFinite(value) ? value*(size.endsWith('px')?.75:1) : null;
}
function dropCapFontSize(range){
  const marks=editor.state.doc.nodeAt(range.from)?.marks ?? [];
  const explicit=fontPoints(editor.schema.marks.textStyle.isInSet(marks)?.attrs.fontSize);
  if(explicit)return explicit;
  const dom=editor.view.nodeDOM(range.from);
  const cap=(dom?.nodeType===Node.ELEMENT_NODE ? dom : dom?.parentElement)?.closest('[data-journal-drop-cap-text]');
  const size=cap ? getComputedStyle(cap).fontSize : '';
  return size.endsWith('px') ? fontPoints(size) : 40.5;
}
function setSize(value,selection=liveEditorSelection()){
  if(selection.$from.doc!==editor.state.doc)selection=liveEditorSelection();
  const text=String(value).trim(), points=Number(text);
  if(text==='' || Number.isFinite(points)&&points>=5&&points<=144){
    const apply=chain=>points ? chain.setFontSize(points+'pt') : chain.unsetFontSize();
    const capRange=dropCapSizeRange(selection);
    if(capRange){
      apply(editor.chain().setTextSelection(capRange))
        .command(({tr})=>{tr.setSelection(selection.map(tr.doc,tr.mapping));return true;})
        .run();
      focusEditor();
    }else{
      runOnLiveSelection(c=>apply(c).run(),selection);
    }
    sync(true);
  }else{
    $('size').value='';$('notice').textContent='Choose a size from 5 to 144 pt.';
  }
}
$('size').onchange=e=>setSize(e.target.value);
$('size').addEventListener('keydown',e=>{if(e.key==='Enter'){e.preventDefault();setSize(e.target.value);}});
act('size-menu',()=>{
  const selection=liveEditorSelection();
  choices('size-menu',sizes.map(size=>[size,String(size)]),value=>setSize(value,selection));
});
function currentFontSize(){
  const capRange=dropCapSizeRange(liveEditorSelection());
  if(capRange)return dropCapFontSize(capRange);
  const explicit=Number($('size').value);
  return explicit || 13.5;
}
act('increase-size',()=>{const size=currentFontSize();setSize(sizes.find(value=>value>size)??Math.min(144,size+4));});
act('decrease-size',()=>{const size=currentFontSize();setSize(size>72?Math.max(72,size-4):[...sizes].reverse().find(value=>value<size)??5);});
act('letter-case',()=>choices('letter-case',[
  ['sentence','Sentence case'],['lower','lowercase'],['upper','UPPERCASE'],['words','Capitalize Each Word'],['toggle','tOGGLE cASE'],
],value=>{changeCase(editor,value);focusEditor();sync();}));
act('borders',()=>choices('borders',borderOptions,
  value=>{setTableBorders(editor,value);focusEditor();},{iconGrid:true}));
$('color').onchange=e=>run(c=>c.setColor(e.target.value).run());
$('highlight-color').onchange=e=>run(c=>c.setHighlight({color:e.target.value}).run());
for(const [id,inputId,channel] of [['sample-text-color','color','text'],['sample-highlight-color','highlight-color','highlight']]){
  act(id,()=>colorSampler.arm({channel,onPick:color=>{
    if(color==='none')return;
    const input=$(inputId);input.value=color;input.dispatchEvent(new window.Event('change',{bubbles:true}));
  },onCancel:focusEditor}));
}
act('highlight',()=>run(c=>c.toggleHighlight({color:$('highlight-color').value}).run()));
function runOnLiveSelection(command,selection=liveEditorSelection()){
  if(!selection.eq(editor.state.selection))editor.view.dispatch(editor.state.tr.setSelection(selection));
  run(command);
}
act('subscript',()=>runOnLiveSelection(c=>c.unsetSuperscript().toggleSubscript().run()));
act('superscript',()=>runOnLiveSelection(c=>c.unsetSubscript().toggleSuperscript().run()));
act('clear',()=>{
  const selection=liveEditorSelection();
  if(!(selection instanceof TextSelection))return;
  let {from,to}=selection;
  if(selection.empty){
    const cap=getMarkRange(selection.$from,editor.schema.marks.dropCapText);
    if(cap){from=cap.from;to=cap.to;}
    else if(selection.$from.parent.attrs.dropCap){
      from=selection.$from.start();to=Math.min(from+1,selection.$from.end());
    }else return;
  }
  const tr=editor.state.tr.setSelection(selection);
  for(const name of ['bold','italic','underline','strike','subscript','superscript','highlight','textStyle','regularWeight']){
    tr.removeMark(from,to,editor.schema.marks[name]);
  }
  removeDropCaps(tr,from,to,editor.schema.marks.dropCapText);
  if(tr.docChanged){editor.view.dispatch(tr);focusEditor();sync();}
});
function liveEditorSelection(){
  if(!(editor.state.selection instanceof NodeSelection))pictures.syncPageSelection();
  const {view,state}=editor;
  const selection=view.dom.ownerDocument.getSelection();
  // The browser may deliver selectionchange after the toolbar click.
  if(!(state.selection instanceof CellSelection || state.selection instanceof NodeSelection) &&
      view.hasFocus() && selection?.anchorNode && selection.focusNode &&
      view.dom.contains(selection.anchorNode) && view.dom.contains(selection.focusNode)){
    const anchor=view.posAtDOM(selection.anchorNode,selection.anchorOffset);
    const head=view.posAtDOM(selection.focusNode,selection.focusOffset);
    return TextSelection.between(state.doc.resolve(anchor),state.doc.resolve(head));
  }
  return state.selection;
}
act('expand-reference',()=>{
  const selection=liveEditorSelection();
  if(selection.empty || !selection.$from.sameParent(selection.$to)){
    $('notice').textContent='Select a Bible reference in your note.';
    return;
  }
  const {doc}=editor.state;
  const reference=doc.textBetween(selection.from,selection.to).trim();
  if(!reference || reference.length>250){
    $('notice').textContent='Select a Bible reference in your note.';
    return;
  }
  if(!selection.eq(editor.state.selection)){
    editor.view.dispatch(editor.state.tr.setSelection(selection));
  }
  const id=++referenceId;
  pendingReference={id,doc,selection};
  $('notice').textContent='Looking up Scripture…';
  post({expandReference:{id,reference}});
});
window.finishJournalReference=(id,passage)=>{
  if(pendingReference?.id!==id)return;
  const {doc,selection}=pendingReference;
  pendingReference=null;
  if(!passage){
    $('notice').textContent='Could not find the complete Bible reference.';
    return;
  }
  if(editor.state.doc!==doc || !editor.state.selection.eq(selection)){
    $('notice').textContent='Select the reference again to expand it.';
    return;
  }
  editor.view.dispatch(closeHistory(editor.state.tr));
  pastePlainText(editor,passage,{from:selection.from,to:selection.to});
  focusEditor();
  $('notice').textContent='Scripture inserted.';
};
act('drop-cap',()=>{
  applyDropCap(editor,dropCapTarget(editor,liveEditorSelection()));
  focusEditor();
  sync();
});
for(const [id,dir] of [['indent',1],['outdent',-1]])act(id,()=>{indent(editor,dir);focusEditor();});
function applyParagraphSpacing(attr,value){
  run(c=>c.updateAttributes('paragraph',{[attr]:value}).updateAttributes('heading',{[attr]:value}).run());
}
act('spacing',()=>choices('spacing',lineSpacing,value=>{
  if(value!=='custom'){
    $('custom-spacing').hidden=true;
    applyParagraphSpacing('lineSpacing',parseLineSpacing(value));
    return;
  }
  const type=editor.isActive('heading')?'heading':'paragraph';
  $('custom-lines').value=editor.getAttributes(type).lineSpacing??1.65;
  $('spacing-error').textContent='';
  $('custom-spacing').hidden=false;
  $('custom-lines').focus();
  $('custom-lines').select();
}));
$('custom-spacing').onsubmit=event=>{
  event.preventDefault();
  const value=parseLineSpacing($('custom-lines').value);
  if(value===null){$('spacing-error').textContent='Enter a spacing between 0.5 and 5 lines.';return;}
  $('custom-spacing').hidden=true;
  applyParagraphSpacing('lineSpacing',value);
};
act('cancel-spacing',()=>{$('custom-spacing').hidden=true;focusEditor();});
$('custom-spacing').addEventListener('keydown',event=>{
  if(event.key==='Escape'){event.stopPropagation();$('cancel-spacing').click();}
});
installParagraphSpacing({editor,element:$,act,choices,apply:applyParagraphSpacing,focus:focusEditor});
act('link',()=>{const url=prompt('Link address',editor.getAttributes('link').href||'https://');if(!url)return;if(safeLink(url))run(c=>c.extendMarkRange('link').setLink({href:url}).run());else $('notice').textContent='Use an https, http, mailto or studybible link.';});
act('unlink',()=>run(c=>c.extendMarkRange('link').unsetLink().run()));
act('import-tag-list',()=>{
  if(pendingTagImport)return;
  const id=++tagImportId;
  pendingTagImport={id,doc:editor.state.doc,position:liveEditorSelection().to};
  post({importTagList:id});
});
window.finishJournalTagImport=(id,html)=>{
  if(pendingTagImport?.id!==id)return false;
  const {doc,position}=pendingTagImport;
  if(html==null){
    pendingTagImport=null;
    return false;
  }
  if(editor.state.doc!==doc)return false;
  editor.view.dispatch(closeHistory(editor.state.tr));
  const inserted=editor.commands.insertContentAt(position,cleanHTML(html));
  if(!inserted)return false;
  editor.view.dispatch(closeHistory(editor.state.tr));
  pendingTagImport=null;
  $('notice').textContent='Tag list inserted.';
  return true;
};
function selectedImage(){
  const {selection}=editor.state;
  return selection instanceof NodeSelection && selection.node.type.name==='journalImage'
    ? selection : null;
}
for(const [action,source] of [['insert-image','library'],['insert-file-image','files']])act(action,()=>{
  if(pendingImage)return;
  const id=++imageId;
  pendingImage={id,doc:editor.state.doc,position:liveEditorSelection().to};
  post({insertImage:id,source});
});
window.finishJournalImage=(id,attributes)=>{
  if(pendingImage?.id!==id)return;
  const {doc,position}=pendingImage;
  pendingImage=null;
  if(!attributes)return;
  if(editor.state.doc!==doc){
    $('notice').textContent='The note changed while choosing the image. Insert it again.';
    return;
  }
  if(editor.getHTML().length + attributes.src.length > 6 * 1024 * 1024){
    $('notice').textContent='This note has reached its image storage limit.';
    return;
  }
  editor.view.dispatch(closeHistory(editor.state.tr));
  const node=editor.schema.nodes.journalImage.create(attributes);
  const content=[node.toJSON()];
  if(typeof attributes.caption==='string' && attributes.caption.trim()){
    content.push({type:'paragraph',content:[{type:'text',text:attributes.caption.trim()}]});
  }
  if(editor.commands.insertContentAt(position,content)){
    editor.view.dispatch(closeHistory(editor.state.tr));
    $('notice').textContent='Image inserted. Drag the picture to move it or a corner to resize it.';
  }
};
function showAlignment(target,point=null,selection=selectedImage()){
  const {state}=editor;
  if(target==='cell-align' || (editor.isActive('table') && !selection?.node.attrs.anchor)){
    choices(target,cellPositions,value=>{
      if(editor.state.doc!==state.doc || !editor.state.selection.eq(state.selection))return;
      alignCellContents(editor,value,!!selection);
      focusEditor();
    },{point,iconGrid:true,placement:'Align cell contents',checked:currentCellAlignment(state)});
    return;
  }
  if(!selection)return;
  const {from,node}=selection;
  const pageGrid=()=>choices(target,pagePositions,value=>{
    if(editor.state.doc.nodeAt(from)===node)pictures.wrapPicture(selection,node.attrs.flow || 'square',value);
  },{point,iconGrid:true,placement:'Position picture on page',checked:pictures.pageAlignment(selection)});
  if(node.attrs.anchor || node.attrs.wrap)return pageGrid();
  const options=[['left','Align paragraph left'],['center','Center paragraph'],['right','Align paragraph right'],['page','Position on page…']];
  choices(target,options,value=>{
    if(editor.state.doc.nodeAt(from)!==node)return;
    if(value==='page')return pageGrid();
    editor.commands.setTextAlign(value);
    focusEditor();
  },{point,menuLabel:'Align inline picture'});
}
act('context-align',()=>showImageSizes(null,selectedImage(),'context-align'));
act('cell-align',()=>showAlignment('cell-align'));
function changeObjectGroup(objects,groupPath){
  const {state}=editor,tr=closeHistory(state.tr);
  for(const {node,pos} of objects){
    tr.setNodeMarkup(pos,undefined,{...node.attrs,group:groupPath(node.attrs.group)});
  }
  if(state.selection instanceof NodeSelection)tr.setSelection(NodeSelection.create(tr.doc,state.selection.from));
  editor.view.dispatch(tr);editor.view.dispatch(closeHistory(editor.state.tr));
}
function ungroupObjects(objects){
  changeObjectGroup(objects,path=>path?.split(' ').slice(1).join(' ') || null);
}
function showLayerOrder(target,item,point){
  const options=[['front','Bring to Front'],['forward','Bring Forward'],
    ['backward','Send Backward'],['back','Send to Back']];
  if(item.node.type.name==='journalImage')options.push(['behind','Send Behind Text']);
  options.push(['group','Group Objects…',groupIcon]);
  const members=groupMembers(editor.state.doc,item.node);
  if(members.length>1)options.push(['ungroup',hasSubgroups(members)?'Ungroup Outer Layer':'Ungroup',ungroupIcon]);
  choices(target,options,direction=>{
    const {state}=editor,{from,node}=item;
    const anchor=validAnchor(node.attrs.anchor);
    if(!anchor || state.doc.nodeAt(from)!==node)return;
    if(direction==='group')return pageGroupPicker.begin(from);
    if(direction==='ungroup'){
      ungroupObjects(members);
      $('notice').textContent=hasSubgroups(members)?'Outer group removed.':members.length+' objects ungrouped.';
      focusEditor();return;
    }
    if(direction==='behind')return pictures.wrapPicture(item,'behind');
    const behind=node.attrs.flow==='behind';
    const objects=pageObjects(state.doc,anchor.page).filter(({node})=>(node.attrs.flow==='behind')===behind);
    // When no explicit order is saved, the page paints images before tables.
    objects.sort((a,b)=>pageLayer(a.node.attrs.layer)-pageLayer(b.node.attrs.layer) ||
      Number(a.node.type.name==='table')-Number(b.node.type.name==='table'));
    const index=objects.findIndex(object=>object.pos===from);
    if(index<0 || objects.length<2)return focusEditor();
    const destination={
      front:objects.length-1,forward:Math.min(objects.length-1,index+1),
      backward:Math.max(0,index-1),back:0,
    }[direction];
    if(index===destination && ['forward','backward'].includes(direction))return focusEditor();
    const [moving]=objects.splice(index,1);
    objects.splice(destination,0,moving);
    const tr=closeHistory(state.tr);
    objects.forEach(({pos,node},order)=>{
      if(node.attrs.layer!==order+1)tr.setNodeMarkup(pos,undefined,{...node.attrs,layer:order+1});
    });
    if(tr.docChanged){
      if(state.selection instanceof NodeSelection && state.selection.from===from){
        tr.setSelection(NodeSelection.create(tr.doc,from));
      }
      editor.view.dispatch(tr);
      editor.view.dispatch(closeHistory(editor.state.tr));
    }
    focusEditor();
  },{point,menuLabel:'Layer Order'});
}
const insertableShapes=[['square','Square'],['rectangle','Rectangle'],['circle','Circle'],
  ['oval','Oval'],['triangle','Triangle'],['text-box','Text Box']];
const shapeAspect=kind=>kind==='rectangle' || kind==='oval'?2/3:1;
const shapeFills=[
  ['sample','Pick color from another item…',eyedropper],
  ['#324f6e','Blue'],['#e3ac45','Gold'],['#43634e','Green'],
  ['#943d40','Red'],['#79539a','Purple'],['#2b2a2a','Black'],
  ['#ffffff','White'],['#a2a3a8','Gray'],
];
const shapeFormat=document.createElement('form');
shapeFormat.id='shape-format';shapeFormat.hidden=true;
shapeFormat.setAttribute('role','dialog');shapeFormat.setAttribute('aria-label','Format Shape');
shapeFormat.innerHTML='<strong id="object-format-title">Format Shape</strong>'+
  '<div class="color-picker-row"><label>Fill <input type="color" name="fill"></label>'+iconButton('sample-shape-fill',eyedropper,'Pick fill color from another item')+'</div>'+
  '<label>No fill <input type="checkbox" name="noFill"></label>'+
  '<div class="color-picker-row"><label>Border color <input type="color" name="stroke"></label>'+iconButton('sample-shape-stroke',eyedropper,'Pick border color from another item')+'</div>'+
  '<label>Border width (px) <input name="border" type="number" min="0" max="16" step="1" required></label>'+
  '<div id="shape-transparency"><label>Fill transparency (%) <input name="fillTransparency" type="number" min="0" max="100" step="1" required></label>'+
  '<label>Border transparency (%) <input name="strokeTransparency" type="number" min="0" max="100" step="1" required></label></div>'+
  '<label id="shape-rotation">Rotation (°) <input name="angle" type="number" min="0" max="359" step="1" required></label>'+
  '<div><button type="submit">Apply</button> <button type="button" id="shape-format-cancel">Cancel</button></div>';
document.body.append(shapeFormat);
let shapeFormatting=null;
function closeShapeFormat(){shapeFormat.hidden=true;shapeFormatting=null;focusEditor();}
$('shape-format-cancel').onclick=closeShapeFormat;
shapeFormat.elements.noFill.onchange=()=>{shapeFormat.elements.fill.disabled=shapeFormat.elements.noFill.checked;};
for(const [id,field] of [['sample-shape-fill','fill'],['sample-shape-stroke','stroke']]){
  $(id).onclick=()=>{
    if(!shapeFormatting)return;
    shapeFormat.hidden=true;
    colorSampler.arm({channel:field,onPick:color=>{
      if(!shapeFormatting)return;
      if(field==='fill'){
        shapeFormat.elements.noFill.checked=color==='none';
        shapeFormat.elements.noFill.onchange();
      }
      if(color!=='none')shapeFormat.elements[field].value=color;
      shapeFormat.hidden=false;(color==='none'?$(id):shapeFormat.elements[field]).focus();
    },onCancel:()=>{if(shapeFormatting)shapeFormat.hidden=false;}});
  };
}
shapeFormat.onkeydown=event=>{if(event.key==='Escape'){event.preventDefault();event.stopPropagation();closeShapeFormat();}};
function openShapeFormat(item){
  const {textBox,boxStyle,shape}=item.node.attrs;
  const style=textBox?textBoxAppearance(boxStyle):shapeSettings(shape);
  const {fill,stroke}=style;
  const title=textBox?'Format Text Box':'Format Shape';
  shapeFormatting=item;
  $('object-format-title').textContent=title;
  shapeFormat.setAttribute('aria-label',title);
  $('shape-rotation').hidden=Boolean(textBox);
  $('shape-transparency').hidden=Boolean(textBox);
  for(const name of ['fillTransparency','strokeTransparency']){
    shapeFormat.elements[name].disabled=Boolean(textBox);
    shapeFormat.elements[name].value=style[name] ?? 0;
  }
  shapeFormat.elements.angle.disabled=Boolean(textBox);
  shapeFormat.elements.border.setCustomValidity('');
  shapeFormat.elements.fill.value=fill==='none'?'#324f6e':fill;
  shapeFormat.elements.noFill.checked=fill==='none';
  shapeFormat.elements.noFill.onchange();
  shapeFormat.elements.stroke.value=stroke;
  shapeFormat.elements.border.value=textBox?style.width:style.border;
  shapeFormat.elements.angle.value=style.angle ?? 0;
  shapeFormat.hidden=false;shapeFormat.elements.fill.focus();
}
shapeFormat.onsubmit=event=>{
  event.preventDefault();
  if(!shapeFormatting || !shapeFormat.reportValidity())return;
  const {from,node}=shapeFormatting,{fill,noFill,stroke,border,angle}=shapeFormat.elements;
  const color=noFill.checked?'none':fill.value;
  if(node.attrs.textBox){
    tableTools.update(shapeFormatting,{boxStyle:[color,stroke.value,border.valueAsNumber].join(' ')});
    closeShapeFormat();return;
  }
  if(noFill.checked && border.valueAsNumber===0){border.setCustomValidity('Add a border or turn on the fill.');border.reportValidity();return;}
  pictures.commit(from,node,shapePicture({...shapeSettings(node.attrs.shape),...shapeDimensions(node),
    fill:color,stroke:stroke.value,border:border.valueAsNumber,angle:angle.valueAsNumber,
    fillTransparency:shapeFormat.elements.fillTransparency.valueAsNumber,
    strokeTransparency:shapeFormat.elements.strokeTransparency.valueAsNumber}));
  closeShapeFormat();
};
shapeFormat.oninput=()=>shapeFormat.elements.border.setCustomValidity('');
function defaultPageObjectBounds(kind){
  const textBox=kind==='text-box';
  const viewport=pagesSurface.getBoundingClientRect();
  const middle=(viewport.top+viewport.bottom)/2;
  const sheets=[...pagesSurface.querySelectorAll('.journal-sheet')];
  const active=sheets.find(sheet=>{
    const bounds=sheet.getBoundingClientRect();
    return bounds.top<=middle && bounds.bottom>middle;
  }) ?? sheets.find(sheet=>sheet.getBoundingClientRect().bottom>viewport.top);
  const page=Number(active?.dataset.page ?? 1);
  const size=pictures.pageSize(page),bounds=active?.getBoundingClientRect();
  const width=Math.max(1,Math.min(textBox?224:144,Math.floor(size.width-size.left-size.right)));
  const height=textBox?48:width*shapeAspect(kind);
  const centerY=bounds?.width?(middle-bounds.top)*size.width/bounds.width:size.height/3;
  const x=Math.round((size.left+size.width-size.right-width)/2);
  const y=Math.round(Math.max(size.top,Math.min(size.height-size.bottom-height,centerY-height/2)));
  return {page,x,y,width,height};
}
function insertPageObject(kind,bounds=defaultPageObjectBounds(kind)){
  const {$to:$end}=liveEditorSelection();
  const {state}=editor;
  const position=$end.depth?$end.after(1):$end.pos;
  const textBox=kind==='text-box';
  const {page,x,y,width,height}=bounds;
  let layer=0;
  state.doc.descendants(node=>{
    if(validAnchor(node.attrs.anchor)?.page===page && node.attrs.flow!=='behind')layer=Math.max(layer,pageLayer(node.attrs.layer));
  });
  const attributes={anchor:[page,x,y].join(' '),flow:'front',layer:Math.min(999999,layer+1)};
  const nodes=state.schema.nodes;
  const object=textBox
    ? nodes.table.create({...attributes,textBox:true,background:'transparent'},
      nodes.tableRow.create({rowHeight:height},nodes.tableCell.create({colwidth:[width]},nodes.paragraph.create())))
    : nodes.paragraph.create(null,nodes.journalImage.create({...attributes,width,
      alt:insertableShapes.find(([value])=>value===kind)[1],
      ...shapePicture({kind,width,height,fill:kind==='circle'?'#e3ac45':'#324f6e'})}));
  const tr=closeHistory(state.tr).insert(position,object);
  tr.setSelection(textBox?TextSelection.near(tr.doc.resolve(position+1),1):NodeSelection.create(tr.doc,position+1));
  editor.view.dispatch(tr);
  editor.view.dispatch(closeHistory(editor.state.tr));
  if(!pictures.isPreview())pictures.showPages(true,page);
  if(textBox){
    if(activeFamily!=='table')$('table-tools-toggle').click();
    focusEditor();
    $('notice').textContent='Use Text and Paragraph to format the text. Open Text Box to set the fill and border.';
  }
}
act('insert-shape',()=>choices('insert-shape',insertableShapes,
  kind=>kind==='text-box'?textBoxDrawing.begin():insertPageObject(kind),{menuLabel:'Insert Shapes and Text Box'}));

function showImageSizes(point=null,selection=selectedImage(),target='image-size'){
  if(!selection)return;
  const {from,node}=selection;
  const locked=node.attrs.aspectLock===null?!node.attrs.shape:node.attrs.aspectLock==='true';
  const padding=getComputedStyle(editor.view.dom);
  const textWidth=editor.view.dom.clientWidth
    -(parseFloat(padding.paddingLeft)||0)-(parseFloat(padding.paddingRight)||0);
  const fullWidth=textWidth>0 ? Math.min(640,textWidth) : 640;
  const widths=['Small','Medium','Large','Extra Large'].map(
    (label,index)=>[Math.max(1,Math.round(fullWidth*(index+1)/4)),label]);
  const modes=[['aspect','Lock aspect ratio: '+(locked?'On':'Off')],['rotate','Rotate…'],
    ['align','Alignment…'],['styles','Text wrapping…'],['spacing','Text spacing…'],
    ['inline','Inline'],['left','Wrap left'],['right','Wrap right'],['exact','Exact position…']];
  const groupCount=groupMembers(editor.state.doc,node).length;
  if(node.attrs.anchor)modes.unshift(['group',groupCount>1?'Add object to group…':'Group with another object…']);
  if(groupCount>1)modes.unshift(['copy-group',`Copy ${groupCount} objects as one picture`]);
  if(node.attrs.anchor)modes.splice(3,0,['order','Layer Order…']);
  if(node.attrs.shape)modes.unshift(['format','Format Shape…'],['fill','Shape Fill…']);
  choices(target,[...modes,...widths,[0,'Remove Image']],width=>{
    const {state}=editor;
    if(state.doc.nodeAt(from)!==node)return;
    if(width==='copy-group')return copySelection({selection:NodeSelection.create(state.doc,from)});
    if(width==='group')return pageGroupPicker.begin(from);
    if(width==='aspect'){
      const members=groupMembers(state.doc,node);
      const targets=members.length>1?members:[{node,pos:from}];
      const tr=closeHistory(state.tr);
      for(const item of targets)tr.setNodeMarkup(item.pos,undefined,
        {...item.node.attrs,aspectLock:locked?'false':'true'});
      tr.setSelection(NodeSelection.create(tr.doc,from));
      editor.view.dispatch(tr);editor.view.dispatch(closeHistory(editor.state.tr));
      return;
    }
    if(width==='rotate')return pictures.openRotation({from,node});
    if(width==='align')return showAlignment(target,point,selection);
    if(width==='styles'){
      const style=node.attrs.flow || (node.attrs.anchor || node.attrs.wrap?'square':'inline');
      choices(target,wrappingStyles,value=>pictures.wrapPicture({from,node},value),{point,iconGrid:true,wrapping:style});
      return;
    }
    if(width==='spacing')return choices(target,spacingOptions,value=>pictures.commit(from,node,{gap:textGap(value)}),
      {point,checked:node.attrs.gap || 'standard',menuLabel:'Picture text spacing'});
    if(width==='exact')return pictures.position({from,node});
    if(width==='order')return showLayerOrder(target,{from,node},point);
    if(width==='format')return openShapeFormat({from,node});
    if(width==='fill'){
      const style=shapeSettings(node.attrs.shape);
      return choices(target,shapeFills,fill=>{
        if(fill==='sample'){
          colorSampler.arm({channel:'fill',onPick:color=>{
            if(editor.state.doc.nodeAt(from)!==node)return;
            pictures.commit(from,node,shapePicture({...style,...shapeDimensions(node),fill:color}));focusEditor();
          },onCancel:focusEditor});
          return;
        }
        pictures.commit(from,node,shapePicture({...style,...shapeDimensions(node),fill}));
      },
        {point,checked:style.fill,menuLabel:'Shape Fill'});
    }
    if(width==='inline')return pictures.wrapPicture({from,node},'inline');
    if(typeof width==='string'){
      pictures.commit(from,node,{wrap:width,anchor:null,flow:null,layer:0,group:null});
      if(pictures.isPreview())pictures.showPages(false);
      return;
    }
    if(width && node.attrs.anchor){
      const a=node.attrs.anchor.split(' ').map(Number),p=initial.page||{},img=editor.view.nodeDOM(from);
      const ratio=node.attrs.height?node.attrs.height/node.attrs.width:
        (img.naturalWidth ? img.naturalHeight/img.naturalWidth : 1);
      width=Math.max(1,Math.min(width,Math.floor((p.width||612)*4/3-a[1]),Math.floor(((p.height||792)*4/3-a[2])/ratio)));
    }
    const height=width && locked && node.attrs.height
      ? Math.max(1,Math.round(node.attrs.height*width/node.attrs.width)):node.attrs.height;
    const tr=width ? state.tr.setNodeMarkup(from,undefined,{...node.attrs,width,height})
      : state.tr.delete(from,from+node.nodeSize);
    if(width)tr.setSelection(NodeSelection.create(tr.doc,from));
    editor.view.dispatch(tr);
  },{point});
}
act('image-size',()=>showImageSizes());
const pictures=pictureControls(editor,initial,showImageSizes,{button,icon,fonts,alignment,sizes,fontSizeIcons,colorSampler,eyedropper,saveView:schedulePosition,
  resizeShape:(node,width,height)=>shapePicture({...shapeSettings(node.attrs.shape),width,height})});
act('insert-page-text',()=>choices('insert-page-text',[
  ['header','Edit Header…'],['footer','Edit Footer…'],
],pictures.editPageText,{menuLabel:'Header and Footer'}));
const pagesSurface=$('picture-sheets');
enableJournalNavigation({editor,view,canvas,pages:pagesSurface,pictures,toolbar:$('primary-tools')});
enablePagedTextSelection(pagesSurface,{
  ready:()=>pictures.isPreview() && pictures.pagesCurrent() && !painter &&
    !document.body.matches('[data-drawing-text-box],[data-picking-group],.placing-inline-picture'),
  position:pictures.pagePosition,sync:pictures.syncPageSelection,
});
pagesSurface.addEventListener('pointerdown',editorInteraction,true);
pagesSurface.addEventListener('focusin',editorInteraction);
pagesSurface.addEventListener('paste',editorInteraction,true);
enableTableImageGestures(editor,showImageSizes,pictures.moveToPage);
const referenceEditor=document.createElement('form');
referenceEditor.id='reference-editor';referenceEditor.hidden=true;
referenceEditor.setAttribute('role','dialog');referenceEditor.setAttribute('aria-labelledby','reference-title');
referenceEditor.innerHTML='<strong id="reference-title"></strong>'+
  '<textarea name="text" aria-label="Note text" required></textarea>'+
  '<div class="row"><button type="submit">Save</button><button type="button" id="reference-cancel">Cancel</button>'+
  '<button type="button" id="reference-remove">Remove Note</button></div>';
document.body.append(referenceEditor);
let activeReference=null;
function closeReference(restoreFocus=true){
  referenceEditor.hidden=true;activeReference=null;
  if(restoreFocus)focusEditor();
}
function openReference(kind,from=null){
  const selection=liveEditorSelection();
  const outline=outlineLevel(kind)>0;
  if(!outline && from===null && !selection.$to.parent.isTextblock){
    $('notice').textContent='Put the cursor in the text where you want the note.';
    return;
  }
  const {doc}=editor.state,node=from===null?null:doc.nodeAt(from);
  if(from!==null && node?.type.name!=='journalNote')return;
  const insertAt=outline && selection.$from.depth?selection.$from.before(1):selection.to;
  const marks=kind==='footnote' && !node
    ? (editor.state.storedMarks ?? selection.$to.marks()).filter(mark=>mark.type.name==='textStyle')
    : undefined;
  activeReference={doc,from:from ?? insertAt,node,kind:node?.attrs.kind ?? kind,marks};
  $('reference-title').textContent=outline?'New '+outlineLabel(kind):
    (node?'Edit ':'Insert ')+(activeReference.kind==='footnote'?'Footnote':'Chapter Endnote');
  $('reference-remove').hidden=!node;
  referenceEditor.toggleAttribute('data-chapter',outline);
  referenceEditor.elements.text.setAttribute('aria-label',outline?outlineLabel(kind)+' title':'Note text');
  referenceEditor.elements.text.value=node?.attrs.text ?? '';
  referenceEditor.hidden=false;referenceEditor.elements.text.focus();
}
function saveReference(remove=false){
  if(!activeReference || (remove && !activeReference.node))return;
  const {doc,from,node,kind,marks}=activeReference,{state}=editor;
  if(doc!==state.doc){
    closeReference();$('notice').textContent='The document changed. Open the note again.';return;
  }
  const text=referenceEditor.elements.text.value.trim();
  if(!remove && !text)return;
  const tr=closeHistory(state.tr);
  const outline=outlineLevel(kind)>0;
  if(outline){
    const title=state.schema.text(text.replace(/\s+/g,' '));
    tr.insert(from,state.schema.nodes.heading.create(outlineAttrs(kind),title));
    tr.setSelection(TextSelection.create(tr.doc,from+1+title.nodeSize));
  }else if(remove)tr.delete(from,from+node.nodeSize);
  else if(node)tr.setNodeMarkup(from,undefined,{kind,text});
  else tr.insert(from,state.schema.nodes.journalNote.create({kind,text},null,marks));
  if(!outline)tr.setSelection(TextSelection.near(tr.doc.resolve(from+(remove?0:1)),1));
  editor.view.dispatch(tr);
  editor.view.dispatch(closeHistory(editor.state.tr));
  if(!outline && !remove){
    closeReference(false);
    const selector=kind==='footnote'?'.journal-footnotes [data-journal-edit-note':'.journal-chapter-endnote [data-journal-endnote-index';
    pictures.revealReference(selector+'="'+from+'"]');
    return;
  }
  closeReference();
}
referenceEditor.onsubmit=event=>{event.preventDefault();saveReference();};
$('reference-cancel').onclick=()=>closeReference();
$('reference-remove').onclick=()=>saveReference(true);
referenceEditor.onkeydown=event=>{
  if(event.key==='Escape'){event.preventDefault();event.stopPropagation();closeReference();}
};
function editReference(event){
  const target=event.target.closest?.(noteSelector+', [data-journal-edit-note], [data-journal-endnote-index], [data-journal-heading-link], [data-journal-reference-link], div['+contentsAttribute+']');
  if(!target || (event.type==='keydown' && event.key!=='Enter' && event.key!==' '))return;
  event.preventDefault();event.stopPropagation();
  if(target.hasAttribute('data-journal-heading-link')){
    $(target.dataset.journalHeadingLink)?.scrollIntoView({block:'start'});
  }else if(target.hasAttribute('data-journal-reference-link')){
    const marker=$(target.dataset.journalReferenceLink);
    marker?.scrollIntoView({block:'center',inline:'nearest'});
    marker?.focus({preventScroll:true});
  }else if(target.hasAttribute(contentsAttribute)){
    pictures.showPages(true);pictures.focusPage();
  }else{
    const pagePosition=target.dataset.notePos ?? target.dataset.journalEditNote ?? target.dataset.journalEndnoteIndex;
    if(pagePosition!==undefined && !pictures.pagesCurrent())return;
    const from=pagePosition===undefined?editor.view.posAtDOM(target,0):Number(pagePosition);
    if(target.dataset.journalNote==='endnote' || target.hasAttribute('data-journal-endnote-index')){
      pictures.revealReference('[data-journal-index-note="'+from+'"]');
    }else openReference(null,from);
  }
}
for(const surface of [editor.view.dom,pagesSurface]){
  surface.addEventListener('click',editReference,true);
  surface.addEventListener('keydown',editReference,true);
}
function findContents(){
  let existing=null;
  editor.state.doc.forEach((node,pos)=>{if(node.type.name==='journalContents' && !existing)existing={node,pos};});
  return existing;
}
function showContents(){
  if(!findContents()){
    const {$from}=liveEditorSelection(),{state}=editor;
    const tr=closeHistory(state.tr);
    const empty=emptyPrintedContentsRange(state.doc);
    if(empty)tr.replaceWith(empty.from,empty.to,state.schema.nodes.journalContents.create());
    else tr.insert($from.depth?$from.before(1):$from.pos,state.schema.nodes.journalContents.create());
    editor.view.dispatch(tr);
    editor.view.dispatch(closeHistory(editor.state.tr));
  }
  pictures.revealReference('.journal-contents');
}
act('insert-contents',showContents);
act('insert-reference',()=>{
  const existing=findContents();
  const menu=[['footnote','Footnote…'],['endnote','Chapter Endnote…'],
    ...outlineRoles.map(role=>[role,'New '+outlineLabel(role)+'…'])];
  if(editor.view.dom.querySelector(noteSelector))menu.push(['notes-index','Go to Notes Index']);
  menu.push(existing?['remove-contents','Remove Table of Contents']:['contents','Table of Contents']);
  const heading=liveEditorSelection().$from;
  if(heading.depth===1 && heading.parent.type.name==='heading'){
    menu.unshift(['heading-break',heading.parent.attrs.sectionStart?'Remove Page Break Before Heading':'Add Page Break Before Heading']);
  }
  choices('insert-reference',menu,kind=>{
    if(kind==='footnote' || kind==='endnote' || outlineLevel(kind)){openReference(kind);return;}
    if(kind==='notes-index'){pictures.revealReference('#journal-notes-index');return;}
    if(kind==='contents'){showContents();return;}
    const {$from}=liveEditorSelection(),{state}=editor;
    const tr=closeHistory(state.tr);
    if(kind==='remove-contents')tr.delete(existing.pos,existing.pos+existing.node.nodeSize);
    else if(kind==='heading-break'){
      if($from.depth!==1 || $from.parent.type.name!=='heading')return;
      const attrs=$from.parent.attrs;
      tr.setNodeMarkup($from.before(1),undefined,{...attrs,sectionStart:!attrs.sectionStart});
    }
    editor.view.dispatch(tr);
    editor.view.dispatch(closeHistory(editor.state.tr));
    if(!pictures.isPreview() && kind!=='remove-contents')pictures.showPages(true);
    focusEditor();
  },{menuLabel:'References'});
});
act('insert-page-break',()=>{
  const {$to}=liveEditorSelection();
  const position=$to.depth>1?$to.before(1):$to.pos;
  editor.view.dispatch(closeHistory(editor.state.tr));
  const inserted=editor.chain().insertContentAt(position,{type:'journalPageBreak'}).command(({tr,state})=>{
    if(tr.doc.lastChild?.type.name==='journalPageBreak'){
      const end=tr.doc.content.size;
      tr.insert(end,state.schema.nodes.paragraph.create());
      tr.setSelection(TextSelection.create(tr.doc,end+1));
    }
    return true;
  }).run();
  if(inserted){
    editor.view.dispatch(closeHistory(editor.state.tr));
    if(!pictures.isPreview())pictures.showPages(true);
    focusEditor();
  }
});
const tableFrame=document.createElement('div');
tableFrame.id='table-frame';tableFrame.hidden=true;
tableFrame.innerHTML=iconButton('move-table','M12 3v18M3 12h18M9 6l3-3 3 3M9 18l3 3 3-3M6 9l-3 3 3 3M18 9l3 3-3 3','Move table')+
  iconButton('resize-table','M5 19L19 5M11 5h8v8M5 11v8h8','Resize table. Drag sideways for width or vertically for height.')+
  button('select-text-box','Select box','Select text box');
const tableGuide=document.createElement('div');
tableGuide.id='table-drop-guide';tableGuide.hidden=true;tableGuide.setAttribute('aria-hidden','true');
document.body.append(tableFrame,tableGuide);
const tableTools=enableTableGestures(editor,{canvas,pages:pagesSurface},pictures,{
  frame:tableFrame,move:$('move-table'),resize:$('resize-table'),selectBox:$('select-text-box'),indicator:tableGuide,returnInline:$('inline-table'),
  openSettings:showTableLayout,toolsVisible:()=>activeFamily==='table',
  painterActive:()=>Boolean(painter),
});
const groupControls=document.createElement('div');
groupControls.id='page-group-select';groupControls.hidden=true;
groupControls.setAttribute('role','group');groupControls.setAttribute('aria-label','Object grouping');
groupControls.innerHTML='<button type="button" id="group-pick-apply">'+icon(groupIcon)+
  '<span></span></button><button type="button" id="group-pick-ungroup" hidden>'+icon(ungroupIcon)+
  '<span></span></button><span id="group-pick-status" role="status" hidden></span>'+
  '<button type="button" id="group-pick-undo">Undo</button><button type="button" id="group-pick-cancel">Cancel</button>';
$('document-view').append(groupControls);
const pageGroupPicker=enablePageGroupSelection(editor,pagesSurface,{
  controls:groupControls,ready:()=>pictures.pagesCurrent(),isPainting:()=>Boolean(painter),
  announce:message=>{$('notice').textContent=message;},
  interrupt(){
    closeChoices();pictures.cancelPendingMove();tableTools.cancelPendingSelection();
  },
  group(objects){
    const parent=availableGroupId(editor.state.doc);
    changeObjectGroup(objects,path=>path?parent+' '+path:parent);
  },
  ungroup:ungroupObjects,
});
const textBoxDrawing=enableTextBoxDrawing(editor,{
  pages:pagesSurface,pictures,button:$('insert-text-box'),notice:$('notice'),
  prepare(){
    closeChoices();pageGroupPicker.cancel();pictures.cancelPendingMove();tableTools.cancelPendingSelection();
    if(painter)stopPainter();
  },
  insert:bounds=>insertPageObject('text-box',bounds),
});
$('insert-text-box').setAttribute('aria-pressed','false');
act('insert-text-box',()=>textBoxDrawing.begin());
$('move-table').setAttribute('aria-haspopup','menu');
async function tablePlacement(table){
  try{
    const placement=await tableTools.layoutFor(table);
    if(placement)return placement;
    $('notice').textContent='Fit the table on one page before positioning it.';
  }catch{
    $('notice').textContent='Wait for the page to finish loading, then try again.';
  }
  return null;
}
const paddingSides=['Top','Right','Bottom','Left'];
const tablePanel=document.createElement('form');
tablePanel.id='table-size-panel';tablePanel.hidden=true;tablePanel.setAttribute('role','dialog');
tablePanel.setAttribute('aria-labelledby','table-size-title');
tablePanel.innerHTML='<strong id="table-size-title"></strong><div id="table-insert-grid" aria-label="Choose rows and columns"></div>'+
  '<label id="table-rows-label">Rows <input name="rows" type="number" min="1" max="100" step="1" required></label>'+
  '<label id="table-cols-label">Columns <input name="cols" type="number" min="1" max="30" step="1" required></label>'+
  '<label id="table-amount-label"><span></span><input name="amount" type="number" min="0.011" max="125" step="any" required></label>'+
  '<div id="table-padding-fields">'+paddingSides.map(side=>'<label>'+side+' (pt) <input name="pad-'+side.toLowerCase()+'" type="number" min="0" max="72" step="0.01"></label>').join('')+'</div>'+
  '<span id="table-size-error" role="alert"></span><div><button type="submit">Apply</button> <button type="button" id="table-size-cancel">Cancel</button> <button type="button" id="table-padding-reset" hidden>Reset to Default</button></div>';
document.body.append(tablePanel);
let tableSize=null;
const insertGrid=$('table-insert-grid');
function showGridSize(rows,cols){
  for(const cell of insertGrid.children)cell.toggleAttribute('data-highlight',Number(cell.dataset.rows)<=rows && Number(cell.dataset.cols)<=cols);
}
function closeTableSize(){
  tablePanel.hidden=true;tableSize=null;
}
for(let rows=1;rows<=6;rows++)for(let cols=1;cols<=6;cols++){
  const cell=document.createElement('button');cell.type='button';cell.tabIndex=-1;
  cell.dataset.rows=rows;cell.dataset.cols=cols;cell.setAttribute('aria-label',rows+' rows by '+cols+' columns');
  cell.onpointerenter=()=>showGridSize(rows,cols);
  cell.onclick=()=>{
    tablePanel.elements.rows.value=rows;tablePanel.elements.cols.value=cols;tablePanel.requestSubmit();
  };
  insertGrid.append(cell);
}
insertGrid.onpointerleave=()=>showGridSize(Number(tablePanel.elements.rows.value),Number(tablePanel.elements.cols.value));
for(const axis of ['rows','cols'])tablePanel.elements[axis].oninput=insertGrid.onpointerleave;
$('table-size-cancel').onclick=closeTableSize;
function applyCellPadding(changes){
  const error=tableSize?.padding?.apply(changes);
  if(error){$('table-size-error').textContent=error;return;}
  closeTableSize();focusEditor();
}
$('table-padding-reset').onclick=()=>applyCellPadding(null);
tablePanel.onkeydown=event=>{if(event.key==='Escape'){event.preventDefault();event.stopPropagation();closeTableSize();}};
function openTableSize(options){
  tableSize=options;
  const inserting=!options.dimension && !options.padding;
  for(const id of ['table-insert-grid','table-rows-label','table-cols-label'])$(id).hidden=!inserting;
  for(const name of ['rows','cols'])tablePanel.elements[name].disabled=!inserting;
  $('table-amount-label').hidden=!options.dimension;tablePanel.elements.amount.disabled=!options.dimension;
  $('table-padding-fields').hidden=$('table-padding-reset').hidden=!options.padding;
  for(const [index,side] of paddingSides.entries()){
    const input=tablePanel.elements['pad-'+side.toLowerCase()];
    input.disabled=!options.padding;
    if(options.padding){
      const value=options.padding.values[index];
      input.value=value ?? '';
      input.placeholder=value===null?'Mixed':'';
    }
  }
  $('table-size-title').textContent=options.title;$('table-size-error').textContent='';
  tablePanel.querySelector('[type=submit]').textContent=inserting?'Insert':'Apply';
  if(inserting){
    tablePanel.elements.rows.value=tablePanel.elements.cols.value='3';
    showGridSize(3,3);
  }else if(options.dimension){
    $('table-amount-label').querySelector('span').textContent=options.label;
    tablePanel.elements.amount.value=Number((options.dimension.value/96).toFixed(3));
  }
  tablePanel.hidden=false;
  tablePanel.elements[inserting?'rows':options.padding?'pad-top':'amount'].focus();
}
tablePanel.onsubmit=event=>{
  event.preventDefault();
  if(!tableSize || !tablePanel.reportValidity())return;
  const {dimension,padding,selection}=tableSize;
  if(padding){
    const values=paddingSides.map(side=>{
      const input=tablePanel.elements['pad-'+side.toLowerCase()];
      return input.value===''?null:input.valueAsNumber;
    });
    return applyCellPadding(values);
  }
  if(dimension){
    const error=dimension.apply(Math.round(Number(tablePanel.elements.amount.value)*96));
    if(error){$('table-size-error').textContent=error;return;}
    closeTableSize();focusEditor();return;
  }
  if(selection.$from.doc!==editor.state.doc){$('table-size-error').textContent='The document changed. Open Insert Table again.';return;}
  const rows=Number(tablePanel.elements.rows.value),cols=Number(tablePanel.elements.cols.value);
  if(rows<1 || cols<1)return;
  closeTableSize();
  runOnLiveSelection(c=>c.insertTable({rows,cols,withHeaderRow:false}).run(),selection);
};

function showTableLayout(target,table=tableTools.selectedTable(),point=null){
  if(!table)return;
  const padding=tableTools.selectedCellPadding(table);
  const {textBox}=table.node.attrs;
  const options=[['align','Alignment…'],['wrap','Text wrapping…'],['spacing',textBox?'Space Around Text Box…':'Space Around Table…']];
  if(textBox)options.unshift(['format-box','Format Text Box…']);
  else options.push(['background','Background…']);
  if(padding)options.push(['cell-padding','Cell Padding…']);
  options.push(['exact','Exact position…'],['column-width','Column Width…'],['row-height','Row Height…']);
  if(table.node.attrs.anchor)options.push(['order','Layer Order…'],
    ['keep',table.node.attrs.keepParagraphs?'Allow Paragraph Splits':'Keep Paragraphs Together']);
  const place=(placement,position,properties)=>{
    const error=placement.place(position,properties);
    if(error)$('notice').textContent=error;
  };
  choices(target,options,async value=>{
    if(editor.state.doc.nodeAt(table.from)!==table.node)return;
    if(value==='format-box')return openShapeFormat(table);
    if(value==='column-width' || value==='row-height'){
      const row=value==='row-height',dimension=tableTools.dimension(table,row?'row':'column');
      if(!dimension){$('notice').textContent='Click a cell in the row or column to resize it.';return;}
      return openTableSize({title:row?'Row Height':'Column Width',label:row?'Height (in)':'Width (in)',dimension});
    }
    if(value==='cell-padding')return openTableSize({
      title:padding.count===1?'Cell Padding':'Cell Padding · '+padding.count+' cells',padding,
    });
    if(value==='order')return showLayerOrder(target,table,point);
    if(value==='background')return choices(target,[['default','Automatic'],['transparent','Transparent'],['solid','Page Color']],
      value=>tableTools.update(table,{background:value==='default'?null:value}),
      {point,checked:table.node.attrs.background || 'default',menuLabel:'Table Background'});
    if(value==='keep')return tableTools.update(table,{keepParagraphs:!table.node.attrs.keepParagraphs});
    if(value==='spacing')return choices(target,spacingOptions,gap=>tableTools.update(table,{gap:textGap(gap)}),
      {point,checked:table.node.attrs.gap || 'standard',menuLabel:textBox?'Space Around Text Box':'Space Around Table'});
    if(value==='wrap')return choices(target,tableWrappingStyles,async mode=>{
      if(mode==='inline')return tableTools.inline(table);
      const placement=await tablePlacement(table);
      if(placement)place(placement,placement.anchor,{flow:mode});
    },{point,iconGrid:true,wrapping:table.node.attrs.anchor?(table.node.attrs.flow || 'square'):'inline'});
    const placement=await tablePlacement(table);
    if(!placement)return;
    if(value==='exact')return pictures.position(table,placement);
    choices(target,tablePositions,position=>{
      const [row,column]=position.split(' ');
      place(placement,{page:placement.anchor.page,x:placement.x[column],y:placement.y[row]});
    },{point,iconGrid:true,placement:'Position table on page',checked:placement.alignment});
  },{point,menuLabel:textBox?'Text Box':'Table Layout'});
}
act('table-layout',()=>showTableLayout('table-layout'));
act('select-row',()=>tableTools.select('row'));
act('select-column',()=>tableTools.select('column'));
act('rule',()=>run(c=>c.setHorizontalRule().run()));
for(const id of ['table','insert-table'])act(id,()=>openTableSize({title:'Insert Table',selection:liveEditorSelection()}));
for(const [id,command] of [['merge-cells','mergeCells'],['split-cell','splitCell'],['header-row','toggleHeaderRow'],['row','addRowAfter'],['column','addColumnAfter'],['remove-row','deleteRow'],['remove-column','deleteColumn'],['remove-table','deleteTable']])act(id,()=>run(c=>c[command]().run()));
let pendingPaste=null,pasteId=Date.now(),groupCopyJob=null,lastGroupCopy=null;
function requestPaste(plain=false,selection=liveEditorSelection()){
  if(pendingPaste)return;
  if(!plain && groupCopyJob){
    const job=groupCopyJob;
    $('notice').textContent='Finishing the group picture before pasting…';
    job.then(()=>queueMicrotask(()=>{
      if(lastGroupCopy)requestPaste(false,selection);
      else $('notice').textContent='The group picture could not be copied. Paste was canceled.';
    }));
    return;
  }
  const id=++pasteId;
  pendingPaste={id,doc:editor.state.doc,selection:!plain && lastGroupCopy?.doc===editor.state.doc
    ?lastGroupCopy.selection:selection};
  if(!plain && lastGroupCopy && Date.now()-lastGroupCopy.time<5000){
    const html=lastGroupCopy.html;
    queueMicrotask(()=>window.finishJournalPaste(id,'html','<html><body>'+html+'</body></html>'));
    return;
  }
  post(plain ? {paste:id,plain:true} : {paste:id});
}
// The toolbar's Paste fills the find or replace box in use, when there is one.
function pasteIntoFind(field){
  if(pendingPaste)return;
  const id=++pasteId;
  pendingPaste={id,field};
  post({paste:id,find:true});
}
act('paste',()=>{
  const field=finder.pasteTarget();
  if(field){pasteIntoFind(field);return;}
  const selection=capturedToolbarObject() ?? liveEditorSelection();
  choices('paste',[['formatted','Paste Formatted Text'],['plain','Paste Plain Text']],
    mode=>requestPaste(mode==='plain',selection),{menuLabel:'Paste'});
});
const pasteSurfaces=[editor.view.dom,$('picture-sheets')];
for(const surface of pasteSurfaces){
  // AppKit may deliver Edit > Paste directly to WebKit without a keydown.
  surface.addEventListener('paste',event=>{
    const data=event.clipboardData;
    const image=Array.from(data?.items || []).some(item=>item.kind==='file' || item.type.startsWith('image/'));
    if(!image && !pictures.isPreview()){
      const html=data?.getData('text/html');
      if(!initial.useEditorContextMenu || (!/<(?:img|v:imagedata)\b/i.test(html || '') && (html || data?.getData('text/plain'))))return;
    }
    event.preventDefault();event.stopPropagation();requestPaste();
  },true);
  surface.addEventListener('keydown',event=>{
    if((!initial.useEditorContextMenu && !pictures.isPreview()) || !(event.metaKey || event.ctrlKey) ||
        event.altKey || event.shiftKey || event.key.toLowerCase()!=='v')return;
    event.preventDefault();event.stopPropagation();requestPaste();
  },true);
}
// A false reply asks the native reader for the next clipboard representation.
// Keep the original selection through a failed HTML probe and asynchronous image encoding.
window.finishJournalPaste=(id,kind,value)=>{
  const saved=pendingPaste;
  if(!saved || saved.id!==id)return true;
  if(saved.field){
    const code=kind==='html'?findClipboardCode({html:value}):kind==='text'?findClipboardCode({text:value}):'';
    // Copied HTML without words: ask for the plain text instead.
    if(!code && kind==='html')return false;
    pendingPaste=null;
    if(code){saved.field.focus();insertFindCode(saved.field,code);$('notice').textContent='';}
    else $('notice').textContent=kind==='notice'?value:'The clipboard holds no words. Copy the text again, then Paste.';
    return true;
  }
  if(saved.doc!==editor.state.doc){
    pendingPaste=null;$('notice').textContent='The note changed before pasting finished. Paste again.';return true;
  }
  const groupCopy=kind==='html' && /<img\b[^>]*\bdata-journal-group-copy=["']1["']/i.test(value);
  let slice,hasImage=kind==='image';
  if(kind==='html'){
    const template=document.createElement('template');
    template.innerHTML=cleanHTML(value);
    const content=template.content;
    hasImage=!!content.querySelector('img');
    // An image copied from another app may have only a private URL in HTML.
    if(!content.textContent.trim() && !hasImage && !content.querySelector('table,hr'))return false;
    if(hasImage && !content.textContent.trim() && content.querySelectorAll('img').length===1 && !content.querySelector('table')){
      const image=content.querySelector('img');
      value={src:image.getAttribute('src'),alt:image.alt,width:Number(image.getAttribute('width')),
        ...(groupCopy?{height:Number(image.getAttribute('height')),
          anchor:image.getAttribute('data-journal-anchor'),flow:'front',group:null,rotation:0}:{})};
      kind='image';
    }else{
      slice=ModelParser.fromSchema(editor.schema).parseSlice(content,{context:saved.selection.$from});
    }
  }
  pendingPaste=null;
  if(kind==='notice'){$('notice').textContent=value;return true;}
  if(kind==='text'){
    pastePlainText(editor,value,saved.selection);focusEditor();return true;
  }
  const tr=closeHistory(editor.state.tr).setSelection(saved.selection);
  if(kind==='image' && groupCopy && saved.selection instanceof NodeSelection){
    const position=saved.selection.$to.depth>0?saved.selection.$to.after(1):saved.selection.to;
    tr.insert(position,editor.schema.nodes.paragraph.create(null,
      editor.schema.nodes.journalImage.create(value)));
    tr.setSelection(NodeSelection.create(tr.doc,position+1));
  }else if(kind==='image')tr.replaceSelectionWith(editor.schema.nodes.journalImage.create(value),false);
  else tr.replaceSelection(slice);
  if(hasImage && getHTMLFromFragment(tr.doc.content,editor.schema).length>6*1024*1024){
    $('notice').textContent='This note has reached its image storage limit.';return true;
  }
  editor.view.dispatch(tr.scrollIntoView());editor.view.dispatch(closeHistory(editor.state.tr));
  focusEditor();
  if(hasImage)$('notice').textContent=groupCopy
    ? 'One flattened picture pasted. The original group remains; drag the selected copy to separate it.'
    : 'Picture pasted.';
  return true;
};
// These commands also insert a verse or source quotation from other Journal panels.
window.pasteJournalText=text=>{pastePlainText(editor,text);focusEditor();};
window.pasteJournalHtml=html=>run(chain=>chain.insertContent(cleanHTML(html)).run());
// "Send to #tag": the selected content as HTML, pictures included, or null.
window.journalToggleTagEntry=()=>{const starts=toggleTagEntryStart(editor);sync();focusEditor();return starts;};
window.journalSelectionForTag=()=>{
  const selection=liveEditorSelection();
  if(selection.empty)return null;
  const {dom}=editor.view.serializeForClipboard(selection.content());
  return dom.innerHTML;
};
async function copySelection({plain=false,cut=false,selection=liveEditorSelection()}={}){
  if(selection.empty){
    $('notice').textContent='Select something to copy first.';post({copyFailed:'Nothing is selected.'});return;
  }
  lastGroupCopy=null;
  const doc=editor.state.doc;
  const grouped=selection instanceof NodeSelection && groupMembers(doc,selection.node).length>1;
  if(!grouped){
    const {dom,text}=editor.view.serializeForClipboard(selection.content());
    const token=cut ? ++cutId : null;
    if(token)pendingCut={token,doc,selection};
    post({copy:{html:dom.innerHTML,text,token,...(plain ? {plain:true} : {})}});
    return;
  }
  $('notice').textContent='Preparing the group as one picture…';
  const work=pictures.copyGroupPicture(selection);
  groupCopyJob=work;
  const group=await work;
  if(groupCopyJob===work)groupCopyJob=null;
  // Never leave an older clipboard in place silently: say why nothing was copied.
  if(!group || group.error){
    const reason=group?.error || 'The group could not be copied.';
    $('notice').textContent=reason;post({copyFailed:reason});return;
  }
  if(editor.state.doc!==doc){$('notice').textContent='The note changed before copying finished. Copy again.';return;}
  const {html,text}=group;
  lastGroupCopy={html,time:Date.now(),doc,selection};
  $('notice').textContent=`Copied ${group.members.length} objects as one picture: ${group.labels.join(', ')}. Paste to insert the copy.`;
  const token=cut ? ++cutId : null;
  if(token)pendingCut={token,doc,selection,members:group.members};
  post({copy:{html,text,token,...(plain ? {plain:true} : {})}});
}
act('cut',()=>copySelection({cut:true,selection:capturedToolbarObject() ?? liveEditorSelection()}));
act('copy',()=>{
  const selection=capturedToolbarObject() ?? liveEditorSelection();
  if(selection.empty){post({copyFailed:'Nothing is selected.'});return;}
  // The Copy button copies at once, like Word and Pages. Plain text stays in the right-click menu.
  copySelection({selection});
});
// A selected group must reach copySelection however Copy arrives: a key press
// inside the pages, or AppKit's Edit > Copy delivered straight to WebKit while
// focus sits elsewhere. Otherwise WebKit copies nothing and the older (even
// Universal Clipboard) contents are what paste brings back.
const selectedGroup=()=>{
  const selection=editor.state.selection;
  return selection instanceof NodeSelection && groupMembers(editor.state.doc,selection.node).length>1;
};
let lastKeyCopy=0;
document.addEventListener('keydown',event=>{
  if(!(event.metaKey || event.ctrlKey) || event.altKey || event.shiftKey)return;
  const action={c:'copy',x:'cut'}[event.key.toLowerCase()];
  if(!action)return;
  const inPages=pagesSurface.contains(event.target) || event.target===document.body;
  if(!inPages && !selectedGroup())return;
  if(!(editor.state.selection instanceof NodeSelection))pictures.syncPageSelection();
  if(editor.state.selection.empty)return;
  event.preventDefault();event.stopPropagation();
  lastKeyCopy=Date.now();
  copySelection({cut:action==='cut'});
},true);
for(const type of ['copy','cut'])document.addEventListener(type,event=>{
  if(!selectedGroup())return;
  event.preventDefault();event.stopPropagation();
  if(Date.now()-lastKeyCopy<500)return;
  copySelection({cut:type==='cut'});
},true);
if(initial.useEditorContextMenu){
  canvas.addEventListener('contextmenu',event=>{
    // macOS can abort when a native WebKit menu receives a scroll gesture.
    event.preventDefault();
    const point={x:event.clientX,y:event.clientY};
    const {selection}=editor.state;
    if(event.button===2){
      const target=editor.view.posAtCoords({left:point.x,top:point.y});
      if(target && (selection.empty || target.pos<selection.from || target.pos>selection.to)){
        editor.commands.setTextSelection(target.pos);
      }
    }
    const targetSelection=editor.state.selection;
    const actions=[
      ...(!targetSelection.empty ? [['cut','Cut'],['copy','Copy Formatted Text'],['copy-plain','Copy Plain Text']] : []),
      ['paste','Paste Formatted Text'],['paste-plain','Paste Plain Text'],
    ];
    choices(editor.view.dom,actions,id=>{
      if(id.startsWith('paste'))requestPaste(id==='paste-plain',targetSelection);
      else copySelection({selection:targetSelection,plain:id==='copy-plain',cut:id==='cut'});
    },{point,menuLabel:'Clipboard'});
  });
}
window.finishJournalCut=token=>{
  if(pendingCut?.token!==token)return;
  const {doc,selection,members}=pendingCut;
  pendingCut=null;
  if(editor.state.doc!==doc)return;
  if(members?.length){
    const tr=closeHistory(editor.state.tr);
    for(const pos of [...members].sort((a,b)=>b-a)){
      const node=tr.doc.nodeAt(pos);
      if(node)tr.delete(pos,pos+node.nodeSize);
    }
    editor.view.dispatch(tr);
    editor.view.dispatch(closeHistory(editor.state.tr));
  }else editor.view.dispatch(editor.state.tr.setSelection(selection).deleteSelection());
  focusEditor();
};
const brush=$('paint-format'),notice=$('notice');
const brushCursorSvg='<svg xmlns="http://www.w3.org/2000/svg" width="32" height="32" viewBox="0 0 32 32"><path d="M3 29c6 0 8-3 9-7 1-3 4-3 5-1 2 3-1 7-6 8z" fill="#e5a02b" stroke="#111" stroke-width="1.3"/><path d="M12 19 25 5a3 3 0 0 1 4 4L16 23z" fill="#f5f5f5" stroke="#111" stroke-width="1.3"/><path d="M22 8l4 4" stroke="#e5a02b" stroke-width="3"/></svg>';
const brushCursor=`url("data:image/svg+xml,${encodeURIComponent(brushCursorSvg)}") 3 29, crosshair`;
const paragraphFormatting=['textAlign','indent','firstIndent','rightIndent','tabStops','lineSpacing','spaceBefore','spaceAfter'];
const isParagraph=node=>['paragraph','heading'].includes(node.type.name);
let brushPress=null,brushTimer,paintDrag=null;
function stopPainter(){
  painter=null;
  brush.setAttribute('aria-pressed','false');
  canvas.style.cursor=pagesSurface.style.cursor='';
}
function paintSelection(selection){
  if(!painter || !(selection instanceof TextSelection) || selection.empty ||
      selection.from===painter.from && selection.to===painter.to)return false;
  const {from,to}=selection;
  const tr=closeHistory(editor.state.tr.setSelection(selection));
  for(const mark of Object.values(editor.schema.marks)){
    if(!['link','dropCapText'].includes(mark.name))tr.removeMark(from,to,mark);
  }
  removeDropCaps(tr,from,to,editor.schema.marks.dropCapText);
  for(const mark of painter.marks)tr.addMark(from,to,mark);
  if(painter.paragraph){
    tr.doc.nodesBetween(from,to,(node,pos)=>{
      if(isParagraph(node))tr.setNodeMarkup(pos,undefined,{...node.attrs,...painter.paragraph});
    });
  }
  if(tr.docChanged){
    const scroll=canvas.scrollTop;
    editor.view.dispatch(tr);
    editor.view.dispatch(closeHistory(editor.state.tr));
    canvas.scrollTop=scroll;
  }
  painter.from=from;
  painter.to=to;
  if(!painter.locked){stopPainter();notice.textContent='Formatting applied.';}
  return true;
}
function armPainter(locked,selection){
  if(!painter){
    selection ??= liveEditorSelection();
    if(!(selection instanceof TextSelection) || selection.$from.doc!==editor.state.doc)return;
    const {from,to}=selection;
    const {doc}=editor.state;
    let source=selection.$from,inlineMarks;
    doc.nodesBetween(from,to,(node,pos)=>{
      if(node.isText && !inlineMarks){
        source=doc.resolve(Math.max(from,pos));
        inlineMarks=node.marks;
      }
    });
    const marks=(inlineMarks ?? source.marks()).filter(mark=>!['link','dropCapText'].includes(mark.type.name));
    const {bold,regularWeight,textStyle}=editor.schema.marks;
    const heading=source.parent.type.name==='heading';
    const inheritsBold=heading || isJournalBold({doc,selection:TextSelection.create(doc,source.pos),storedMarks:marks});
    if(inheritsBold && !bold.isInSet(marks) && !regularWeight.isInSet(marks))marks.push(bold.create());
    if(heading){
      const style=textStyle.isInSet(marks),element=editor.view.nodeDOM(source.before());
      // A heading's type size is part of its appearance even without a font-size mark.
      if(!style?.attrs.fontSize && element){
        const size=fontPoints(getComputedStyle(element).fontSize);
        if(size){
          if(style)marks.splice(marks.indexOf(style),1);
          marks.push(textStyle.create({...style?.attrs,fontSize:Number(size.toFixed(2))+'pt'}));
        }
      }
    }
    const paragraph=isParagraph(source.parent) &&
      (selection.$from.sameParent(selection.$to) || from<=source.start() && to>=source.end())
      ? Object.fromEntries(paragraphFormatting.map(key=>[key,source.parent.attrs[key]]))
      : null;
    painter={marks,paragraph,from,to,locked};
  }
  if(locked)painter.locked=true;
  brush.setAttribute('aria-pressed','true');
  canvas.style.cursor=pagesSurface.style.cursor=brushCursor;
  notice.textContent=painter.locked?'Format Painter is on. Press Esc to stop.':
    painter.paragraph?'Paragraph formatting copied, including line spacing. Click a target paragraph to apply it, or drag across a text range.':
    'Text formatting copied. Drag across target text to apply it.';
}
stopPainter();
function completeTargetParagraph(selection){
  if(!painter?.paragraph || !(selection instanceof TextSelection) || selection.empty ||
      !selection.$from.sameParent(selection.$to) || !isParagraph(selection.$from.parent) ||
      selection.from===painter.from && selection.to===painter.to)return selection;
  return TextSelection.create(selection.$from.doc,selection.$from.start(),selection.$from.end());
}
act('paint-format',event=>{
  if(event.detail && (brushPress?.held || brushPress?.moved))return;
  if(!painter)armPainter(false,event.detail?brushPress?.selection:undefined);
  else if(!paintSelection(completeTargetParagraph(liveEditorSelection()))){stopPainter();notice.textContent='';}
});
brush.addEventListener('dblclick',()=>{if(!brushPress?.moved)armPainter(true,brushPress?.selection);});
brush.addEventListener('pointerdown',event=>{
  if(event.button!==0 || event.isPrimary===false)return;
  clearTimeout(brushTimer);
  const press=brushPress={id:event.pointerId,x:event.clientX,y:event.clientY,active:true,selection:liveEditorSelection()};
  if(event.pointerType==='touch')brushTimer=setTimeout(()=>{press.held=true;armPainter(true,press.selection);},450);
});
function trackBrushPress(event){
  const press=brushPress;
  if(!press?.active || press.id!==event.pointerId)return;
  if(Math.hypot(event.clientX-press.x,event.clientY-press.y)>6){
    press.moved=true;
    clearTimeout(brushTimer);
  }
}
window.addEventListener('pointermove',trackBrushPress,true);
function finishBrushPress(event){
  if(!brushPress || brushPress.id!==event.pointerId)return;
  trackBrushPress(event);
  brushPress.active=false;
  clearTimeout(brushTimer);
}
window.addEventListener('pointerup',finishBrushPress,true);
window.addEventListener('pointercancel',finishBrushPress,true);
brush.addEventListener('contextmenu',event=>event.preventDefault());
brush.addEventListener('dragstart',event=>event.preventDefault());

function paintPoint({clientX:x,clientY:y},surface){
  const onPage=surface===pagesSurface;
  if(onPage && !pictures.pagesCurrent())return null;
  const selector=onPage?'[data-writing-pos]':'p,h1,h2,h3,h4,h5,h6,pre';
  const target=document.elementFromPoint?.(x,y)?.closest(selector);
  if(!target || !surface.contains(target))return null;
  const caret=browserCaret(x,y);
  if(!caret || !target.contains(caret.startContainer))return null;
  // WebKit can give the nearest caret for a click in empty page space.
  const box=caret.getBoundingClientRect();
  if(!box.height || y<box.top || y>box.bottom || x<box.left-18 || x>box.right+18)return null;
  return onPage?pictures.pagePosition(caret.startContainer,caret.startOffset,false):
    editor.view.posAtDOM(caret.startContainer,caret.startOffset);
}
function showPaintSelection(selection,surface){
  if(!selection.eq(editor.state.selection))editor.view.dispatch(editor.state.tr.setSelection(selection));
  if(surface===pagesSurface)pictures.restorePageSelection();
}
function beginSelection(event){
  if(event.button!==0 || event.isPrimary===false || selectionPointer!==null)return;
  const surface=event.currentTarget;
  if(painter && event.pointerType!=='touch' && !event.target.closest('img[src]')){
    event.preventDefault();
    event.stopImmediatePropagation();
    const anchor=paintPoint(event,surface);
    if(anchor===null)return;
    const {doc,selection}=editor.state;
    if(!doc.resolve(anchor).parent.isTextblock)return;
    const block=surface===pagesSurface && !event.target.closest('table')
      ? event.target.closest('[data-writing-pos]') : null;
    paintDrag={doc,selection,anchor,surface,block,x:event.clientX,y:event.clientY};
    if(surface===pagesSurface)surface.focus({preventScroll:true});
    else editor.view.focus();
    try{surface.setPointerCapture?.(event.pointerId);}catch{/* Some WebViews skip capture for synthetic events. */}
  }else if(surface===pagesSurface)return;
  selectionPointer=event.pointerId;
  clearTimeout(scrollTimer);
}
function paintedWord(doc,position){
  const resolved=doc.resolve(position),parent=resolved.parent;
  if(!parent.isTextblock)return null;
  // An inline atom occupies one model position too. Keeping that placeholder
  // prevents a picture or hard break from shifting the word's model offsets.
  const text=parent.textBetween(0,parent.content.size,'','\ufffc'),offset=resolved.parentOffset;
  const words=typeof Intl.Segmenter==='function'
    ? [...new Intl.Segmenter(undefined,{granularity:'word'}).segment(text)].filter(word=>word.isWordLike)
    : [...text.matchAll(/[\p{L}\p{N}\p{M}]+(?:['’][\p{L}\p{N}\p{M}]+)*/gu)].map(match=>({index:match.index,segment:match[0]}));
  const word=words.find(word=>word.index<=offset && offset<word.index+word.segment.length) ||
    words.find(word=>word.index+word.segment.length===offset);
  return word?TextSelection.create(doc,resolved.start()+word.index,resolved.start()+word.index+word.segment.length):null;
}
function paintRange(event,drag,allowClick=false){
  if(editor.state.doc!==drag.doc)return null;
  const moved=Math.hypot(event.clientX-drag.x,event.clientY-drag.y)>=5;
  if(!moved && !allowClick)return null;
  const edge=caretAtTableEdge(drag.block,event.clientX,event.clientY);
  const head=edge?pictures.pagePosition(edge.startContainer,edge.startOffset,false):paintPoint(event,drag.surface);
  if(head===null)return null;
  const end=drag.doc.resolve(head);
  if(!end.parent.isTextblock)return null;
  if(moved)return TextSelection.create(drag.doc,drag.anchor,head);
  if(!isParagraph(end.parent) || !end.sameParent(drag.doc.resolve(drag.anchor)))return null;
  return painter?.paragraph?TextSelection.create(drag.doc,end.start(),end.end()):paintedWord(drag.doc,head);
}
window.addEventListener('pointermove',event=>{
  if(!paintDrag || event.pointerId!==selectionPointer)return;
  const selection=paintRange(event,paintDrag);
  if(selection)showPaintSelection(selection,paintDrag.surface);
},true);
function finishSelection(event,applyBrush){
  const pointer=selectionPointer;
  if(pointer===null || (event && pointer!==event.pointerId))return;
  if(paintDrag){
    const drag=paintDrag;paintDrag=null;selectionPointer=null;
    if(drag.surface.hasPointerCapture?.(pointer))drag.surface.releasePointerCapture(pointer);
    if(editor.state.doc===drag.doc){
      const selection=applyBrush && painter?paintRange(event,drag,true):null;
      showPaintSelection(selection && !selection.empty?selection:drag.selection,drag.surface);
      if(selection)paintSelection(selection);
    }
    sync();
    schedulePosition();
    return;
  }
  requestAnimationFrame(()=>{
    if(selectionPointer!==pointer)return;
    selectionPointer=null;
    sync();
    schedulePosition();
  });
}
for(const surface of [editor.view.dom,pagesSurface]){
  surface.addEventListener('pointerdown',beginSelection,true);
  surface.addEventListener('lostpointercapture',event=>{if(paintDrag)finishSelection(event,false);});
  surface.addEventListener('keyup',event=>{
    if(painter && event.key==='Shift')paintSelection(liveEditorSelection());
  });
}
window.addEventListener('pointerup',event=>finishSelection(event,true),true);
window.addEventListener('pointercancel',event=>finishSelection(event,false),true);
window.addEventListener('blur',()=>{
  clearTimeout(brushTimer);
  finishSelection(null,false);
});
document.addEventListener('keydown',event=>{if(event.key==='Escape' && paintDrag)finishSelection(null,false);},true);
window.insertJournalLink=(label,url)=>{if(safeLink(url))run(c=>c.insertContent([{type:'text',text:label,marks:[{type:'link',attrs:{href:url}}]},{type:'text',text:' '}]).run());};
window.journalSnapshot=snapshot;window.flushJournal=report;
const finder=createFindPanel({readClipboard:field=>pasteIntoFind(field),editor,panel:findPanel,$,canvas,sheets:pagesSurface,pictures,notice:$('notice'),
  focusEditor,setOpen:setFindPanelOpen,beforeOpen:()=>showFamily(null)});
act('find',()=>finder.toggle());
document.addEventListener('keydown',e=>{if(e.key==='Escape'){if(activeFamily && tools.contains(document.activeElement)){
  const toggle=$(activeFamily+'-tools-toggle');showFamily(null);toggle.focus();return;
}if(dictationPhase!=='idle'){clearDictation();post({dictation:'cancel'});}dismissTip();setFindPanelOpen(false);if(painter){stopPainter();$('notice').textContent='';}focusEditor();}});
canvas.addEventListener('scroll',schedulePosition);
// A toolbar button can lose keyboard focus while the mouse is still over it.
// Track both inputs, including the border buttons created when their menu opens.
let hoveredTool=null, focusedTool=null, shownTool=null, tipTimer;
function toolAt(target){
  return target?.closest?.('#tools [aria-label]:is(button,input,select), #status [aria-label]:is(button,input), #picture-frame button[aria-label], #table-frame button[aria-label], .ruler-track [aria-label], #choice-menu:is([data-icons],[data-placement]) button[aria-label]') ?? null;
}
function dismissTip(){
  clearTimeout(tipTimer);
  hoveredTool=focusedTool=shownTool=null;
  tip.hidden=true;
}
function positionTip(){
  if(tip.hidden || !shownTool)return;
  if(!shownTool.isConnected || shownTool.closest('[hidden]')){dismissTip();return;}
  const icon=shownTool.getBoundingClientRect();
  const group=shownTool.closest('#tools,#status,#choice-menu,.ruler-track.horizontal');
  const bounds=group?.getBoundingClientRect() ?? icon;
  // An open family strip floats below the toolbar; keep the tip clear of it too.
  const strip=group?.id==='tools' ? group.querySelector('.family-panel:not([hidden])')?.getBoundingClientRect() : null;
  const bottom=Math.max(bounds.bottom,strip?.bottom ?? -Infinity);
  const gap=12,edge=8,{offsetWidth:width,offsetHeight:height}=tip;
  const below=bottom+gap,above=bounds.top-gap-height;
  let top=below+height<=window.innerHeight-edge?below:above;
  if(top<edge)top=icon.bottom+gap+height<=window.innerHeight-edge?icon.bottom+gap:Math.max(edge,icon.top-gap-height);
  const x=icon.left+(icon.width-width)/2;
  tip.style.left=Math.max(edge,Math.min(x,window.innerWidth-width-edge))+'px';
  tip.style.top=top+'px';
}
function refreshTip(){
  clearTimeout(tipTimer);
  if(!$('tool-descriptions').checked){dismissTip();return;}
  const tool=hoveredTool || focusedTool;
  if(!tool){
    if(!tip.hidden)tipTimer=setTimeout(dismissTip,4000);
    return;
  }
  const label=tool.id==='inline-picture-handle'?'Drag to a text position, or click here and then between words.':tool.getAttribute('aria-label');
  if(tool!==shownTool || tip.textContent!==label)tip.textContent=label;
  shownTool=tool;
  tip.hidden=false;
  positionTip();
}
// Menus (such as the icon-only alignment grid) show the same help as toolbars.
for(const surface of [tools,status,choiceMenu,$('picture-frame'),tableFrame,...document.querySelectorAll('.ruler-track')]){
  surface.addEventListener('pointerover',e=>{
    if(e.pointerType==='touch')return;
    const tool=toolAt(e.target);
    if(tool===hoveredTool)return;
    hoveredTool=tool;
    refreshTip();
  },true);
  surface.addEventListener('pointerout',e=>{
    if(e.pointerType==='touch' || !hoveredTool || toolAt(e.target)!==hoveredTool)return;
    const next=toolAt(e.relatedTarget);
    if(next===hoveredTool)return;
    hoveredTool=next;
    refreshTip();
  },true);
  surface.addEventListener('focusin',e=>{
    focusedTool=toolAt(e.target);
    refreshTip();
  });
  surface.addEventListener('focusout',e=>{
    focusedTool=toolAt(e.relatedTarget);
    refreshTip();
  });
}
$('tool-descriptions').addEventListener('change',dismissTip);
enableTouchTips({surfaces:[tools,status,choiceMenu],toolAt,
  show:tool=>{if(!$('tool-descriptions').checked)return;hoveredTool=tool;refreshTip();},
  hide:()=>{hoveredTool=null;refreshTip();}});
enableFamilyAutoClose({editorDom:editor.view.dom,isOpen:()=>activeFamily!==null,close:()=>showFamily(null)});
let typingFrame;
function revealTypingCaret(){
  cancelAnimationFrame(typingFrame);
  if(!document.body.classList.contains('journal-typing'))return;
  typingFrame=requestAnimationFrame(()=>{
    const surface=$(pictures.isPreview()?'picture-sheets':'canvas');
    const selection=document.getSelection();
    if(!surface.contains(document.activeElement) ||
       !selection?.isCollapsed || !surface.contains(selection.anchorNode))return;
    const caret=selection.getRangeAt(0).getBoundingClientRect();
    if(!caret.height)return;
    const visible=surface.getBoundingClientRect();
    if(caret.bottom>visible.bottom-8)surface.scrollTop+=caret.bottom-visible.bottom+8;
    else if(caret.top<visible.top+8)surface.scrollTop+=caret.top-visible.top-8;
  });
}
window.setJournalTyping=enabled=>{
  if(document.body.classList.contains('journal-typing')===enabled)return;
  document.body.classList.toggle('journal-typing',enabled);
  if(!enabled)$('primary-tools').scrollLeft=0;
  revealTypingCaret();
};
window.addEventListener('resize',revealTypingCaret);
window.addEventListener('resize',positionTip);
window.addEventListener('scroll',positionTip,true);
pagesSurface.addEventListener('journal-layout',positionTip);
document.addEventListener('pointerdown',dismissTip,true);
document.addEventListener('keydown',e=>{
  if(e.key==='Escape')dismissTip();
  if(e.key==='Tab')hoveredTool=null;
},true);
// Restore without focusing: phones keep their keyboard closed until the user taps.
try{const p=JSON.parse(initial.position||'{}');pictures.restore(p?.view,Object.keys(p || {}).every(key=>key==='independentHeading'));if(p.version===2){const max=editor.state.doc.content.size;editor.commands.setTextSelection({from:Math.max(1,Math.min(max,p.from||1)),to:Math.max(1,Math.min(max,p.to||1))});}else if(p.start||p.end){const point=offset=>{const w=document.createTreeWalker(editor.view.dom,NodeFilter.SHOW_TEXT);let n,last;while(n=w.nextNode()){last=n;if(offset<=n.length)return editor.view.posAtDOM(n,offset);offset-=n.length;}return last?editor.view.posAtDOM(last,last.length):1;};editor.commands.setTextSelection({from:point(p.start||0),to:point(p.end||0)});}requestAnimationFrame(()=>canvas.scrollTop=p.scroll||0);}catch(_){/* Keep the document usable when an old position cannot be restored. */}
ready=true;sync();post({ready:true});

window.addEventListener("pagehide",()=>{ready=false;clearTimeout(scrollTimer);editor.destroy();});
