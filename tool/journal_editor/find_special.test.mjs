import {test,after} from 'node:test';
import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
const dom=new JSDOM('<!doctype html><html><head></head><body></body></html>',{pretendToBeVisual:true,url:'https://local.test'});
for(const name of ['window','document','navigator','DOMParser','Node','NodeFilter','HTMLElement','Element','MutationObserver','getComputedStyle','Event'])Object.defineProperty(globalThis,name,{value:dom.window[name],configurable:true});
globalThis.requestAnimationFrame=cb=>setTimeout(cb,0);globalThis.cancelAnimationFrame=clearTimeout;
dom.window.Range.prototype.getClientRects=()=>[];dom.window.Range.prototype.getBoundingClientRect=()=>({top:0,left:0,right:0,bottom:0,width:0,height:0});
const {createEditor,cleanHTML,findMatches,replaceMatches}=await import('./core.mjs');
const {findPieces,enableFindPaste,findCodesFromHtml}=await import('./find_special.mjs');
const editors=[];
const make=html=>{const node=document.createElement('div');document.body.append(node);const editor=createEditor(node,html);editors.push(editor);return editor;};
after(()=>{editors.forEach(e=>e.destroy());dom.window.close();});

const verses='<p>For by him were all things created:</p><p>— Colossians 1:16</p><p>Who created all things by Jesus Christ:</p><p>— Ephesians 3:9</p>';

test('codes stand for breaks and tabs; ^^ is a caret',()=>{
 assert.deepEqual(findPieces('a^pb^lc^td^^e^P'),['a','\n','b','\u2028','c','\t','d^e','\n']);
 assert.deepEqual(findPieces('^x'),['^x']);
});

test('a paragraph break can be found and replaced, joining the lines',()=>{
 const editor=make(verses),before=editor.getHTML();
 const found=findMatches(editor.state.doc,'^p—');
 assert.equal(found.length,2);
 replaceMatches(editor,found,' —');
 assert.equal(editor.getHTML(),'<p>For by him were all things created: — Colossians 1:16</p><p>Who created all things by Jesus Christ: — Ephesians 3:9</p>');
 assert.ok(editor.commands.undo());
 assert.equal(editor.getHTML(),before);
});

test('a replacement can make paragraph and line breaks and tabs',()=>{
 const editor=make('<p>One; two; three</p>');
 replaceMatches(editor,findMatches(editor.state.doc,'; '),'^p');
 assert.equal(editor.getHTML(),'<p>One</p><p>two</p><p>three</p>');
 replaceMatches(editor,findMatches(editor.state.doc,'two'),'2^l2b^t!');
 assert.match(editor.getHTML(),/<p>2<br>2b<span data-journal-tab="true">\t<\/span>!<\/p>/);
 assert.equal(findMatches(editor.state.doc,'2^l2b^t').length,1);
});

test('empty paragraphs are breaks too, and tables are not crossed',()=>{
 const editor=make('<p>End.</p><p></p><p>— John 1:3</p><table><tr><td><p>Cell</p></td></tr></table><p>After</p>');
 assert.equal(findMatches(editor.state.doc,'.^p^p—').length,1);
 assert.equal(findMatches(editor.state.doc,'3^pCell').length,0);
 assert.equal(findMatches(editor.state.doc,'Cell^pAfter').length,0);
});

test('plain searches behave as before',()=>{
 const editor=make('<p>Faith and hope.</p><p>faith</p>');
 assert.equal(findMatches(editor.state.doc,'faith').length,2);
 assert.equal(findMatches(editor.state.doc,'FAITH',true).length,0);
 assert.equal(findMatches(editor.state.doc,'hope.^pfaith',false,true).length,1);
});

const paste=(input,data)=>{
 const event=new window.Event('paste',{bubbles:true,cancelable:true});
 event.clipboardData={getData:type=>data[type]??''};
 input.dispatchEvent(event);
 return event.defaultPrevented;
};
const findBox=()=>{const input=document.createElement('input');document.body.append(input);enableFindPaste(input);return input;};

test('pasting text copied from another app writes its breaks as codes',()=>{
 const input=findBox();
 assert.ok(paste(input,{'text/plain':'him:\n— Eph'}));
 assert.equal(input.value,'him:^p— Eph');
});

test('a break copied from the page pastes as one ^p, not two',()=>{
 const input=findBox();
 // The page copies paragraphs with a blank line between them in plain text.
 assert.ok(paste(input,{'text/plain':'Christ:\n\n—','text/html':'<meta charset="utf-8"><p data-pm-slice="1 1 []">Christ:</p><p>—</p>'}));
 assert.equal(input.value,'Christ:^p—');
 const editor=make(verses.replace('all things by Jesus Christ:','all things by Jesus Christ:'));
 assert.equal(findMatches(editor.state.doc,input.value).length,1);
 // Just the break between two paragraphs, as selected in the page.
 assert.equal(findCodesFromHtml('<p data-pm-slice="1 1 []"></p><p></p>'),'^p');
 assert.equal(findCodesFromHtml('<p>a<br>b<span data-journal-tab="true">\t</span>c ^</p>'),'a^lb^tc ^^');
});

test('a plain word pastes as itself, into either box',()=>{
 const input=findBox();input.value='by ';input.setSelectionRange(3,3);
 assert.ok(paste(input,{'text/plain':'grace','text/html':'<p>grace</p>'}));
 assert.equal(input.value,'by grace');
 const other=findBox();
 assert.ok(paste(other,{'text/plain':'—'}));
 assert.equal(other.value,'—');
});

test('a Bible list inserted from a #tag screen matches ^p before each reference',()=>{
 const editor=make(cleanHTML('<p data-tag-list="#SabbathBRHC">#SabbathBRHC</p><p></p><p data-tag-entry="1:0:a">Thus the heavens and the earth were finished.</p><p>— Genesis 2:1</p><p></p><p data-tag-entry="2:0:b">And on the seventh day God ended his work.</p><p>— Genesis 2:2</p>'));
 assert.equal(findMatches(editor.state.doc,'^p—').length,2);
});
