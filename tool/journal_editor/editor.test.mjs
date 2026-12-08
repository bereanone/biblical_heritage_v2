import {test,after} from 'node:test';
import assert from 'node:assert/strict';
import {JSDOM} from 'jsdom';
import {NodeSelection} from '@tiptap/pm/state';
import {CellSelection} from '@tiptap/pm/tables';
const dom=new JSDOM('<!doctype html><html><head></head><body></body></html>',{pretendToBeVisual:true,url:'https://local.test'});
for(const name of ['window','document','navigator','DOMParser','Node','NodeFilter','HTMLElement','Element','MutationObserver','getComputedStyle'])Object.defineProperty(globalThis,name,{value:dom.window[name],configurable:true});
globalThis.requestAnimationFrame=cb=>setTimeout(cb,0);globalThis.cancelAnimationFrame=clearTimeout;
dom.window.Range.prototype.getClientRects=()=>[];dom.window.Range.prototype.getBoundingClientRect=()=>({top:0,left:0,right:0,bottom:0,width:0,height:0});
const {createEditor,cleanHTML,findMatches,replaceMatches,indent,pastePlainText,changeCase,alignCellContents,currentCellAlignment,setTableBorders,applyDropCap,dropCapTarget}=await import('./core.mjs');
const {applySavedStyle,captureSavedStyle,readSavedStyles}=await import('./saved_styles.mjs');
const {prepareReferences}=await import('./document_references.mjs');
const editors=[];const make=html=>{const el=document.createElement('div');document.body.append(el);const e=createEditor(el,html);editors.push(e);return e;};
test('unmodified Backspace at a cursor deletes one complete character',()=>{
 const e=make('<p>εὐαγγελίζομαι)T</p>');
 const end=e.state.doc.firstChild.nodeSize-1;
 e.commands.setTextSelection(end);
 const backspace=()=>e.view.dom.dispatchEvent(new window.KeyboardEvent('keydown',{
   key:'Backspace',bubbles:true,cancelable:true,
 }));
 assert.equal(backspace(),false);
 assert.equal(e.getText(),'εὐαγγελίζομαι)');
 e.commands.setContent('<p>Aá</p>');
 e.commands.setTextSelection(e.state.doc.firstChild.nodeSize-1);
 assert.equal(backspace(),false);
 assert.equal(e.getText(),'A');
});
after(()=>{window.dispatchEvent(new window.Event('pagehide'));editors.forEach(e=>e.destroy());dom.window.close();});
test('formatting survives clean, serialization and reopening with source links',()=>{
 const e=make('<p>Faith and hope <a href="studybible://promise/12">source</a></p>');
 e.commands.selectAll();e.chain().setFontFamily('Georgia').setFontSize('18pt').setColor('#123456').toggleBold().setTextAlign('center').updateAttributes('paragraph',{lineSpacing:1.5,spaceAfter:12,indent:24}).run();
 const html=e.getHTML();const reopened=make(html);
 assert.equal(reopened.getHTML(),html);assert.match(html,/text-align: center/);assert.match(html,/font-size: 18pt/);assert.match(html,/line-height: 1.5/);assert.match(html,/studybible:\/\/promise\/12/);
});
test('a saved paragraph style updates linked paragraphs, keeps links, and survives reopening',()=>{
 const e=make('<p style="line-height:1.5"><span style="font-family:Georgia">Source text.</span></p><p><a href="studybible://promise/12">Linked text.</a></p><p>Other text.</p>');
 e.commands.setTextSelection(3);
 const style=captureSavedStyle(e,'Body');
 assert.equal(style.attrs.lineSpacing,1.5);
 assert.equal(style.marks.find(mark=>mark.type==='textStyle')?.attrs.fontFamily,'Georgia');
 assert.equal(applySavedStyle(e,style),1);
 const second=e.state.doc.firstChild.nodeSize+3;
 e.commands.setTextSelection(second);
 assert.equal(applySavedStyle(e,style),1);
 const saved=e.getHTML();
 assert.match(saved,/data-journal-style="Body"/);
 assert.match(saved,/href="studybible:\/\/promise\/12"/);
 assert.equal(make(cleanHTML(saved)).getHTML(),saved);
 const restored=readSavedStyles(JSON.parse(JSON.stringify([style])));
 assert.deepEqual(restored,JSON.parse(JSON.stringify([style])));
 const changed={...style,attrs:{...style.attrs,lineSpacing:2}};
 e.commands.setTextSelection(3);
 assert.equal(applySavedStyle(e,changed,{allLinked:true}),2);
 assert.equal((e.getHTML().match(/line-height: 2/g)||[]).length,2);
 assert.match(e.getHTML(),/href="studybible:\/\/promise\/12"/);
 assert.ok(e.commands.undo());
 assert.equal(e.getHTML(),saved);
});
test('a saved style drops each target paragraph’s own first character',()=>{
 const e=make('<p style="line-height:1.6"><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Almendra Display">A</span>lpha.</p><p>Beta.</p>');
 e.commands.setTextSelection(2);
 const style=captureSavedStyle(e,'Opening');
 assert.equal(style.dropCap.font,'Almendra Display');
 e.commands.setTextSelection(e.state.doc.firstChild.nodeSize+2);
 assert.equal(applySavedStyle(e,style),1);
 const paragraphs=e.view.dom.querySelectorAll('p');
 assert.equal(paragraphs[1].querySelector('[data-journal-drop-cap-text="start"]').textContent,'B');
 assert.equal(paragraphs[1].querySelector('[data-journal-drop-cap-font]').getAttribute('data-journal-drop-cap-font'),'Almendra Display');
 assert.match(e.getHTML(),/line-height: 1.6/);
 assert.equal(make(e.getHTML()).getHTML(),e.getHTML());
 assert.deepEqual(readSavedStyles(JSON.parse(JSON.stringify([style])))[0].dropCap,style.dropCap);
});
test('a saved style can make each target paragraph’s first word a drop cap',()=>{
 const e=make('<p>Alpha first.</p><p><span>Be</span><em>ta</em> next.</p>');
 e.commands.setTextSelection(3);
 const style={...captureSavedStyle(e,'First word'),dropCap:{font:'Almendra Display',fontSize:null,scope:'word'}};
 e.commands.setTextSelection(e.state.doc.firstChild.nodeSize+2);
 assert.equal(applySavedStyle(e,style),1);
 const target=e.view.dom.querySelectorAll('p')[1];
 assert.equal([...target.querySelectorAll('[data-journal-drop-cap-text="start"]')]
   .map(node=>node.textContent).join(''),'Beta');
 assert.equal(captureSavedStyle(e,'Reused').dropCap.scope,'word');
 assert.equal(readSavedStyles([style])[0].dropCap.scope,'word');
});
test('capturing a drop cap style keeps its enlarged letter separate from body size',()=>{
 const e=make('<p><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Almendra Display"><span style="font-size:52pt">A</span></span><span style="font-size:12pt">lpha.</span></p><p>Beta.</p>');
 e.commands.setTextSelection(2);
 const style=captureSavedStyle(e,'Opening size');
 assert.equal(style.dropCap.fontSize,'52pt');
 assert.equal(style.marks.find(mark=>mark.type==='textStyle')?.attrs.fontSize,'12pt');
 e.commands.setTextSelection(e.state.doc.firstChild.nodeSize+2);
 assert.equal(applySavedStyle(e,style),1);
 const target=e.view.dom.querySelectorAll('p')[1];
 assert.equal(target.querySelector('[data-journal-drop-cap-text="start"]').textContent,'B');
 assert.equal(target.querySelector('[data-journal-drop-cap-text="start"] [style*="font-size"]').style.fontSize,'52pt');
 assert.equal(target.querySelector('[style*="font-size: 12pt"]').textContent,'eta.');
});
test('a saved paragraph style can assign a chosen TOC level',()=>{
 const e=make('<p>Source chapter.</p><p>Second chapter.</p>');
 e.commands.setTextSelection(3);
 const style={...captureSavedStyle(e,'Chapters'),kind:'heading',tocLevel:2};
 assert.equal(applySavedStyle(e,style),1);
 e.commands.setTextSelection(e.state.doc.firstChild.nodeSize+3);
 assert.equal(applySavedStyle(e,style),1);
 assert.equal(e.state.doc.firstChild.attrs.level,2);
 assert.equal(e.view.dom.querySelectorAll('h2[data-journal-style="Chapters"]').length,2);
 const source=document.createElement('main');
 source.innerHTML='<div data-journal-toc="true"></div>'+e.getHTML();
 prepareReferences(source);
 assert.deepEqual([...source.querySelectorAll('.journal-contents li span:first-child')]
   .map(span=>span.textContent),['Source chapter.','Second chapter.']);
 assert.equal(source.querySelector('.journal-contents li').style.getPropertyValue('--heading-indent'),'0');
 assert.equal(readSavedStyles(JSON.parse(JSON.stringify([style])))[0].tocLevel,2);
});
test('a selected first word after a blank line wraps and keeps its chosen size',()=>{
 const e=make('<p><br>This is a note about the Sabbath Day.</p>');
 const {from,to}=findMatches(e.state.doc,'This')[0];
 e.commands.setTextSelection({from,to});
 applyDropCap(e,dropCapTarget(e),'Explora');
 e.commands.setFontSize('52pt');
 const cap=e.view.dom.querySelector('br + [data-journal-drop-cap-text="start"]');
 assert.equal(cap.textContent,'This');
 assert.equal(cap.querySelector('span').style.fontSize,'52pt');
 assert.equal(cap.getAttribute('data-journal-drop-cap-font'),'Explora');
 const saved=e.getHTML();
 assert.equal(make(saved).getHTML(),saved);
 assert.equal(make(saved.replace('"start"','"inline"')).getHTML(),saved);
 assert.match(make('<p>A later <span data-journal-drop-cap-text="inline">word</span></p>').getHTML(),/"inline">word/);
});
test('Almendra Display drop cap survives save, reopen, and cleaning',()=>{
 const e=make('<p>Walking through the valley</p>');
 e.commands.setTextSelection(4);
 applyDropCap(e,dropCapTarget(e),'Almendra Display');
 const saved=e.getHTML();
 assert.match(saved,/data-journal-drop-cap-font="Almendra Display"/);
 assert.equal(make(saved).getHTML(),saved);
 assert.match(cleanHTML(saved),/data-journal-drop-cap-font="Almendra Display"/);
});
test('Drop Cap with no selection marks the first letter as a selectable span, not a CSS ::first-letter',()=>{
 const e=make('<p>Walking through the valley</p>');
 e.commands.setTextSelection(4);
 applyDropCap(e,dropCapTarget(e));
 assert.equal(e.view.dom.querySelector('p').getAttribute('data-journal-drop-cap'),null);
 const cap=e.view.dom.querySelector('[data-journal-drop-cap-text="start"]');
 assert.equal(cap.textContent,'W');
 assert.equal(e.getText(),'Walking through the valley');
 const saved=e.getHTML();
 assert.equal(make(saved).getHTML(),saved);
 // Toggling off removes the mark.
 applyDropCap(e,dropCapTarget(e));
 assert.equal(e.view.dom.querySelector('[data-journal-drop-cap-text]'),null);
 // An old document still using the CSS ::first-letter attribute migrates to
 // the selectable span the next time its Drop Cap is turned off, then on.
 const legacy=make('<p data-journal-drop-cap="2">Walking through the valley</p>');
 legacy.commands.setTextSelection(4);
 applyDropCap(legacy,dropCapTarget(legacy));
 assert.equal(legacy.view.dom.querySelector('p').getAttribute('data-journal-drop-cap'),null);
 applyDropCap(legacy,dropCapTarget(legacy));
 assert.equal(legacy.view.dom.querySelector('[data-journal-drop-cap-text="start"]').textContent,'W');
});
test('formatting and indentation undo/redo use history',()=>{
 const e=make('<p>Original words</p>'),before=e.getHTML();e.commands.selectAll();e.chain().setTextAlign('right').setFontSize('24pt').run();const formatted=e.getHTML();assert.notEqual(formatted,before);assert.ok(e.commands.undo());assert.equal(e.getHTML(),before);assert.ok(e.commands.redo());assert.equal(e.getHTML(),formatted);
 indent(e,1);assert.match(e.getHTML(),/margin-left: 24px/);
});
test('find spans formatting; replacement is literal and undoable',()=>{
 const e=make('<p><b>Faith</b> and hope. Faith and hope.</p>');const before=e.getHTML(),found=findMatches(e.state.doc,'Faith and hope');assert.equal(found.length,2);
 replaceMatches(e,found,'<new>');assert.equal(e.getText(),'<new>. <new>.');assert.ok(e.commands.undo());assert.equal(e.getHTML(),before);
 assert.equal(findMatches(e.state.doc,'.').length,2);assert.equal(findMatches(e.state.doc,'faith',true).length,0);
});
test('whole-word find respects Unicode letters and apostrophes during replacement',()=>{
 const e=make('<p>faith faithful faith’s faith. λόγος λόγοι λόγος; אֱמֶת אֱמֶתּ</p>');
 const faith=findMatches(e.state.doc,'faith',false,true);
 assert.equal(faith.length,2);
 assert.equal(findMatches(e.state.doc,'faith').length,4);
 assert.equal(findMatches(e.state.doc,'λόγος',false,true).length,2);
 assert.equal(findMatches(e.state.doc,'אֱמֶת',false,true).length,1);
 replaceMatches(e,faith,'hope');
 assert.match(e.getText(),/^hope faithful faith’s hope\./);
});
test('unsafe pasted HTML loses executable markup, keeps formatting and citations',()=>{
 const html=cleanHTML('<p style="text-align:center;background-image:url(https://bad.test);font-size:18pt" onclick="evil()"><script>evil()</script><a href="javascript:evil()">bad</a><a href="studybible://lesson/2026-11-13">lesson</a><iframe src="https://bad.test"></iframe> words</p>');
 assert.doesNotMatch(html,/script|onclick|iframe|background-image/);assert.match(html,/text-align: center/);assert.match(html,/studybible:/);assert.match(html,/words/);
});
test('lists, tables, subscript, highlight and headings survive reopening',()=>{
 const e=make('<h1>Title</h1><ul><li><p>Point <sub>2</sub> <sup>3</sup><mark data-color="#ffff00" style="background-color:#ffff00">light</mark></p></li></ul><table><tr><th>One</th><th>Two</th></tr><tr><td>A</td><td>B</td></tr></table>');assert.equal(make(e.getHTML()).getHTML(),e.getHTML());assert.match(e.getHTML(),/<table/);assert.match(e.getHTML(),/<sub>2/);assert.match(e.getHTML(),/<sup>3/);
});
test('alignment applies to each selected cell once and survives Undo and reopening',()=>{
 const e=make('<table><tr><th rowspan="2"><p style="text-align:right"><b>A</b></p></th><td><p>B</p><p>C</p></td></tr><tr><td>D</td></tr></table>');
 const positions=[];e.state.doc.descendants((n,pos)=>{if(['tableCell','tableHeader'].includes(n.type.name))positions.push(pos);});
 e.view.dispatch(e.state.tr.setSelection(CellSelection.create(e.state.doc,positions[0],positions[2])));
 const before=e.getHTML();
 assert.equal(currentCellAlignment(e.state),null);
 alignCellContents(e,'bottom center');
 assert.ok(e.state.selection instanceof CellSelection);
 assert.equal(currentCellAlignment(e.state),'bottom center');
 const cells=[...e.view.dom.querySelectorAll('th,td')];
 assert.ok(cells.every(c=>c.style.textAlign==='center' && c.style.verticalAlign==='bottom'));
 assert.equal(cells[0].rowSpan,2);
 assert.equal(cells[0].querySelector('p').style.textAlign,'');
 assert.equal(cells[0].querySelector('strong').textContent,'A');
 const after=e.getHTML();
 assert.equal(make(after).getHTML(),after);
 assert.ok(e.commands.undo());assert.equal(e.getHTML(),before);
 assert.ok(e.commands.redo());assert.equal(e.getHTML(),after);
 e.commands.setTextSelection(positions[1]+2);
 alignCellContents(e,'top left');
 assert.equal(e.view.dom.querySelector('th').style.verticalAlign,'bottom');
 assert.equal(e.view.dom.querySelector('td').style.textAlign,'left');
});
test('merged rectangles and column widths survive reopening; split and undo preserve content',()=>{
 const e=make('<table><tr><td colwidth="120">A</td><td colwidth="180"><p><strong>B</strong></p></td><td colwidth="100">C</td></tr><tr><td colwidth="120">D</td><td colwidth="180">E</td><td colwidth="100">F</td></tr></table><p></p>');
 const original=e.getHTML();
 const cells=[];e.state.doc.descendants((n,p)=>{if(n.type.name==='tableCell')cells.push(p);});
 e.view.dispatch(e.state.tr.setSelection(CellSelection.create(e.state.doc,cells[0],cells[4])));
 assert.equal(e.can().mergeCells(),true);
 assert.ok(e.commands.mergeCells());
 const merged=e.getHTML();
 assert.match(merged,/colspan="2" rowspan="2"/);
 assert.match(merged,/colwidth="120,180"/);
 assert.match(merged,/<strong>B<\/strong>/);
 assert.equal(make(merged).getHTML(),merged);
 assert.ok(e.commands.undo());assert.equal(e.getHTML(),original);
 assert.ok(e.commands.redo());assert.equal(e.getHTML(),merged);
 assert.ok(e.commands.splitCell());
 assert.equal(e.view.dom.querySelectorAll('td').length,6);
 assert.equal(e.getText().replace(/\s/g,''),'ABDECF');
 assert.ok(e.commands.undo());assert.equal(e.getHTML(),merged);
 const options=e.extensionManager.extensions.find(x=>x.name==='table').options;
 assert.equal(options.resizable,true);
});
test('inside and outside borders follow the selected rectangle and survive reopening',()=>{
 const e=make('<table><tr><td>A</td><td>B</td><td>C</td></tr><tr><td>D</td><td>E</td><td>F</td></tr></table>');
 const positions=[];e.state.doc.descendants((n,p)=>{if(n.type.name==='tableCell')positions.push(p);});
 e.view.dispatch(e.state.tr.setSelection(CellSelection.create(e.state.doc,positions[0],positions[4])));
 setTableBorders(e,'outside');
 const borders=()=>{const values=[];e.state.doc.descendants(n=>{if(n.type.name==='tableCell')values.push(n.attrs.hiddenBorders);});return values;};
 assert.deepEqual(new Set(borders()[0]),new Set(['right','bottom']));
 assert.deepEqual(new Set(borders()[4]),new Set(['top','left']));
 assert.deepEqual(borders()[2],[]);
 assert.equal(make(e.getHTML()).getHTML(),e.getHTML());
 setTableBorders(e,'inside');
 assert.deepEqual(new Set(borders()[0]),new Set(['top','left']));
 assert.deepEqual(new Set(borders()[4]),new Set(['right','bottom']));
 assert.deepEqual(borders()[5],[]);
 assert.equal(make(e.getHTML()).getHTML(),e.getHTML());
});
test('case changes keep marks across runs and support undo',()=>{
 const e=make('<p>scr<strong>ip</strong>ture and <a href="https://example.com">notes</a>.</p>');
 const original=e.getHTML();
 e.commands.selectAll();changeCase(e,'words');
 assert.equal(e.getText(),'Scripture And Notes.');
 assert.match(e.getHTML(),/Scr<strong>ip<\/strong>ture/);
 assert.match(e.getHTML(),/href="https:\/\/example\.com"/);
 assert.ok(e.commands.undo());assert.equal(e.getHTML(),original);
});
test('table borders apply to the active cell and survive reopening',()=>{
 const e=make('<table><tr><td>First</td><td>Second</td></tr></table>');
 let position;
 e.state.doc.descendants((node,pos)=>{if(node.text==='First')position=pos;});
 e.commands.setTextSelection(position);
 setTableBorders(e,'bottom');
 assert.match(e.getHTML(),/<td[^>]*data-journal-borders="bottom"[^>]*><p>First<\/p>/);
 assert.equal(make(e.getHTML()).getHTML(),e.getHTML());
 setTableBorders(e,'all');
 assert.doesNotMatch(e.getHTML(),/data-journal-borders/);
});
test('picture placement validates imported coordinates and survives reopening',()=>{
 const src='data:image/png;base64,iVBORw0KGgo=';
 const makeImage=attr=>'<p><img src="'+src+'" width="173" '+attr+'></p>';
 const marked=make(makeImage('data-journal-anchor="2 120.25 240" data-journal-wrap="left"'));
 assert.match(marked.getHTML(), /data-journal-anchor="2 120.25 240"/);
 assert.doesNotMatch(marked.getHTML(), /data-journal-wrap/);
 assert.equal(make(marked.getHTML()).getHTML(),marked.getHTML());
 for(const anchor of ['0 20 30','2 -1 7','NaN 0 1','1 0 Infinity','1000 0 0']){
   assert.doesNotMatch(cleanHTML(makeImage('data-journal-anchor="'+anchor+'"')), /data-journal-anchor/);
 }
 assert.match(make(makeImage('data-journal-wrap="right"')).getHTML(), /data-journal-wrap="right"/);
});
async function checkFreePictureDrag(editor,photo){
 const originalBounds=window.HTMLElement.prototype.getBoundingClientRect;
 const box=(x,y,w,h)=>({left:x,top:y,right:x+w,bottom:y+h,width:w,height:h});
 const sheetArea=document.getElementById('picture-sheets');
 const dimensions=Object.getOwnPropertyDescriptor(sheetArea,'clientWidth');
 Object.defineProperty(sheetArea,'clientWidth',{configurable:true,value:842});
 window.HTMLElement.prototype.getBoundingClientRect=function(){
   if(this.id==='picture-sheets' || this.id==='canvas')return box(0,0,842,800);
   if(this.matches('.journal-sheet'))return box(12,20,816,1056);
   if(this.matches('img[src]'))return box(100,100,160,80);
   return originalBounds.call(this);
 };
 const pointer=(target,type,x,y)=>{
   const e=new window.MouseEvent(type,{bubbles:true,cancelable:true,clientX:x,clientY:y,button:0});
   Object.defineProperty(e,'pointerId',{value:71});target.dispatchEvent(e);
 };
 try{
   editor.commands.setContent('<p>Before <img src="'+photo+'" alt="Bear" width="160" data-journal-anchor="1 28 60"> after</p>');
   const img=editor.view.dom.querySelector('img[src]'),before=editor.getHTML();
   Object.defineProperties(img,{naturalWidth:{value:200},naturalHeight:{value:100}});
   pointer(img,'pointerdown',180,140);pointer(window,'pointermove',194,150);
   assert.equal(sheetArea.hidden,false);assert.ok(sheetArea.querySelector('.picture-move-ghost'));
   pointer(window,'pointermove',420,320);pointer(window,'pointerup',420,320);
   assert.match(editor.getHTML(),/data-journal-anchor="1 328 260"/);
   assert.equal(editor.view.dom.querySelectorAll('img[src]').length,1);
   assert.equal(editor.view.dom.querySelector('img[src]').getAttribute('width'),'160');
   assert.ok(editor.commands.undo());assert.equal(editor.getHTML(),before);
   document.getElementById('picture-pages').click();
   await new Promise(requestAnimationFrame);
 }finally{
   window.HTMLElement.prototype.getBoundingClientRect=originalBounds;
   if(dimensions)Object.defineProperty(sheetArea,'clientWidth',dimensions);else delete sheetArea.clientWidth;
 }
}
async function checkTableImageGestures(editor, photo) {
 const editorNode=editor.view.dom;
 // A short drag moves exactly one embedded node. A stationary hold uses the
 // same size menu as the toolbar, including on merged header cells.
 const gestureTable='<table><tr><td><p>Before<img src="'+photo+'" alt="Bear" width="117"> after</p></td><th colspan="2"><p>Header</p></th></tr></table>';
 editor.commands.setContent(gestureTable);
 const beforeMove=editor.getHTML();
 const tableCells=()=>editorNode.querySelectorAll('td, th');
 const tablePicture=()=>editorNode.querySelector('td img[src], th img[src]');
 const previousHitTest=document.elementFromPoint;
 let hit=tableCells()[1];
 document.elementFromPoint=()=>hit;
 function pointer(target,type,x,y,id=8){
   const event=new window.MouseEvent(type,{bubbles:true,cancelable:true,clientX:x,clientY:y,button:0});
   Object.defineProperty(event,'pointerId',{value:id});
   target.dispatchEvent(event);
 }
 const startPicture=()=>pointer(tablePicture(),'pointerdown',5,5);
 const dragTo=(target)=>{
   hit=target;
   startPicture();
   pointer(window,'pointermove',42,10);
   pointer(window,'pointerup',42,10);
 };
 startPicture();pointer(window,'pointerup',5,5);
 assert.ok(editor.state.selection instanceof NodeSelection);
 assert.equal(editor.getHTML(),beforeMove);
 dragTo(tableCells()[1]);
 assert.equal(tableCells()[0].textContent,'Before after');
 assert.equal(tableCells()[0].querySelector('img[src]'),null);
 assert.equal(tableCells()[1].textContent,'Header');
 assert.equal(tableCells()[1].getAttribute('colspan'),'2');
 assert.equal(tablePicture().getAttribute('width'),'117');
 assert.equal(tablePicture().alt,'Bear');
 assert.equal(tablePicture().getAttribute('src'),photo);
 assert.equal(make(editor.getHTML()).getHTML(),editor.getHTML());
 const moved=editor.getHTML();
 assert.ok(editor.commands.undo());assert.equal(editor.getHTML(),beforeMove);
 assert.ok(editor.commands.redo());assert.equal(editor.getHTML(),moved);
 dragTo(tableCells()[0]);
 assert.equal(tableCells()[0].querySelector('img[src]').alt,'Bear');
 const movedBack=editor.getHTML();
 dragTo(null);assert.equal(editor.getHTML(),movedBack);
 startPicture();pointer(window,'pointermove',42,10);pointer(window,'pointercancel',42,10);
 assert.equal(document.querySelector('.journal-image-drag-preview'),null);
 assert.equal(editor.getHTML(),movedBack);
 startPicture();
 await new Promise(resolve=>setTimeout(resolve,540));
 assert.equal(document.getElementById('choice-menu').hidden,false);
 assert.deepEqual([...document.querySelectorAll('#choice-menu button')].map(b=>b.textContent),
   ['Lock aspect ratio: On','Rotate…','Alignment…','Text wrapping…','Text spacing…','Inline',
     'Wrap left','Wrap right','Exact position…','Small','Medium','Large','Extra Large','Remove Image']);
 hit=tableCells()[1];pointer(window,'pointermove',42,10);pointer(window,'pointerup',42,10);
 assert.equal(editor.getHTML(),movedBack);
 [...document.querySelectorAll('#choice-menu button')].find(b=>b.textContent==='Large').click();
 assert.equal(tableCells()[0].querySelector('img[src]').getAttribute('width'),'480');
 // Resize a table picture to a width between presets with a single undo step.
 const source=tablePicture();
 Object.defineProperties(source,{naturalWidth:{value:200},naturalHeight:{value:100}});
 source.getBoundingClientRect=()=>({left:20,top:30,right:500,bottom:270,width:480,height:240});
 window.dispatchEvent(new window.Event('resize'));
 await new Promise(resolve=>setTimeout(resolve,20));
 const handle=document.querySelector('#picture-frame [data-corner="se"]');
 pointer(handle,'pointerdown',500,270);pointer(window,'pointermove',443,241.5);pointer(window,'pointerup',443,241.5);
 assert.equal(tablePicture().getAttribute('width'),'423');
 assert.ok(editor.commands.undo());assert.equal(tablePicture().getAttribute('width'),'480');
 if(previousHitTest)document.elementFromPoint=previousHitTest;
 else delete document.elementFromPoint;
}

