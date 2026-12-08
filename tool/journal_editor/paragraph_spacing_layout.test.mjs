import {build} from 'esbuild';
import {test} from 'node:test';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {tmpdir} from 'node:os';
import {writeFile,mkdtemp,rm} from 'node:fs/promises';
import {execFileSync} from 'node:child_process';
const dir=path.dirname(fileURLToPath(import.meta.url));
async function checkParagraphSpacing(){
  const writing=document.querySelector('.tiptap'),editor=writing.editor,pages=document.getElementById('picture-sheets');
  const assert=(value,message)=>{if(!value)throw Error(message);};
  const words=Array.from({length:850},(_,i)=>'reading'+i).join(' ');
  editor.commands.setContent('<p style="margin-top:12pt;margin-bottom:6pt;line-height:1.5">'+words+'</p><p>Neighbor stays.</p>');
  const saved=editor.getHTML();
  const rendered=new Promise(resolve=>pages.addEventListener('journal-layout',resolve,{once:true}));
  document.getElementById('pages-view').click();await rendered;
  const fragments=[...pages.querySelectorAll('p[data-writing-pos="0"]')];
  assert(fragments.length>1,'Fixture must span multiple pages');
  assert(fragments[0].style.marginTop==='12pt','Opening spacing disappeared');
  assert(fragments.slice(1).every(node=>parseFloat(getComputedStyle(node).marginTop)===0),'Continuation repeated paragraph opening space');
  assert(fragments.slice(0,-1).every(node=>parseFloat(getComputedStyle(node).marginBottom)===0),'Space after paragraph appeared before final fragment');
  assert(fragments.at(-1).style.marginBottom==='6pt','Final fragment lost paragraph after-space');
  assert(fragments.map(node=>node.textContent).join('')===words,'Pagination changed document words');
  assert(editor.getHTML()===saved,'Page view mutated the saved document');
  document.getElementById('write-view').click();
  assert(writing.querySelector('p').style.marginTop==='12pt','Continuous view lost opening spacing');
}
test('paragraph spacing occurs once across page fragments at desktop and phone widths',{skip:process.platform!=='darwin' && 'Uses macOS WebKit'},async()=>{
  const scratch=await mkdtemp(path.join(tmpdir(),'journal-paragraph-spacing-'));
  try{
    const result=await build({entryPoints:[dir+'/editor.mjs'],bundle:true,write:false,format:'iife',target:'safari15'});
    const file=scratch+'/spacing.html';
    await writeFile(file,'<!doctype html><meta charset="utf-8"><body><script>window.JournalInitial={html:"<p></p>",position:\'{"view":{"pages":false}}\'};window.requestAnimationFrame=fn=>setTimeout(()=>fn(performance.now()),8);window.cancelAnimationFrame=clearTimeout;'+result.outputFiles[0].text.replace(/<\/script/gi,'<\\/script')+'</script><script>('+checkParagraphSpacing.toString()+')().then(()=>window.webkit.messageHandlers.layoutTest.postMessage("passed"),e=>window.webkit.messageHandlers.layoutTest.postMessage(String(e)+"\\n"+e.stack));</script>');
    for(const width of [1073,900,390])execFileSync('swift',[dir+'/layout_webkit.swift',file,String(width)],{encoding:'utf8',timeout:60000,stdio:['ignore','pipe','inherit']});
  }finally{await rm(scratch,{recursive:true,force:true});}
});
