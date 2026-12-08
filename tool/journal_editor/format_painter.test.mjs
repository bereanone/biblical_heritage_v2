import {build} from 'esbuild';
import {test} from 'node:test';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {tmpdir} from 'node:os';
import {readFile,writeFile,mkdtemp,rm} from 'node:fs/promises';
import {execFileSync} from 'node:child_process';
const dir=path.dirname(fileURLToPath(import.meta.url));
async function checkWordPainting(){
 const writing=document.querySelector('.tiptap'),editor=writing.editor,id=n=>document.getElementById(n);
 const pages=id('picture-sheets'),brush=id('paint-format');
 const wait=async f=>{for(let i=0;i<140&&!f();i++)await new Promise(r=>setTimeout(r,12));if(!f())throw Error('Painter view did not update');};
 const assert=(ok,m)=>{if(!ok)throw Error(m);};
 const point=(text,offset)=>{const r=document.createRange();r.setStart(text,offset);r.collapse(true);const b=r.getBoundingClientRect();return [b.left,(b.top+b.bottom)/2];};
 const pointer=(target,type,[x,y])=>target.dispatchEvent(new PointerEvent(type,{bubbles:true,cancelable:true,button:0,pointerType:'mouse',pointerId:67,isPrimary:true,clientX:x,clientY:y}));
 Element.prototype.setPointerCapture=function(){};
 const fixture='<p><span style="font-size:10pt"><strong>Prologue - </strong></span><span style="font-size:18pt"><strong>The Storm Clouds Gather</strong></span></p><p>Keep this paragraph unchanged.</p>';
 for(const paged of [false,true]){
  editor.commands.setContent(fixture);if(paged)id('pages-view').click();else if(!pages.hidden)id('write-view').click();
  const surface=paged?pages:writing;
  for(const click of [true,false]){
   await wait(()=>surface.querySelector('p span') && surface.querySelectorAll('p span').length===2);
   const paragraph=surface.querySelector('p'),prefix=paragraph.querySelector('span strong').firstChild;
   const title=paragraph.querySelector('span:last-child strong').firstChild;
   const saved=editor.getHTML(),wordBefore=editor.getText();
   const source=writing.querySelector('p span:last-child strong').firstChild;
   editor.commands.setTextSelection({from:editor.view.posAtDOM(source,6),to:editor.view.posAtDOM(source,9)});
   window.getSelection().setBaseAndExtent(title,6,title,9);brush.click();
   assert(brush.getAttribute('aria-pressed')==='true','Brush did not copy title formatting');
   const start=point(prefix,click?3:8),end=click?start:point(prefix,0);
   pointer(paragraph,'pointerdown',start);pointer(window,'pointermove',end);pointer(window,'pointerup',end);
   const marks=editor.state.doc.resolve(4).marks(),style=marks.find(m=>m.type.name==='textStyle');
   assert(style?.attrs.fontSize==='18pt',(paged?'Pages':'Continuous')+' '+(click?'click':'backwards drag')+' failed to format Prologue: '+JSON.stringify({html:editor.getHTML(),selection:editor.state.selection.toJSON(),armed:brush.getAttribute('aria-pressed'),notice:id('notice').textContent,start,end}));
   assert(editor.getText()===wordBefore,'Painter changed manuscript words');
   assert(writing.querySelectorAll('p')[1].outerHTML==='<p>Keep this paragraph unchanged.</p>','Painter changed neighboring text');
   const redraw=paged?new Promise(resolve=>pages.addEventListener('journal-layout',resolve,{once:true})):Promise.resolve();
   assert(editor.commands.undo() && editor.getHTML()===saved,'Painting was not one reversible edit');
   await redraw;
  }
 }
}
async function checkCursorParagraph(){
 const writing=document.querySelector('.tiptap'),editor=writing.editor,id=n=>document.getElementById(n);
 const pages=id('picture-sheets'),brush=id('paint-format');
 const wait=async f=>{for(let i=0;i<140&&!f();i++)await new Promise(r=>setTimeout(r,12));if(!f())throw Error('Paragraph painter view did not update');};
 const assert=(ok,m)=>{if(!ok)throw Error(m);};
 const point=(text,offset)=>{const r=document.createRange();r.setStart(text,offset);r.collapse(true);const b=r.getBoundingClientRect();return [b.left,(b.top+b.bottom)/2];};
 const pointer=(target,type,[x,y])=>target.dispatchEvent(new PointerEvent(type,{bubbles:true,cancelable:true,button:0,pointerType:'mouse',pointerId:68,isPrimary:true,clientX:x,clientY:y}));
 for(const paged of [false,true]){
  if(paged)id('pages-view').click();else if(!pages.hidden)id('write-view').click();
  const surface=paged?pages:writing;
  for(const sourceMode of ['caret','selected-word'])for(const applyMode of ['click','second-tap'])for(const layout of ['default','explicit']){
   const targetWords=`Target ${sourceMode} ${applyMode} ${layout}.`;
   const sourceStyle=layout==='explicit'?' style="line-height:1.6;margin-top:10pt;margin-bottom:8pt"':'';
   const fixture=`<p${sourceStyle}><span style="font-family:Times New Roman;font-size:15pt">Source paragraph.</span></p><p style="margin-top:5pt;margin-bottom:5pt;line-height:1"><span style="font-family:Arial;font-size:12pt">${targetWords}</span></p><p style="margin-top:9pt">Other paragraph.</p>`;
   editor.commands.setContent(fixture);
   await wait(()=>surface.querySelectorAll('p').length===3 && surface.querySelectorAll('p')[1].textContent===targetWords);
   const source=surface.querySelector('p span').firstChild,model=writing.querySelector('p span').firstChild;
   const from=editor.view.posAtDOM(model,3),to=editor.view.posAtDOM(model,8);
   if(sourceMode==='caret'){
    editor.commands.setTextSelection(from);window.getSelection().collapse(source,3);
   }else{
    editor.commands.setTextSelection({from,to});window.getSelection().setBaseAndExtent(source,3,source,8);
   }
   const saved=editor.getHTML();brush.click();
   assert(brush.getAttribute('aria-pressed')==='true','Brush did not arm from '+sourceMode);
   assert(id('notice').textContent.startsWith('Paragraph formatting copied'),sourceMode+' did not copy paragraph layout');
   assert(getComputedStyle(id('canvas')).cursor.includes('data:image/svg+xml') &&
     getComputedStyle(id('canvas')).cursor.includes('crosshair'),'Active painter did not show a brush cursor');
   const target=surface.querySelectorAll('p')[1],text=target.querySelector('span').firstChild;
   if(applyMode==='click'){
    const at=point(text,5);pointer(target,'pointerdown',at);pointer(window,'pointerup',at);
   }else{
    const targetModel=writing.querySelectorAll('p')[1].querySelector('span').firstChild;
    editor.commands.setTextSelection({from:editor.view.posAtDOM(targetModel,3),to:editor.view.posAtDOM(targetModel,8)});
    window.getSelection().setBaseAndExtent(text,3,text,8);brush.click();
   }
   const result=writing.querySelectorAll('p')[1],style=result.querySelector('span')?.style;
   assert(result.textContent===targetWords,'Painter changed target words');
   assert(style?.fontFamily.includes('Times New Roman') && style?.fontSize==='15pt',
     'Painter missed full paragraph text style: '+result.outerHTML);
   assert(layout==='default'?!result.style.marginTop && !result.style.marginBottom && !result.style.lineHeight:
     result.style.marginTop==='10pt' && result.style.marginBottom==='8pt' && result.style.lineHeight==='1.6',
     (paged?'Pages':'Continuous')+' '+sourceMode+' '+applyMode+' missed line/paragraph spacing: '+result.outerHTML);
   assert(writing.querySelectorAll('p')[2].style.marginTop==='9pt','Painter changed another paragraph');
   assert(!id('canvas').style.cursor,'Brush cursor stayed on after one application');
   assert(editor.commands.undo() && editor.getHTML()===saved,'Paragraph painting was not one reversible edit');
  }
 }
}
async function checkToolbarTypefaces(){
 const writing=document.querySelector('.tiptap'),editor=writing.editor,id=n=>document.getElementById(n),pages=id('picture-sheets');
 const wait=async f=>{for(let i=0;i<150&&!f();i++)await new Promise(r=>setTimeout(r,12));if(!f())throw Error('Typeface controls did not follow the clicked text');};
 const point=(text)=>{const r=document.createRange();r.setStart(text,3);r.collapse(true);const b=r.getBoundingClientRect();return [b.left,(b.top+b.bottom)/2];};
 for(const paged of [false,true]){
  editor.commands.setContent('<h2>Heading font</h2><p><span style="font-family:Georgia;font-size:10pt">Prologue </span><span style="font-family:Times New Roman;font-size:18pt">Large title</span></p><p><span style="font-family:Arial;font-size:12pt">Body paragraph.</span></p>');
  if(paged)id('pages-view').click();else if(!pages.hidden)id('write-view').click();
  const surface=paged?pages:writing;
  await wait(()=>surface.querySelectorAll('p span').length===3 && surface.querySelector('h2'));
  for(const [selector,family,size] of [['p span','Georgia',10],['p span:last-child','Times New Roman',18],['p:last-child span','Arial',12],['h2',null,null]]){
   const element=surface.querySelector(selector),text=element.firstChild;
   const style=getComputedStyle(element),expectedFamily=family || style.fontFamily.split(',')[0].trim().replace(/^['"]|['"]$/g,''),expectedSize=size || parseFloat(style.fontSize)*.75;
   if(paged){
    const [x,y]=point(text),target=text.parentElement;
    target.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,cancelable:true,pointerId:91,pointerType:'mouse',button:0,isPrimary:true,clientX:x,clientY:y}));
    target.dispatchEvent(new MouseEvent('mousedown',{bubbles:true,cancelable:true,detail:1,button:0,clientX:x,clientY:y}));
    window.dispatchEvent(new PointerEvent('pointerup',{bubbles:true,cancelable:true,pointerId:91,pointerType:'mouse',button:0,isPrimary:true,clientX:x,clientY:y}));
   }else{
    const model=writing.querySelector(selector).firstChild;editor.commands.setTextSelection(editor.view.posAtDOM(model,3));
   }
   await wait(()=>Math.abs(Number(id('size').value)-expectedSize)<.03 && id('font').textContent.includes(expectedFamily));
  }
 }
}

