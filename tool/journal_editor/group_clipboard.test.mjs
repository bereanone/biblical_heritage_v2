import {test} from 'node:test';
import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
import {NodeSelection} from '@tiptap/pm/state';
import {flattenPictureGroup,nearbyCopyAnchor} from './group_clipboard.mjs';

test('a copied group draws behind pictures first with rotation baked into one image',async()=>{
  globalThis.Node={DOCUMENT_POSITION_FOLLOWING:4};
  globalThis.getComputedStyle=()=>({opacity:'1'});
  const calls=[];
  const top={naturalWidth:80,decode:async()=>{},compareDocumentPosition:other=>other===bottom?4:0};
  const bottom={naturalWidth:160,decode:async()=>{},compareDocumentPosition:other=>other===top?2:0};
  const context={
    scale:(...args)=>calls.push(['scale',...args]),
    save:()=>calls.push(['save']),restore:()=>calls.push(['restore']),
    translate:(...args)=>calls.push(['translate',...args]),
    rotate:angle=>calls.push(['rotate',angle]),
    drawImage:(image,...args)=>calls.push(['draw',image===bottom?'bottom':'top',...args]),
  };
  const canvas={getContext:()=>context,toDataURL:()=>
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAAB'};
  const plan={page:1,left:100,top:200,width:240,height:160,boxes:[
    {node:{type:{name:'journalImage'},attrs:{flow:'front'}},element:top,x:230,y:270,width:80,height:80,rotation:90},
    {node:{type:{name:'journalImage'},attrs:{flow:'behind'}},element:bottom,x:100,y:200,width:160,height:100,rotation:0},
  ]};
  assert.deepEqual(await flattenPictureGroup(plan,{createCanvas:()=>canvas}),
    {src:canvas.toDataURL(),width:240,height:160});
  assert.deepEqual(calls.filter(call=>call[0]==='draw').map(call=>call[1]),['bottom','top']);
  assert.deepEqual(calls.filter(call=>call[0]==='rotate').map(call=>call[1]),[0,Math.PI/2]);
  assert.equal(canvas.width,480);assert.equal(canvas.height,320);
  assert.equal(nearbyCopyAnchor(plan,{imageLeft:72,imageRight:816,height:1122}),'1 132 232');
  assert.equal(nearbyCopyAnchor({...plan,top:975},{imageLeft:72,imageRight:816,height:1122}),
    '1 132 943');
});

test('Copy on a selected page group offers one independent picture for paste',async()=>{
  const dom=new JSDOM('<!doctype html><html><head></head><body></body></html>',
    {pretendToBeVisual:true,url:'https://local.test'});
  for(const name of ['window','document','navigator','DOMParser','Node','NodeFilter',
    'HTMLElement','Element','MutationObserver','getComputedStyle'])
    Object.defineProperty(globalThis,name,{value:dom.window[name],configurable:true});
  globalThis.requestAnimationFrame=callback=>setTimeout(callback,0);
  globalThis.cancelAnimationFrame=clearTimeout;
  dom.window.Range.prototype.getClientRects=()=>[];
  dom.window.Range.prototype.getBoundingClientRect=()=>({top:0,left:0,right:0,bottom:0,width:0,height:0});
  const box=(x,y,width,height)=>({left:x,top:y,right:x+width,bottom:y+height,width,height});
  dom.window.HTMLElement.prototype.getBoundingClientRect=function(){
    if(this.matches('.journal-sheet'))return box(12,20,816,1056);
    if(this.id==='picture-sheets' || this.id==='canvas')return box(0,0,842,800);
    return box(0,0,0,0);
  };
  Object.defineProperties(dom.window.HTMLImageElement.prototype,{
    naturalWidth:{get:()=>1,configurable:true},naturalHeight:{get:()=>1,configurable:true},
    decode:{value:async()=>{},configurable:true},
  });
  dom.window.HTMLCanvasElement.prototype.getContext=()=>({
    scale(){},save(){},translate(){},rotate(){},drawImage(){},restore(){},
  });
  const photo='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jf2sAAAAASUVORK5CYII=';
  dom.window.HTMLCanvasElement.prototype.toDataURL=()=>photo;
  const messages=[];
  window.JournalInitial={html:'<p><img src="'+photo+'" alt="Chart" width="160" height="80" '+
    'data-journal-anchor="1 200 300" data-journal-group="g1"></p><p><img src="'+photo+'" '+
    'alt="Circle" width="80" height="80" data-journal-anchor="1 230 330" '+
    'data-journal-group="g1" data-journal-rotation="30"></p>',
    position:'{"view":{"pages":true}}',useEditorContextMenu:true};
  window.Journal={postMessage:value=>messages.push(JSON.parse(value))};
  await import('./editor.mjs');
  const editor=document.querySelector('#canvas .tiptap').editor;
  const pages=document.getElementById('picture-sheets');
  if(pages.hidden)document.getElementById('picture-pages').click();
  await new Promise(resolve=>setTimeout(resolve,35));
  assert.equal(pages.querySelectorAll('img[data-journal-group="g1"]').length,2);
  let sourcePos;
  editor.state.doc.descendants((node,pos)=>{
    if(sourcePos===undefined && node.type.name==='journalImage')sourcePos=pos;
  });
  editor.view.dispatch(editor.state.tr.setSelection(NodeSelection.create(editor.state.doc,sourcePos)));
  assert.ok(editor.state.selection instanceof NodeSelection);
  const beforeToolbarDoc=editor.state.doc,beforeToolbarNode=editor.state.doc.nodeAt(sourcePos);
  // WebKit may replace the node selection with an empty text caret as toolbar
  // focus changes between pointerdown and click.
  document.getElementById('copy').dispatchEvent(new window.MouseEvent('pointerdown',
    {bubbles:true,cancelable:true,button:0}));
  editor.commands.setTextSelection(1);
  assert.strictEqual(editor.state.doc,beforeToolbarDoc);
  assert.strictEqual(editor.state.doc.nodeAt(sourcePos),beforeToolbarNode);
  assert.equal(document.getElementById('copy').disabled,false);
  // One tap on Copy copies; no menu stands in the way.
  document.getElementById('copy').click();
  assert.equal(document.querySelectorAll('#choice-menu button').length===0 ||
    document.getElementById('choice-menu').hidden,true,'Copy opened a menu instead of copying');
  // Paste before the asynchronous bitmap and native clipboard write finish.
  document.getElementById('paste').dispatchEvent(new window.MouseEvent('pointerdown',
    {bubbles:true,cancelable:true,button:0}));
  document.getElementById('paste').click();
  document.querySelector('#choice-menu button').click();
  await new Promise(resolve=>setTimeout(resolve,0));
  const copied=messages.findLast(message=>message.copy)?.copy;
  assert.ok(copied?.html.includes('data-journal-group-copy="1"'));
  assert.equal((copied.html.match(/<img\b/g)||[]).length,1);
  assert.doesNotMatch(copied.html,/data-journal-group="g1"|data-journal-rotation=/);
  const images=[];editor.state.doc.descendants(node=>{
    if(node.type.name==='journalImage')images.push(node);
  });
  assert.equal(images.length,3);
  assert.equal(images.filter(node=>node.attrs.group==='g1').length,2);
  assert.equal(images.find(node=>node.attrs.alt==='Copied picture group').attrs.rotation,0);
  assert.match(document.getElementById('notice').textContent,/One flattened picture pasted.*original group remains/);
  editor.view.dispatch(editor.state.tr.setSelection(NodeSelection.create(editor.state.doc,sourcePos)));
  document.getElementById('image-size').click();
  const groupAction=[...document.querySelectorAll('#choice-menu button')]
    .find(button=>button.textContent==='Copy 2 objects as one picture');
  assert.ok(groupAction,'the object menu did not offer a clear group-copy action');
  groupAction.click();
  await new Promise(resolve=>setTimeout(resolve,0));
  assert.equal(messages.filter(message=>message.copy).length,2);
  assert.match(document.getElementById('notice').textContent,/Chart, Circle/);
  document.getElementById('image-size').click();
  const addToGroup=[...document.querySelectorAll('#choice-menu button')]
    .find(button=>button.textContent==='Add object to group…');
  assert.ok(addToGroup,'Object menu did not offer direct group editing');
  addToGroup.click();
  assert.match(document.getElementById('notice').textContent,/Selected for group: Chart, Circle/);
  assert.equal(document.getElementById('page-group-select').hidden,false);
  document.getElementById('group-pick-cancel').click();
  await new Promise(resolve=>setTimeout(resolve,100));
  window.dispatchEvent(new window.Event('pagehide'));
  editor.destroy();
  await new Promise(resolve=>setTimeout(resolve,100));
  dom.window.close();
});

test('a group with a text box draws the text box snapshot in place of the table',async()=>{
  globalThis.Node={DOCUMENT_POSITION_FOLLOWING:4};
  globalThis.getComputedStyle=()=>({opacity:'1'});
  const drawn=[];
  const picture={naturalWidth:50,decode:async()=>{},compareDocumentPosition:()=>4};
  const table={compareDocumentPosition:()=>2};
  const snapshot={snapshot:true};
  const context={scale(){},save(){},restore(){},translate(){},rotate(){},
    drawImage:image=>drawn.push(image===snapshot?'text box':image===picture?'picture':'raw table')};
  const canvas={getContext:()=>context,toDataURL:()=>'data:image/png;base64,AAAA'};
  const plan={page:1,left:0,top:0,width:300,height:200,boxes:[
    {node:{type:{name:'journalImage'},attrs:{}},element:picture,x:0,y:0,width:50,height:50,rotation:0},
    {node:{type:{name:'table'},attrs:{}},element:table,x:60,y:0,width:240,height:200,rotation:0},
  ]};
  await flattenPictureGroup(plan,{createCanvas:()=>canvas,drawTextBox:box=>box.element===table?snapshot:null});
  assert.deepEqual(drawn,['picture','text box']);
});
