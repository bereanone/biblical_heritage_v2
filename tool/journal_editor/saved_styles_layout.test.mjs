import {build} from 'esbuild';
import {test} from 'node:test';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {tmpdir} from 'node:os';
import {writeFile,mkdtemp,rm} from 'node:fs/promises';
import {execFileSync} from 'node:child_process';

const dir=path.dirname(fileURLToPath(import.meta.url));

async function checkSavedStyleLayout(){
  const writing=document.querySelector('.tiptap'),editor=writing.editor;
  const pages=document.getElementById('picture-sheets');
  const assert=(value,message)=>{if(!value)throw Error(message);};
  editor.commands.setContent('<div data-journal-toc="true"></div><p>Body baseline</p>'+
    '<h2 data-journal-style="Chapter"><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Almendra Display">A</span>lpha chapter</h2>'+
    '<h2 data-journal-style="Chapter"><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Almendra Display">B</span>eta chapter</h2>');
  const cap=writing.querySelector('h2 [data-journal-drop-cap-text="start"]');
  assert(cap && parseFloat(getComputedStyle(cap).fontSize)>parseFloat(getComputedStyle(cap.parentElement).fontSize)*2,
    'The heading style did not show a large drop cap');
  const styled=writing.querySelector('h2[data-journal-style="Chapter"]');
  assert(Math.abs(parseFloat(getComputedStyle(styled).fontSize)-
    parseFloat(getComputedStyle(writing.querySelector('p')).fontSize))<1,
    'TOC level enlarged the saved paragraph style');
  assert(getComputedStyle(styled).fontWeight==='400',
    'TOC level made the saved paragraph style bold');
  if(document.getElementById('paragraph-tools').hidden)
    document.getElementById('paragraph-tools-toggle').click();
  document.getElementById('saved-styles').click();
  const save=[...document.querySelectorAll('#choice-menu button')]
    .find(button=>button.textContent==='Save current paragraph as new style…');
  assert(save,'The style menu has no Save style action');save.click();
  const form=document.getElementById('save-style-form'),bounds=form.getBoundingClientRect();
  assert(!form.hidden && !form.querySelector('select') &&
    bounds.left>=0 && bounds.right<=innerWidth && bounds.bottom<=innerHeight,
    'The style editor is clipped or uses native popup controls');
  assert(form.querySelector('input[name="style-drop-scope"][value="word"]'),
    'The style editor has no first-word drop cap option');
  document.getElementById('cancel-save-style').click();
  const saved=editor.getHTML();
  const rendered=new Promise(resolve=>pages.addEventListener('journal-layout',resolve,{once:true}));
  document.getElementById('pages-view').click();
  await rendered;
  const entries=[...pages.querySelectorAll('.journal-contents li')].map(node=>node.textContent.trim());
  assert(entries.length===2 && entries[0].includes('Alpha chapter') && entries[1].includes('Beta chapter'),
    'The styled headings did not appear in the printed contents');
  const pageHeading=pages.querySelector('h2[data-journal-style="Chapter"]');
  const pageParagraph=pages.querySelector('p');
  assert(pageHeading && pageParagraph &&
    Math.abs(parseFloat(getComputedStyle(pageHeading).fontSize)-parseFloat(getComputedStyle(pageParagraph).fontSize))<1,
    'Page view enlarged the TOC linked paragraph style');
  assert(editor.getHTML()===saved,'Page view changed the styled document');
}

test('saved heading styles render drop caps and printed contents in WebKit',{
  skip:process.platform!=='darwin' && 'Uses macOS WebKit',
},async()=>{
  const scratch=await mkdtemp(path.join(tmpdir(),'journal-saved-styles-'));
  try{
    const result=await build({entryPoints:[dir+'/editor.mjs'],bundle:true,write:false,format:'iife',target:'safari15'});
    const file=path.join(scratch,'styles.html');
    const script=result.outputFiles[0].text.replace(/<\/script/gi,'<\\/script');
    await writeFile(file,'<!doctype html><meta charset="utf-8"><body><script>window.JournalInitial={html:"<p></p>",position:\'{"view":{"pages":false}}\'};window.requestAnimationFrame=fn=>setTimeout(()=>fn(performance.now()),8);window.cancelAnimationFrame=clearTimeout;'+script+'</script><script>('+checkSavedStyleLayout.toString()+')().then(()=>window.webkit.messageHandlers.layoutTest.postMessage("passed"),e=>window.webkit.messageHandlers.layoutTest.postMessage(String(e)+"\\n"+e.stack));</script>');
    for(const width of [1073,390])execFileSync('swift',[dir+'/layout_webkit.swift',file,String(width)],{encoding:'utf8',timeout:60000,stdio:['ignore','pipe','inherit']});
  }finally{await rm(scratch,{recursive:true,force:true});}
});
