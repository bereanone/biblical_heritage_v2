import {test,after} from 'node:test';
import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
const dom=new JSDOM('<!doctype html><html><head></head><body></body></html>',{pretendToBeVisual:true,url:'https://local.test'});
for(const name of ['window','document','navigator','DOMParser','Node','NodeFilter','HTMLElement','Element','MutationObserver','getComputedStyle','Event','KeyboardEvent'])Object.defineProperty(globalThis,name,{value:dom.window[name],configurable:true});
globalThis.requestAnimationFrame=cb=>setTimeout(cb,0);globalThis.cancelAnimationFrame=clearTimeout;
dom.window.Range.prototype.getClientRects=()=>[];dom.window.Range.prototype.getBoundingClientRect=()=>({top:0,left:0,right:0,bottom:0,width:0,height:0});
dom.window.HTMLElement.prototype.scrollIntoView=()=>{};
const html='<p>He said ‘grace’ twice: grace, grace.</p><p>For by him were all things created:</p><p>— Colossians 1:16</p><p>Who created all things:</p><p>— Ephesians 3:9</p><p>his work which he had made.--<br><br>— Genesis 2:2</p>';
const posted=[];window.Journal={postMessage:message=>posted.push(JSON.parse(message))};
window.JournalInitial={html,position:'{}'};
await import('./editor.mjs');
const editor=document.querySelector('#canvas .tiptap').editor;
after(async()=>{window.dispatchEvent(new window.Event('pagehide'));await new Promise(r=>setTimeout(r,400));editor.destroy();dom.window.close();});
const $=id=>document.getElementById(id);
const tick=()=>new Promise(resolve=>setTimeout(resolve,0));
const key=(target,init)=>target.dispatchEvent(new window.KeyboardEvent('keydown',{bubbles:true,cancelable:true,...init}));
const type=value=>{$('query').value=value;$('query').dispatchEvent(new window.Event('input'));};
const marked=()=>document.querySelectorAll('#canvas .journal-find-match').length;
const current=()=>document.querySelector('#canvas .journal-find-current')?.textContent;
const selected=()=>editor.state.doc.textBetween(editor.state.selection.from,editor.state.selection.to);

test('every match is highlighted and counted, and the cursor stays in Find',async()=>{
 $('find').click();await tick();
 assert.equal(document.activeElement,$('query'));
 type('grace');
 assert.equal($('matches').textContent,'1 of 3');
 assert.equal(marked(),3);
 key($('query'),{key:'Enter'});
 assert.equal($('matches').textContent,'2 of 3');
 assert.equal(document.activeElement,$('query'));
 assert.equal(selected(),'grace');
 key($('query'),{key:'Enter'});key($('query'),{key:'Enter'});
 assert.match($('matches').textContent,/^From the top · 1 of 3$/);
 key($('query'),{key:'Enter',shiftKey:true});
 assert.match($('matches').textContent,/^From the end · 3 of 3$/);
 type('nothing like this');
 assert.equal($('matches').textContent,'No matches');
 assert.equal(marked(),0);
});

test('straight quotes find curly ones',()=>{
 type("'grace'");
 assert.equal($('matches').textContent,'1 of 1');
});

test('Replace changes the current match and moves on; Replace All is one undo',()=>{
 const before=editor.getHTML();
 editor.commands.setTextSelection(1);
 type('grace');
 $('replacement').value='mercy';
 key($('replacement'),{key:'Enter'});
 assert.match(editor.getText(),/‘mercy’ twice: grace, grace/);
 assert.match($('matches').textContent,/^Replaced 1 · 1 of 2$/);
 assert.equal(current(),'grace');
 $('replace-all').click();
 assert.match(editor.getText(),/‘mercy’ twice: mercy, mercy/);
 assert.match($('matches').textContent,/^Replaced 2/);
 assert.ok(editor.commands.undo());assert.ok(editor.commands.undo());
 assert.equal(editor.getHTML(),before);
});

test('paragraph breaks can be found and replaced from the bar',()=>{
 type('^p—');
 assert.equal($('matches').textContent,'1 of 2');
 $('replacement').value=' —';
 $('replace-all').click();
 assert.match(editor.getHTML(),/<p>For by him were all things created: — Colossians 1:16<\/p>/);
 assert.match(editor.getHTML(),/<p>Who created all things: — Ephesians 3:9<\/p>/);
 editor.commands.undo();
});

test('the Special menu writes codes into the box last used',()=>{
 type('');
 $('query').focus();
 const menu=$('find-special');menu.value='^p';menu.dispatchEvent(new window.Event('change'));
 assert.equal($('query').value,'^p');
 assert.equal(menu.value,'');
});

test('Escape closes the bar, clears highlights and leaves the match selected',async()=>{
 type('Colossians');
 key($('query'),{key:'Escape'});await tick();
 assert.equal($('find-panel').hidden,true);
 assert.equal($('find').getAttribute('aria-expanded'),'false');
 assert.equal(marked(),0);
 assert.equal(selected(),'Colossians');
});

