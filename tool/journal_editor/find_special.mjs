// Find and Replace across paragraph breaks, line breaks and tabs, written
// as Word writes them: ^p is a paragraph break, ^l a line break (Shift-
// Return), ^t a tab and ^^ a caret. Searching "^p—" finds every paragraph
// that starts with a dash, together with the break before it, and replacing
// it with " —" joins each such line to the one above.

import {Extension} from '@tiptap/core';
import {Plugin,PluginKey} from '@tiptap/pm/state';
import {Decoration,DecorationSet} from '@tiptap/pm/view';

const PARAGRAPH='\n',LINE='\u2028',TAB='\t',BARRIER='￼';

export const findCodes=[
  {code:'^p',label:'Paragraph break'},
  {code:'^l',label:'Line break'},
  {code:'^t',label:'Tab'},
  {code:'^^',label:'Caret ^'},
];

/// The pieces of a search or replacement: plain text, and the break and
/// tab characters its codes stand for.
export function findPieces(value){
  const pieces=[];let text='';
  for(let i=0;i<value.length;i++){
    const code=value[i]==='^'?(value[i+1]||'').toLowerCase():'';
    const special={p:PARAGRAPH,l:LINE,t:TAB}[code];
    if(special){if(text)pieces.push(text);text='';pieces.push(special);i++;}
    else if(code==='^'){text+='^';i++;}
    else text+=value[i];
  }
  if(text)pieces.push(text);
  return pieces;
}

// Curly and straight quotes, and non-breaking and ordinary spaces, match
// each other, as in Word. Each stands for one character, so places in the
// text are unchanged.
const folded={'\u2018':"'",'\u2019':"'",'\u201A':"'",'\u2032':"'",'\u02BC':"'",'\u201C':'"','\u201D':'"','\u201E':'"','\u2033':'"','\u00A0':' '};
const fold=value=>value.replace(/[\u2018\u2019\u201A\u2032\u02BC\u201C\u201D\u201E\u2033\u00A0]/g,ch=>folded[ch]);

/// The document as one run of text, with each character's place in it.
/// Neighbouring paragraphs are joined by a paragraph break; anything else
/// between them (a table, a list item's edge) is a barrier no match crosses.
function flatten(doc){
  let text='';const start=[],after=[];let last=null;
  doc.descendants((node,pos)=>{
    if(!node.isTextblock)return true;
    if(last){
      const end=last.pos+last.node.nodeSize;
      text+=end===pos?PARAGRAPH:BARRIER;start.push(end-1);after.push(pos+1);
    }
    let offset=pos+1;
    node.forEach(child=>{
      if(child.isText){
        const words=fold(child.text);
        for(let i=0;i<words.length;i++){text+=words[i];start.push(offset+i);after.push(offset+i+1);}
      }else{
        const name=child.type.name;
        text+=name==='hardBreak'?LINE:name==='journalTab'?TAB:BARRIER;
        start.push(offset);after.push(offset+child.nodeSize);
      }
      offset+=child.nodeSize;
    });
    last={node,pos};
    return false;
  });
  return {text,start,after};
}

