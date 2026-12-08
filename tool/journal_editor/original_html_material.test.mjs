import {test} from 'node:test';
import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
import {build} from 'esbuild';
import {execFileSync} from 'node:child_process';
import {mkdtemp,rm,writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const dom=new JSDOM('<!doctype html>');
globalThis.window=dom.window;globalThis.DOMParser=dom.window.DOMParser;
const {cleanOriginalHtmlMaterial,safeMaterialLink}=await import('./original_html_material.mjs');

test('tag-list material keeps entry, reference, note and inline formatting boundaries',()=>{
  const clean=cleanOriginalHtmlMaterial('<div>#Hope</div><div>John 3:16</div><div><b>For God so loved.</b></div><div>Note: <span style="font-style:italic;color:#123456">Hope.</span></div><div></div><div>Romans 8:1</div>');
  const body=new DOMParser().parseFromString(clean,'text/html').body;
  assert.equal(body.children.length,6);
  assert.deepEqual([...body.children].map(node=>node.textContent),['#Hope','John 3:16','For God so loved.','Note: Hope.','','Romans 8:1']);
  assert.equal(body.querySelector('b').textContent,'For God so loved.');
  assert.equal(body.querySelector('span').style.fontStyle,'italic');
});

test('inserted material preserves safe study links and strips active markup and CSS',()=>{
  const body=new DOMParser().parseFromString(cleanOriginalHtmlMaterial('<style>body{display:none}</style><script>bad()</script><iframe src="https://example.com"></iframe><p onclick="bad()" style="position:fixed;background-image:url(https://example.com/x);font-weight:bold">Text <a href="studybible://promise/12">Promise</a><a href="javascript:bad()">Unsafe</a><a href="data:text/html,bad">Data</a></p>'),'text/html').body;
  assert.equal(body.querySelector('style,script,iframe,[onclick]'),null);
  assert.equal(body.querySelector('p').style.position,'');
  assert.equal(body.querySelector('p').style.backgroundImage,'');
  assert.equal(body.querySelector('p').style.fontWeight,'bold');
  assert.deepEqual([...body.querySelectorAll('a')].map(link=>link.getAttribute('href')),['studybible://promise/12',null,null]);
});

test('source-link validation matches journal schemes and rejects whitespace or active URLs',()=>{
  for(const value of ['https://example.com','http://example.com','mailto:dean@example.com','studybible://promise/12','#section'])assert.equal(safeMaterialLink(value),true,value);
  for(const value of ['javascript:bad()','data:text/html,bad','file:///tmp/x',' https://example.com','studybible://promise/12\n','java\tscript:bad()'])assert.equal(safeMaterialLink(value),false,value);
});

test('inserted paragraph material retains before and after spacing',()=>{
  const body=new DOMParser().parseFromString(cleanOriginalHtmlMaterial('<p style="margin-top:12pt;margin-bottom:18pt;text-indent:24pt;line-height:1.5">Spaced quotation.</p>'),'text/html').body;
  assert.equal(body.firstChild.style.marginTop,'12pt');
  assert.equal(body.firstChild.style.marginBottom,'18pt');
  assert.equal(body.firstChild.style.textIndent,'24pt');
  assert.equal(body.firstChild.style.lineHeight,'1.5');
});

async function checkMaterial(){
  const check=(ok,message)=>{if(!ok)throw Error(message);};
  const wait=async(fn)=>{for(let i=0;i<350&&!fn();i++)await new Promise(resolve=>setTimeout(resolve,15));check(fn(),'Original HTML did not open');};
  await wait(()=>window.htmlReady);
  let frame=document.getElementById('html-frame'),doc=frame.contentDocument;
  const originalCover=doc.getElementById('cover').outerHTML;
  const originalStyle=doc.querySelector('style').textContent;
  const selectEnd=()=>{
    const range=doc.createRange();range.selectNodeContents(doc.body.lastElementChild);range.collapse(false);
    const selection=frame.contentWindow.getSelection();selection.removeAllRanges();selection.addRange(range);
    doc.dispatchEvent(new Event('selectionchange'));
  };
  document.getElementById('html-edit').click();selectEnd();
  window.pasteJournalHtml('<div>#Hope</div><div>John 3:16</div><div><b>For God so loved.</b></div><div>Note: <i>Hope.</i></div><div>Romans 8:1</div>');
  check([...doc.querySelectorAll('div')].some(node=>node.textContent==='John 3:16'),'Reference lost its block');
  check([...doc.querySelectorAll('div')].some(node=>node.textContent==='Romans 8:1'),'Second reference lost its block');
  check(doc.querySelector('b')?.textContent==='For God so loved.','Quote formatting was lost');
  check(doc.querySelector('i')?.textContent==='Hope.','Note formatting was lost');
  selectEnd();window.insertJournalLink('Promise source','studybible://promise/12');
  check(doc.querySelector('a[href="studybible://promise/12"]')?.textContent==='Promise source','StudyBible source link was not inserted');
  const before=window.journalSnapshot().html;
  for(const url of ['javascript:bad()','data:text/html,bad','file:///tmp/x'])check(window.insertJournalLink('Unsafe',url)===false,'Unsafe source link accepted');
  check(window.journalSnapshot().html===before,'Rejected links changed the document');
  selectEnd();window.pasteJournalHtml('<script>window.badMaterial=true</script><p onclick="bad()">Safe note.</p>');
  check(!frame.contentWindow.badMaterial && !doc.querySelector('[onclick]'),'Unsafe inserted material survived');
  const saved=window.journalSnapshot().html;
  check(saved===window.journalPrintablePages(),'Export differs from saved material');
  check(doc.getElementById('cover').outerHTML===originalCover && doc.querySelector('style').textContent===originalStyle,'Insertion changed authored cover or CSS');
  window.htmlReady=false;window.reopenOriginal({html:saved,position:'{}'});await wait(()=>window.htmlReady);
  frame=document.getElementById('html-frame');doc=frame.contentDocument;
  check(window.journalSnapshot().html===saved,'Reopen rewrote saved material');
  check(doc.querySelector('b')?.textContent==='For God so loved.' && doc.querySelector('i')?.textContent==='Hope.','Reopen lost inserted formatting');
  check(doc.querySelector('a[href="studybible://promise/12"]'),'Reopen lost source link');
  check(doc.getElementById('cover').outerHTML===originalCover && doc.querySelector('style').textContent===originalStyle,'Reopen changed original cover or CSS');
}

test('WebKit inserts tag lists and study links into original HTML, then exports and reopens',{
  skip:process.platform!=='darwin' && 'Uses macOS WebKit',
},async()=>{
  const directory=path.dirname(fileURLToPath(import.meta.url));
  const scratch=await mkdtemp(path.join(tmpdir(),'journal-html-material-'));
  try{
    const bundle=await build({stdin:{contents:"import {openOriginalHtml} from './original_html.mjs';window.reopenOriginal=openOriginalHtml;openOriginalHtml(window.JournalInitial);",resolveDir:directory},bundle:true,write:false,format:'iife',target:'safari15'});
    const source='<!doctype html><html><head><style>#cover{color:#123456;font-size:30px}</style></head><body><header id="cover"><h1>Original title</h1></header><p>Original manuscript.</p></body></html>';
    const file=path.join(scratch,'material.html');
    await writeFile(file,'<!doctype html><body><script>window.JournalInitial='+JSON.stringify({html:source,position:'{}'})+';window.Journal={postMessage:json=>{if(JSON.parse(json).ready)window.htmlReady=true;}};'+bundle.outputFiles[0].text.replace(/<\/script/gi,'<\\/script')+'</script><script>('+checkMaterial.toString().replace(/<\/script/gi,'<\\/script')+')().then(()=>window.webkit.messageHandlers.layoutTest.postMessage("passed"),e=>window.webkit.messageHandlers.layoutTest.postMessage(String(e)+"\\n"+e.stack));</script>');
    for(const width of [390,1100])execFileSync('swift',['-module-cache-path',path.join(scratch,'swift-cache'),path.join(directory,'layout_webkit.swift'),file,String(width)],{encoding:'utf8',timeout:90000,stdio:['ignore','pipe','inherit']});
  }finally{await rm(scratch,{recursive:true,force:true});}
});
