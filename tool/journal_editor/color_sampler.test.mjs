import {test} from 'node:test';
import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
import {colorHex,sampleDocumentColor,createColorSampler} from './color_sampler.mjs';

test('eyedropper reads exact saved object colors, text, and highlight',()=>{
  const dom=new JSDOM('<main id="surface"><img id="shape" data-journal-shape="rectangle #324f6e #943d40 8 0 50 75"><table id="box" data-journal-text-box="true" data-journal-text-box-style="#ead8ff #482575 3"><tr><td><span id="box-words" style="color:#ad3456">Box</span></td></tr></table><p><span id="words" style="color:#245678">Words</span> <mark id="marked" style="background-color:#ccaa55">marked</mark></p></main>');
  const {window}=dom;globalThis.Element=window.Element;
  const byId=id=>window.document.getElementById(id);
  assert.equal(sampleDocumentColor(byId('shape'),'fill'),'#324f6e');
  assert.equal(sampleDocumentColor(byId('shape'),'stroke'),'#943d40');
  assert.equal(sampleDocumentColor(byId('box').querySelector('td'),'fill'),'#ead8ff');
  assert.equal(sampleDocumentColor(byId('box'),'stroke'),'#482575');
  assert.equal(sampleDocumentColor(byId('box-words'),'text'),'#ad3456');
  assert.equal(sampleDocumentColor(byId('words'),'text'),'#245678');
  assert.equal(sampleDocumentColor(byId('marked'),'highlight'),'#ccaa55');
  assert.equal(colorHex('rgb(36, 86, 120)'),'#245678');
  dom.window.close();
});

test('eyedropper intercepts the source click and cancels with Escape',()=>{
  const dom=new JSDOM('<main id="surface"><img id="shape" data-journal-shape="circle #43634e"></main><p id="notice"></p>');
  const {window}=dom;globalThis.window=window;globalThis.document=window.document;globalThis.Element=window.Element;
  const surface=document.getElementById('surface'),source=document.getElementById('shape');
  const sampler=createColorSampler({surfaces:()=>[surface],notice:document.getElementById('notice')});
  let selected=0,picked,cancelled=0;
  source.addEventListener('pointerdown',()=>selected++);
  source.addEventListener('click',()=>selected++);
  sampler.arm({channel:'fill',onPick:color=>{picked=color;},onCancel:()=>cancelled++});
  assert.match(window.getComputedStyle(source).cursor,/data:image\/png;base64/);
  const pointer=new window.MouseEvent('pointerdown',{bubbles:true,cancelable:true,button:0});
  Object.defineProperty(pointer,'pointerId',{value:1});source.dispatchEvent(pointer);
  source.dispatchEvent(new window.MouseEvent('click',{bubbles:true,cancelable:true}));
  assert.equal(picked,'#43634e');assert.equal(selected,0);assert.equal(sampler.active,false);
  assert.doesNotMatch(window.getComputedStyle(source).cursor,/data:image\/png;base64/);
  sampler.arm({channel:'stroke',onPick:()=>{},onCancel:()=>cancelled++});
  window.dispatchEvent(new window.KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));
  assert.equal(cancelled,1);assert.equal(sampler.active,false);
  dom.window.close();
});