const wordCharacter=/[\p{L}\p{M}\p{N}_'’]/u;

export function findMatches(doc,query,matchCase=false,wholeWord=false){
  const needle=fold(findPieces(query||'').join(''));
  if(!needle)return [];
  const {text,start,after}=flatten(doc);
  const re=new RegExp(needle.replace(/[.*+?^${}()|[\]\\]/g,'\\$&'),matchCase?'gu':'giu');
  const found=[];
  for(const m of text.matchAll(re)){
    if(!m[0].length||m[0].includes(BARRIER))continue;
    if(wholeWord){
      const before=text[m.index-1]||'',next=text[m.index+m[0].length]||'';
      if(wordCharacter.test(before)||wordCharacter.test(next))continue;
    }
    found.push({from:start[m.index],to:after[m.index+m[0].length-1]});
  }
  return found;
}

/// Replaces each match; a match across a paragraph break joins the two
/// paragraphs, and ^p, ^l and ^t in the replacement make breaks and tabs.
export function replaceMatches(editor,matches,replacement){
  const {schema}=editor;const tr=editor.state.tr;
  const pieces=findPieces(replacement||'');
  for(const m of [...matches].sort((a,b)=>b.from-a.from)){
    const marks=tr.doc.resolve(m.from).marks();
    tr.delete(m.from,m.to);
    let pos=m.from;
    for(const piece of pieces){
      if(piece===PARAGRAPH){tr.split(pos);pos+=2;}
      else if(piece===LINE&&schema.nodes.hardBreak){tr.insert(pos,schema.nodes.hardBreak.create());pos+=1;}
      else if(piece===TAB&&schema.nodes.journalTab){tr.insert(pos,schema.nodes.journalTab.create());pos+=1;}
      else{tr.insert(pos,schema.text(piece,marks));pos+=piece.length;}
    }
  }
  editor.view.dispatch(tr);
}

/// Puts [code] into a find or replace box at its cursor.
export function insertFindCode(input,code){
  const from=input.selectionStart??input.value.length,to=input.selectionEnd??from;
  input.value=input.value.slice(0,from)+code+input.value.slice(to);
  input.setSelectionRange(from+code.length,from+code.length);
  input.dispatchEvent(new Event('input',{bubbles:true}));
}

const blockTags=new Set(['P','H1','H2','H3','H4','H5','H6','LI','PRE','BLOCKQUOTE','DIV','DT','DD']);

/// The codes for copied HTML: one ^p between paragraphs, ^l for line
/// breaks, ^t for tabs. Null when the HTML holds no paragraphs or holds a
/// table, which a search cannot cross.
export function findCodesFromHtml(html){
  if(!html||!/<(?:p|h[1-6]|li|div|pre|blockquote)\b/i.test(html)||/<t(?:able|d|r)\b/i.test(html))return null;
  const body=new DOMParser().parseFromString(html,'text/html').body;
  const leaves=[...body.querySelectorAll('*')].filter(el=>blockTags.has(el.tagName)&&![...el.querySelectorAll('*')].some(inner=>blockTags.has(inner.tagName)));
  if(!leaves.length)return null;
  const words=node=>[...node.childNodes].map(child=>{
    if(child.nodeType===3)return child.textContent.replace(/\^/g,'^^').replace(/\t/g,'^t').replace(/\r?\n/g,' ');
    if(child.nodeType!==1)return '';
    if(child.tagName==='BR')return '^l';
    if(child.getAttribute('data-journal-tab')==='true')return '^t';
    return words(child);
  }).join('');
  return leaves.map(words).join('^p');
}

/// What a copy becomes in a find or replace box: its words, with breaks and
/// tabs as codes. The formatted copy is read first: the plain copy of a page
/// puts a blank line between paragraphs, which would read as two breaks.
export function findClipboardCode({html,text}){
  const blocks=findCodesFromHtml(html);
  if(blocks!=null)return blocks;
  if(!text && html)text=new DOMParser().parseFromString(html,'text/html').body.textContent||'';
  return (text??'').replace(/\^/g,'^^').replace(/\r\n?|\n/g,'^p').replace(/\u2028/g,'^l').replace(/\t/g,'^t');
}

/// Pasting into a find or replace box. The boxes always paste for
/// themselves: in the app's web views a plain paste into a text box can be
/// announced without the text arriving.
/// When the paste brings no words the page can read, [readClipboard] (the
/// app's own clipboard reader, as the toolbar's Paste uses) is asked instead.
export function enableFindPaste(input,readClipboard=null){
  input.addEventListener('paste',event=>{
    const data=event.clipboardData;
    const code=findClipboardCode({html:data?.getData('text/html'),text:data?.getData('text/plain')});
    if(!code && !readClipboard)return;
    event.preventDefault();
    if(code)insertFindCode(input,code);
    else readClipboard(input);
  });
}

/// Highlights for the find bar: every match, and the current one.
export const findHighlightKey=new PluginKey('journalFindHighlight');
export const JournalFindHighlight=Extension.create({
  name:'journalFindHighlight',
  addProseMirrorPlugins(){return [new Plugin({
    key:findHighlightKey,
    state:{
      init:()=>DecorationSet.empty,
      apply(tr,set){
        const marks=tr.getMeta(findHighlightKey);
        if(!marks)return set.map(tr.mapping,tr.doc);
        return DecorationSet.create(tr.doc,marks.map(m=>Decoration.inline(m.from,m.to,
          {class:m.current?'journal-find-match journal-find-current':'journal-find-match'})));
      },
    },
    props:{decorations:state=>findHighlightKey.getState(state)},
  })];},
});