async function checkDropCapPainting(){
 const writing=document.querySelector('.tiptap'),editor=writing.editor,id=n=>document.getElementById(n);
 const pages=id('picture-sheets'),brush=id('paint-format');
 const assert=(ok,m)=>{if(!ok)throw Error(m);};
 const wait=async f=>{for(let i=0;i<140&&!f();i++)await new Promise(r=>setTimeout(r,12));if(!f())throw Error('Drop cap painter view did not update');};
 const point=(text,offset)=>{const r=document.createRange();r.setStart(text,offset);r.collapse(true);const b=r.getBoundingClientRect();return [b.left,(b.top+b.bottom)/2];};
 const pointer=(target,type,[x,y])=>target.dispatchEvent(new PointerEvent(type,{bubbles:true,cancelable:true,button:0,pointerType:'mouse',pointerId:72,isPrimary:true,clientX:x,clientY:y}));
 const fixture='<p style="line-height:1.6"><span style="font-family:Georgia">Plain source.</span></p><p style="line-height:1"><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Almendra Display">Whenever</span> possible.</p>';
 for(const paged of [false,true]){
  editor.commands.setContent(fixture);
  if(paged)id('pages-view').click();else if(!pages.hidden)id('write-view').click();
  const surface=paged?pages:writing;
  await wait(()=>surface.querySelectorAll('p').length===2 && surface.querySelector('[data-journal-drop-cap-text]'));
  const source=surface.querySelector('p span').firstChild,model=writing.querySelector('p span').firstChild;
  editor.commands.setTextSelection(editor.view.posAtDOM(model,3));
  window.getSelection().collapse(source,3);
  const before=editor.getHTML();
  brush.click();
  assert(brush.getAttribute('aria-pressed')==='true','Painter did not arm');
  const target=surface.querySelectorAll('p')[1],text=target.querySelector('[data-journal-drop-cap-text]').firstChild;
  const at=point(text,3);pointer(target,'pointerdown',at);pointer(window,'pointerup',at);
  const after=editor.getHTML();
  assert(!after.includes('data-journal-drop-cap'),(paged?'Pages':'Continuous')+' retained drop cap: '+after);
  assert(after.includes('line-height: 1.6'),(paged?'Pages':'Continuous')+' missed source spacing: '+after);
  assert(editor.getText()==='Plain source.\n\nWhenever possible.','Painter changed text');
  assert(editor.commands.undo() && editor.getHTML()===before,'Drop cap painting was not one reversible edit');
 }
}

