import {TextSelection} from '@tiptap/pm/state';
import {setShowBreaks,showBreaksCSS,showBreaksOn} from './show_breaks.mjs';
import {enableFindPaste,findCodes,findHighlightKey,findMatches,findPieces,insertFindCode,replaceMatches} from './find_special.mjs';

// The find bar, working as in Word and Pages: every match is highlighted and
// counted ("3 of 12"), the current one stands out, and the cursor stays in
// the find box while stepping through them. Replace changes the current
// match and moves to the next; Replace All is one change Undo reverses.
// Closing the bar leaves the current match selected in the page. The same
// highlights appear in Page View.

export const findPanelCSS=showBreaksCSS+`
.journal-find-match{background:rgba(255,206,0,.42);border-radius:2px}
.journal-find-current{background:#ff9632;color:#111}
::highlight(journal-find){background-color:rgba(255,206,0,.42)}
::highlight(journal-find-current){background-color:#ff9632;color:#111}
#matches{min-width:6.5em}
@media (max-width:600px){.find #query,.find #replacement{flex:1 1 100%}}
`;

export function findSpecialMenu(){
  return `<label class="choice" title="Show paragraph marks ¶, line breaks ↵ and tabs →"><input type="checkbox" id="show-breaks">Show breaks</label><select id="find-special" aria-label="Insert a special character into Find or Replace" title="Paragraph breaks, line breaks and tabs"><option value="">Special…</option>${findCodes.map(c=>`<option value="${c.code}">${c.label} (${c.code})</option>`).join('')}</select>`;
}

const apple=/Mac|iPhone|iPad|iPod/.test(navigator.platform||navigator.userAgent||'');

