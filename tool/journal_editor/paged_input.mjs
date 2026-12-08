import {TextSelection} from '@tiptap/pm/state';

const editKeys = {
  insertParagraph: 'Enter',
  insertLineBreak: 'Shift-Enter',
  deleteContentBackward: 'Backspace',
  deleteContentForward: 'Delete',
};
const formats = {
  formatBold: 'toggleBold',
  formatItalic: 'toggleItalic',
  formatUnderline: 'toggleUnderline',
  formatStrikeThrough: 'toggleStrike',
  historyUndo: 'undo',
  historyRedo: 'redo',
};

// The numbered sheets display the same ProseMirror document as Continuous
// view. Native selection and input land here, and only transactions save edits.
export function enablePagedInput({editor,sheets,syncSelection,position,repaint,restoreSelection}) {
  let composition=null,ended=false;
  sheets.contentEditable='true';
  sheets.setAttribute('role','textbox');
  sheets.setAttribute('aria-multiline','true');
  sheets.setAttribute('aria-label','Journal document on numbered pages');

  function insert(text){
    if(text!=null && text!=='')editor.view.dispatch(editor.state.tr.insertText(text));
  }
  function selectInputRange(event){
    const range=event.getTargetRanges?.()[0];
    if(!range || range.collapsed)return;
    const from=position(range.startContainer,range.startOffset,false);
    const to=position(range.endContainer,range.endOffset,true);
    if(from==null || to==null)return;
    editor.commands.setTextSelection({from,to});
  }
  sheets.addEventListener('beforeinput',event=>{
    // An IME updates a provisional DOM range. Commit its text only on end.
    if(event.isComposing || composition)return;
    if(event.inputType==='insertFromComposition' && ended){
      event.preventDefault();
      return;
    }
    if(!event.cancelable)return;
    event.preventDefault();
    syncSelection();
    const type=event.inputType;
    if(type==='insertText' || type==='insertReplacementText'){
      if(type==='insertReplacementText')selectInputRange(event);
      insert(event.data);
    }else if(editKeys[type]){
      const key=editKeys[type];
      const handled=editor.view.someProp('handleKeyDown',handle=>handle(
        editor.view,new KeyboardEvent('keydown',{key:key==='Shift-Enter'?'Enter':key,shiftKey:key==='Shift-Enter'})
      ));
      if(!handled && type.startsWith('delete')){
        selectInputRange(event);
        editor.commands.deleteSelection();
      }
    }else if(type.startsWith('delete') && type!=='deleteByCut'){
      selectInputRange(event);
      editor.commands.deleteSelection();
    }else if(formats[type]){
      editor.commands[formats[type]]();
    }
  });
  sheets.addEventListener('input',()=>{
    if(!composition)repaint();
  });
  sheets.addEventListener('compositionstart',()=>{
    syncSelection();
    composition={doc:editor.state.doc,selection:editor.state.selection};
    ended=false;
  });
  sheets.addEventListener('compositionend',event=>{
    const pending=composition;
    composition=null;
    if(!pending || editor.state.doc!==pending.doc){repaint();return;}
    ended=true;
    setTimeout(()=>{ended=false;},0);
    editor.view.dispatch(editor.state.tr.setSelection(pending.selection));
    if(event.data)insert(event.data);else repaint();
  });
  sheets.addEventListener('keydown',event=>{
    if(event.isComposing || composition || event.target.closest('img'))return;
    const key=event.key.toLowerCase(),mod=event.metaKey || event.ctrlKey;
    if(mod && !event.altKey && key==='a'){
      event.preventDefault();
      const selection=TextSelection.between(editor.state.doc.resolve(0),
        editor.state.doc.resolve(editor.state.doc.content.size));
      editor.view.dispatch(editor.state.tr.setSelection(selection));
      restoreSelection();
    }else if((mod && !event.altKey && ['b','i','u','z','y'].includes(key)) ||
       (!mod && !event.altKey && ['Tab','Backspace','Delete','Enter'].includes(event.key))){
      syncSelection();
      const handled=editor.view.someProp('handleKeyDown',handle=>handle(editor.view,event));
      if(handled){
        event.preventDefault();
        restoreSelection();
      }
    }
  });
  return {isComposing:()=>composition!==null};
}
