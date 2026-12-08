import {Extension,Node as TiptapNode} from '@tiptap/core';
import {Plugin} from '@tiptap/pm/state';
import {isHistoryTransaction} from '@tiptap/pm/history';

export const noteKindAttribute='data-journal-note';
export const noteTextAttribute='data-journal-note-text';
export const contentsAttribute='data-journal-toc';
export const sectionAttribute='data-journal-section';
export const outlineAttribute='data-journal-outline';
export const outlineRoles=['section','chapter','subchapter'];
export const outlineLevel=role=>outlineRoles.indexOf(role)+1;
export const isOutlineBoundary=role=>role==='section' || role==='chapter';
export const pageBreakAttribute='data-journal-page-break';
export const noteSelector='sup['+noteKindAttribute+']';
export const isNoteKind=value=>value==='footnote' || value==='endnote';

export const JournalNote=TiptapNode.create({
  name:'journalNote',group:'inline',inline:true,atom:true,selectable:false,
  addAttributes(){
    return {
      kind:{
        default:'footnote',parseHTML:el=>el.getAttribute(noteKindAttribute),
        renderHTML:attrs=>({[noteKindAttribute]:attrs.kind}),
      },
      text:{
        default:'',parseHTML:el=>el.getAttribute(noteTextAttribute),
        renderHTML:attrs=>({[noteTextAttribute]:attrs.text}),
      },
    };
  },
  parseHTML:()=>[{tag:noteSelector,priority:60,getAttrs:el=>
    isNoteKind(el.getAttribute(noteKindAttribute)) && Boolean(el.getAttribute(noteTextAttribute)?.trim())?null:false}],
  renderHTML:({node,HTMLAttributes})=>['sup',{
    ...HTMLAttributes,contenteditable:'false',role:'button',tabindex:0,
    'aria-label':node.attrs.kind==='footnote'?'Edit footnote':'Find endnote in Notes Index',
  }],
});

export const JournalContents=TiptapNode.create({
  name:'journalContents',group:'block',atom:true,
  parseHTML:()=>[{tag:'div['+contentsAttribute+'="true"]'}],
  renderHTML:()=>['div',{[contentsAttribute]:'true'}],
  addProseMirrorPlugins(){return [new Plugin({
    // Keep the TOC connected as soon as heading styles are applied. Existing
    // imported empty stubs are repaired on reopen without resetting the note.
    appendTransaction(transactions,_old,state){
      return !transactions.some(isHistoryTransaction) && transactions.some(tr=>tr.docChanged)?connectPrintedContents(state):null;
    },
    view(view){
      let pristine=true;
      queueMicrotask(()=>{
        if(view.isDestroyed || !pristine)return;
        const tr=connectPrintedContents(view.state);if(tr)view.dispatch(tr);
      });
      return {update(current,previous){if(current.state.doc!==previous.doc)pristine=false;}};
    },
  })];},
});

export const JournalPageBreak=TiptapNode.create({
  name:'journalPageBreak',group:'block',atom:true,
  parseHTML:()=>[{tag:'div['+pageBreakAttribute+'="true"]'}],
  renderHTML:()=>['div',{[pageBreakAttribute]:'true'}],
});

export const JournalSections=Extension.create({
  name:'journalSections',
  addGlobalAttributes(){return [{types:['heading'],attributes:{
    sectionStart:{
      default:false,parseHTML:element=>element.getAttribute(sectionAttribute)==='true',
      renderHTML:attrs=>attrs.sectionStart?{[sectionAttribute]:'true'}:{},
    },
    outlineRole:{
      default:null,
      parseHTML:element=>{
        const role=element.getAttribute(outlineAttribute);
        return outlineLevel(role)?role:null;
      },
      renderHTML:attrs=>outlineLevel(attrs.outlineRole)?{[outlineAttribute]:attrs.outlineRole}:{},
    },
  }}];},
});