export function createFindPanel({readClipboard=null,editor,panel,$,canvas,sheets,pictures,notice,focusEditor,setOpen=open=>{panel.hidden=!open;},beforeOpen=()=>{}}){
  const query=$('query'),replacement=$('replacement'),count=$('matches');
  let all=[],current=-1,timer=null,field=query,leftField=0;
  for(const input of [query,replacement]){
    input.setAttribute('autocapitalize','off');input.setAttribute('autocorrect','off');
    input.setAttribute('autocomplete','off');input.spellcheck=false;
    enableFindPaste(input,readClipboard);
    input.addEventListener('focus',()=>{field=input;});
    input.addEventListener('blur',()=>{leftField=Date.now();});
  }
  query.setAttribute('enterkeyhint','search');replacement.setAttribute('enterkeyhint','done');
  const isOpen=()=>!panel.hidden;
  const options=()=>[$('match-case').checked,$('whole-word').checked];
  const say=text=>{if(notice)notice.textContent=text;};

  /// When nothing matches a search for one kind of break, says how many
  /// there are of the other kind (a line break where a paragraph break was
  /// searched for, or the reverse).
  function otherBreaks(){
    if(!/\^[pl]/i.test(query.value))return '';
    const swapped=query.value.replace(/\^\^|\^[pPlL]/g,code=>code==='^^'?code:/p/i.test(code)?'^l':'^p');
    const found=findMatches(editor.state.doc,swapped,...options()).length;
    if(!found)return '';
    return /\^p/i.test(query.value)
      ?` · ${found} with line breaks (^l) instead`
      :` · ${found} with paragraph breaks (^p) instead`;
  }
  function label(extra=''){
    const text=!query.value?'':!all.length?'No matches'+otherBreaks()
      :current<0?`${all.length} match${all.length===1?'':'es'}`:`${current+1} of ${all.length}`;
    count.textContent=extra?(text?`${extra} · ${text}`:extra):text;
  }
  function paintPages(){
    const highlights=globalThis.CSS?.highlights;
    if(!highlights || typeof Highlight==='undefined')return;
    highlights.delete('journal-find');highlights.delete('journal-find-current');
    if(!isOpen() || !pictures?.isPreview?.() || !pictures.pagesCurrent?.())return;
    const others=[],chosen=[];
    all.slice(0,3000).forEach((m,i)=>{
      const range=pictures.pageRange?.(m.from,m.to);
      if(range)(i===current?chosen:others).push(range);
    });
    highlights.set('journal-find',new Highlight(...others));
    highlights.set('journal-find-current',new Highlight(...chosen));
  }
  /// Draws the highlights; with [select], the current match is also
  /// selected in the page, as Pages does, while the cursor stays here.
  function paint(select=false){
    const marks=isOpen()?all.map((m,i)=>({from:m.from,to:m.to,current:i===current})):[];
    const tr=editor.state.tr.setMeta(findHighlightKey,marks).setMeta('addToHistory',false);
    const m=all[current];
    if(select && m)tr.setSelection(TextSelection.create(tr.doc,m.from,m.to));
    editor.view.dispatch(tr);
    paintPages();
  }
  /// Finds the matches again; the current one is the first at or after
  /// [anchor] (wrapping to the first), or none when [anchor] is null.
  function refresh(anchor){
    all=query.value?findMatches(editor.state.doc,query.value,...options()):[];
    current=anchor==null||!all.length?-1:Math.max(0,all.findIndex(m=>m.from>=anchor));
    if(anchor!=null && all.length && all.every(m=>m.from<anchor))current=0;
    paint();label();
  }
  function reveal(){
    const m=all[current];if(!m)return;
    if(pictures?.isPreview?.()){
      const range=pictures.pageRange?.(m.from,m.to),rect=range?.getBoundingClientRect(),area=sheets.getBoundingClientRect();
      if(rect?.height && (rect.top<area.top+30 || rect.bottom>area.bottom-30))sheets.scrollTop+=rect.top-area.top-area.height/3;
      return;
    }
    try{
      const rect=editor.view.coordsAtPos(m.from),area=canvas.getBoundingClientRect();
      if(rect.top<area.top+30 || rect.bottom>area.bottom-30)canvas.scrollTop+=rect.top-area.top-area.height/3;
    }catch{/* The match is not drawn yet. */}
  }
  function step(direction){
    if(!all.length){label();return;}
    let wrapped=false;
    if(current<0){
      const {from,to}=editor.state.selection;
      current=direction>0?all.findIndex(m=>m.from>=to):all.findLastIndex(m=>m.to<=from);
      if(current<0){current=direction>0?0:all.length-1;wrapped=true;}
    }else{
      current+=direction;
      if(current>=all.length){current=0;wrapped=true;}
      if(current<0){current=all.length-1;wrapped=true;}
    }
    paint(true);reveal();
    label(wrapped && all.length>1?(direction>0?'From the top':'From the end'):'');
  }
  const insertedLength=value=>findPieces(value).reduce((sum,piece)=>sum+(piece==='\n'?2:piece.length),0);
  function replaceOne(){
    const m=all[current];
    if(!m){step(1);return;}
    replaceMatches(editor,[m],replacement.value);
    refresh(m.from+insertedLength(replacement.value));
    if(all.length){reveal();label('Replaced 1');}
    else label('Replaced 1');
  }
  function replaceAll(){
    const n=all.length;
    if(!n){label();say('No matches to replace.');return;}
    replaceMatches(editor,all,replacement.value);
    refresh(null);
    label(`Replaced ${n}`);
    say(`Replaced ${n}. Undo reverses this change.`);
  }

  function selectedText(){
    const {from,to,empty}=editor.state.selection;
    if(empty || to-from>400)return null;
    const text=editor.state.doc.textBetween(from,to,'\n','');
    return text.trim()?text.replace(/\^/g,'^^').replace(/\n/g,'^p').replace(/\t/g,'^t'):null;
  }
  function open({replace=false}={}){
    const text=selectedText();
    beforeOpen();
    setOpen(true);
    if(text)query.value=text;
    const target=replace?replacement:query;
    target.focus();target.select();
    refresh(editor.state.selection.from);
    reveal();
  }
  function close(){
    const m=all[current];
    setOpen(false);
    if(m)editor.view.dispatch(editor.state.tr.setSelection(TextSelection.create(editor.state.doc,m.from,m.to)));
    focusEditor();
  }

  // Highlights come and go with the bar, however it opens or closes.
  new MutationObserver(()=>{
    if(isOpen())refresh(all[current]?.from ?? editor.state.selection.from);
    else{all=[];current=-1;paint();}
  }).observe(panel,{attributes:true,attributeFilter:['hidden']});
  editor.on('update',()=>{
    if(!isOpen())return;
    clearTimeout(timer);
    const at=all[current]?.from;
    timer=setTimeout(()=>{if(!editor.isDestroyed)refresh(at ?? null);},150);
  });
  editor.on('destroy',()=>clearTimeout(timer));
  sheets?.addEventListener('journal-layout',()=>{if(isOpen())paintPages();});
  query.addEventListener('input',()=>{refresh(editor.state.selection.from);reveal();});
  const breaks=$('show-breaks');
  breaks.checked=showBreaksOn(editor);
  breaks.addEventListener('change',()=>setShowBreaks(editor,breaks.checked));
  for(const id of ['match-case','whole-word'])$(id).addEventListener('change',()=>refresh(all[current]?.from ?? editor.state.selection.from));
  $('find-special').addEventListener('change',event=>{
    const code=event.target.value;event.target.value='';
    if(code){field.focus();insertFindCode(field,code);}
  });
  for(const [id,action] of [['previous',()=>step(-1)],['next',()=>step(1)],['replace',replaceOne],['replace-all',replaceAll],['close-find',close]]){
    $(id).addEventListener('click',event=>{event.preventDefault();action();});
  }
  panel.addEventListener('keydown',event=>{
    if(event.key==='Escape'){event.preventDefault();event.stopPropagation();close();return;}
    if(event.key!=='Enter' || event.isComposing)return;
    if(event.target===query){event.preventDefault();step(event.shiftKey?-1:1);}
    else if(event.target===replacement){event.preventDefault();replaceOne();}
  });
  document.addEventListener('keydown',event=>{
    const command=event.metaKey||event.ctrlKey;
    const letter=code=>event.code==='Key'+code || (event.key||'').toLowerCase()===code.toLowerCase();
    if(command && !event.shiftKey && !event.altKey && letter('F')){event.preventDefault();open();return;}
    if((apple && event.metaKey && event.altKey && event.code==='KeyF') || (!apple && event.ctrlKey && !event.altKey && event.code==='KeyH')){
      event.preventDefault();open({replace:true});return;
    }
    // Word's Show/Hide ¶ shortcut.
    if(command && event.shiftKey && !event.altKey && (event.code==='Digit8' || event.key==='8' || event.key==='*')){
      event.preventDefault();breaks.checked=!showBreaksOn(editor);setShowBreaks(editor,breaks.checked);return;
    }
    const again=(command && !event.altKey && letter('G')) || event.key==='F3';
    if(again && query.value){
      event.preventDefault();
      if(!isOpen()){beforeOpen();setOpen(true);}
      step(event.shiftKey?-1:1);
    }
  },true);

  /// The find or replace box a toolbar Paste should fill: the one being
  /// typed in, or the one just left to tap the toolbar.
  function pasteTarget(){
    if(!isOpen())return null;
    if(document.activeElement===query || document.activeElement===replacement)return document.activeElement;
    return Date.now()-leftField<2500?field:null;
  }
  return {open,close,isOpen,pasteTarget,toggle:()=>isOpen()?close():open()};
}
