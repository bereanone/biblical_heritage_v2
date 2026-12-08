import test from 'node:test';
import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
import {enableJournalNavigation} from './journal_navigation.mjs';

test('editable document navigation lists headings and pages without changing content',()=>{
  const dom=new JSDOM('<div id="toolbar"><button id="find"></button></div><div id="view"><main id="canvas"></main><main id="pages"></main></div>',{pretendToBeVisual:true});
  const {document,Event}=dom.window;
  globalThis.document=document;
  globalThis.requestAnimationFrame=callback=>callback();
  const scroll=[];
  dom.window.HTMLElement.prototype.scrollIntoView=function(){scroll.push(this);};
  const sheet=document.createElement('section');
  sheet.className='journal-sheet';sheet.dataset.page='1';
  sheet.innerHTML='<div class="journal-band"><h2 data-writing-pos="0">Chapter 10</h2><p>Body paragraph</p></div>';
  document.querySelector('#pages').append(sheet);
  const selections=[];
  const listeners={};
  const editor={
    state:{doc:{descendants(callback){callback({type:{name:'heading'},textContent:'Chapter 10',attrs:{level:2}},0);}}},
    commands:{setTextSelection(position){selections.push(position);}},
    view:{nodeDOM(){return document.querySelector('#canvas');}},
    on(event,callback){listeners[event]=callback;},
  };
  let preview=false,refits=0;
  const pictures={isPreview:()=>preview,showPages(on){preview=on;},refit(){refits++;}};
  const nav=enableJournalNavigation({editor,view:document.querySelector('#view'),canvas:document.querySelector('#canvas'),pages:document.querySelector('#pages'),pictures,toolbar:document.querySelector('#toolbar')});
  assert.ok(nav.toggle.querySelector('svg'));
  assert.equal(nav.toggle.getAttribute('aria-label'),'Show document navigation');
  nav.toggle.click();
  assert.equal(nav.panel.hidden,false);
  assert.equal(nav.panel.querySelectorAll('.document-navigation-item').length,1);
  nav.panel.querySelector('.document-navigation-item').click();
  assert.deepEqual(selections,[1]);
  nav.selectTab('pages');
  assert.equal(preview,true);
  assert.equal(nav.panel.querySelector('.document-navigation-item').textContent,'Page 1 · Chapter 10');
  nav.panel.querySelector('.document-navigation-item').click();
  assert.equal(scroll.at(-1),sheet);
  nav.selectTab('headings');
  nav.panel.querySelector('.document-navigation-item').click();
  assert.equal(scroll.at(-1).dataset.writingPos,'0');
  assert.deepEqual(selections,[1]);
  assert.ok(refits>0);
  nav.panel.querySelector('#close-document-navigation').click();
  assert.equal(nav.panel.hidden,true);
  delete globalThis.document;
  delete globalThis.requestAnimationFrame;
});
