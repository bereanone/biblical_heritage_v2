import {Extension} from '@tiptap/core';

// #tag list formatting. A page that holds a #tag list marks the list's name
// line (data-tag-list) and the first line of each entry (data-tag-entry), so
// the Journal knows where one entry ends and the next begins, and which saved
// entry each came from. Neither mark is copied when a line is split, so
// pressing Return inside an entry continues that entry.

export const tagListAttribute='data-tag-list';
export const tagEntryAttribute='data-tag-entry';
export const tagAttributes=[tagListAttribute,tagEntryAttribute];

const cleanValue=value=>{
  const text=(value??'').trim();
  return text && text.length<=300 && !/[<>"]/.test(text)?text:null;
};

export const JournalTagEntries=Extension.create({
  name:'journalTagEntries',
  addGlobalAttributes(){return [{types:['paragraph','heading'],attributes:{
    tagList:{
      default:null,keepOnSplit:false,
      parseHTML:element=>cleanValue(element.getAttribute(tagListAttribute)),
      renderHTML:attrs=>attrs.tagList?{[tagListAttribute]:attrs.tagList}:{},
    },
    tagEntry:{
      default:null,keepOnSplit:false,
      parseHTML:element=>cleanValue(element.getAttribute(tagEntryAttribute)),
      renderHTML:attrs=>attrs.tagEntry?{[tagEntryAttribute]:attrs.tagEntry}:{},
    },
  }}];},
});

/// The block (paragraph or heading) holding the cursor, or null.
function currentBlock(state){
  const {$from}=state.selection;
  for(let depth=$from.depth;depth>0;depth--){
    const node=$from.node(depth);
    if(node.type.name==='paragraph'||node.type.name==='heading'){
      return {node,pos:$from.before(depth)};
    }
  }
  return null;
}

/// Starts a new #tag entry at the cursor's line, or, when that line already
/// starts one the Journal added, makes it part of the entry above. Returns
/// true when the line now starts an entry.
export function toggleTagEntryStart(editor){
  const block=currentBlock(editor.state);
  if(!block)return false;
  const starts=!block.node.attrs.tagEntry;
  const tr=editor.state.tr.setNodeMarkup(block.pos,undefined,{
    ...block.node.attrs,tagEntry:starts?'new':null,tagList:null,
  });
  editor.view.dispatch(tr);
  return starts;
}

/// The marks are shown only while writing; printed and saved pages keep
/// their own look.
export const tagEntryCSS=`
.tiptap [${tagListAttribute}]{font-weight:700}
.tiptap [${tagEntryAttribute}]{border-top:1px dashed var(--outline,#9aa3ad);padding-top:.35em;margin-top:.5em}
.tiptap [${tagEntryAttribute}]::before{content:"# entry";float:right;font:600 .62rem system-ui;opacity:.55;margin-left:.6em}
`;
