import {test} from 'node:test';
import {execFileSync} from 'node:child_process';
import {mkdtemp,rm,writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {build} from 'esbuild';

async function checkShapeAndTextBoxControls(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets'),menu=id('choice-menu');
  const editor=document.querySelector('.tiptap').editor;
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const wait=async(test,message)=>{
    for(let i=0;i<180 && !test();i++)await new Promise(r=>setTimeout(r,12));
    check(test(),message);
  };
  const choose=label=>{
    const option=[...menu.querySelectorAll('button')].find(b=>b.getAttribute('aria-label')===label);
    check(!menu.hidden && option,'Missing '+label);option.click();
  };
  const pointer=(target,type,x,y)=>target.dispatchEvent(new PointerEvent(type,{
    bubbles:true,cancelable:true,pointerId:82,pointerType:'mouse',isPrimary:true,button:0,clientX:x,clientY:y,
  }));
  Element.prototype.setPointerCapture=function(){};
  window.setJournalPage({width:612,height:792,margin:48});
  editor.commands.setContent('<p>Shape and text-box editing</p>');
  if(id('insert-tools').hidden)id('insert-tools-toggle').click();
  id('insert-shape').click();choose('Rectangle');
  const shape=()=>pages.querySelector('img[data-journal-shape]');
  await wait(()=>shape()?.complete && shape().naturalWidth,'Shape failed to insert');
  shape().dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  choose('Format Shape…');
  const form=id('shape-format');
  form.elements.fill.value='#324f6e';form.elements.stroke.value='#943d40';form.elements.border.value=8;
  form.elements.fillTransparency.value=50;form.elements.strokeTransparency.value=75;
  form.querySelector('[type=submit]').click();
  await wait(()=>shape()?.complete && shape().dataset.journalShape==='rectangle #324f6e #943d40 8 0 50 75','Appearance did not persist');
  const bitmap=document.createElement('canvas');bitmap.width=shape().naturalWidth;bitmap.height=shape().naturalHeight;
  const ctx=bitmap.getContext('2d');ctx.drawImage(shape(),0,0);
  const pixel=(x,y)=>ctx.getImageData(Math.floor(x),Math.floor(y),1,1).data;
  check(Math.abs(pixel(bitmap.width/2,bitmap.height/2)[3]-128)<3,'Fill transparency did not change real PNG pixels');
  check(Math.abs(pixel(2*bitmap.width/Number(shape().getAttribute('width')),bitmap.height/2)[3]-64)<3,'Border transparency did not change real PNG pixels');
  async function resize(side,dx,dy){
    shape().scrollIntoView({block:'center'});
    const handle=id('picture-frame').querySelector('[data-corner="'+side+'"]');
    await wait(()=>!id('picture-frame').hidden && !handle.hidden,'Resize handle is not reachable: '+side);
    const before=shape().getBoundingClientRect(),r=handle.getBoundingClientRect();
    const x=r.left+r.width/2,y=r.top+r.height/2;
    pointer(handle,'pointerdown',x,y);pointer(window,'pointermove',x+dx,y+dy);pointer(window,'pointerup',x+dx,y+dy);
    await wait(()=>shape()?.complete && Math.abs(shape().getBoundingClientRect().width-before.width)+
      Math.abs(shape().getBoundingClientRect().height-before.height)>8,'Resize did not commit: '+side);
    return {before,after:shape().getBoundingClientRect()};
  }
  let result=await resize('e',28,0);
  check(result.after.width>result.before.width+20 && Math.abs(result.after.height-result.before.height)<2,'Side handle changed the height');
  result=await resize('s',0,24);
  check(result.after.height>result.before.height+17 && Math.abs(result.after.width-result.before.width)<2,'Bottom handle changed the width');
  result=await resize('se',22,18);
  check(result.after.width>result.before.width+15 && result.after.height>result.before.height+12,'Corner failed to change both dimensions');
  const source=shape().getAttribute('src'),descriptor=shape().dataset.journalShape;
  const ratio=shape().naturalHeight/shape().naturalWidth;
  const saved=editor.getHTML();editor.commands.setContent(saved);
  await wait(()=>shape()?.complete && shape().getAttribute('src')===source,'Resized shape failed to reopen');
  check(shape().dataset.journalShape===descriptor && Math.abs(shape().naturalHeight/shape().naturalWidth-ratio)<.001,'Shape dimensions or transparency changed on reopen');
  const printed=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+saved+'</body>'),'text/html');
  check(printed.querySelector('img').getAttribute('src')===source,'Print changed the standard PNG image');

  // Ordinary photos retain their proportions and original image bytes.
  editor.commands.setContent('<p><img width="180" src="'+source+'" data-journal-anchor="1 100 200"></p>');
  const photo=()=>pages.querySelector('img');
  await wait(()=>photo()?.complete && photo().naturalWidth,'Photo did not load');
  photo().scrollIntoView({block:'center'});
  const pr=photo().getBoundingClientRect();pointer(photo(),'pointerdown',pr.left+20,pr.top+20);pointer(photo(),'pointerup',pr.left+20,pr.top+20);
  await wait(()=>!id('picture-frame').hidden,'Photo did not select');
  check(id('picture-frame').querySelector('[data-corner="e"]').hidden,'Photo gained an aspect-changing side handle');
  const ph=id('picture-frame').querySelector('[data-corner="se"]'),hr=ph.getBoundingClientRect();
  pointer(ph,'pointerdown',hr.left+hr.width/2,hr.top+hr.height/2);
  pointer(window,'pointermove',hr.left+hr.width/2+35,hr.top+hr.height/2+20);
  pointer(window,'pointerup',hr.left+hr.width/2+35,hr.top+hr.height/2+20);
  const savedWidth=Number(editor.view.dom.querySelector('img[src]').getAttribute('width'));
  check(savedWidth>180,'Photo width did not increase');
  await new Promise(resolve=>{
    const resized=()=>photo()?.complete && Number(photo().getAttribute('width'))===savedWidth;
    if(resized())return resolve();
    const onLayout=()=>{if(resized()){pages.removeEventListener('journal-layout',onLayout);resolve();}};
    pages.addEventListener('journal-layout',onLayout);
  });
  const afterPhoto=photo().getBoundingClientRect();
  check(Math.abs(afterPhoto.height/afterPhoto.width-pr.height/pr.width)<.01,'Photo proportions changed');
  check(photo().getAttribute('src')===source,'Photo was unnecessarily re-encoded');

  // A transparent text box over artwork must be selectable without Table tools.
  editor.commands.setContent('<p>Labels</p><p><img width="400" src="'+source+'" data-journal-anchor="1 100 200" data-journal-flow="behind"></p>'+
    '<table data-journal-anchor="1 150 250" data-journal-flow="front" data-journal-text-box="true" data-journal-text-box-style="none #28251f 0" style="width:240px"><tbody><tr><td><p>Editable label</p></td></tr></tbody></table>');
  if(id('text-tools').hidden)id('text-tools-toggle').click();
  const box=()=>pages.querySelector('table[data-journal-text-box]');
  await wait(()=>box(),'Text box did not appear');box().scrollIntoView({block:'center'});
  let r=box().getBoundingClientRect();pointer(box(),'pointerover',r.left+12,r.top+12);
  await wait(()=>!id('table-frame').hidden && !id('select-text-box').hidden,'Text-box selection control requires Table tools');
  const content=editor.getHTML();id('select-text-box').click();
  check(editor.state.selection.node?.attrs.textBox,'Select box did not select the entire text box');
  check(editor.getHTML()===content,'Selecting the box changed its content');
  editor.commands.setTextSelection(editor.state.selection.from+4);
  r=box().getBoundingClientRect();pointer(box(),'pointerdown',r.left+2,r.top+r.height/2);
  check(editor.state.selection.node?.attrs.textBox,'Clicking the border selected artwork or text instead of the box');
  const from=editor.state.selection.from;editor.commands.setTextSelection(from+4);
  editor.commands.insertContent('More ');
  check(editor.getHTML().includes('More Editable label'),'Text could not be edited after selecting the whole box');

  // Sampling another object's saved colors must leave the target untouched
  // until Apply, and must not select or move the source object.
  editor.commands.setContent('<p>Color samples</p>');
  if(id('insert-tools').hidden)id('insert-tools-toggle').click();
  id('insert-shape').click();choose('Rectangle');
  const colorShape=kind=>[...pages.querySelectorAll('img[data-journal-shape]')].find(img=>img.dataset.journalShape.startsWith(kind+' '));
  await wait(()=>colorShape('rectangle')?.complete,'Source shape did not appear');
  colorShape('rectangle').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  choose('Format Shape…');
  form.elements.stroke.value='#943d40';form.elements.border.value=8;form.querySelector('[type=submit]').click();
  await wait(()=>colorShape('rectangle')?.dataset.journalShape.includes('#943d40 8'),'Source border did not save');
  id('insert-shape').click();choose('Circle');
  await wait(()=>colorShape('circle')?.complete,'Target shape did not appear');
  const beforeSample=editor.getHTML();
  colorShape('circle').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  choose('Format Shape…');
  id('sample-shape-fill').click();
  check(form.hidden && document.body.hasAttribute('data-color-sampling'),'Fill eyedropper did not arm');
  let sample=colorShape('rectangle'),point=sample.getBoundingClientRect();
  check(getComputedStyle(sample).cursor.includes('data:image/png;base64'),'Active sampler still shows a plus cursor');
  pointer(sample,'pointerdown',point.left+point.width/2,point.top+point.height/2);
  pointer(window,'pointerup',point.left+point.width/2,point.top+point.height/2);
  sample.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true}));
  check(!form.hidden && form.elements.fill.value==='#324f6e','Fill eyedropper missed the exact source color');
  check(colorShape('circle').dataset.journalShape.startsWith('circle #e3ac45'),'Sampling changed the target before Apply');
  form.querySelector('[type=submit]').click();
  await wait(()=>colorShape('circle')?.dataset.journalShape.startsWith('circle #324f6e'),'Applying the sampled fill failed');
  colorShape('circle').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  choose('Format Shape…');
  id('sample-shape-stroke').click();
  sample=colorShape('rectangle');point=sample.getBoundingClientRect();
  pointer(sample,'pointerdown',point.left+point.width/2,point.top+point.height/2);
  pointer(window,'pointerup',point.left+point.width/2,point.top+point.height/2);
  sample.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true}));
  check(form.elements.stroke.value==='#943d40','Border eyedropper missed the exact source color');
  form.elements.border.value=8;form.querySelector('[type=submit]').click();
  await wait(()=>colorShape('circle')?.dataset.journalShape.includes('#943d40 8'),'Applying the sampled border failed');
  colorShape('circle').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  choose('Shape Fill…');choose('Gold');
  await wait(()=>colorShape('circle')?.dataset.journalShape.startsWith('circle #e3ac45'),'Quick fill did not apply');
  colorShape('circle').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  choose('Shape Fill…');choose('Pick color from another item…');
  sample=colorShape('rectangle');point=sample.getBoundingClientRect();
  pointer(sample,'pointerdown',point.left+point.width/2,point.top+point.height/2);
  pointer(window,'pointerup',point.left+point.width/2,point.top+point.height/2);
  sample.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true}));
  await wait(()=>colorShape('circle')?.dataset.journalShape.startsWith('circle #324f6e'),'Quick fill eyedropper failed');
  check(colorShape('rectangle').dataset.journalShape.includes('#943d40 8'),'Sampling changed the source shape');
  check(editor.getHTML()!==beforeSample,'Applying sampled colors did not save to the document');
  colorShape('circle').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  choose('Format Shape…');id('sample-shape-fill').click();
  window.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));
  check(!form.hidden && !document.body.hasAttribute('data-color-sampling'),'Escape did not restore the unfinished color dialog');
  id('shape-format-cancel').click();
}