test('mounted toolbar commands, literal paste, clear keeps links, initial HTML preserved',async()=>{
 const original='<p><b>Existing</b> <a href="studybible://promise/1">source</a></p>';
 const messages=[];window.JournalInitial={html:original,position:'{}',dictationAvailable:true,useEditorContextMenu:true};window.Journal={postMessage:s=>messages.push(JSON.parse(s))};
 await import('./editor.mjs');assert.ok(messages.some(m=>m.ready));assert.equal(window.journalSnapshot().html,original);
 const pickFamily=id=>document.getElementById(id+'-tools-toggle').click();
 const familyVisible=id=>!document.getElementById(id+'-tools').hidden;
 const help=document.getElementById('tip');
 const formatTool=document.getElementById('paint-format'), copyTool=document.getElementById('copy');
 const hover=(el,type,relatedTarget=null)=>el.dispatchEvent(new window.MouseEvent(type,{bubbles:true,relatedTarget}));
 hover(formatTool,'pointerover');
 assert.match(help.textContent,/Format Painter/);
 copyTool.dispatchEvent(new window.FocusEvent('focusout',{bubbles:true}));
 assert.equal(help.hidden,false);
 hover(formatTool,'pointerout',formatTool.querySelector('path'));
 assert.equal(help.hidden,false);
 hover(formatTool,'pointerout');
 assert.equal(help.hidden,false);
 hover(copyTool,'pointerover');
 assert.equal(help.textContent,'Copy');
 document.dispatchEvent(new window.KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
 assert.equal(help.hidden,true);
 const magnifier=document.getElementById('find'), panel=document.getElementById('find-panel');
 assert.ok(magnifier.querySelector('svg'));
 assert.equal(magnifier.getAttribute('aria-label'),'Find / Replace');
 assert.equal(magnifier.getAttribute('aria-expanded'),'false');
 magnifier.click();
 assert.equal(panel.hidden,false);
 assert.equal(magnifier.getAttribute('aria-expanded'),'true');
 assert.equal(document.activeElement.id,'query');
 const query=document.getElementById('query');
 query.value='Existing';query.dispatchEvent(new window.Event('input'));
 assert.equal(document.getElementById('matches').textContent,'1 of 1');
 document.getElementById('whole-word').click();
 document.getElementById('previous').click();
 const searchEditor=document.querySelector('#canvas .tiptap').editor;
 assert.equal(searchEditor.state.doc.textBetween(searchEditor.state.selection.from,searchEditor.state.selection.to),'Existing');
 magnifier.click();
 assert.equal(panel.hidden,true);
 assert.equal(magnifier.getAttribute('aria-expanded'),'false');
 const findShortcut=()=>document.dispatchEvent(new window.KeyboardEvent('keydown',{key:'f',metaKey:true,bubbles:true,cancelable:true}));
 findShortcut();
 findShortcut();
 assert.equal(panel.hidden,false);
 pickFamily('paragraph');
 assert.equal(panel.hidden,true);
 assert.equal(magnifier.getAttribute('aria-expanded'),'false');
 pickFamily('paragraph');
 assert.equal(document.querySelectorAll('.family-panel:not([hidden])').length,0);
 pickFamily('text');
 document.getElementById('font').click();
 assert.equal([...document.querySelectorAll('#choice-menu button')].find(b=>b.textContent==='Georgia').style.fontFamily,'Georgia');
 document.getElementById('size-menu').click();
 assert.ok([...document.querySelectorAll('#choice-menu button')].some(b=>b.textContent==='10.5'));
 document.getElementById('size-menu').click();
 pickFamily('paragraph');
 assert.ok(!familyVisible('text') && familyVisible('paragraph'));
 document.getElementById('spacing').click();
 assert.ok([...document.querySelectorAll('#choice-menu button')].some(b=>b.textContent==='Double (2)'));
 [...document.querySelectorAll('#choice-menu button')].find(b=>b.textContent==='Custom…').click();
 const custom=document.getElementById('custom-spacing');
 document.getElementById('custom-lines').value='1,85';
 custom.dispatchEvent(new window.Event('submit',{bubbles:true,cancelable:true}));
 assert.ok(custom.hidden);
 assert.match(window.journalSnapshot().html,/line-height: 1\.85/);
 document.getElementById('drop-cap').click();
 // A collapsed cursor drops the cap on a real, selectable span rather than a
 // CSS ::first-letter pseudo-element WebKit cannot double-tap to select.
 assert.match(window.journalSnapshot().html,/data-journal-drop-cap-text="start">.*?E/);
 assert.match(make(window.journalSnapshot().html).getHTML(),/data-journal-drop-cap-text="start">.*?E/);
 document.getElementById('drop-cap').click();
 assert.doesNotMatch(window.journalSnapshot().html,/data-journal-drop-cap/);
 const sel=window.getSelection(),range=document.createRange();range.selectNodeContents(document.querySelector('#canvas .tiptap'));sel.removeAllRanges();sel.addRange(range);
 // Programmatic DOM selection is delivered through ProseMirror's observer.
 await new Promise(r=>setTimeout(r,30));
 for(const id of ['center','right','justify','left'])document.getElementById(id).click();
 pickFamily('text');
 for(const id of ['bold','italic','underline','strike','subscript','superscript','highlight','clear'])document.getElementById(id).click();
 assert.match(window.journalSnapshot().html,/studybible:/);
 window.pasteJournalText('<script>literal text</script>');assert.match(window.journalSnapshot().html,/&lt;script&gt;literal text&lt;\/script&gt;/);
 assert.doesNotMatch(window.journalSnapshot().html,/<script>/);
 document.getElementById('undo').click();assert.doesNotMatch(window.journalSnapshot().html,/literal text/);

 const editorNode=document.querySelector('#canvas .tiptap');
 editorNode.dispatchEvent(new window.MouseEvent('pointerdown',{bubbles:true,button:2}));
 assert.equal(messages.at(-1).editorInteraction,true);
 const editor=editorNode.editor;
 editor.commands.setContent('<p><strong><span style="font-family: Courier New">Sample</span></strong> first second third</p>');
 const selectWord=word=>editor.commands.setTextSelection(findMatches(editor.state.doc,word)[0]);
 editor.commands.setContent('<h2><strong>Keep</strong> <em><span style="color: red">Clear</span></em> <a href="https://example.com"><strong>link</strong></a></h2>');
 const clear=findMatches(editor.state.doc,'Clear')[0];
 const link=findMatches(editor.state.doc,'link')[0];
 editor.commands.setTextSelection({from:clear.from,to:link.to});
 const clearButton=document.getElementById('clear');
 assert.equal(clearButton.textContent,'Clear Formatting');
 clearButton.click();
 assert.equal(editor.state.doc.firstChild.type.name,'heading');
 assert.match(editor.getHTML(),/<strong>Keep<\/strong> Clear <a[^>]+>link<\/a>/);
 const cleared=editor.getHTML();
 editor.commands.setTextSelection(clear.from);
 clearButton.click();
 assert.equal(editor.getHTML(),cleared);
 editor.commands.setContent('<p><strong><span style="font-family: Courier New">Sample</span></strong> first second third</p>');

 selectWord('first');
 editor.view.posAtCoords=()=>({pos:editor.state.selection.from,inside:-1});
 const openEditorMenu=()=>{
   const event=new window.MouseEvent('contextmenu',{bubbles:true,cancelable:true,button:2});
   editorNode.dispatchEvent(event);
   assert.ok(event.defaultPrevented);
   return [...document.querySelectorAll('#choice-menu button')];
 };
 const menu=openEditorMenu();
 assert.deepEqual(menu.map(b=>b.textContent),['Cut','Copy Formatted Text','Copy Plain Text','Paste Formatted Text','Paste Plain Text']);
 menu[1].click();
 assert.equal(messages.at(-1).copy.text,'first');
 openEditorMenu()[2].click();
 assert.equal(messages.at(-1).copy.plain,true);
 assert.equal(messages.at(-1).copy.text,'first');
 document.getElementById('paste').click();
 const pasteOptions=[...document.querySelectorAll('#choice-menu button')];
 assert.deepEqual(pasteOptions.map(b=>b.textContent),['Paste Formatted Text','Paste Plain Text']);
 pasteOptions[1].click();
 assert.equal(messages.at(-1).plain,true);
 window.finishJournalPaste(messages.at(-1).paste,'text','<b>Literal</b>');
 assert.match(editor.getHTML(),/&lt;b&gt;Literal&lt;\/b&gt;/);
 selectWord('Literal');
 openEditorMenu()[3].click();
 const pasteId=messages.at(-1).paste;assert.ok(Number.isInteger(pasteId));
 window.finishJournalPaste(pasteId,'html','<p><strong>Replaced</strong></p>');
 assert.match(editor.getHTML(),/<strong>Replaced<\/strong>/);
 assert.doesNotMatch(editor.getText(),/first/);
 pickFamily('tags');
 assert.ok(familyVisible('tags') && !familyVisible('text'));
 editor.commands.setContent('<p>Before</p><p>After</p>');
 selectWord('Before');
 document.getElementById('import-tag-list').click();
 const importId=messages.at(-1).importTagList;
 assert.ok(Number.isInteger(importId));
 selectWord('After');
 assert.equal(window.finishJournalTagImport(importId,'<div>#Study</div><div>Genesis 1:8</div><div><strong>A note</strong></div>'),true);
 assert.match(editor.getHTML(),/Before.*#Study.*Genesis 1:8.*<strong>A note<\/strong>.*After/);
 assert.equal(make(editor.getHTML()).getHTML(),editor.getHTML());
 assert.ok(editor.commands.undo());
 assert.equal(editor.getHTML(),'<p>Before</p><p>After</p>');
 document.getElementById('import-tag-list').click();
 const cancelledImport=messages.at(-1).importTagList;
 window.finishJournalTagImport(cancelledImport,null);
 assert.equal(window.finishJournalTagImport(cancelledImport,'<p>Unexpected</p>'),false);
 assert.equal(editor.getHTML(),'<p>Before</p><p>After</p>');
 const expand=document.getElementById('expand-reference');
 pickFamily('insert');
 const photo='data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jf2sAAAAASUVORK5CYII=';
 editor.commands.setContent('<p>Before after</p>');
 selectWord('Before');
 document.getElementById('insert-image').click();
 const imageId=messages.at(-1).insertImage;
 window.finishJournalImage(imageId,{src:photo,alt:'Example',width:320});
 assert.match(editor.getHTML(),/Before<img .*width="320".*> after/);
 assert.equal(make(editor.getHTML()).getHTML(),editor.getHTML());
 let imagePos;
 editor.state.doc.descendants((node,pos)=>{if(node.type.name==='journalImage')imagePos=pos;});
 editor.view.dispatch(editor.state.tr.setSelection(NodeSelection.create(editor.state.doc,imagePos)));
 document.getElementById('image-size').click();
 [...document.querySelectorAll('#choice-menu button')].find(b=>b.textContent==='Large').click();
 assert.match(editor.getHTML(),/width="480"/);
 assert.match(make(editor.getHTML()).getHTML(),/width="480"/);
 assert.ok(editor.commands.undo());
 assert.match(editor.getHTML(),/width="320"/);
 assert.doesNotMatch(cleanHTML('<img src="https://example.test/image.png"><img src="data:image/svg+xml;base64,PHN2Zy8+">'),/<img/);
 // Library captions are inserted literally at the saved caret and undo with the image.
 editor.commands.setContent('<p>Before after</p>');
 selectWord('Before');
 document.getElementById('insert-image').click();
 const libraryId=messages.at(-1).insertImage;
 window.finishJournalImage(libraryId,{src:photo,alt:'Daniel 2',width:320,caption:'Daniel 2:31–33 — <gold> & silver'});
 assert.match(editor.getHTML(),/Before<img /);
 assert.ok(editor.getText().indexOf('Before')<editor.getText().indexOf('Daniel 2:31–33'));
 assert.ok(editor.getText().indexOf('Daniel 2:31–33')<editor.getText().indexOf('after'));
 assert.match(editor.getHTML(),/&lt;gold&gt; &amp; silver/);
 const reopenedImageNote=make(editor.getHTML());
 assert.match(reopenedImageNote.getHTML(),/alt="Daniel 2" width="320"/);
 assert.match(reopenedImageNote.getText(),/Before[\s\S]*Daniel 2:31–33 — <gold> & silver[\s\S]*after/);
 assert.ok(editor.commands.undo());
 assert.equal(editor.getHTML(),'<p>Before after</p>');
 document.getElementById('insert-image').click();
 window.finishJournalImage(messages.at(-1).insertImage,null);
 assert.equal(editor.getHTML(),'<p>Before after</p>');
 document.getElementById('insert-image').click();
 const changedImageId=messages.at(-1).insertImage;
 editor.commands.insertContent('Changed');
 const changedImageNote=editor.getHTML();
 window.finishJournalImage(changedImageId,{src:photo,alt:'Daniel 2',width:320,caption:'Do not insert'});
 assert.equal(editor.getHTML(),changedImageNote);

 await checkTableImageGestures(editor,photo);
 await checkFreePictureDrag(editor,photo);

 editor.commands.setContent('<p>Read Galatians 1:9–12 today.</p>');
 selectWord('Galatians 1:9–12');
 expand.click();
 const expansion=messages.at(-1).expandReference;
 assert.equal(expansion.reference,'Galatians 1:9–12');
 window.finishJournalReference(expansion.id,'Verse <9>\nVerse 10\n\nGalatians 1:9–12 (KJV)');
 assert.match(editor.getHTML(),/Read Verse &lt;9&gt;<br>Verse 10<br><br>Galatians 1:9–12 \(KJV\) today/);
 assert.equal(make(editor.getHTML()).getHTML(),editor.getHTML());
 assert.ok(editor.commands.undo());
 assert.equal(editor.getText(),'Read Galatians 1:9–12 today.');
 selectWord('Galatians 1:9–12');
 expand.click();
 const missing=messages.at(-1).expandReference;
 window.finishJournalReference(missing.id,null);
 assert.equal(editor.getText(),'Read Galatians 1:9–12 today.');
 expand.click();
 const stale=messages.at(-1).expandReference;
 selectWord('today');
 window.finishJournalReference(stale.id,'A stale replacement');
 assert.equal(editor.getText(),'Read Galatians 1:9–12 today.');
 editor.commands.setContent('<p><strong><span style="font-family: Courier New">Sample</span></strong> first second third</p>');
 const brush=document.getElementById('paint-format');
 const previousHitTest=document.elementFromPoint,previousCaret=document.caretRangeFromPoint;
 document.elementFromPoint=(_x,y)=>y===10?editorNode.querySelector('p'):null;
 document.caretRangeFromPoint=(x,y)=>{
   const {node,offset}=editor.view.domAtPos(x);
   const range=document.createRange();
   range.setStart(node,offset);range.collapse(true);
   range.getBoundingClientRect=()=>({left:x,right:x,top:y-8,bottom:y+8,height:16});
   return range;
 };
 const pointer=(type,x,y=10,target=editorNode)=>{
   const event=new window.MouseEvent(type,{bubbles:true,cancelable:true,button:0,clientX:x,clientY:y});
   Object.defineProperty(event,'pointerId',{value:1});
   target.dispatchEvent(event);
 };
 const rangeOf=word=>findMatches(editor.state.doc,word)[0];
 const paint=word=>{
   const {from,to}=rangeOf(word);
   pointer('pointerdown',from);
   pointer('pointermove',to);
   pointer('pointerup',to);
 };
 selectWord('Sample');
 pointer('pointerdown',0,0,brush);
 pointer('pointermove',40,0,brush);
 pointer('pointerup',40,0,brush);
 brush.dispatchEvent(new window.MouseEvent('click',{bubbles:true,detail:1}));
 assert.equal(brush.getAttribute('aria-pressed'),'false');
 brush.click();
 const first=rangeOf('first');
 pointer('pointerdown',first.from);
 editor.commands.selectAll();
 pointer('pointerup',first.to,30,window);
 assert.doesNotMatch(editor.getHTML(),/<strong>first/);
 assert.equal(brush.getAttribute('aria-pressed'),'true');
 pointer('pointerdown',first.from);
 const reportsBeforeDrag=messages.filter(message=>'html' in message).length;
 pointer('pointermove',rangeOf('second').to);
 editor.commands.selectAll();
 await new Promise(resolve=>setTimeout(resolve,170));
 assert.equal(messages.filter(message=>'html' in message).length,reportsBeforeDrag);
 assert.match(document.getElementById('font').textContent,/Courier New/);
 assert.doesNotMatch(editor.getHTML(),/<strong>first/);
 pointer('pointerup',first.to);
 assert.match(editor.getHTML(),/<span[^>]*><strong>first<\/strong><\/span> second third/);
 assert.equal(brush.getAttribute('aria-pressed'),'false');
 pointer('pointerdown',0,0,brush);
 selectWord('Sample');brush.click();brush.dispatchEvent(new window.MouseEvent('dblclick'));
 paint('second');paint('third');
 assert.match(editor.getHTML(),/<strong>second<\/strong><\/span> <span[^>]*><strong>third<\/strong>/);
 assert.equal(brush.getAttribute('aria-pressed'),'true');
 document.dispatchEvent(new window.KeyboardEvent('keydown',{key:'Escape'}));
 assert.equal(brush.getAttribute('aria-pressed'),'false');
 if(previousHitTest)document.elementFromPoint=previousHitTest;
 else delete document.elementFromPoint;
 if(previousCaret)document.caretRangeFromPoint=previousCaret;
 else delete document.caretRangeFromPoint;
 selectWord('second');document.getElementById('cut').click();
 const cut=messages.findLast(message=>message.copy)?.copy;
 assert.equal(cut?.text,'second');
 assert.match(cut?.html,/<strong>second<\/strong>/);
 assert.match(editor.getText(),/second/);
 window.finishJournalCut(cut.token);
 assert.doesNotMatch(editor.getText(),/second/);
 editor.commands.setContent('<p>Before the table</p>');
 editor.commands.setTextSelection(1);
 pickFamily('table');
 const tableToggle=document.getElementById('table-tools-toggle');
 assert.equal(tableToggle.getAttribute('aria-expanded'),'true');
 assert.equal(editorNode.querySelector('table'),null);
 assert.ok(document.getElementById('row').disabled);
 document.getElementById('table').click();
 document.querySelector('#table-size-panel [type=submit]').click();
 assert.equal(editorNode.querySelectorAll('tr').length,3);
 assert.equal(document.getElementById('row').disabled,false);
 document.getElementById('row').click();
 assert.equal(editorNode.querySelectorAll('tr').length,4);
 const positions=[];editor.state.doc.descendants((node,pos)=>{if(['tableCell','tableHeader'].includes(node.type.name))positions.push(pos);});
 assert.equal(document.getElementById('merge-cells').disabled,true);
 editor.view.dispatch(editor.state.tr.setSelection(CellSelection.create(editor.state.doc,positions[0],positions[1])));
 assert.equal(document.getElementById('merge-cells').disabled,false);
 assert.ok(document.getElementById('merge-cells').querySelector('svg'));
 assert.equal(document.getElementById('merge-cells').getAttribute('aria-label'),'Merge Cells');
 const beforeMerge=editor.getHTML();
 document.getElementById('merge-cells').click();
 assert.match(editor.getHTML(),/colspan="2"/);
 assert.equal(document.getElementById('split-cell').disabled,false);
 assert.equal(make(editor.getHTML()).getHTML(),editor.getHTML());
 document.getElementById('split-cell').click();
 assert.equal(editorNode.querySelectorAll('tr')[0].children.length,3);
 assert.equal(document.getElementById('split-cell').disabled,true);

 editor.commands.setContent('<table><tr><td>Cell</td></tr></table>');
 selectWord('Cell');
 document.getElementById('borders').click();
 assert.equal(document.querySelectorAll('#choice-menu button svg').length,8);
 document.querySelector('#choice-menu button[aria-label="Bottom Border"]').click();
 assert.match(editor.getHTML(),/data-journal-borders="bottom"/);
 pickFamily('table');
 assert.ok(!familyVisible('table'));
 assert.equal(tableToggle.getAttribute('aria-expanded'),'false');
 assert.match(editor.getHTML(),/data-journal-borders="bottom"/);
 editor.commands.setContent('<p>Before selected after.</p>');
 selectWord('selected');
 const dictate=document.getElementById('dictate');
 dictate.click();
 assert.equal(messages.at(-1).dictation,'toggle');
 window.setJournalDictationStatus('listening','Listening');
 assert.equal(dictate.getAttribute('aria-label'),'Stop dictation');
 const preview=()=>document.querySelector('.journal-dictation-preview');
 window.previewJournalDictation('A tentative phrase');
 assert.equal(preview()?.textContent,'A tentative phrase');
 window.previewJournalDictation('Greek <word>');
 assert.equal(preview()?.textContent,'Greek <word>');
 assert.equal(preview()?.childElementCount,0);
 assert.equal(window.journalSnapshot().html,'<p>Before selected after.</p>');
 dictate.click();
 assert.equal(messages.at(-1).dictation,'toggle');
 window.setJournalDictationStatus('finishing','Finishing');
 assert.equal(window.insertJournalDictation('Greek <word>'),true);
 assert.equal(editor.getText(),'Before Greek <word> after.');
 assert.match(editor.getHTML(),/&lt;word&gt;/);
 assert.equal(preview(),null);
 window.previewJournalDictation('Late result');
 assert.equal(preview(),null);
 window.setJournalDictationStatus('idle','Dictation added');
 assert.equal(window.insertJournalDictation('unwanted repeat'),false);
 document.getElementById('undo').click();
 assert.equal(editor.getText(),'Before selected after.');
 editor.commands.setContent('<p>Greek reference)</p>');
 editor.commands.setTextSelection(editor.state.doc.firstChild.nodeSize-1);
 dictate.click();
 window.previewJournalDictation('Discard me.');
 assert.equal(preview()?.textContent,' Discard me.');
 document.dispatchEvent(new window.KeyboardEvent('keydown',{key:'Escape'}));
 assert.equal(messages.at(-1).dictation,'cancel');
 assert.equal(preview(),null);
 assert.equal(editor.getText(),'Greek reference)');
 assert.equal(window.insertJournalDictation('Late cancelled result'),false);
 window.setJournalDictationStatus('idle','Dictation stopped');
 dictate.click();
 assert.equal(window.insertJournalDictation('A new sentence.'),true);
 assert.equal(editor.getText(),'Greek reference) A new sentence.');

 const lesson='<p>12 For I neither received it of man.</p><p>Our interpretation of Scripture.</p>';
 pickFamily('paragraph');
 editor.commands.setContent(lesson);
 editor.commands.setTextSelection(1);
 editor.view.focus();
 const secondParagraph=editorNode.querySelectorAll('p')[1];
 // Commit immediately after a backwards drag, before selectionchange updates
 // ProseMirror's previous caret in the verse paragraph.
 sel.setBaseAndExtent(secondParagraph.firstChild,3,secondParagraph.firstChild,0);
 assert.equal(sel.toString(),'Our');
 assert.equal(editor.state.selection.from,1);
 const dropCap=document.getElementById('drop-cap');
 dropCap.click();
 assert.equal(editor.getHTML(),'<p>12 For I neither received it of man.</p><p><span data-journal-drop-cap-text="start">Our</span> interpretation of Scripture.</p>');
 assert.equal(make(editor.getHTML()).getHTML(),editor.getHTML());

 editor.commands.setTextSelection(findMatches(editor.state.doc,'Our')[0]);
 document.getElementById('font').click();
 [...document.querySelectorAll('#choice-menu button')].find(b=>b.textContent==='Explora').click();
 assert.match(editor.getHTML(),/data-journal-drop-cap-text="start" data-journal-drop-cap-font="Explora">Our<\/span>/);
 editor.commands.setTextSelection(findMatches(editor.state.doc,'Our')[0]);
 document.getElementById('font').click();
 const almendra=[...document.querySelectorAll('#choice-menu button')].find(b=>b.textContent==='Almendra Display');
 assert.ok(almendra);
 assert.equal(almendra.style.fontFamily,'Almendra Display');
 almendra.click();
 assert.match(editor.getHTML(),/data-journal-drop-cap-text="start" data-journal-drop-cap-font="Almendra Display">Our<\/span>/);
 assert.equal(make(editor.getHTML()).getHTML(),editor.getHTML());
 editor.view.focus();
 dropCap.click();
 assert.equal(editor.getHTML(),lesson);
 selectWord('Scripture');
 dropCap.click();
 assert.match(editor.getHTML(),/interpretation of <span data-journal-drop-cap-text="inline">Scripture<\/span>\./);
 editor.commands.undo();
 assert.equal(editor.getHTML(),lesson);
 const word=editorNode.querySelectorAll('p')[1].firstChild;
 pickFamily('text');
 sel.setBaseAndExtent(word,2,word,3);
 assert.equal(sel.toString(),'r');
 document.getElementById('superscript').click();
 assert.match(editor.getHTML(),/<p>Ou<sup>r<\/sup> interpretation/);
 document.getElementById('subscript').click();
 assert.match(editor.getHTML(),/<p>Ou<sub>r<\/sub> interpretation/);

 editor.commands.setContent('<p><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Explora">Th<strong>is</strong></span> begins the note.</p>');
 const caret=findMatches(editor.state.doc,'This')[0].from+1;
 const cap=()=>editorNode.querySelector('[data-journal-drop-cap-text]');
 const size=document.getElementById('size');
 editor.commands.setTextSelection(caret);
 editor.view.focus();
 assert.equal(size.value,'40.5');
 document.getElementById('increase-size').click();
 assert.equal(cap().querySelector('span').style.fontSize,'48pt');
 assert.equal(cap().textContent,'This');
 assert.equal(cap().querySelector('strong').textContent,'is');
 assert.equal(editor.state.selection.from,caret);
 assert.equal(editor.state.selection.empty,true);
 assert.equal(size.value,'48');
 document.getElementById('size-menu').click();
 [...document.querySelectorAll('#choice-menu button')].find(b=>b.textContent==='72').click();
 assert.equal(cap().querySelector('span').style.fontSize,'72pt');
 size.focus();
 size.value='56';
 size.dispatchEvent(new window.KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
 assert.equal(cap().querySelector('span').style.fontSize,'56pt');
 assert.equal(cap().parentElement.lastChild.textContent,' begins the note.');
 assert.equal(cap().parentElement.lastChild.nodeType,Node.TEXT_NODE);
 assert.equal(make(editor.getHTML()).getHTML(),editor.getHTML());
 editor.commands.setTextSelection(findMatches(editor.state.doc,'begins')[0].from+1);
 document.getElementById('increase-size').click();
 assert.equal(cap().querySelector('span').style.fontSize,'56pt');
 editor.commands.setContent('<p><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Explora">A</span>lpha begins.</p>');
 editor.commands.setTextSelection(findMatches(editor.state.doc,'A')[0]);
 document.getElementById('font').click();
 [...document.querySelectorAll('#choice-menu button')].find(b=>b.textContent==='Arial').click();
 assert.doesNotMatch(editor.getHTML(),/data-journal-drop-cap-font/);
 assert.match(editor.getHTML(),/font-family: Arial/);
 assert.equal(make(editor.getHTML()).getHTML(),editor.getHTML());
 editor.commands.setContent('<p>Alpha begins.</p>');
 selectWord('Alpha');
 document.getElementById('font').click();
 [...document.querySelectorAll('#choice-menu button')].find(b=>b.textContent==='Almendra Display').click();
 assert.match(editor.getHTML(),/font-family: Almendra Display/);
 assert.equal(make(editor.getHTML()).getHTML(),editor.getHTML());

 editor.commands.setContent('<p><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Almendra Display">Whenever</span> possible.</p>');
 const beforeClear=editor.getHTML();
 editor.commands.setTextSelection(findMatches(editor.state.doc,'ever')[0]);
 document.getElementById('clear').click();
 assert.equal(editor.getText(),'Whenever possible.');
 assert.doesNotMatch(editor.getHTML(),/data-journal-drop-cap/);
 assert.ok(editor.commands.undo());
 assert.equal(editor.getHTML(),beforeClear);
 editor.commands.setTextSelection(findMatches(editor.state.doc,'Whenever')[0].from+3);
 document.getElementById('clear').click();
 assert.doesNotMatch(editor.getHTML(),/data-journal-drop-cap/);

 editor.commands.setContent('<p data-journal-drop-cap="2" data-journal-drop-cap-font="Explora">Legacy cap.</p>');
 editor.commands.setTextSelection(findMatches(editor.state.doc,'Legacy')[0]);
 document.getElementById('clear').click();
 assert.doesNotMatch(editor.getHTML(),/data-journal-drop-cap/);

 editor.commands.setContent('<p style="line-height:1.6"><span style="font-family:Georgia">Source paragraph.</span></p><p style="line-height:1"><span data-journal-drop-cap-text="start" data-journal-drop-cap-font="Almendra Display">Whenever</span> possible.</p>');
 const beforePaint=editor.getHTML();
 editor.commands.setTextSelection(findMatches(editor.state.doc,'Source')[0].from+2);
 const painterBrush=document.getElementById('paint-format');
 painterBrush.click();
 assert.equal(painterBrush.getAttribute('aria-pressed'),'true');
 editor.commands.setTextSelection(findMatches(editor.state.doc,'Whenever')[0]);
 painterBrush.click();
 const painted=editor.getHTML();
 assert.equal(editor.getText(),'Source paragraph.\n\nWhenever possible.');
 assert.doesNotMatch(painted,/data-journal-drop-cap/);
 assert.match(painted,/line-height: 1.6/);
 assert.ok(editor.commands.undo());
 assert.equal(editor.getHTML(),beforePaint);

 editor.commands.setContent('<p style="line-height:1.6">Style source.</p><p>Style target.</p><p>Unlinked.</p>');
 editor.commands.setTextSelection(findMatches(editor.state.doc,'source')[0].from);
 if(!familyVisible('paragraph'))pickFamily('paragraph');
 document.getElementById('saved-styles').click();
 [...document.querySelectorAll('#choice-menu button')]
   .find(button=>button.textContent==='Save current paragraph as new style…').click();
 assert.equal(document.getElementById('save-style-form').hidden,false);
 assert.equal(document.querySelector('#save-style-form select'),null,
   'style options should not open native WebKit popup menus');
 document.getElementById('style-name').value='Body';
 document.getElementById('save-style-form').dispatchEvent(new window.Event('submit',{bubbles:true,cancelable:true}));
 assert.equal(window.journalSnapshot().position.styles[0].name,'Body');
 editor.commands.setTextSelection(findMatches(editor.state.doc,'target')[0].from);
 document.getElementById('saved-styles').click();
 [...document.querySelectorAll('#choice-menu button')]
   .find(button=>button.textContent==='Body').click();
 assert.equal((editor.getHTML().match(/data-journal-style="Body"/g)||[]).length,2);
 assert.equal((editor.getHTML().match(/line-height: 1.6/g)||[]).length,2);
 editor.commands.setTextSelection(findMatches(editor.state.doc,'Unlinked')[0].from);
 document.getElementById('saved-styles').click();
 [...document.querySelectorAll('#choice-menu button')]
   .find(button=>button.textContent==='Edit saved style…').click();
 [...document.querySelectorAll('#choice-menu button')]
   .find(button=>button.textContent==='Body').click();
 assert.equal(document.getElementById('style-name').value,'Body');
 assert.equal(document.getElementById('style-line-spacing').value,'1.6');
 document.getElementById('style-name').value='Opening';
 document.getElementById('style-body-size').value='12';
 document.getElementById('style-line-spacing').value='1.25';
 document.getElementById('style-before').value='5';
 document.getElementById('style-drop-cap').checked=true;
 document.querySelector('input[name="style-drop-font"][value="Almendra Display"]').checked=true;
 document.querySelector('input[name="style-drop-scope"][value="word"]').checked=true;
 document.getElementById('style-toc').checked=true;
 document.querySelector('input[name="style-toc-level"][value="3"]').checked=true;
 document.getElementById('save-style-form').dispatchEvent(new window.Event('submit',{bubbles:true,cancelable:true}));
 assert.equal(window.journalSnapshot().position.styles[0].tocLevel,3);
 assert.equal(window.journalSnapshot().position.styles[0].name,'Opening');
 assert.equal(window.journalSnapshot().position.styles[0].marks.find(mark=>mark.type==='textStyle').attrs.fontSize,'12pt');
 assert.equal(window.journalSnapshot().position.styles[0].dropCap.scope,'word');
 assert.equal(document.querySelectorAll('#canvas h3[data-journal-style="Opening"]').length,2);
 assert.equal([...document.querySelectorAll('#canvas h3 [data-journal-drop-cap-text="start"]')]
   .map(node=>node.textContent).join(''),'StyleStyle');
 assert.equal(document.querySelectorAll('#canvas p').length,1,'editing a style must not format the unlinked selection');
 assert.match(editor.getHTML(),/margin-top: 5pt/);
 const beforeColors=editor.getHTML();
 editor.commands.setContent('<p><span style="color:#245678">Source</span> Target <mark data-color="#c9a769" style="background-color:#c9a769">Glow</mark></p>');
 pickFamily('text');
 const sourceColor=editorNode.querySelector('span[style*="color"]'),highlight=editorNode.querySelector('mark');
 const pickFrom=element=>{
   const event=new window.MouseEvent('pointerdown',{bubbles:true,cancelable:true,button:0});
   Object.defineProperty(event,'pointerId',{value:88});
   element.dispatchEvent(event);
   element.dispatchEvent(new window.MouseEvent('click',{bubbles:true,cancelable:true}));
 };
 editor.commands.setTextSelection(findMatches(editor.state.doc,'Target')[0]);
 document.getElementById('sample-text-color').click();pickFrom(sourceColor);
 const targetMarks=()=>{
   const {from,to}=findMatches(editor.state.doc,'Target')[0];let marks=[];
   editor.state.doc.nodesBetween(from,to,node=>{if(node.isText)marks=node.marks;});
   return marks;
 };
 assert.equal(targetMarks().find(mark=>mark.type.name==='textStyle')?.attrs.color,'#245678','text eyedropper did not color the target');
 editor.commands.setTextSelection(findMatches(editor.state.doc,'Target')[0]);
 document.getElementById('sample-highlight-color').click();pickFrom(highlight);
 assert.equal(targetMarks().find(mark=>mark.type.name==='highlight')?.attrs.color,'#c9a769','highlight eyedropper did not color the target');
 editor.commands.setContent(beforeColors);
 // Pasting a flattened group next to its selected source must make a separate,
 // upright object. It must not replace the source or inherit its group ID.
 editor.commands.setContent('<p><img src="'+photo+'" alt="Chart" width="160" data-journal-anchor="1 200 300" data-journal-group="g1"></p>'+ 
   '<p><img src="'+photo+'" alt="Circle" width="80" data-journal-anchor="1 230 330" data-journal-group="g1"></p>');
 const sourcePos=(()=>{let found;editor.state.doc.descendants((node,pos)=>{
   if(found===undefined && node.type.name==='journalImage')found=pos;
 });return found;})();
 editor.view.dispatch(editor.state.tr.setSelection(NodeSelection.create(editor.state.doc,sourcePos)));
 document.getElementById('paste').click();
 document.querySelector('#choice-menu button').click();
 const groupPasteId=messages.at(-1).paste;
 const groupHtml='<html><body><p><img src="'+photo+'" alt="Copied picture group" width="240" height="160" '+
   'data-journal-anchor="1 232 332" data-journal-flow="front" data-journal-group-copy="1"></p></body></html>';
 assert.equal(window.finishJournalPaste(groupPasteId,'html',groupHtml),true);
 const images=[];editor.state.doc.descendants(node=>{if(node.type.name==='journalImage')images.push(node);});
 assert.equal(images.length,3);
 assert.equal(images.filter(node=>node.attrs.group==='g1').length,2);
 const pasted=images.find(node=>node.attrs.alt==='Copied picture group');
 assert.equal(pasted.attrs.group,null);
 assert.equal(pasted.attrs.rotation,0);
 assert.equal(pasted.attrs.width,240);
 assert.equal(pasted.attrs.height,160);
 assert.equal(pasted.attrs.anchor,'1 232 332');
 assert.equal(editor.state.selection.node?.attrs.alt,'Copied picture group');
});

test('compact-mode toolbar rows get scroll hints that reveal tools past the edge',()=>{
 const row=document.getElementById('primary-tools');
 const left=row.querySelector('.scroll-left'),right=row.querySelector('.scroll-right');
 assert.ok(left && right,'both scroll hint buttons are present');
 // A plain click on a toolbar button blurs the contentEditable, which closes
 // the software keyboard; these hints must guard against that like every
 // other toolbar button does.
 assert.equal(right.dispatchEvent(new window.MouseEvent('mousedown',{cancelable:true})),false,'mousedown is prevented so the keyboard stays open');
 assert.equal(left.hidden,true);
 assert.equal(right.hidden,true);
 Object.defineProperty(row,'scrollWidth',{value:800,configurable:true});
 Object.defineProperty(row,'clientWidth',{value:300,configurable:true});
 Object.defineProperty(row,'scrollLeft',{value:0,configurable:true});
 row.dispatchEvent(new window.Event('scroll'));
 assert.equal(left.hidden,true,'at the start, only the right hint shows');
 assert.equal(right.hidden,false);
 let scrolledBy=null;
 row.scrollBy=opts=>{scrolledBy=opts;};
 right.click();
 assert.ok(scrolledBy?.left>0,'the right hint scrolls the row forward, not just displays');
 Object.defineProperty(row,'scrollLeft',{value:200,configurable:true});
 row.dispatchEvent(new window.Event('scroll'));
 assert.equal(left.hidden,false,'once scrolled away from the start, the left hint also shows');
 assert.equal(right.hidden,false,'and the row has not yet reached its end, so the right hint stays too');
});

test('a selection stays visibly highlighted after the editor blurs, so formatting it still feels safe',()=>{
 const e=make('<p>Hello sample world</p>');
 const m=findMatches(e.state.doc,'sample')[0];
 e.commands.setTextSelection({from:m.from,to:m.to});
 assert.equal(e.view.dom.querySelector('.journal-held-selection'),null,'no extra highlight while still focused');
 e.view.dom.dispatchEvent(new window.FocusEvent('blur'));
 const held=e.view.dom.querySelector('.journal-held-selection');
 assert.ok(held,'a muted highlight appears once the editor blurs, e.g. when the keyboard closes');
 assert.equal(held.textContent,'sample');
 e.chain().focus().toggleBold().run();
 assert.match(e.getHTML(),/<strong>sample<\/strong>/,'formatting commands still act on the held selection, not just display it');
 e.view.dom.dispatchEvent(new window.FocusEvent('focus'));
 assert.equal(e.view.dom.querySelector('.journal-held-selection'),null,'the muted highlight steps aside once the normal selection returns');
});

test('moving a picture preserves the paragraph line grid across changes in width',async()=>{
 const {paginate}=await import('./picture_pages.mjs');
 const host=document.createElement('div');document.body.append(host);
 const content='<p style="margin-bottom:30px">'+Array(120).fill('word').join(' ')+'</p>';
 const bounds=HTMLElement.prototype.getBoundingClientRect;
 const lines=(p,band)=>Math.ceil(p.textContent.trim().split(/\s+/).length/Math.floor(parseFloat(band.style.width)/40));
 HTMLElement.prototype.getBoundingClientRect=function(){
   if(!this.classList.contains('journal-band'))return bounds.call(this);
   const height=[...this.children].reduce((y,p)=>y+20*lines(p,this)+(parseFloat(p.style.marginBottom)||0),0);
   return {height};
 };
 try{
   // All nine words fit above the picture. Only their space-after crosses it.
   const short=document.createElement('div');
   short.innerHTML='<p style="margin-bottom:30px">'+Array(9).fill('word').join(' ')+'</p><p>Next paragraph<img src="pic" width="96" data-journal-anchor="1 210 52"></p>';
   paginate(host,short,{width:300,height:600,margin:15},new Map([['pic',1]]));
   assert.equal(host.querySelector('.journal-band p').textContent,Array(9).fill('word').join(' '));
   for(const top of [111,125,143]){
     const source=document.createElement('div');source.innerHTML=content+'<p><img src="pic" width="96" data-journal-anchor="1 210 '+top+'"></p>';
     paginate(host,source,{width:300,height:600,margin:15},new Map([['pic',1]]));
     const bands=[...host.querySelectorAll('.journal-band')];
     assert.ok(bands.length>=3);
     assert.equal(bands.map(b=>b.textContent).join(' ').trim().split(/\s+/).length,120);
     for(const [i,band] of bands.entries()){
       const p=band.firstElementChild;
       if(i===bands.length-1)assert.equal(p.style.marginBottom,'30px');
       else{
         assert.equal(p.style.marginBottom,'0px');
         assert.equal(parseFloat(bands[i+1].style.top),parseFloat(band.style.top)+20*lines(p,band));
       }
     }
   }
 }finally{HTMLElement.prototype.getBoundingClientRect=bounds;host.remove();}
});

test('numbered pages and writing share the editable heading independently of the document name',async()=>{
 await import('./editor.mjs');
 const editorNode=document.getElementById('canvas').querySelector('.tiptap');
 const editor=editorNode.editor;
 editor.commands.setContent('<h1>The vision</h1><p><strong>Existing</strong> <a href="studybible://promise/1">source</a></p>');
 const byId=id=>document.getElementById(id);
 const documentTitle='Daniel 7 & the vision';
 window.setJournalPage({title:documentTitle});
 assert.equal(editorNode.querySelector('h1').textContent,'The vision');
 assert.equal(editorNode.contains(editorNode.querySelector('h1')),true);
 const wordCount=byId('word-count').textContent;
 byId('picture-pages').click();
 await new Promise(requestAnimationFrame);
 assert.equal(document.querySelector('.journal-band h1').textContent,'The vision');
 for(const id of ['paste','text-tools-toggle','insert-tools-toggle','table-tools-toggle','find']){
   assert.equal(byId(id).closest('[hidden]'),null);
 }
 if(byId('text-tools').hidden)byId('text-tools-toggle').click();
 assert.equal(byId('text-tools').hidden,false);
 assert.equal(byId('picture-sheets').hidden,false);
 const pageText=document.querySelector('.journal-band a').firstChild;
 const selected=document.createRange();selected.selectNodeContents(pageText);
 document.getSelection().removeAllRanges();document.getSelection().addRange(selected);
 document.dispatchEvent(new window.Event('selectionchange'));
 assert.equal(byId('copy').disabled,false);
 byId('italic').click();
 assert.equal(byId('canvas').hidden,true);
 assert.equal(byId('picture-sheets').hidden,false);
 assert.match(window.journalSnapshot().html,/<em>source<\/em>/);
 assert.equal(editorNode.querySelector('h1').textContent,'The vision');
 assert.equal(byId('word-count').textContent,wordCount);
 assert.doesNotMatch(window.journalSnapshot().html,/Daniel|data-writing-pos/);
 byId('undo').click();
 byId('text-tools-toggle').click();
 window.setJournalPage({title:'Renamed'});
 await new Promise(requestAnimationFrame);
 assert.equal(document.querySelector('.journal-band h1').textContent,'The vision');
 byId('picture-pages').click();
 assert.equal(editorNode.querySelector('h1').textContent,'The vision');
 window.setJournalPage({});
 assert.equal(editorNode.querySelector('h1').textContent,'The vision');
});

test('plain text paste stays at the caret, keeps newlines literal and can undo',()=>{
 const e=make('<p>before after</p>'),before=e.getHTML();
 e.commands.setTextSelection(8);pastePlainText(e,'literal <b>text</b>\nsecond line ');
 assert.equal(e.getHTML(),'<p>before literal &lt;b&gt;text&lt;/b&gt;<br>second line after</p>');
 assert.equal(make(e.getHTML()).getHTML(),e.getHTML());
 const match=findMatches(e.state.doc,'second line')[0];assert.equal(e.state.doc.textBetween(match.from,match.to),'second line');
 assert.ok(e.commands.undo());assert.equal(e.getHTML(),before);
});

test('Heading 2 fills a live TOC when replacing an empty printed contents stub',async()=>{
 const {emptyPrintedContentsRange,prepareReferences}=await import('./document_references.mjs');
 const e=make('<p>Contents</p><p><strong>1.</strong></p><p>5.</p><p>17.</p><h2>The Storm Clouds Gather</h2><p>Preserved manuscript.</p>');
 const original=e.getHTML(),range=emptyPrintedContentsRange(e.state.doc);
 assert.ok(range);
 e.view.dispatch(e.state.tr.replaceWith(range.from,range.to,e.schema.nodes.journalContents.create()));
 const render=()=>{const root=document.createElement('div');root.innerHTML=e.getHTML();prepareReferences(root);return root;};
 assert.equal(render().querySelector('.journal-contents a span').textContent,'The Storm Clouds Gather');
 assert.equal(render().querySelectorAll('.journal-contents li').length,1);
 assert.ok(e.getText().includes('Preserved manuscript.'));
 e.commands.undo();assert.equal(e.getHTML(),original);
 assert.equal(emptyPrintedContentsRange(make('<p>Contents</p><p>1. Existing title</p><p>5. Another title</p><h2>Chapter</h2>').state.doc),null);
});

test('creating Heading 2 automatically connects an imported contents list',async()=>{
 const {prepareReferences}=await import('./document_references.mjs');
 const e=make('<p>Contents</p><p>1.</p><p>5.</p><p>First chapter</p>');
 const paragraph=e.view.dom.querySelector('p:last-child');e.commands.setTextSelection(e.view.posAtDOM(paragraph.firstChild,0));
 e.commands.setHeading({level:2});
 assert.equal(e.view.dom.querySelectorAll('[data-journal-toc]').length,1);
 assert.equal(e.view.dom.querySelector('h2').textContent,'First chapter');
 const root=document.createElement('div');root.innerHTML=e.getHTML();prepareReferences(root);
 assert.equal(root.querySelector('.journal-contents a span').textContent,'First chapter');
 e.commands.insertContentAt(e.state.doc.content.size,{type:'heading',attrs:{level:3},content:[{type:'text',text:'Second entry'}]});
 root.innerHTML=e.getHTML();prepareReferences(root);
 assert.deepEqual([...root.querySelectorAll('.journal-contents a span:first-child')].map(n=>n.textContent),['First chapter','Second entry']);
 const saved=e.getHTML();await new Promise(r=>setTimeout(r,0));assert.equal(e.getHTML(),saved);
});