test('Format Painter copies title formatting to a clicked word and preserves drag and Undo', {skip:process.platform!=='darwin' && 'Uses macOS WebKit'}, async()=>{
const scratch=await mkdtemp(path.join(tmpdir(),'journal-format-painter-'));
try{
 const result=await build({entryPoints:[dir+'/editor.mjs'],bundle:true,write:false,format:'iife',target:'safari15'});
 const source=await readFile(dir+'/layout.test.mjs','utf8');const start=source.indexOf('async function checkFormatPainter(){'),end=source.indexOf('\nasync function ',start+20);const previous=source.slice(start,end);
 const pre='<!doctype html><meta charset="utf-8"><body><script>window.JournalInitial={html:"<p></p>",position:\'{"view":{"pages":false}}\',useEditorContextMenu:true};window.requestAnimationFrame=fn=>setTimeout(()=>fn(performance.now()),8);window.cancelAnimationFrame=clearTimeout;'+result.outputFiles[0].text.replace(/<\/script/gi,'<\\/script')+'</script><script>';
 for(const [name,fn] of [['word',checkWordPainting.toString()],['paragraph',checkCursorParagraph.toString()],['existing',previous],['typefaces',checkToolbarTypefaces.toString()],['drop-cap',checkDropCapPainting.toString()]]){
  const file=scratch+'/'+name+'.html';await writeFile(file,pre+'('+fn+')().then(()=>window.webkit.messageHandlers.layoutTest.postMessage("passed"),e=>window.webkit.messageHandlers.layoutTest.postMessage(String(e)+"\\n"+e.stack));</script>');
  for(const width of [1073,900,390])execFileSync('swift',[dir+'/layout_webkit.swift',file,String(width)],{encoding:'utf8',timeout:60000,stdio:['ignore','pipe','inherit']});
 }
 console.log('Prologue click and backwards drag, existing painter controls, and Undo passed in continuous/page views at 1073,900,390 widths.');
}finally{await rm(scratch,{recursive:true,force:true});}

});
