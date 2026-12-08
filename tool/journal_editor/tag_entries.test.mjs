import {test,after} from 'node:test';
import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
const dom=new JSDOM('<!doctype html><html><head></head><body></body></html>',{pretendToBeVisual:true,url:'https://local.test'});
for(const name of ['window','document','navigator','DOMParser','Node','NodeFilter','HTMLElement','Element','MutationObserver','getComputedStyle'])Object.defineProperty(globalThis,name,{value:dom.window[name],configurable:true});
globalThis.requestAnimationFrame=cb=>setTimeout(cb,0);globalThis.cancelAnimationFrame=clearTimeout;
dom.window.Range.prototype.getClientRects=()=>[];dom.window.Range.prototype.getBoundingClientRect=()=>({top:0,left:0,right:0,bottom:0,width:0,height:0});
const {createEditor,cleanHTML}=await import('./core.mjs');
const {toggleTagEntryStart}=await import('./tag_entries.mjs');
const editors=[];
const make=html=>{const node=document.createElement('div');document.body.append(node);const editor=createEditor(node,html);editors.push(editor);return editor;};
after(()=>{editors.forEach(e=>e.destroy());dom.window.close();});

const list='<p data-tag-list="#grace">#grace</p><p></p><p data-tag-entry="12:0:abc">Romans 5:8</p><p>But God commendeth his love.</p>';

test('tag list and entry marks survive pasting, saving and reopening',()=>{
 const pasted=cleanHTML(list);
 assert.match(pasted,/data-tag-list="#grace"/);
 assert.match(pasted,/data-tag-entry="12:0:abc"/);
 const editor=make(pasted),saved=editor.getHTML();
 assert.match(saved,/<p data-tag-list="#grace">#grace<\/p>/);
 assert.match(saved,/<p data-tag-entry="12:0:abc">Romans 5:8<\/p>/);
 assert.equal(make(saved).getHTML(),saved);
});

test('Return inside an entry continues it instead of copying the mark',()=>{
 const editor=make(list);
 editor.commands.setTextSelection(editor.state.doc.content.size-1);
 editor.commands.splitBlock();
 assert.equal(editor.getHTML().match(/data-tag-entry/g).length,1);
 editor.commands.setTextSelection(editor.state.doc.child(2).nodeSize+editor.state.doc.child(0).nodeSize+editor.state.doc.child(1).nodeSize-1);
 editor.commands.splitBlock();
 assert.equal(editor.getHTML().match(/data-tag-entry/g).length,1);
});

test('a line can start a new entry, and the mark can be taken off again',()=>{
 const editor=make(list);
 editor.commands.setTextSelection(editor.state.doc.content.size-2);
 assert.equal(toggleTagEntryStart(editor),true);
 assert.match(editor.getHTML(),/<p data-tag-entry="new">But God/);
 assert.equal(toggleTagEntryStart(editor),false);
 assert.doesNotMatch(editor.getHTML(),/data-tag-entry="new"/);
});

test('unsafe mark values are dropped',()=>{
 const editor=make('<p data-tag-entry="x&quot;><img>">Words</p>');
 assert.doesNotMatch(editor.getHTML(),/data-tag-entry/);
});
