import {getMarkRange} from '@tiptap/core';

// A selected fragment of a cap still represents one drop-cap object. Clearing
// only the fragment would leave the rest enlarged and split the word.
export function removeDropCaps(tr,from,to,type){
  const ranges=new Map(),paragraphs=[];
  tr.doc.nodesBetween(from,to,(node,pos)=>{
    if(node.type.name==='paragraph' && (node.attrs.dropCap || node.attrs.dropCapFont)){
      paragraphs.push({node,pos});
    }
    if(!node.isText || !type.isInSet(node.marks))return;
    const range=getMarkRange(tr.doc.resolve(Math.max(from,pos)),type);
    if(range)ranges.set(range.from,range);
  });
  for(const {from:start,to:end} of ranges.values())tr.removeMark(start,end,type);
  for(const {node,pos} of paragraphs){
    tr.setNodeMarkup(pos,undefined,{...node.attrs,dropCap:false,dropCapFont:null});
  }
  return tr;
}
