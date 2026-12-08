import { Editor, Extension, Mark, Node as TiptapNode } from '@tiptap/core';
import { closeHistory } from '@tiptap/pm/history';
import {TableMap, mergeCells as mergeTableCells, selectedRect} from '@tiptap/pm/tables';
import { NodeSelection, Plugin, PluginKey, TextSelection } from '@tiptap/pm/state';
import { Decoration, DecorationSet } from '@tiptap/pm/view';
import StarterKit from '@tiptap/starter-kit';
import Bold from '@tiptap/extension-bold';
import TextAlign from '@tiptap/extension-text-align';
import { BackgroundColor, TextStyleKit } from '@tiptap/extension-text-style';
import { TableKit, Table, TableView } from '@tiptap/extension-table';
import Highlight from '@tiptap/extension-highlight';
import Subscript from '@tiptap/extension-subscript';
import Superscript from '@tiptap/extension-superscript';
import DOMPurify from 'dompurify';
import {highlightInk} from './highlight_contrast.mjs';
import {styleName} from './saved_styles.mjs';
import {JournalTagEntries,tagAttributes} from './tag_entries.mjs';
import {contentsAttribute,isNoteKind,JournalContents,JournalNote,JournalPageBreak,JournalSections,noteKindAttribute,noteTextAttribute,outlineAttribute,outlineLevel,pageBreakAttribute,sectionAttribute} from './document_references.mjs';

