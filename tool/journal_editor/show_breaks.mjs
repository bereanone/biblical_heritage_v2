import {Extension} from '@tiptap/core';
import {Plugin,PluginKey} from '@tiptap/pm/state';
import {Decoration,DecorationSet} from '@tiptap/pm/view';

// Show Breaks, like Word's ¶ button and Pages' Show Invisibles: a ¶ ends
// each paragraph, ↵ marks each line break (Shift-Return) and → each tab, so
// it is clear which break Find's ^p, ^l and ^t will match. The marks are
// drawn by the page's style, not written as text, so they are never copied,
// printed, saved or counted.

export const showBreaksKey=new PluginKey('journalShowBreaks');

function lineBreakMarks(doc){
  const marks=[];
  doc.descendants((node,pos)=>{
    if(node.type.name==='hardBreak'){
      marks.push(Decoration.widget(pos,()=>{
        const mark=document.createElement('span');
        mark.className='journal-break-mark';mark.contentEditable='false';
        return mark;
      },{side:-1,ignoreSelection:true,key:'line-break'}));
    }
  });
  return DecorationSet.create(doc,marks);
}

export const JournalShowBreaks=Extension.create({
  name:'journalShowBreaks',
  addProseMirrorPlugins(){return [new Plugin({
    key:showBreaksKey,
    state:{
      init:()=>({on:false,marks:DecorationSet.empty}),
      apply(tr,value,_old,state){
        const meta=tr.getMeta(showBreaksKey);
        const on=meta==null?value.on:meta;
        if(!on)return {on,marks:DecorationSet.empty};
        return {on,marks:meta!=null||tr.docChanged?lineBreakMarks(state.doc):value.marks};
      },
    },
    props:{
      decorations:state=>showBreaksKey.getState(state).marks,
      attributes:state=>showBreaksKey.getState(state).on?{class:'journal-show-breaks'}:{},
    },
  })];},
});

export function setShowBreaks(editor,on){
  editor.view.dispatch(editor.state.tr.setMeta(showBreaksKey,on).setMeta('addToHistory',false));
  document.body.classList.toggle('journal-show-breaks',on);
}
export const showBreaksOn=editor=>showBreaksKey.getState(editor.state)?.on===true;

const mark='color:var(--accent,#c8902e);opacity:.7;font-weight:400;font-style:normal;text-decoration:none;pointer-events:none;user-select:none;-webkit-user-select:none';
export const showBreaksCSS=`
body.journal-show-breaks :is(.tiptap,.journal-sheet) :is(p,h1,h2,h3,h4,h5,h6,li>p)::after{content:'¶';${mark};margin-left:.15em}
body.journal-show-breaks :is(.tiptap,.journal-sheet) .journal-break-mark::before{content:'↵';${mark}}
.journal-break-mark{display:none}
body.journal-show-breaks .journal-break-mark{display:inline}
body.journal-show-breaks :is(.tiptap,.journal-sheet) span[data-journal-tab]{position:relative}
body.journal-show-breaks :is(.tiptap,.journal-sheet) span[data-journal-tab]::before{content:'→';${mark};position:absolute;left:0}
`;