export const referenceCSS=`
.tiptap{counter-reset:journal-footnotes journal-endnotes}
.tiptap sup[data-journal-note="footnote"]::before{counter-increment:journal-footnotes;content:counter(journal-footnotes)}
.tiptap sup[data-journal-note="endnote"]::before{counter-increment:journal-endnotes;content:counter(journal-endnotes,lower-roman)}
.journal-sheet sup[data-journal-note]::before{content:attr(data-journal-note-number)}
sup[data-journal-note]{cursor:pointer;font-size:.7em;line-height:0;font-weight:600;vertical-align:super}
sup[data-journal-note="footnote"]{font-size:max(1pt,calc(1em - 2pt))}
.tiptap div[data-journal-toc="true"]{cursor:pointer;border-inline-start:2px solid var(--outline);padding:.35em .6em}
.tiptap div[data-journal-toc="true"]::before{content:"Table of Contents · Open Page View"}
.tiptap div[data-journal-page-break="true"]{text-align:center;border-block:1px dashed var(--outline);margin:.6em 0}
.tiptap div[data-journal-page-break="true"]::before{content:"Page Break";font:.75em system-ui}
.journal-contents{list-style:none;padding:0}
.journal-contents:not(.continued)::before{content:"Table of Contents";display:block;font-weight:700;margin-bottom:.4em}
.journal-contents li{margin-inline-start:calc(var(--heading-indent,0)*1em)}
.journal-contents li a{display:grid;grid-template-columns:minmax(0,1fr) 4ch;gap:.65em;color:inherit;text-decoration:none}
.journal-contents li a:hover{text-decoration:underline}
.journal-contents li span:last-child{text-align:end;white-space:nowrap}
.journal-footnotes{position:absolute;z-index:3;background:inherit;border-top:1px solid currentColor;
  padding-top:.35em;font-size:.75em;line-height:1.35;display:flow-root}
.journal-note-entry{margin:.2em 0;white-space:pre-wrap;overflow-wrap:anywhere}
.journal-note-entry [data-journal-edit-note]{cursor:pointer}
.journal-note-entry [data-journal-endnote-index]{cursor:pointer;text-decoration:underline}
.journal-note-entry a{color:inherit}
.journal-note-source,.journal-note-edit{margin-inline-start:.45em}
.journal-note-edit{padding:0 .25em;font-size:.85em}
`;

const romans=[[1000,'m'],[900,'cm'],[500,'d'],[400,'cd'],[100,'c'],[90,'xc'],[50,'l'],[40,'xl'],[10,'x'],[9,'ix'],[5,'v'],[4,'iv'],[1,'i']];
function roman(number){
  if(number>3999)return String(number);
  return romans.map(([value,letters])=>{
    const count=Math.floor(number/value);
    number%=value;
    return letters.repeat(count);
  }).join('');
}

function noteEntry(marker,index=false){
  const entry=document.createElement('p');
  entry.className='journal-note-entry';
  const label=document.createElement('strong');
  const endnote=marker.dataset.journalNote==='endnote',number=marker.dataset.journalNoteNumber;
  const from=marker.dataset.notePos;
  if(index){
    const link=referenceLink(marker,(endnote?'Endnote ':'Footnote ')+number+'.');
    if(from!==undefined){
      link.dataset.journalIndexNote=from;
      link.tabIndex=0;
    }
    label.append(link);
  }else label.textContent=number+'.';
  if(!index && from!==undefined){
    if(endnote)label.dataset.journalEndnoteIndex=from;
    else label.dataset.journalEditNote=from;
    label.tabIndex=0;label.setAttribute('role','button');
    label.setAttribute('aria-label',endnote?'Find endnote '+number+' in Notes Index':'Edit footnote '+number);
  }
  entry.append(label,' '+marker.getAttribute(noteTextAttribute));
  return entry;
}

function chapterEndnotes(endnotes){
  if(!endnotes.length)return [];
  const heading=document.createElement('h2');
  heading.textContent='Chapter Endnotes';
  const entries=endnotes.splice(0);
  for(const entry of entries)entry.classList.add('journal-chapter-endnote');
  return [heading,...entries];
}

function referenceLink(marker,text){
  const link=document.createElement('a');
  link.href='#'+marker.dataset.journalReference;
  link.dataset.journalReferenceLink=marker.dataset.journalReference;
  link.textContent=text;
  return link;
}

function indexEntry(marker){
  const entry=noteEntry(marker,true);
  const link=referenceLink(marker,'Page …');
  link.className='journal-note-source';
  entry.append(link);
  if(marker.dataset.notePos!==undefined){
    const edit=document.createElement('button');
    edit.type='button';edit.className='journal-note-edit';edit.textContent='Edit note';
    edit.dataset.journalEditNote=marker.dataset.notePos;
    edit.setAttribute('aria-label','Edit '+marker.dataset.journalNote+' '+marker.dataset.journalNoteNumber);
    entry.append(edit);
  }
  return entry;
}

