import {test} from 'node:test';
import {execFileSync} from 'node:child_process';
import {mkdtemp,rm,readFile,writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {build} from 'esbuild';

async function checkOriginalHtml(){
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const wait=async(test,message)=>{
    const deadline=performance.now()+5000;
    while(!test() && performance.now()<deadline)await new Promise(r=>setTimeout(r,15));
    check(test(),message);
  };
  const source=window.JournalInitial.html;
  await wait(()=>window.htmlReady,'Original HTML did not open');
  const frame=document.getElementById('html-frame'),doc=frame.contentDocument;
  const revealed=target=>{
    const view=frame.contentWindow,rect=target.getBoundingClientRect();
    const atEnd=view.scrollY+view.innerHeight>=doc.documentElement.scrollHeight-2;
    // scrollIntoView cannot top-align a final heading when the document ends
    // shortly below it. It must still expose that heading inside the viewport.
    return rect.top>=-1 && rect.bottom<=view.innerHeight+1 && (rect.top<100 || atEnd);
  };
  await wait(()=>[...doc.images].every(image=>image.complete),'Embedded artwork did not finish loading');
  check(window.journalSnapshot().html===source,'Untouched HTML was rewritten');
  check(doc.querySelector('.cover-title h1 span'),'Cover subtitle was flattened');
  const style=node=>frame.contentWindow.getComputedStyle(node);
  const title=doc.querySelector('.cover-title h1'),subtitle=title.querySelector('span'),rule=doc.querySelector('.cover-divider');
  check(parseFloat(style(title).fontSize)>parseFloat(style(subtitle).fontSize),'Title and subtitle typography lost');
  check(style(subtitle).fontStyle==='italic','Subtitle lost its italic style');
  check(parseFloat(style(rule).height)===1 && style(rule).backgroundColor==='rgb(201, 167, 105)','Gold rule was lost');
  check(style(doc.querySelector('.original-cover')).backgroundImage.includes('linear-gradient') ||
    [...doc.styleSheets].some(sheet=>[...sheet.cssRules].some(rule=>rule.cssText.includes('linear-gradient'))),'Cover shading lost');
  check(doc.querySelector('img').getAttribute('src')===new DOMParser().parseFromString(source,'text/html').querySelector('img').getAttribute('src'),'Original artwork changed');
  check(doc.querySelector('.author').textContent.trim()==='Dean L. Bowen','Author changed');
  const headings=[...doc.querySelectorAll('main h2,main h3,main h4')].map(node=>[node.tagName,node.id,node.textContent]);
  const links=[...doc.querySelectorAll('nav a')].map(node=>node.getAttribute('href'));
  check(headings.length===50 && links.length===50,'Contents or structural headings changed');
  // Exercise clicks rather than just checking that links exist.
  const allLinks=[...doc.querySelectorAll('nav a')];
  for(const link of [allLinks[0],allLinks[allLinks.length-1]]){
    const target=doc.getElementById(decodeURIComponent(link.getAttribute('href').slice(1)));
    check(target,'Missing contents target');
    link.click();
    await wait(()=>revealed(target),'Contents click did not reveal its destination');
    check(window.journalSnapshot().html===source,'Following a contents link edited the document');
  }
  const styles=[...doc.querySelectorAll('style')].map(node=>node.textContent);
  document.getElementById('html-edit').click();
  check(doc.designMode==='on','Text editing did not start');
  const p=doc.querySelector('main p'),before=p.textContent;
  const range=doc.createRange();range.selectNodeContents(p);range.collapse(true);
  const selection=frame.contentWindow.getSelection();selection.removeAllRanges();selection.addRange(range);
  doc.dispatchEvent(new Event('selectionchange'));
  window.pasteJournalText('Review sentence. ');
  check(p.textContent==='Review sentence. '+before,'Text edit failed');
  // Actual input events must reach autosave too.
  let inputReported=false;
  const bridge=window.Journal;window.Journal={postMessage:json=>{if(JSON.parse(json).html)inputReported=true;bridge.postMessage(json);}};
  p.dispatchEvent(new frame.contentWindow.Event('input',{bubbles:true}));
  check(inputReported,'Text input events did not reach autosave');
  const coverBefore=doc.querySelector('.original-cover').outerHTML;
  document.getElementById('html-pick-color').click();
  check(doc.body.hasAttribute('data-color-sampling'),'Original-layout color eyedropper did not arm');
  const goldRule=doc.querySelector('.cover-divider');
  check(style(goldRule).cursor.includes('data:image/png;base64'),'Original-layout sampler still shows a plus cursor');
  check(!window.journalSnapshot().html.includes('journal-color-sample-surface'),'Eyedropper cursor leaked into saved HTML');
  goldRule.dispatchEvent(new frame.contentWindow.PointerEvent('pointerdown',{
    bubbles:true,cancelable:true,pointerId:71,pointerType:'mouse',isPrimary:true,button:0}));
  frame.contentWindow.dispatchEvent(new frame.contentWindow.PointerEvent('pointerup',{
    bubbles:true,cancelable:true,pointerId:71,pointerType:'mouse',isPrimary:true,button:0}));
  goldRule.dispatchEvent(new frame.contentWindow.MouseEvent('click',{bubbles:true,cancelable:true}));
  check(document.getElementById('html-color').value==='#c9a769','Original-layout eyedropper missed the exact gold rule');
  check(doc.querySelector('.original-cover').outerHTML===coverBefore,'Sampling changed the source artwork');
  document.getElementById('html-edit').click();
  check(doc.designMode==='off','Text editing did not finish');
  const firstLink=doc.querySelector('nav a');firstLink.click();
  await wait(()=>Math.abs(doc.getElementById(firstLink.getAttribute('href').slice(1)).getBoundingClientRect().top)<100,'Contents did not navigate after editing');
  const saved=window.journalSnapshot().html;
  const roundtrip=new DOMParser().parseFromString(saved,'text/html');
  check(JSON.stringify([...roundtrip.querySelectorAll('style')].map(node=>node.textContent))===JSON.stringify(styles),'Text editing changed the stylesheet');
  check(roundtrip.querySelector('.cover-title').outerHTML===doc.querySelector('.cover-title').outerHTML,'Text editing changed the cover');
  check(!saved.includes('journalRuntime') && !saved.includes('data-journal-runtime') && !saved.includes('html-tools'),'Runtime controls leaked into saved HTML');
  check(JSON.stringify([...roundtrip.querySelectorAll('main h2,main h3,main h4')].map(node=>[node.tagName,node.id,node.textContent]))===JSON.stringify(headings),'Text edit changed heading structure');
  check(window.journalPrintablePages()===saved,'Printing regenerated the original HTML');
  // Imported markup cannot run scripts even if a caller passes unsanitized HTML.
  check(!window.originalScriptExecuted,'Imported script ran in the host');
  check(!frame.contentWindow.originalScriptExecuted,'Imported script ran in the document');
}

test('WebKit keeps original book CSS, cover, artwork, contents and text edits',{
  skip:process.platform!=='darwin' && 'Uses macOS WebKit',
},async()=>{
  const directory=path.dirname(fileURLToPath(import.meta.url));
  const scratch=await mkdtemp(path.join(tmpdir(),'journal-original-html-'));
  try{
    const bundle=await build({entryPoints:[path.join(directory,'bootstrap.mjs')],bundle:true,write:false,format:'iife',target:'safari15'});
    const script=bundle.outputFiles[0].text.replace(/<\/script/gi,'<\\/script');
    const manuscript=process.env.JOURNAL_HTML_FIXTURE;
    const sample='<!doctype html><html><head><style>.original-cover{background:linear-gradient(#123,#456)}.cover-title h1{font-size:54px}.cover-title h1 span{font-size:35px;font-style:italic}.cover-divider{height:1px;width:76px;background:#c9a769}</style></head><body><header class="original-cover"><img src="data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aYZ0AAAAASUVORK5CYII="><div class="cover-title"><h1>Title<span>Subtitle</span></h1><div class="cover-divider"></div><div class="author">Dean L. Bowen</div></div></header><nav>'+Array.from({length:50},(_,i)=>'<a href="#c'+i+'">Heading '+i+'</a>').join('')+'</nav><main>'+Array.from({length:50},(_,i)=>'<h2 id="c'+i+'">Heading '+i+'</h2><p>Paragraph '+i+'.</p>').join('')+'</main></body></html>';
    const source=(manuscript?await readFile(manuscript,'utf8'):sample).replace('</body>','<script>window.originalScriptExecuted=true</script></body>');
    const file=path.join(scratch,'original.html');
    await writeFile(file,'<!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src \'none\'; style-src \'unsafe-inline\'; script-src \'unsafe-inline\'; img-src data:; font-src data:; frame-src about:;"><body><script>'+ 
      'window.addEventListener("error",event=>window.webkit.messageHandlers.layoutTest.postMessage("Script error: "+event.message));window.JournalInitial='+JSON.stringify({html:source,position:'{}'}) .replace(/</g,'\\u003c')+';'+
      'window.Journal={postMessage:json=>{if(JSON.parse(json).ready)window.htmlReady=true;}};'+script+
      '</script><script>('+checkOriginalHtml.toString()+')().then(()=>window.webkit.messageHandlers.layoutTest.postMessage("passed"),e=>window.webkit.messageHandlers.layoutTest.postMessage(String(e)+"\\n"+e.stack));</script>');
    for(const width of [1073,900,390])execFileSync('swift',['-module-cache-path',path.join(scratch,'swift-cache'),path.join(directory,'layout_webkit.swift'),file,String(width)],{encoding:'utf8',timeout:90000,stdio:['ignore','pipe','inherit']});
  }finally{await rm(scratch,{recursive:true,force:true});}
});