test('Cmd/Ctrl+F starts with the selected words; Cmd/Ctrl+G finds again',async()=>{
 const start=editor.state.doc.textContent.indexOf('Ephesians');
 let from=0;editor.state.doc.descendants((node,pos)=>{if(node.isText&&node.text.includes('Ephesians'))from=pos+node.text.indexOf('Ephesians');});
 editor.commands.setTextSelection({from,to:from+9});
 key(document,{key:'f',code:'KeyF',metaKey:true});await tick();
 assert.ok(start>=0);
 assert.equal($('query').value,'Ephesians');
 assert.equal($('matches').textContent,'1 of 1');
 type('all things');
 key(document,{key:'g',code:'KeyG',metaKey:true});
 assert.equal($('matches').textContent,'2 of 2');
});

test('a search for a paragraph break says when line breaks would match',()=>{
 $('find').click();
 type('made.--^p—');
 assert.equal($('matches').textContent,'No matches');
 type('.--^p^p—');
 assert.equal($('matches').textContent,'No matches · 1 with line breaks (^l) instead');
 type('.--^l^l—');
 assert.equal($('matches').textContent,'1 of 1');
});

test('Show breaks marks paragraph ends and line breaks, without adding text',()=>{
 const text=editor.getText(),html=editor.getHTML();
 $('show-breaks').click();
 assert.ok(document.body.classList.contains('journal-show-breaks'));
 assert.equal(document.querySelectorAll('#canvas .journal-break-mark').length,2);
 assert.equal(editor.getText(),text);assert.equal(editor.getHTML(),html);
 key(document,{key:'8',code:'Digit8',metaKey:true,shiftKey:true});
 assert.equal(document.body.classList.contains('journal-show-breaks'),false);
 assert.equal($('show-breaks').checked,false);
 assert.equal(document.querySelectorAll('#canvas .journal-break-mark').length,0);
});

test('the toolbar Paste fills the find box in use, not the page',()=>{
 $('find').click();
 const page=editor.getHTML();
 $('replacement').focus();$('replacement').value='';
 $('paste').click();
 const request=posted.findLast(message=>message.paste);
 assert.ok(request);assert.notEqual(request.plain,true);
 window.finishJournalPaste(request.paste,'html','<html><body><p data-pm-slice="1 1 []">made.</p><p>— Gen</p></body></html>');
 assert.equal($('replacement').value,'made.^p— Gen');
 assert.equal(document.activeElement,$('replacement'));
 assert.equal(editor.getHTML(),page);
 $('query').focus();$('query').value='';
 $('paste').click();
 const plain=posted.findLast(message=>message.paste);
 window.finishJournalPaste(plain.paste,'text','grace');
 assert.equal($('query').value,'grace');
});

test('Paste into Find asks for words only and explains an empty clipboard',()=>{
 if($('find-panel').hidden)$('find').click();
 $('query').focus();$('query').value='';
 $('paste').click();
 const request=posted.findLast(message=>message.paste);
 assert.equal(request.find,true);
 // Copied HTML without words is passed over for the plain text.
 assert.equal(window.finishJournalPaste(request.paste,'html','<html><body><img src="x.png"></body></html>'),false);
 assert.equal(window.finishJournalPaste(request.paste,'text','\n\n—'),true);
 assert.equal($('query').value,'^p^p—');
 // The copy from the page itself keeps its line breaks.
 $('query').value='';$('paste').click();
 const again=posted.findLast(message=>message.paste);
 window.finishJournalPaste(again.paste,'html','<html><body><p data-pm-slice="1 1 []"><br><br>—</p></body></html>');
 assert.equal($('query').value,'^l^l—');
 assert.equal($('matches').textContent,'1 of 1');
 // Only a picture: the box is left alone and the reason is given.
 $('replacement').focus();$('replacement').value='kept';
 $('paste').click();
 const picture=posted.findLast(message=>message.paste);
 window.finishJournalPaste(picture.paste,'notice','The clipboard holds no words.');
 assert.equal($('replacement').value,'kept');
 assert.match($('notice').textContent,/no words/);
});

test('a paste the page cannot read goes to the app clipboard reader',()=>{
 if($('find-panel').hidden)$('find').click();
 $('replacement').focus();$('replacement').value='';
 const before=posted.length;
 const event=new window.Event('paste',{bubbles:true,cancelable:true});
 event.clipboardData={getData:()=>''};
 $('replacement').dispatchEvent(event);
 assert.equal(event.defaultPrevented,true);
 const request=posted.slice(before).find(message=>message.paste);
 assert.equal(request?.find,true);
 window.finishJournalPaste(request.paste,'text','mercy');
 assert.equal($('replacement').value,'mercy');
});