export function prepareReferences(source){
  const markers=[...source.querySelectorAll(noteSelector)];
  let feet=0,ends=0;
  for(const marker of markers){
    const kind=marker.getAttribute(noteKindAttribute);
    const number=kind==='footnote'?String(++feet):roman(++ends);
    marker.dataset.journalNoteNumber=number;
    marker.dataset.journalReference='journal-'+kind+'-'+number;
  }
  for(const marker of source.querySelectorAll('div['+contentsAttribute+'="true"]')){
    const headings=[...source.querySelectorAll('h1,h2,h3,h4,h5,h6')]
      .filter(heading=>!heading.closest('table') && heading.textContent.trim());
    const levels=headings.map(heading=>outlineLevel(heading.getAttribute(outlineAttribute)) ||
      (heading.hasAttribute('data-journal-style')?Number(heading.tagName.slice(1)):
        heading.matches('h1,['+sectionAttribute+'="true"]')?2:3));
    const base=levels.length?Math.min(...levels):1;
    const list=document.createElement('ol');
    list.className='journal-contents';
    for(const [index,heading] of headings.entries()){
      const id='journal-heading-'+(index+1);
      heading.dataset.journalHeading=id;
      const entry=document.createElement('li'),link=document.createElement('a');
      const title=document.createElement('span'),page=document.createElement('span');
      entry.style.setProperty('--heading-indent',String(levels[index]-base));
      title.textContent=heading.textContent.trim();page.dataset.headingPage=id;
      link.href='#'+id;link.dataset.journalHeadingLink=id;
      link.append(title,page);entry.append(link);list.append(entry);
    }
    if(!headings.length){
      const entry=document.createElement('li');
      entry.textContent='Apply heading styles to add entries.';
      list.append(entry);
    }
    marker.replaceWith(list);
  }
  if(!markers.length)return;
  const endnotes=[];
  for(const block of [...source.children]){
    if(block.hasAttribute(sectionAttribute) || isOutlineBoundary(block.getAttribute(outlineAttribute))){
      block.before(...chapterEndnotes(endnotes));
    }
    for(const marker of block.querySelectorAll('sup[data-journal-note="endnote"]'))endnotes.push(noteEntry(marker));
  }
  const heading=document.createElement('h2');
  heading.id='journal-notes-index';
  heading.tabIndex=-1;
  heading.dataset.journalNotesIndex='';
  heading.textContent='Notes Index';
  source.append(...chapterEndnotes(endnotes),heading,...markers.map(indexEntry));
}

export function pageFootnoteEntries(sheet){
  const markers=[...sheet.querySelectorAll('sup[data-journal-note="footnote"]')];
  markers.sort((a,b)=>Number(a.dataset.journalNoteNumber)-Number(b.dataset.journalNoteNumber));
  return markers.map(marker=>noteEntry(marker));
}

export function numberContentsPages(host){
  const pages=new Map();
  for(const heading of host.querySelectorAll('[data-journal-heading]')){
    const id=heading.dataset.journalHeading;
    if(pages.has(id))continue;
    heading.id=id;
    pages.set(id,heading.closest('.journal-sheet').dataset.page);
  }
  for(const field of host.querySelectorAll('[data-heading-page]'))field.textContent=pages.get(field.dataset.headingPage) ?? '';
  const references=new Map();
  for(const marker of host.querySelectorAll('[data-journal-reference]')){
    const id=marker.dataset.journalReference;
    if(references.has(id))continue;
    marker.id=id;
    references.set(id,marker.closest('.journal-sheet').dataset.page);
  }
  for(const link of host.querySelectorAll('.journal-note-source')){
    const page=references.get(link.dataset.journalReferenceLink);
    if(page)link.textContent='Page '+page;
    else link.remove();
  }
}

// A legacy typed contents list may have imported as page numbers with no
// titles. Upgrade that empty stub only when the writer requests a live TOC.
// Nonempty printed contents and the manuscript body are left alone.
export function emptyPrintedContentsRange(doc){
  const blocks=[];doc.forEach((node,pos)=>blocks.push({node,pos}));
  for(let i=0;i<blocks.length;i++){
    const first=blocks[i];
    if(first.node.type.name!=='paragraph' || !/^(?:table of )?contents$/i.test(first.node.textContent.trim()))continue;
    let j=i+1;
    while(j<blocks.length && blocks[j].node.type.name==='paragraph' && /^\d+[.)]?$/.test(blocks[j].node.textContent.trim()))j++;
    if(j-i>2)return {from:first.pos,to:blocks[j-1].pos+blocks[j-1].node.nodeSize};
  }
  return null;
}

function connectPrintedContents(state){
  let heading=false,contents=false;
  state.doc.forEach(node=>{
    if(node.type.name==='heading' && node.textContent.trim())heading=true;
    if(node.type.name==='journalContents')contents=true;
  });
  if(!heading || contents)return null;
  const range=emptyPrintedContentsRange(state.doc);
  return range?state.tr.replaceWith(range.from,range.to,state.schema.nodes.journalContents.create()):null;
}
