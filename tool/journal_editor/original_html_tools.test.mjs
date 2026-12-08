import {test} from 'node:test';
import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
import {installOriginalHtmlTools} from './original_html_tools.mjs';

function fixture(){
  const dom=new JSDOM(`<button id="html-back"></button><button id="html-forward"></button><button id="html-contents"></button><aside id="html-contents-panel" hidden><input id="html-section-filter"><div id="html-sections"></div></aside>
    <button id="html-find"></button><div id="html-find-panel" hidden><input id="html-find-query"><span id="html-find-count"></span><button id="html-find-next"></button><button id="html-find-previous"></button><button id="html-find-close"></button></div>
    <input id="html-size"><select id="html-block"><option value="p">Paragraph</option><option value="h2">Heading 2</option></select><select id="html-font"><option>Georgia</option></select>
    <div id="html-format"><button data-command="bold"></button><button data-command="italic"></button><button data-command="underline"></button></div><button id="html-paragraph-toggle"></button><div id="html-paragraph-tools" hidden><button data-command="justifyCenter"></button></div><iframe></iframe>`,{pretendToBeVisual:true});
  const host=dom.window.document,frame=host.querySelector('iframe'),doc=frame.contentDocument;
  doc.body.innerHTML='<h2 id="one">Chapter One</h2><p style="font:20px Georgia">The first truth.</p><h2 id="two">Chapter Two</h2><p>Another truth.</p>';
  let y=12,reported=0;Object.defineProperty(frame.contentWindow,'scrollY',{get:()=>y});
  frame.contentWindow.scrollTo=(_,position)=>{y=position;};
  for(const [index,node] of [...doc.body.children].entries())node.scrollIntoView=()=>{y=index*100;};
  doc.queryCommandState=()=>false;
  const commands=[];
  const tools=installOriginalHtmlTools({frame,getDocument:()=>doc,isEditing:()=>true,command:(name,value,after)=>{commands.push([name,value]);after?.();},report:()=>reported++});
  return {dom,doc,host,frame,tools,commands,y:()=>y,reported:()=>reported};
}

test('heading navigation and history work while editing without changing authored HTML',()=>{
  const f=fixture(),before=f.doc.documentElement.outerHTML;
  f.host.getElementById('html-contents').click();assert.equal(f.host.getElementById('html-contents-panel').hidden,false);
  assert.equal(f.host.querySelectorAll('#html-sections button').length,2);
  f.host.querySelectorAll('#html-sections button')[1].click();assert.equal(f.y(),200);
  assert.equal(f.host.getElementById('html-back').disabled,false);
  f.host.getElementById('html-back').click();assert.equal(f.y(),12);
  f.host.getElementById('html-forward').click();assert.equal(f.y(),200);
  assert.ok(f.reported()>0);assert.equal(f.doc.documentElement.outerHTML,before);
  const filter=f.host.getElementById('html-section-filter');filter.value='Two';filter.dispatchEvent(new f.dom.window.Event('input'));
  assert.equal(f.host.querySelectorAll('#html-sections button').length,1);
  f.dom.window.close();
});

test('Find selects matches and paragraph tools send editing commands',()=>{
  const f=fixture();f.host.getElementById('html-find').click();
  assert.equal(f.host.getElementById('html-find-panel').hidden,false);
  const query=f.host.getElementById('html-find-query');query.value='truth';query.dispatchEvent(new f.dom.window.Event('input'));
  assert.equal(f.host.getElementById('html-find-count').textContent,'1 / 2');
  assert.equal(f.frame.contentWindow.getSelection().toString(),'truth');
  f.host.getElementById('html-find-next').click();assert.equal(f.host.getElementById('html-find-count').textContent,'2 / 2');
  f.host.getElementById('html-paragraph-toggle').click();assert.equal(f.host.getElementById('html-paragraph-tools').hidden,false);
  f.host.querySelector('[data-command="justifyCenter"]').click();assert.deepEqual(f.commands.at(-1),['justifyCenter',undefined]);
  const block=f.host.getElementById('html-block');block.value='h2';block.dispatchEvent(new f.dom.window.Event('change'));assert.deepEqual(f.commands.at(-1),['formatBlock','h2']);
  f.dom.window.close();
});

test('selection updates font size and heading readouts',()=>{
  const f=fixture(),text=f.doc.querySelector('p').firstChild,range=f.doc.createRange();range.selectNodeContents(text);
  f.frame.contentWindow.getSelection().addRange(range);f.doc.dispatchEvent(new f.dom.window.Event('selectionchange'));
  assert.equal(f.host.getElementById('html-size').value,'15');
  assert.equal(f.host.getElementById('html-font').value,'Georgia');
  assert.equal(f.host.getElementById('html-block').value,'p');
  f.dom.window.close();
});