export const safeLink = value => /^(https?:|mailto:|studybible:|#)/i.test(value) && !/[\u0000-\u0020]/.test(value);
const imageSource = src => typeof src === 'string' &&
  src.length <= 1398136 &&
  /^data:image\/(?:png;base64,iVBORw0KGgo|jpe?g;base64,\/9j\/)[A-Za-z0-9+/]*={0,2}$/.test(src);

function imageWidth(el) {
  const attr = el.getAttribute('width');
  const match = /^(\d+(?:\.\d+)?)(pt|px)$/.exec(el.style.width);
  const pixels = /^\d+$/.test(attr ?? '') ? Number(attr) :
    (match ? Number(match[1]) * (match[2] === 'pt' ? 4 / 3 : 1) : 320);
  return Math.round(Math.min(1200, Math.max(1, pixels)));
}

function imageHeight(el) {
  const attr=el.getAttribute('height');
  const match=/^(\d+(?:\.\d+)?)(pt|px)$/.exec(el.style.height);
  const pixels=/^\d+$/.test(attr ?? '') ? Number(attr) :
    (match ? Number(match[1])*(match[2]==='pt'?4/3:1) : null);
  return pixels===null ? null : Math.round(Math.min(1200,Math.max(1,pixels)));
}

import {cellPaddingLengths,floatingStyle,pageGroup,pageGroupAttribute,pageLayer,pageLayerAttribute,shapeAttribute,shapeStyle,tableBackground,tableBackgroundAttribute,tableCellPadding,tableCellPaddingAttribute,tableFlow,textBoxAppearance,textBoxAttribute,textBoxStyle,textBoxStyleAttribute,textGap} from './picture_wrap.mjs';
const pictureAttrs = ['data-journal-anchor','data-journal-wrap','data-journal-flow',pageLayerAttribute,pageGroupAttribute];
const groupAttribute={
  default:null,
  parseHTML:el=>validAnchor(el.dataset.journalAnchor)?pageGroup(el.getAttribute(pageGroupAttribute)):null,
  renderHTML:attrs=>attrs.anchor && pageGroup(attrs.group)?{[pageGroupAttribute]:attrs.group}:{},
};
const layerAttribute={
  default:0,
  parseHTML:el=>validAnchor(el.dataset.journalAnchor)?pageLayer(el.getAttribute(pageLayerAttribute)):0,
  renderHTML:attrs=>attrs.anchor && pageLayer(attrs.layer)?{[pageLayerAttribute]:attrs.layer}:{},
};
const cellPaddingAttribute = {
  default:null,
  parseHTML:el=>tableCellPadding(el.getAttribute(tableCellPaddingAttribute))?.join(' ') ?? null,
  renderHTML:attrs=>{
    const sides=tableCellPadding(attrs.cellPadding);
    return sides ? {[tableCellPaddingAttribute]:sides.join(' '),style:'--journal-cell-padding: '+cellPaddingLengths(sides)} : {};
  },
};
const spacingAttribute = {
  default:null,parseHTML:el=>textGap(el.dataset.journalGap),
  renderHTML:attrs=>textGap(attrs.gap)?{'data-journal-gap':attrs.gap}:{},
};
const checkedWrap = value => ['left','right'].includes(value) ? value : null;
import {tabStops} from './ruler_format.mjs';
import {paragraphSpacingAttribute} from './paragraph_spacing.mjs';
import {validAnchor} from './picture_pages.mjs';
// A tab is one editable character with a stable HTML representation on reopen.
const JournalTab = TiptapNode.create({
  name:'journalTab',group:'inline',inline:true,atom:true,selectable:false,
  parseHTML:()=>[{tag:'span[data-journal-tab="true"]'}],
  renderHTML:()=>['span',{'data-journal-tab':'true'},'\t'],
  renderText:()=>'\t',
  addNodeView(){return ()=>{
    const dom=document.createElement('span');
    dom.dataset.journalTab='true';dom.textContent='\t';
    return {dom,ignoreMutation:mutation=>mutation.type==='attributes'};
  };},
  addKeyboardShortcuts(){return {Tab:()=>{
    const {editor}=this;
    if(editor.isActive('table') || editor.isActive('listItem') || editor.isActive('codeBlock'))return false;
    return editor.commands.insertContent({type:'journalTab'});
  }};},
});
const JournalImage = TiptapNode.create({
  name: 'journalImage',
  group: 'inline',
  inline: true,
  atom: true,
  addAttributes() {
    return {
      src: {default: null},
      alt: {default: ''},
      shape:{
        default:null,parseHTML:el=>shapeStyle(el.getAttribute(shapeAttribute)),
        renderHTML:attrs=>shapeStyle(attrs.shape)?{[shapeAttribute]:attrs.shape}:{},
      },
      width: {default: 320, parseHTML: imageWidth},
      height:{default:null,parseHTML:imageHeight,
        renderHTML:attrs=>attrs.height?{height:attrs.height}:{}},
      aspectLock:{default:null,parseHTML:el=>['true','false'].includes(el.dataset.journalAspectLock)
        ? el.dataset.journalAspectLock:null,
        renderHTML:attrs=>attrs.aspectLock===null?{}:{'data-journal-aspect-lock':attrs.aspectLock}},
      rotation:{default:0,parseHTML:el=>{
        const angle=Number(el.dataset.journalRotation);
        return Number.isFinite(angle) && Math.abs(angle)<=360?angle:0;
      },renderHTML:attrs=>attrs.rotation?{'data-journal-rotation':attrs.rotation,
        style:'transform:rotate('+attrs.rotation+'deg)'}:{}},
      gap:spacingAttribute,
      layer:layerAttribute,
      group:groupAttribute,
      anchor: {default:null, parseHTML:el=>validAnchor(el.dataset.journalAnchor) ? el.dataset.journalAnchor : null,
        renderHTML:a=>validAnchor(a.anchor) ? {'data-journal-anchor':a.anchor} : {}},
      flow: {default:null,parseHTML:el=>validAnchor(el.dataset.journalAnchor)?floatingStyle(el.dataset.journalFlow):null,
        renderHTML:a=>a.anchor && floatingStyle(a.flow)?{'data-journal-flow':a.flow}:{}},
      wrap: {default:null, parseHTML:el=>checkedWrap(el.dataset.journalWrap),
        renderHTML:a=>!a.anchor && checkedWrap(a.wrap) ? {'data-journal-wrap':a.wrap} : {}},
    };
  },
  parseHTML() {
    return [{tag: 'img', getAttrs: el => imageSource(el.getAttribute('src')) ? null : false}];
  },
  renderHTML({HTMLAttributes}) {
    return ['img', HTMLAttributes];
  },
});

const rowHeightAttribute='data-journal-row-height';
const journalRowHeight=value=>/^[1-9]\d{0,4}$/.test(String(value)) && Number(value)<=12000 ? Number(value) : null;
const JournalRowHeight=Extension.create({
  name:'journalRowHeight',
  addGlobalAttributes(){
    return [{types:['tableRow'],attributes:{rowHeight:{
      default:null,
      parseHTML:element=>journalRowHeight(element.getAttribute(rowHeightAttribute)),
      renderHTML:attrs=>{
        const height=journalRowHeight(attrs.rowHeight);
        return height ? {[rowHeightAttribute]:height,style:'height: '+height+'px'} : {};
      },
    }}}];
  },
});

export function cleanHTML(html) {
  const referenceAttrs=[contentsAttribute,noteKindAttribute,noteTextAttribute,pageBreakAttribute,sectionAttribute,outlineAttribute,...tagAttributes];
  const clean = DOMPurify.sanitize(html, {
    ALLOWED_TAGS: ['p','div','br','strong','b','em','i','u','s','strike','del','h1','h2','h3','h4','h5','h6','blockquote','ul','ol','li','a','span','pre','code','hr','table','thead','tbody','tr','th','td','sub','sup','mark','img'],
    ALLOWED_ATTR: ['data-journal-stops','data-journal-style','data-journal-tab',...pictureAttrs,...referenceAttrs,shapeAttribute,tableBackgroundAttribute,textBoxAttribute,textBoxStyleAttribute,'data-journal-gap','data-journal-keep-paragraphs',tableCellPaddingAttribute,'href','src','alt','width','height','style','data-journal-aspect-lock','data-journal-rotation','colspan','rowspan','colwidth',rowHeightAttribute,'start','data-color','data-journal-borders','data-journal-drop-cap','data-journal-drop-cap-text','data-journal-drop-cap-font'],
    ADD_URI_SAFE_ATTR: ['data-journal-stops','data-journal-style',...pictureAttrs,...referenceAttrs,shapeAttribute,tableBackgroundAttribute,textBoxAttribute,textBoxStyleAttribute,'data-journal-gap','data-journal-keep-paragraphs',tableCellPaddingAttribute,'width','height','data-journal-aspect-lock','data-journal-rotation','colspan','rowspan','colwidth',rowHeightAttribute,'data-journal-borders','data-journal-drop-cap','data-journal-drop-cap-text','data-journal-drop-cap-font'],
    ALLOW_DATA_ATTR: false,
    ALLOWED_URI_REGEXP: /^(https?:|mailto:|studybible:|#)/i,
  });
  const doc = new DOMParser().parseFromString(clean, 'text/html');
  const styles = ['color','background-color','font-family','font-size','text-align','font-weight','font-style','text-decoration','vertical-align','margin-left','margin-right','text-indent','margin-top','margin-bottom','line-height',...borderEdges.map(edge=>`border-${edge}-style`)];
  // A background-color on a block container is virtually always the source
  // app's own page background (e.g. pasting from a note app in dark mode),
  // not a deliberate highlight — highlights are always inline. Keep it only
  // on inline elements, so a paste never drags along someone else's theme.
  const blockBackgroundTags = new Set(['P','DIV','LI','UL','OL','H1','H2','H3','H4','H5','H6','BLOCKQUOTE','PRE','TABLE','THEAD','TBODY','TR','TD','TH']);
  for (const el of doc.body.querySelectorAll('*')) {
    if(el.tagName==='SUP' && isNoteKind(el.getAttribute(noteKindAttribute)) &&
      el.getAttribute(noteTextAttribute)?.trim())el.replaceChildren();
    else{el.removeAttribute(noteKindAttribute);el.removeAttribute(noteTextAttribute);}
    if(el.tagName==='DIV' && el.getAttribute(contentsAttribute)==='true')el.replaceChildren();
    else el.removeAttribute(contentsAttribute);
    if(el.tagName==='DIV' && el.getAttribute(pageBreakAttribute)==='true')el.replaceChildren();
    else el.removeAttribute(pageBreakAttribute);
    if(!/^H[1-6]$/.test(el.tagName) || el.getAttribute(sectionAttribute)!=='true')el.removeAttribute(sectionAttribute);
    if(!/^H[1-6]$/.test(el.tagName) || !outlineLevel(el.getAttribute(outlineAttribute)))el.removeAttribute(outlineAttribute);
    if (el.hasAttribute('data-journal-stops') && (!el.matches('p,h1,h2,h3,h4,h5,h6') || !tabStops(el.dataset.journalStops).length)) el.removeAttribute('data-journal-stops');
    if(el.hasAttribute('data-journal-style')){
      const name=styleName(el.getAttribute('data-journal-style'));
      if(el.matches('p,h1,h2,h3,h4,h5,h6') && name)el.setAttribute('data-journal-style',name);
      else el.removeAttribute('data-journal-style');
    }
    if (el.hasAttribute('data-journal-tab') &&
        (el.tagName!=='SPAN' || el.getAttribute('data-journal-tab')!=='true' || el.textContent!=='\t')) el.removeAttribute('data-journal-tab');
    if(!el.matches('img,table') || !validAnchor(el.dataset.journalAnchor) || !pageLayer(el.getAttribute(pageLayerAttribute))){
      el.removeAttribute(pageLayerAttribute);
    }
    if(!el.matches('img,table') || !validAnchor(el.dataset.journalAnchor) || !pageGroup(el.getAttribute(pageGroupAttribute))){
      el.removeAttribute(pageGroupAttribute);
    }
    if(el.tagName!=='IMG' || !shapeStyle(el.getAttribute(shapeAttribute)))el.removeAttribute(shapeAttribute);
    if(el.tagName!=='TABLE' || !tableBackground(el.getAttribute(tableBackgroundAttribute)))el.removeAttribute(tableBackgroundAttribute);
    if(el.tagName!=='TABLE' || el.getAttribute(textBoxAttribute)!=='true')el.removeAttribute(textBoxAttribute);
    if(!el.matches('img,table') || !textGap(el.dataset.journalGap))el.removeAttribute('data-journal-gap');
    if(!el.matches('table') || !validAnchor(el.dataset.journalAnchor) ||
      el.dataset.journalKeepParagraphs!=='true')el.removeAttribute('data-journal-keep-paragraphs');
    if (el.tagName === 'IMG') {
      if (!imageSource(el.getAttribute('src'))) {
        el.remove();
        continue;
      }
      if (!validAnchor(el.dataset.journalAnchor)) el.removeAttribute('data-journal-anchor');
      if (el.hasAttribute('data-journal-anchor') || !checkedWrap(el.dataset.journalWrap)) el.removeAttribute('data-journal-wrap');
      if(!el.hasAttribute('data-journal-anchor') || !floatingStyle(el.dataset.journalFlow))el.removeAttribute('data-journal-flow');
      el.setAttribute('width', imageWidth(el));
      const height=imageHeight(el);
      if(height)el.setAttribute('height',height);else el.removeAttribute('height');
      if(!['true','false'].includes(el.dataset.journalAspectLock))el.removeAttribute('data-journal-aspect-lock');
      const rotation=Number(el.dataset.journalRotation);
      if(!Number.isFinite(rotation) || rotation===0 || Math.abs(rotation)>360)el.removeAttribute('data-journal-rotation');
      else el.dataset.journalRotation=String(rotation);
      el.setAttribute('alt', (el.getAttribute('alt') ?? '').slice(0, 240));
      el.removeAttribute('style');
      continue;
    }
    const placedTable=el.matches('table') && validAnchor(el.dataset.journalAnchor);
    if(!placedTable)el.removeAttribute('data-journal-anchor');
    if(!placedTable || !tableFlow(el.dataset.journalFlow))el.removeAttribute('data-journal-flow');
    el.removeAttribute('data-journal-wrap');
    const kept = styles.map(key => [key, el.style.getPropertyValue(key)]).filter(([key,value]) => value && !/url\s*\(|expression|@import|var\s*\(/i.test(value) && !(key==='background-color' && blockBackgroundTags.has(el.tagName)));
    el.removeAttribute('style');
    for (const [key,value] of kept) el.style.setProperty(key,value);
    const boxStyle=el.hasAttribute(textBoxAttribute)?textBoxStyle(el.getAttribute(textBoxStyleAttribute)):null;
    if(boxStyle){
      const {backgroundColor,border}=textBoxAppearance(boxStyle);
      el.style.backgroundColor=backgroundColor;
      el.style.border=border;
    }else el.removeAttribute(textBoxStyleAttribute);
    const rowHeight=el.tagName==='TR'?journalRowHeight(el.getAttribute(rowHeightAttribute)):null;
    if(rowHeight)el.style.height=rowHeight+'px';
    else el.removeAttribute(rowHeightAttribute);
    const padding=el.matches('table,td,th')?tableCellPadding(el.getAttribute(tableCellPaddingAttribute)):null;
    if(padding)el.style.setProperty('--journal-cell-padding',cellPaddingLengths(padding));
    else el.removeAttribute(tableCellPaddingAttribute);


    if(el.tagName!=='P' || el.getAttribute('data-journal-drop-cap')!=='2')el.removeAttribute('data-journal-drop-cap');
    if(el.tagName!=='SPAN' || !['start','inline'].includes(el.getAttribute('data-journal-drop-cap-text')))el.removeAttribute('data-journal-drop-cap-text');
    if(!(el.hasAttribute('data-journal-drop-cap') || el.hasAttribute('data-journal-drop-cap-text')) || !['Explora','Almendra Display'].includes(el.getAttribute('data-journal-drop-cap-font')))el.removeAttribute('data-journal-drop-cap-font');
    for (const name of ['colspan','rowspan','colwidth']) {
      const value=el.getAttribute(name);
      if(value!==null && (!['TD','TH'].includes(el.tagName) ||
          !(name==='colwidth' ? /^\d+(,\d+)*$/ : /^[1-9]\d*$/).test(value))) {
        el.removeAttribute(name);
      }
    }
    if (el.tagName === 'A') {
      if (!safeLink(el.getAttribute('href') || '')) el.removeAttribute('href');
      el.setAttribute('rel','noopener noreferrer');
    }
  }
  // A blank line at the start of a paragraph does not make the first word
  // an inline cap. Repair the layout of notes saved by older editors.
  for (const paragraph of doc.body.querySelectorAll('p')) {
    const first = [...paragraph.childNodes].find(node =>
      node.nodeName !== 'BR' && (node.nodeType !== Node.TEXT_NODE || node.textContent.trim()));
    if (first?.nodeName === 'SPAN' &&
        first.getAttribute('data-journal-drop-cap-text') === 'inline') {
      first.setAttribute('data-journal-drop-cap-text', 'start');
    }
  }
  return doc.body.innerHTML;
}
const clamp = (value,max) => Math.min(max,Math.max(0,parseFloat(value)||0));
function rulerLength(value,signed=false) {
  const pixels=(parseFloat(value)||0)*(String(value).endsWith('pt')?4/3:1);
  return Math.min(1800,Math.max(signed?-1800:0,pixels));
}
export function parseLineSpacing(value) {
  const text = String(value ?? '').trim().replace(',', '.');
  if (!/^(?:\d+(?:\.\d+)?|\.\d+)$/.test(text)) return null;
  const lines = Number(text);
  return lines >= 0.5 && lines <= 5 ? Math.round(lines * 100) / 100 : null;
}
export const ParagraphLayout = Extension.create({
  name:'paragraphLayout',
  addGlobalAttributes(){return [{types:['paragraph','heading'],attributes:{
    savedStyle:{default:null,parseHTML:el=>styleName(el.getAttribute('data-journal-style'))||null,
      renderHTML:a=>styleName(a.savedStyle)?{'data-journal-style':styleName(a.savedStyle)}:{}},
    indent:{default:0,parseHTML:el=>rulerLength(el.style.marginLeft),renderHTML:a=>a.indent?{style:`margin-left:${rulerLength(a.indent)}px`}:{}},
    rightIndent:{default:0,parseHTML:el=>rulerLength(el.style.marginRight),renderHTML:a=>a.rightIndent?{style:`margin-right:${rulerLength(a.rightIndent)}px`}:{}},
    firstIndent:{default:0,parseHTML:el=>rulerLength(el.style.textIndent,true),renderHTML:a=>a.firstIndent?{style:`text-indent:${rulerLength(a.firstIndent,true)}px`}:{}},
    tabStops:{default:'',parseHTML:el=>tabStops(el.dataset.journalStops).join(' '),renderHTML:a=>a.tabStops?{'data-journal-stops':a.tabStops}:{}},
    spaceBefore:paragraphSpacingAttribute('margin-top'),
    spaceAfter:paragraphSpacingAttribute('margin-bottom'),
    lineSpacing:{default:null,parseHTML:el=>parseLineSpacing(el.style.lineHeight),renderHTML:a=>{
      const lines=parseLineSpacing(a.lineSpacing);
      return lines===null?{}:{style:`line-height:${lines}`};
    }},
  }},{types:['paragraph'],attributes:{
    dropCap:{
      default:false,
      keepOnSplit:false,
      parseHTML:el=>el.getAttribute('data-journal-drop-cap')==='2',
      renderHTML:attrs=>attrs.dropCap?{'data-journal-drop-cap':'2'}:{},
    },
    dropCapFont:{
      default:null,
      keepOnSplit:false,
      parseHTML:el=>['Explora','Almendra Display'].includes(el.getAttribute('data-journal-drop-cap-font'))?el.getAttribute('data-journal-drop-cap-font'):null,
      renderHTML:attrs=>attrs.dropCap&&['Explora','Almendra Display'].includes(attrs.dropCapFont)?{'data-journal-drop-cap-font':attrs.dropCapFont}:{},
    },
  }}];},
});
const DropCapText = Mark.create({
  name: 'dropCapText',
  priority: 1100,
  inclusive: false,
  addAttributes() {
    return {
      layout: {
        default: 'inline',
        parseHTML: el => el.getAttribute('data-journal-drop-cap-text'),
        renderHTML: attrs => ({'data-journal-drop-cap-text': attrs.layout}),
      },
      font: {
        default: null,
        parseHTML: el => el.getAttribute('data-journal-drop-cap-font'),
        renderHTML: attrs => ['Explora','Almendra Display'].includes(attrs.font) ? {'data-journal-drop-cap-font': attrs.font} : {},
      },
    };
  },
  parseHTML() { return [{tag: 'span[data-journal-drop-cap-text]'}]; },
  renderHTML({HTMLAttributes}) { return ['span', HTMLAttributes, 0]; },
});

export function dropCapTarget(editor, selection = editor.state.selection) {
  const {$from, $to, from, to} = selection;
  if (!(selection instanceof TextSelection) || !$from.sameParent($to) ||
      !['paragraph','heading'].includes($from.parent.type.name)) return null;
  for (let depth = 1; depth < $from.depth; depth++) {
    if (['tableCell', 'tableHeader', 'listItem'].includes($from.node(depth).type.name)) return null;
  }
  const paragraph = $from.parent;
  const start = $from.start();
  const type = editor.schema.marks.dropCapText;
  let first, last, existingMark;
  paragraph.forEach((child, offset) => {
    const mark = type.isInSet(child.marks);
    if (!mark) return;
    first ??= start + offset;
    last = start + offset + child.nodeSize;
    existingMark ??= mark;
  });
  if (selection.empty) {
    if (!paragraph.textContent.trim()) return null;
    return {selection, node: paragraph, start, from: first ?? from, to: last ?? to,
      active: Boolean(paragraph.attrs.dropCap || existingMark)};
  }
  const selectedText = paragraph.textBetween(from - start, to - start, '', '\uFFFC');
  if (!selectedText.trim() || selectedText.includes('\uFFFC')) return null;
  return {selection, node: paragraph, start, from, to, active: from === first && to === last};
}

export function applyDropCap(editor, target, typeface) {
  if (!target) return;
  const {selection, node, start, from, to} = target;
  const {tr, schema} = editor.state;
  const type = schema.marks.dropCapText;
  const enable = typeface !== undefined || !target.active;
  const font = ['Explora','Almendra Display'].includes(typeface) ? typeface : null;
  closeHistory(tr).setSelection(selection);
  tr.removeMark(start, start + node.content.size, type);
  // Clearing data-journal-drop-cap here also migrates a paragraph still using
  // the old CSS ::first-letter styling (see below) to the span-based mark the
  // next time its drop cap is toggled.
  tr.setNodeMarkup(start - 1, undefined, {...node.attrs, dropCap: false, dropCapFont: null});
  if (enable) {
    // An empty selection (the common "place the cursor and click Drop Cap"
    // path) used to set a paragraph-level attribute styled purely with CSS
    // ::first-letter. WebKit's double-tap word selection cannot select a
    // ::first-letter glyph, so the dropped letter could never be re-selected
    // to change its font. Target the first character as real, selectable
    // text instead, the same span-based mark the "select text, then apply"
    // path already uses.
    let markFrom = from, markTo = to;
    if (from === to) {
      const firstCharacter = /^\s*\S/.exec(node.textContent);
      if (!firstCharacter) return;
      markFrom = start + firstCharacter[0].length - 1;
      markTo = markFrom + 1;
    }
    const prefix = node.textBetween(0, markFrom - start, '', leaf =>
      leaf.type.name === 'hardBreak' ? '' : '\uFFFC');
    const layout = prefix.trim() ? 'inline' : 'start';
    tr.addMark(markFrom, markTo, type.create({layout, font}));
  }
  editor.view.dispatch(tr.removeStoredMark(type));
}
const borderEdges = ['top','right','bottom','left'];
const cellRows = ['top','middle','bottom'];
const cellColumns = ['left','center','right'];
const cellStyle = (property, values) => ({
  default: null,
  parseHTML: el => {
    const value = el.style.getPropertyValue(property);
    return values.includes(value) ? value : null;
  },
  renderHTML: attrs => {
    const value = attrs[property];
    return values.includes(value) ? {style: property + ': ' + value} : {};
  },
});
const TableBorders = Extension.create({
  name: 'journalTableBorders',
  addGlobalAttributes() {
    return [{
      types: ['tableCell','tableHeader'],
      attributes: {
        'vertical-align': cellStyle('vertical-align',cellRows),
        'text-align': cellStyle('text-align',cellColumns),
        cellPadding: cellPaddingAttribute,
        hiddenBorders: {
          default: [],
          parseHTML: el => borderEdges.filter(edge =>
            el.getAttribute('data-journal-borders')?.split(' ').includes(edge) ||
            ['hidden','none'].includes(el.style.getPropertyValue(`border-${edge}-style`))),
          renderHTML: attrs => attrs.hiddenBorders.length
            ? {'data-journal-borders': borderEdges.filter(edge => attrs.hiddenBorders.includes(edge)).join(' ')}
            : {},
        },
      },
    }];
  },
});
class JournalTableView extends TableView {
  constructor(node,...options){
    super(node,...options);this.updatePlacementStyles(node);
  }
  update(node){
    if(!super.update(node))return false;
    this.updatePlacementStyles(node);
    return true;
  }
  updatePlacementStyles(node){
    if(node.attrs.gap)this.table.dataset.journalGap=node.attrs.gap;
    else delete this.table.dataset.journalGap;
    if(node.attrs.anchor)this.table.dataset.journalAnchor=node.attrs.anchor;
    else delete this.table.dataset.journalAnchor;
    for(const [name,value] of [[tableBackgroundAttribute,tableBackground(node.attrs.background)],
      [textBoxAttribute,node.attrs.textBox?'true':null]]){
      if(value)this.table.setAttribute(name,value);else this.table.removeAttribute(name);
    }
    const boxStyle=node.attrs.textBox?textBoxStyle(node.attrs.boxStyle):null;
    if(boxStyle){
      const {backgroundColor,border}=textBoxAppearance(boxStyle);
      this.table.setAttribute(textBoxStyleAttribute,boxStyle);
      this.table.style.backgroundColor=backgroundColor;
      this.table.style.border=border;
    }else{
      this.table.removeAttribute(textBoxStyleAttribute);
      this.table.style.removeProperty('background-color');
      this.table.style.removeProperty('border');
    }
    const padding=tableCellPadding(node.attrs.cellPadding);
    if(padding){
      this.table.setAttribute(tableCellPaddingAttribute,padding.join(' '));
      this.table.style.setProperty('--journal-cell-padding',cellPaddingLengths(padding));
    }else{
      this.table.removeAttribute(tableCellPaddingAttribute);
      this.table.style.removeProperty('--journal-cell-padding');
    }
  }
}

// Keep the resized widths when the library combines neighboring cells.
const JournalTable = Table.extend({
  addAttributes() {
    return {
      ...this.parent?.(),
      anchor:{
        default:null,
        parseHTML:el=>validAnchor(el.dataset.journalAnchor) ? el.dataset.journalAnchor : null,
        renderHTML:attrs=>validAnchor(attrs.anchor) ? {'data-journal-anchor':attrs.anchor} : {},
      },
      flow:{
        default:null,
        parseHTML:el=>validAnchor(el.dataset.journalAnchor)?tableFlow(el.dataset.journalFlow):null,
        renderHTML:attrs=>attrs.anchor && tableFlow(attrs.flow)?{'data-journal-flow':attrs.flow}:{},
      },
      keepParagraphs:{
        default:false,
        parseHTML:el=>Boolean(validAnchor(el.dataset.journalAnchor) && el.dataset.journalKeepParagraphs==='true'),
        renderHTML:attrs=>attrs.anchor && attrs.keepParagraphs?{'data-journal-keep-paragraphs':'true'}:{},
      },
      gap:spacingAttribute,
      layer:layerAttribute,
      group:groupAttribute,
      cellPadding:cellPaddingAttribute,
      background:{
        default:null,parseHTML:el=>tableBackground(el.getAttribute(tableBackgroundAttribute)),
        renderHTML:attrs=>tableBackground(attrs.background)?{[tableBackgroundAttribute]:attrs.background}:{},
      },
      textBox:{
        default:false,parseHTML:el=>el.getAttribute(textBoxAttribute)==='true',
        renderHTML:attrs=>attrs.textBox?{[textBoxAttribute]:'true'}:{},
      },
      boxStyle:{
        default:null,
        parseHTML:el=>el.getAttribute(textBoxAttribute)==='true'?textBoxStyle(el.getAttribute(textBoxStyleAttribute)):null,
        renderHTML:attrs=>{
          const value=attrs.textBox?textBoxStyle(attrs.boxStyle):null;
          if(!value)return {};
          const {backgroundColor,border}=textBoxAppearance(value);
          return {[textBoxStyleAttribute]:value,style:'background-color: '+backgroundColor+(border?'; border: '+border:'')};
        },
      },
    };
  },
  addCommands() {
    return {...this.parent?.(),mergeCells:()=>({state,dispatch})=>{
      if(!mergeTableCells(state))return false;
      if(!dispatch)return true;
      const rect=selectedRect(state), widths=[];
      for(let col=rect.left;col<rect.right;col++) {
        let width=0;
        for(let row=rect.top;row<rect.bottom && !width;row++) {
          const position=rect.map.map[row*rect.map.width+col];
          const cell=rect.table.nodeAt(position), left=rect.map.findCell(position).left;
          width=cell.attrs.colwidth?.[col-left] || 0;
        }
        widths.push(width);
      }
      return mergeTableCells(state,tr=>{
        if(widths.some(Boolean)) {
          const position=tr.selection.$anchorCell.pos, cell=tr.doc.nodeAt(position);
          tr.setNodeMarkup(position,undefined,{...cell.attrs,colwidth:widths});
        }
        dispatch(tr);
      });
    }};
  },
});
const RegularWeight = Mark.create({
  name:'regularWeight',
  excludes:'bold regularWeight',
  parseHTML:()=>[{style:'font-weight',getAttrs:value=>/^(normal|400)$/.test(value)?null:false}],
  renderHTML:()=>['span',{style:'font-weight: normal'},0],
});

function inHeaderCell($pos) {
  for(let depth=$pos.depth;depth>0;depth--){
    const role=$pos.node(depth).type.spec.tableRole;
    if(role==='header_cell' || role==='cell')return role==='header_cell';
  }
  return false;
}

function visitSelectedText(doc,selection,visit) {
  for(const {$from,$to} of selection.ranges){
    doc.nodesBetween($from.pos,$to.pos,(node,pos)=>{
      if(node.isText)visit(node,Math.max($from.pos,pos),Math.min($to.pos,pos+node.nodeSize));
    });
  }
}

function effectiveBold(schema,marks,$pos) {
  return Boolean(schema.marks.bold.isInSet(marks) ||
    (inHeaderCell($pos) && !schema.marks.regularWeight.isInSet(marks)));
}

export function isJournalBold({doc,selection,storedMarks}) {
  const schema=doc.type.schema;
  if(selection.empty)return effectiveBold(schema,storedMarks ?? selection.$from.marks(),selection.$from);
  let found=false,allBold=true;
  visitSelectedText(doc,selection,(node,from)=>{
    found=true;
    allBold=allBold && effectiveBold(schema,node.marks,doc.resolve(from));
  });
  return found && allBold;
}

// A header cell is bold even without a bold mark. Record an explicit regular
// weight when removing that inherited appearance so the header remains a header.
const JournalBold = Bold.extend({
  excludes:'bold regularWeight',
  addCommands(){
    return {...this.parent?.(),toggleBold:()=>({tr,commands})=>{
      const {doc,selection}=tr;
      const regular=doc.type.schema.marks.regularWeight;
      if(!isJournalBold(tr))return commands.setBold();
      commands.unsetBold();
      if(selection.empty){
        if(inHeaderCell(selection.$from))tr.addStoredMark(regular.create());
      }else{
        visitSelectedText(doc,selection,(_node,from,to)=>{
          if(inHeaderCell(doc.resolve(from)))tr.addMark(from,to,regular.create());
        });
      }
      return true;
    }};
  },
});

const dictationPreviewKey = new PluginKey('journalDictationPreview');
const DictationPreview = Extension.create({
  name: 'journalDictationPreview',
  addProseMirrorPlugins() {
    return [new Plugin({
      key: dictationPreviewKey,
      state: {
        init: () => DecorationSet.empty,
        apply(tr, previous) {
          const preview = tr.getMeta(dictationPreviewKey);
          if (!preview) return previous.map(tr.mapping, tr.doc);
          if (!preview.text) return DecorationSet.empty;
          return DecorationSet.create(tr.doc, [
            Decoration.widget(preview.position, view => {
              const span = view.dom.ownerDocument.createElement('span');
              span.className = 'journal-dictation-preview';
              span.textContent = preview.text;
              return span;
            }, {side: -1, ignoreSelection: true}),
          ]);
        },
      },
      props: {
        decorations: state => dictationPreviewKey.getState(state),
      },
    })];
  },
});
// WebKit drops the visible text selection, and `document.getSelection()`,
// the moment the editor blurs — which happens whenever the software keyboard
// is dismissed. The selection itself survives in ProseMirror's state (toolbar
// commands already fall back to it via liveEditorSelection), but with no
// visible highlight the selection looks lost, so acting on it feels
// unreliable. Keep a muted highlight over it while blurred, as a visible,
// literal "this is still selected" signal, and let the normal blue selection
// take back over the moment the editor is focused again.
const heldSelectionKey = new PluginKey('journalHeldSelection');
const HeldSelectionHighlight = Extension.create({
  name: 'journalHeldSelectionHighlight',
  addProseMirrorPlugins() {
    return [new Plugin({
      key: heldSelectionKey,
      state: {
        init: () => ({focused: true, decorations: DecorationSet.empty}),
        apply(tr, previous, _old, newState) {
          const meta = tr.getMeta(heldSelectionKey);
          const focused = meta ? meta.focused : previous.focused;
          const sel = newState.selection;
          const decorations = !focused && sel instanceof TextSelection && !sel.empty
            ? DecorationSet.create(newState.doc, [Decoration.inline(sel.from, sel.to, {class: 'journal-held-selection'})])
            : DecorationSet.empty;
          return {focused, decorations};
        },
      },
      props: {
        decorations: state => heldSelectionKey.getState(state).decorations,
        handleDOMEvents: {
          blur(view) {
            view.dispatch(view.state.tr.setMeta(heldSelectionKey, {focused: false}));
            return false;
          },
          focus(view) {
            view.dispatch(view.state.tr.setMeta(heldSelectionKey, {focused: true}));
            return false;
          },
        },
      },
    })];
  },
});
export function setDictationPreview(editor, text = '', position = 0) {
  const state = editor.state;
  if (!text && dictationPreviewKey.getState(state) === DecorationSet.empty) return;
  editor.view.dispatch(state.tr
    .setMeta(dictationPreviewKey, {text, position})
    .setMeta('addToHistory', false));
}
export function commitDictation(editor, text, selection) {
  setDictationPreview(editor);
  // Keep dictation separate from typing before and after it in Undo history.
  editor.view.dispatch(closeHistory(editor.state.tr));
  pastePlainText(editor, text, selection);
  editor.view.dispatch(closeHistory(editor.state.tr));
}
const JournalBackgroundColor = BackgroundColor.extend({
  addGlobalAttributes() {
    return this.parent().map(group => ({...group, attributes: {
      ...group.attributes,
      backgroundColor: {...group.attributes.backgroundColor, renderHTML: attrs => {
        const rendered = group.attributes.backgroundColor.renderHTML(attrs);
        const ink = highlightInk(attrs.backgroundColor);
        return ink ? {style: `${rendered.style}; --journal-highlight-ink: ${ink}`} : rendered;
      }},
    }}));
  },
});

const JournalHighlight = Highlight.extend({
  addAttributes() {
    const attributes = this.parent();
    return {...attributes, color: {...attributes.color, renderHTML: attrs => {
      const rendered = attributes.color.renderHTML(attrs);
      const ink = highlightInk(attrs.color);
      return ink ? {...rendered, style: `${rendered.style}; --journal-highlight-ink: ${ink}`} : rendered;
    }}};
  },
});

export function createEditor(element,html,options={}) {
  return new Editor({
    element,
    extensions:[StarterKit.configure({bold:false,link:{openOnClick:false,autolink:false,protocols:['studybible'],isAllowedUri:url=>safeLink(url)}}),JournalBold,RegularWeight,TextStyleKit.configure({backgroundColor:false}),JournalBackgroundColor,TextAlign.configure({types:['heading','paragraph']}),ParagraphLayout,DropCapText,JournalHighlight.configure({multicolor:true}),Subscript,Superscript,TableKit.configure({table:false}),JournalRowHeight,JournalTable.configure({resizable:true,allowTableNodeSelection:true,handleWidth:8,cellMinWidth:40,View:JournalTableView}),TableBorders,JournalImage,JournalTab,JournalNote,JournalContents,JournalPageBreak,JournalSections,JournalTagEntries,JournalFindHighlight,JournalShowBreaks,DictationPreview,HeldSelectionHighlight],
    content:cleanHTML(html),
    editorProps:{attributes:{role:'textbox','aria-label':'Journal document','aria-multiline':'true',spellcheck:'true'},transformPastedHTML:cleanHTML,handleDrop:()=>true,handleKeyDown:deletePreviousCharacter,
      handleClickOn(view, _pos, node, nodePos, _event, direct) {
        if (!direct || node.type.name !== 'journalImage') return false;
        view.dispatch(view.state.tr.setSelection(NodeSelection.create(view.state.doc, nodePos)));
        return true;
      }},
    ...options,
  });
}

const characterSegments = typeof Intl.Segmenter === 'function'
  ? new Intl.Segmenter(undefined, {granularity: 'grapheme'})
  : null;

function deletePreviousCharacter(view, event) {
  if (event.key !== 'Backspace' || event.metaKey || event.ctrlKey ||
      event.altKey || event.shiftKey || event.isComposing || view.composing ||
      !characterSegments) return false;
  const {selection, tr} = view.state;
  const {$cursor} = selection;
  if (!$cursor?.parent.isTextblock || $cursor.parentOffset === 0) return false;
  const prefix = $cursor.parent.textBetween(0, $cursor.parentOffset, '', '\uFFFC');
  const previous = characterSegments.segment(prefix).containing(prefix.length - 1);
  if (!previous) return false;
  view.dispatch(tr.delete($cursor.pos - previous.segment.length, $cursor.pos).scrollIntoView());
  return true;
}
function selectedCells({doc, selection}) {
  const cells = [];
  if (typeof selection.forEachCell === 'function') {
    selection.forEachCell((node, pos) => cells.push({node, pos}));
  } else {
    const from = selection.$from;
    for (let depth = from.depth; depth > 0; depth--) {
      const node = from.node(depth);
      if (['tableCell','tableHeader'].includes(node.type.name)) {
        const pos = from.before(depth);
        cells.push({node: doc.nodeAt(pos), pos});
        break;
      }
    }
  }
  return cells;
}

// A nested table has its own cell alignment.
function forCellParagraphs(cell,visit) {
  cell.descendants((node,offset)=>{
    if(node.type.name==='table')return false;
    if(node.type.name==='paragraph' || node.type.name==='heading')visit(node,offset);
  });
}
export function currentCellAlignment(state) {
  const positions=new Set();
  for(const {node} of selectedCells(state)){
    const row=node.attrs['vertical-align'] || 'top';
    const column=node.attrs['text-align'] || (node.type.name==='tableHeader'?'center':'left');
    forCellParagraphs(node,block=>positions.add(row+' '+(block.attrs.textAlign || column)));
  }
  return positions.size===1 ? [...positions][0] : null;
}
export function alignCellContents(editor,position,inlinePicture=false) {
  const [row,column]=position.split(' ');
  if(!cellRows.includes(row) || !cellColumns.includes(column))return;
  const {state}=editor,tr=closeHistory(state.tr);
  const selection=state.selection,bookmark=selection.getBookmark();
  const cells=selectedCells(state);
  if(!cells.length)return;
  for(const {node,pos} of cells){
    if(node.attrs['vertical-align']!==row || node.attrs['text-align']!==column){
      tr.setNodeMarkup(pos,undefined,{...node.attrs,'vertical-align':row,'text-align':column});
    }
    forCellParagraphs(node,(block,offset)=>{
      if(block.attrs.textAlign){
        tr.setNodeMarkup(pos+1+offset,undefined,{...block.attrs,textAlign:null});
      }
    });
  }
  if(inlinePicture && selection.node?.type.name==='journalImage' && selection.node.attrs.wrap){
    tr.setNodeMarkup(selection.from,undefined,{...selection.node.attrs,wrap:null});
  }
  if(!tr.docChanged)return;
  // Attribute-only changes keep every position, including the selected picture or cell range.
  tr.setSelection(bookmark.resolve(tr.doc));
  editor.view.dispatch(tr);
  editor.view.dispatch(closeHistory(editor.state.tr));
}
export function setTableBorders(editor, action) {
  const {doc,tr}=editor.state;
  const cells=selectedCells(editor.state);
  if (!cells.length) return;
  let rectangles, region;
  if(['outside','inside'].includes(action)) {
    const resolved=doc.resolve(cells[0].pos);
    for(let depth=resolved.depth;depth>0;depth--) {
      if(resolved.node(depth).type.name!=='table')continue;
      const start=resolved.start(depth), map=TableMap.get(resolved.node(depth));
      rectangles=cells.map(({pos})=>map.findCell(pos-start));
      region={left:Math.min(...rectangles.map(r=>r.left)),top:Math.min(...rectangles.map(r=>r.top)),
        right:Math.max(...rectangles.map(r=>r.right)),bottom:Math.max(...rectangles.map(r=>r.bottom))};
      break;
    }
    if(!region)return;
  }
  const hide = cells.some(({node}) => !node.attrs.hiddenBorders.includes(action));
  for (const [index,{node,pos}] of cells.entries()) {
    const hidden = new Set(node.attrs.hiddenBorders);
    if (action === 'all') hidden.clear();
    else if (action === 'none') borderEdges.forEach(edge => hidden.add(edge));
    else if (region) {
      hidden.clear();
      const cell=rectangles[index];
      for(const edge of borderEdges) {
        const exterior=cell[edge]===region[edge];
        if(action==='outside' ? !exterior : exterior)hidden.add(edge);
      }
    }
    else if (hide) hidden.add(action);
    else hidden.delete(action);
    tr.setNodeMarkup(pos, undefined, {...node.attrs, hiddenBorders:[...hidden]});
  }
  editor.view.dispatch(tr);
}

export function changeCase(editor, mode) {
  const {selection, doc, tr} = editor.state;
  const {from,to} = selection;
  if (from === to) return;
  const changes = [];
  let wordStart = true, sentenceStart = true;
  doc.nodesBetween(from,to,(node,pos) => {
    if (node.isTextblock) {
      wordStart = true;
      sentenceStart = true;
    }
    if (!node.isText) return;
    const start = Math.max(pos,from), end = Math.min(pos + node.nodeSize,to);
    const text = node.text.slice(start-pos,end-pos);
    let replacement = '';
    for (const character of text) {
      const lower = character.toLocaleLowerCase();
      const upper = character.toLocaleUpperCase();
      const cased = lower !== upper;
      const value = {
        lower,
        upper,
        sentence: sentenceStart ? upper : lower,
        words: wordStart ? upper : lower,
        toggle: character === lower ? upper : lower,
      }[mode] ?? character;
      replacement += value;
      wordStart = !/[\p{L}\p{M}\p{N}'’]/u.test(character);
      if (cased) sentenceStart = false;
      if (/[.!?]/u.test(character)) sentenceStart = true;
    }
    if (replacement !== text) changes.push({start,end,replacement,marks:node.marks});
  });
  for (const {start,end,replacement,marks} of changes.reverse()) {
    tr.replaceWith(start,end,editor.schema.text(replacement,marks));
  }
  if (tr.docChanged) editor.view.dispatch(tr);
}
export function indent(editor,direction) {
  if(editor.isActive('listItem')) return direction>0?editor.commands.sinkListItem('listItem'):editor.commands.liftListItem('listItem');
  const tr=editor.state.tr,{from,to}=editor.state.selection;
  editor.state.doc.nodesBetween(from,to,(node,pos)=>{if(['paragraph','heading'].includes(node.type.name))tr.setNodeMarkup(pos,undefined,{...node.attrs,indent:rulerLength(node.attrs.indent+direction*24)});});
  editor.view.dispatch(tr);
}
export {findMatches,replaceMatches} from './find_special.mjs';
import {JournalFindHighlight} from './find_special.mjs';
import {JournalShowBreaks} from './show_breaks.mjs';

// Insert literal clipboard text at the caret; block nodes would split a sentence.
export function pastePlainText(editor,text,selection) {
  const content=[];
  text.split(/\r\n?|\n/).forEach((line,i)=>{
    if(i)content.push({type:'hardBreak'});
    if(line)content.push({type:'text',text:line});
  });
  const chain=editor.chain();
  if(selection)chain.setTextSelection(selection);
  chain.insertContent(content).run();
}