test('WebKit shape axes, transparency, standard-image persistence and text-box selection',{
  skip:process.platform!=='darwin' && 'Uses macOS WebKit',
},async()=>{
  const directory=path.dirname(fileURLToPath(import.meta.url));
  const scratch=await mkdtemp(path.join(tmpdir(),'journal-shape-controls-'));
  try{
    const bundle=await build({entryPoints:[path.join(directory,'editor.mjs')],bundle:true,write:false,format:'iife',target:'safari15'});
    const script=bundle.outputFiles[0].text.replace(/<\/script/gi,'<\\/script');
    const file=path.join(scratch,'controls.html');
    await writeFile(file,'<!doctype html><meta charset="utf-8"><body><script>'+ 
      'window.JournalInitial={html:"<p></p>",position:\'{"view":{"pages":false}}\',useEditorContextMenu:true};'+
      'window.requestAnimationFrame=fn=>setTimeout(()=>fn(performance.now()),8);window.cancelAnimationFrame=clearTimeout;'+
      script+'</script><script>('+checkShapeAndTextBoxControls.toString()+')().then(()=>window.webkit.messageHandlers.layoutTest.postMessage("passed"),e=>window.webkit.messageHandlers.layoutTest.postMessage(String(e)+"\\n"+e.stack));</script>');
    for(const width of [1073,900,390])execFileSync('swift',[path.join(directory,'layout_webkit.swift'),file,String(width)],{encoding:'utf8',timeout:90000,stdio:['ignore','pipe','inherit']});
  }finally{await rm(scratch,{recursive:true,force:true});}
});
