// The writing page has the keyboard while you type, so the Journal's File
// shortcuts (as in Word and Pages) are caught here and handed to the app:
// ⌘S Save, ⌘⇧S Save As, ⌘P Print, ⌘W Close, ⌘O Open, ⌘N New note.
// Ctrl takes the place of ⌘ off Apple devices.

export function fileShortcut(event){
  if(!(event.metaKey || event.ctrlKey) || event.altKey || event.repeat)return null;
  const key=event.key.toLowerCase();
  if(key==='s')return event.shiftKey?'saveAs':'save';
  if(event.shiftKey)return null;
  return {p:'print',w:'close',o:'open',n:'newNote'}[key] ?? null;
}

export function enableFileShortcuts(post){
  // Capture first, so ⌘⇧S means Save As here, as in Word, rather than
  // strikethrough (which keeps its toolbar button).
  window.addEventListener('keydown',event=>{
    const command=fileShortcut(event);
    if(!command)return;
    event.preventDefault();
    event.stopPropagation();
    post({fileCommand:command});
  },true);
}
