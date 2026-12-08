import {test} from 'node:test';
import {execFileSync} from 'node:child_process';
import {mkdtemp, rm, writeFile} from 'node:fs/promises';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {fileURLToPath} from 'node:url';
import {build} from 'esbuild';

async function checkLayouts() {
  const editor = document.querySelector('.tiptap').editor;
  const pages = document.getElementById('picture-sheets');
  const toggle = document.getElementById('picture-pages');
  const canvas = document.createElement('canvas');
  canvas.width = 4;
  canvas.height = 3;
  const picture = canvas.toDataURL();
  const text = Array.from({length: 330}, (_, i) => 'reading' + (i + 1)).join(' ');
  const paragraphText = 'A printed passage can run over several lines without losing its place.';
  const rows = Array.from({length: 18}, (_, i) => '<tr>' +
    (i % 2 === 0 ? '<td rowspan="2"><p>Pair ' + i + '</p></td>' : '') +
    '<td><p>Entry ' + i + '</p></td></tr>').join('');
  const items = Array.from({length: 22}, (_, i) => '<li><p>Item ' + i + '</p></li>').join('');
  const structure = '<h2>Notes</h2><p>First line<br>Second line</p><ol start="7">' + items +
    '</ol><table><tbody>' + rows + '</tbody></table>';
  const scenarios = [
    {name:'Letter, text only', width:612, height:792, margin:72, font:'Georgia', size:14, spacing:1.5, align:'left', pins:[]},
    {name:'A4, opening drop cap', width:595.3, height:841.9, margin:48, font:'Georgia', size:14, spacing:1.6, align:'left', cap:true, pins:[[1,375,200]]},
    {name:'Letter, left picture', width:612, height:792, margin:48, font:'Georgia', size:14, spacing:1.5, align:'left', pins:[[1,64,187]]},
    {name:'A4, wide margins', width:595.3, height:841.9, margin:108, font:'Arial', size:15, spacing:1.8, align:'right', pins:[[1,465,332]]},
    {name:'Letter landscape, two pictures', width:792, height:612, margin:36, font:'Courier New', size:12, spacing:1.6, align:'center', pins:[[1,70,160],[1,610,211]]},
    {name:'Legal, picture on page two', width:612, height:1008, margin:72, font:'Times New Roman', size:16, spacing:2, align:'justify', pins:[[2,316,155]]},
  ];
  const require = (condition, message) => { if (!condition) throw Error(message); };

  function rectangles(paragraph) {
    const result = [];
    const textNodes = document.createTreeWalker(paragraph, NodeFilter.SHOW_TEXT);
    for (let node = textNodes.nextNode(); node; node = textNodes.nextNode()) {
      if (node.parentElement.closest('[data-journal-drop-cap-text]')) continue;
      for (const word of node.data.matchAll(/\S+/gu)) {
        const range = new Range();
        range.setStart(node, word.index);
        range.setEnd(node, word.index + word[0].length);
        result.push(range.getBoundingClientRect());
      }
    }
    return result;
  }

  for (const scenario of scenarios) {
    const {name, font, size, spacing, align, pins} = scenario;
    const check = (condition, reason) => require(condition, name + ' — ' + reason);
    const opening = scenario.cap ? '<span data-journal-drop-cap-text="start">R</span>' : '';
    const body = '<p style="text-align:' + align + ';line-height:' + spacing + ';margin-bottom:21pt">' +
      opening + '<span style="font-family:' + font + ';font-size:' + size + 'pt">' + text + '</span></p>';
    const images = pins.map(pin => '<img src="' + picture + '" width="178" data-journal-anchor="' + pin.join(' ') + '">').join('');
    const html = body + '<p>' + paragraphText + images + '</p>' + structure;
    window.setJournalPage({...scenario, title:name});
    editor.commands.setContent(html);
    await Promise.all([...editor.view.dom.querySelectorAll('img[src]')].map(img => img.decode()));
    const saved = editor.getHTML();
    const original = new DOMParser().parseFromString(saved, 'text/html');
    // Ask the browser for the natural line advance for this styled paragraph.
    const reference = document.createElement('section');
    reference.className = 'journal-sheet';
    reference.style.cssText = 'position:fixed;left:-2000px;top:0;width:600px';
    const sample = original.querySelector('p').cloneNode(true);
    reference.append(sample);
    document.body.append(reference);
    const ys = [...new Set(rectangles(sample).map(r => r.top))];
    reference.remove();
    check(ys.length >= 2, 'control paragraph has too few lines');
    const normalAdvance = ys[1] - ys[0];

    toggle.click();
    // The editor renders after images and fonts are ready.
    if (!pages.querySelector('.journal-sheet')) {
      await new Promise(resolve => {
        const observer = new MutationObserver(() => {
          if (pages.querySelector('.journal-sheet')) { observer.disconnect(); resolve(); }
        });
        observer.observe(pages, {childList:true});
      });
    }
    const sheets = [...pages.querySelectorAll('.journal-sheet')];
    check(sheets.length > 1, 'fixture must cross a page break');
    let measuredLines = 0;
    let wrappedWords = 0;
    for (const sheet of sheets) {
      const scale = sheet.getBoundingClientRect().width / parseFloat(sheet.style.width);
      const images = [...sheet.querySelectorAll(':scope > img')].map(img => img.getBoundingClientRect());
      const fragments = sheet.querySelectorAll('p[data-writing-pos="0"]');
      const rects = [...fragments].flatMap(rectangles);
      const tops = [...new Set(rects.map(r => r.top))].sort((a,b) => a-b);
      for (let index = 1; index < tops.length; index++) {
        const advance = (tops[index] - tops[index-1]) / scale;
        check(Math.abs(advance - normalAdvance) < .5, 'line spacing ' + advance + ', expected ' + normalAdvance);
        measuredLines++;
      }
      for (const obstacle of images) {
        for (const rect of rects) {
          if (rect.bottom <= obstacle.top || rect.top >= obstacle.bottom) continue;
          check(rect.right <= obstacle.left + .5 || rect.left >= obstacle.right - .5, 'text overlaps a picture');
          wrappedWords++;
        }
      }
    }
    check(measuredLines > 6, 'fixture did not exercise enough lines');
    check(!pins.length || wrappedWords > 0, 'fixture did not exercise picture wrapping');
    check(pages.querySelectorAll('.journal-sheet > img').length === pins.length, 'picture missing or duplicated');
    check(pages.querySelectorAll('[data-journal-drop-cap-text="start"]').length === Number(Boolean(scenario.cap)), 'drop cap missing or repeated');
    const fragments = [...pages.querySelectorAll('[data-writing-pos="0"]')];
    check(fragments.length > 1, 'long paragraph did not split');
    check(fragments.slice(0,-1).every(p => parseFloat(getComputedStyle(p).marginBottom) === 0), 'space-after inside a paragraph');
    check(Math.abs(parseFloat(getComputedStyle(fragments.at(-1)).marginBottom) - 28) < .1, 'paragraph space-after lost');
    check(fragments.every(p => getComputedStyle(p).textAlign === align), 'paragraph alignment changed');
    const previewText = [...pages.querySelectorAll('.journal-band')].map(b => b.textContent).join('');
    check(previewText === original.body.textContent, 'text lost, repeated or reordered');
    check(pages.querySelectorAll('.journal-band br:not([data-page-placeholder])').length === 1, 'manual line break lost or duplicated');
    check(pages.querySelectorAll('.journal-band li').length === 22, 'list items lost or duplicated');
    let expectedNumber = 7;
    for (const list of pages.querySelectorAll('.journal-band ol')) {
      check(list.start === expectedNumber, 'numbered list restarted at a break');
      expectedNumber += list.children.length;
    }
    for (const table of pages.querySelectorAll('.journal-band table')) {
      check(table.rows.length % 2 === 0 && table.rows[0].cells[0].rowSpan === 2, 'split through a merged row pair');
    }
    if (pins.length) {
      const printed = new DOMParser().parseFromString(window.journalPrintablePages(
        '<html><body>' + saved + '</body></html>'), 'text/html');
      const bands = root => [...root.querySelectorAll('.journal-band')].map(b => [b.style.top,b.style.left,b.style.width,b.textContent]);
      check(JSON.stringify(bands(printed)) === JSON.stringify(bands(pages)), 'print page breaks differ from preview');
    }
    check(editor.getHTML() === saved, 'pagination altered the saved body');
    toggle.click();
  }
}

async function checkFormatPainter(){
  const writing=document.querySelector('.tiptap'),editor=writing.editor;
  const pages=document.getElementById('picture-sheets'),brush=document.getElementById('paint-format');
  const fixture='<p><strong>Sample</strong> first second third</p><p>Another paragraph stays the same.</p>';
  const check=(condition,message)=>{if(!condition)throw Error('Format Painter — '+message);};
  const tick=()=>new Promise(resolve=>setTimeout(resolve,16));
  function point(text,offset){
    const range=document.createRange();range.setStart(text,offset);range.collapse(true);
    const rect=range.getBoundingClientRect();
    return [rect.left,(rect.top+rect.bottom)/2];
  }
  function pointer(target,type,[x,y]){
    const event=new PointerEvent(type,{bubbles:true,cancelable:true,button:0,
      pointerType:'mouse',pointerId:34,isPrimary:true,clientX:x,clientY:y});
    target.dispatchEvent(event);
    return event;
  }
  for(const surface of [writing,pages]){
    const onPage=surface===pages,view=onPage?'Pages':'Continuous';
    editor.commands.setContent(fixture);
    if(onPage)document.getElementById('pages-view').click();
    for(let i=0;i<45 && !surface.querySelector('p strong');i++)await tick();
    const paragraph=surface.querySelector('p'),sample=paragraph.querySelector('strong').firstChild,plain=sample.parentNode.nextSibling;
    editor.commands.setTextSelection({from:1,to:7});
    window.getSelection().setBaseAndExtent(sample,0,sample,6);
    brush.click();
    check(brush.getAttribute('aria-pressed')==='true',view+' did not arm the brush');
    const start=point(plain,1),end=point(plain,6),outside=[start[0],0];
    const down=pointer(paragraph,'pointerdown',start);
    check(down.defaultPrevented,view+' used native drag selection for the brush');
    editor.commands.selectAll();
    pointer(window,'pointerup',outside);
    check(editor.getHTML()===fixture,view+' painted on an outside release');
    pointer(paragraph,'pointerdown',start);
    pointer(paragraph,'pointermove',end);
    check(editor.state.selection.to-editor.state.selection.from===5,view+' did not preview only the brushed word');
    check(editor.getHTML()===fixture,view+' changed formatting before release');
    editor.commands.selectAll();
    pointer(window,'pointerup',end);
    check(editor.getHTML()===fixture.replace(' first',' <strong>first</strong>'),view+' painted beyond the brushed word: '+editor.getHTML());
    check(editor.commands.undo() && editor.getHTML()===fixture,view+' paint was not one undo step');
    for(let i=0;i<45 && surface.querySelector('p').querySelectorAll('strong').length!==1;i++)await tick();
    const copyFrom=surface.querySelector('p strong').firstChild;
    const pasteTo=copyFrom.parentNode.nextSibling;
    editor.commands.setTextSelection({from:1,to:7});
    window.getSelection().setBaseAndExtent(copyFrom,0,copyFrom,6);
    brush.click();
    editor.commands.setTextSelection({from:14,to:20});
    window.getSelection().setBaseAndExtent(pasteTo,7,pasteTo,13);
    check(editor.getHTML()===fixture,view+' changed selected formatting before the second tap');
    brush.click();
    check(editor.getHTML()==='<p><strong>Sample first second third</strong></p><p>Another paragraph stays the same.</p>',
      view+' did not paste the full paragraph formatting using the brush twice: '+editor.getHTML());

    editor.commands.setContent('<h1>Sample heading</h1><p>Paint this word.</p>');
    for(let i=0;i<45&&!surface.querySelector('h1');i++)await tick();
    const heading=surface.querySelector('h1'),headingText=heading.firstChild;
    const target=surface.querySelector('p'),targetText=target.firstChild;
    editor.commands.setTextSelection({from:1,to:7});
    window.getSelection().setBaseAndExtent(headingText,0,headingText,6);
    brush.click();
    pointer(target,'pointerdown',point(targetText,6));
    pointer(window,'pointerup',point(targetText,10));
    const painted=writing.querySelector('p span strong');
    check(painted?.textContent==='this',view+' did not copy the heading’s inherited bold weight');
    const size=parseFloat(getComputedStyle(heading).fontSize)*.75;
    check(Math.abs(parseFloat(painted.parentElement.style.fontSize)-size)<.02,view+' did not copy the heading’s type size');

    editor.commands.setContent('<p style="text-align:center;line-height:2;margin-top:12pt;margin-bottom:6pt"><em><u><span style="color:#872000;font-family:Courier New;font-size:22pt">Format</span></u></em></p><p>Entire target paragraph.</p><p>Leave this one alone.</p>');
    for(let i=0;i<45 && !surface.querySelector('p em');i++)await tick();
    const paragraphs=surface.querySelectorAll('p'),sourceText=paragraphs[0].querySelector('u').textContent;
    window.getSelection().setBaseAndExtent(paragraphs[0],0,paragraphs[0],paragraphs[0].childNodes.length);
    editor.commands.setTextSelection({from:1,to:1+sourceText.length});
    brush.click();
    const wholeTarget=paragraphs[1].firstChild;
    pointer(paragraphs[1],'pointerdown',point(wholeTarget,0));
    pointer(window,'pointerup',point(wholeTarget,wholeTarget.length));
    const result=writing.querySelectorAll('p')[1];
    const textStyle=result.querySelector('span').style;
    check(result.style.textAlign==='center' && result.style.lineHeight==='2' && result.style.marginTop==='12pt' && result.style.marginBottom==='6pt',view+' did not copy full paragraph layout');
    check(result.querySelector('em u') && textStyle.color && textStyle.fontFamily.includes('Courier New') && textStyle.fontSize==='22pt',view+' missed source character styles');
    check(writing.querySelectorAll('p')[2].outerHTML==='<p>Leave this one alone.</p>',view+' changed the neighboring paragraph');

    editor.commands.setContent('<p style="text-align:right">1 John 3:2</p>'+
      '<p><strong>Keep this bold.</strong> Paint the middle words.</p><p>Apply with a click.</p>');
    for(let i=0;i<45 && !surface.querySelector('p strong');i++)await tick();
    function copyCitation(moveSelection=false){
      const citation=surface.querySelector('p').firstChild;
      if(onPage)surface.focus({preventScroll:true});else editor.view.focus();
      const selected=window.getSelection();
      selected.setBaseAndExtent(citation,citation.length,citation,0);
      if(moveSelection){
        const rect=brush.getBoundingClientRect(),press=[rect.left+5,rect.top+5];
        pointer(brush,'pointerdown',press);
        selected.removeAllRanges();
        editor.commands.setTextSelection(16);
        pointer(brush,'pointerup',press);
        brush.dispatchEvent(new MouseEvent('click',{bubbles:true,detail:1}));
      }else brush.click();
      check(document.getElementById('notice').textContent.startsWith('Paragraph formatting copied'),
        view+' did not capture the citation as a full paragraph');
    }
    copyCitation(true);
    const middle=surface.querySelectorAll('p')[1],middleText=middle.lastChild;
    pointer(middle,'pointerdown',point(middleText,1));
    pointer(window,'pointerup',point(middleText,6));
    const paintedParagraphs=writing.querySelectorAll('p');
    check(paintedParagraphs[1].style.textAlign==='right',view+' a partial target stroke lost paragraph alignment');
    check(paintedParagraphs[1].querySelector('strong')?.textContent==='Keep this bold.',
      view+' a partial stroke changed character formatting outside the selected text');
    check(!paintedParagraphs[2].style.textAlign,view+' a partial stroke aligned another paragraph');

    for(let i=0;i<45 && surface.querySelectorAll('p')[1].style.textAlign!=='right';i++)await tick();
    copyCitation();
    const clickTarget=surface.querySelectorAll('p')[2],clickPoint=point(clickTarget.firstChild,4);
    pointer(clickTarget,'pointerdown',clickPoint);
    pointer(window,'pointerup',clickPoint);
    check(writing.querySelectorAll('p')[2].style.textAlign==='right',
      view+' clicking a paragraph did not apply the copied alignment');
  }
}

async function checkMixedSizeWrappedLine(){
  const editor=document.querySelector('.tiptap').editor;
  const pages=document.getElementById('picture-sheets');
  const check=(condition,message)=>{if(!condition)throw Error('Mixed-size wrapped line — '+message);};
  const table='<table data-journal-anchor="1 480 64" data-journal-flow="text-left"><tbody>'+
    '<tr><td colwidth="136"><p>Table</p></td><td colwidth="136"><p>Here</p></td></tr>'.repeat(4)+'</tbody></table>';
  const paragraph='<p>2 Beloved, now <span style="font-size:36pt"><strong>ar</strong></span>e we the sons of God, and it doth not yet appear what we shall be.</p>';
  window.setJournalPage({width:612,height:792,margin:48});
  editor.commands.setContent(table+paragraph+'<p style="text-align:right">1 John 3:2</p>');
  document.getElementById('pages-view').click();
  for(let i=0;i<60 && !pages.querySelector('.journal-placed-table');i++)await new Promise(r=>setTimeout(r,15));
  const paragraphStart=pages.querySelector('.journal-band p');
  const strong=paragraphStart?.querySelector('strong');
  check(strong?.textContent==='ar' && paragraphStart.textContent.startsWith('2 Beloved, now are'),
    'the table split the text before the larger letters: '+paragraphStart?.textContent);
  const range=document.createRange();
  const text=paragraphStart.firstChild;
  range.setStart(text,text.length-4);range.setEnd(text,text.length-1);
  const before=range.getBoundingClientRect(),large=strong.getBoundingClientRect();
  check(large.left>=before.right-.5 && large.top<before.bottom && large.bottom>before.top,
    'the larger letters should be on the same line as the preceding words');
  const printed=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+editor.getHTML()+'</body>'),'text/html');
  check(printed.querySelector('.journal-band p')?.textContent.startsWith('2 Beloved, now are'),'print split the same line');
  check(!editor.getHTML().includes('<br>'),'the stored paragraph acquired a line break');
  const citation=[...pages.querySelectorAll('.journal-band p')].find(p=>p.textContent==='1 John 3:2');
  const anchored=pages.querySelector('.journal-placed-table');
  const pointer=(target,type,px,py)=>target.dispatchEvent(new PointerEvent(type,{
    pointerId:21,pointerType:'mouse',isPrimary:true,button:0,bubbles:true,cancelable:true,clientX:px,clientY:py,
  }));
  const frame=document.getElementById('table-frame'),toggle=document.getElementById('table-tools-toggle');
  const tick=()=>new Promise(r=>setTimeout(r,32));
  pointer(anchored,'pointerover',anchored.getBoundingClientRect().left+2,anchored.getBoundingClientRect().top+2);
  await tick();
  check(frame.hidden,'hover showed table controls with the Table tools closed');
  toggle.click();
  await tick();
  const rect=anchored.getBoundingClientRect();
  const point=range.cloneRange();point.selectNodeContents(citation);
  const citationBounds=point.getBoundingClientRect(),x=citationBounds.right-1.5,y=(citationBounds.top+citationBounds.bottom)/2;
  check(y>=rect.top && y<=rect.bottom,'citation is not beside the table');
  pointer(anchored,'pointerover',rect.left+2,y);
  for(let i=0;i<45 && frame.hidden;i++)await tick();
  check(!frame.hidden,'table handles did not open');
  const hit=document.elementFromPoint(x,y);
  check(citation.contains(hit),'the last digit hits '+hit?.tagName+' '+hit?.className+' '+hit?.getAttribute('aria-label'));
  pointer(citation,'pointerdown',citationBounds.left+.8,y);
  check(frame.hidden,'table handles remain over the page during a text drag');
  const native=window.getSelection();
  native.setBaseAndExtent(citation.firstChild,0,anchored.rows[1].cells[0].querySelector('p').firstChild,2);
  const diagonalY=citation.getBoundingClientRect().top-3;
  pointer(window,'pointermove',rect.left+2,diagonalY);
  check(native.toString()==='1 John 3:2','a diagonal drag into the near table edge changed the citation selection to '+native.toString());
  pointer(window,'pointerup',rect.left+2,diagonalY);
  await tick();
  check(editor.state.doc.textBetween(editor.state.selection.from,editor.state.selection.to)==='1 John 3:2',
    'the citation selection spilled into the table or following text');
}

async function checkBinderGutter(){
  const editor=document.querySelector('.tiptap').editor,area=document.getElementById('picture-sheets');
  const check=(condition,message)=>{if(!condition)throw Error('Binder gutter — '+message);};
  const canvas=document.createElement('canvas');canvas.width=4;canvas.height=3;
  const picture=canvas.toDataURL();
  const images=[[1,0,850],[2,810,850],[3,0,850]].map(pin=>
    '<p><img src="'+picture+'" width="120" data-journal-anchor="'+pin.join(' ')+'"></p>').join('');
  const body='<p>A margin for the binder.</p>'.repeat(110)+images;
  const setup={width:612,height:792,margin:48,edges:{left:36,right:54,top:48,bottom:48}};
  document.getElementById('write-view').click();
  editor.commands.setContent(body);
  await Promise.all([...editor.view.dom.querySelectorAll('img[src]')].map(img=>img.decode()));
  window.setJournalPage({...setup,gutter:36});
  for(let i=0;i<60 && !area.querySelector('[data-page="3"]');i++)await new Promise(resolve=>setTimeout(resolve,15));
  const exported=()=>new DOMParser().parseFromString(window.journalPrintablePages('<body>'+editor.getHTML()+'</body>'),'text/html');
  const describe=(root,number)=>{
    const sheet=root.querySelector('.journal-sheet[data-page="'+number+'"]');
    const band=sheet?.querySelector('.journal-band'),image=sheet?.querySelector(':scope > img');
    return {left:parseFloat(band?.style.left),width:parseFloat(band?.style.width),image:parseFloat(image?.style.left)};
  };
  // The document is unchanged while checking its three pages. Reuse the
  // same print layout instead of paginating identical content three times.
  const printed=exported();
  for(const [number,left,image] of [[1,96,96],[2,48,576],[3,96,96]]){
    for(const root of [area,printed]){
      const sheet=describe(root,number);
      check(sheet.left===left && sheet.width===648 && sheet.image===image,
        'unexpected page '+number+' geometry: '+JSON.stringify(sheet));
    }
  }
  window.setJournalPage(setup);
  const even=describe(exported(),2);
  check(even.left===48 && even.width===696 && even.image===696,'removing gutter did not restore base margins');
}

async function checkPageEditing(){
  const id=name=>document.getElementById(name),root=id('picture-sheets');
  const editor=document.querySelector('.tiptap').editor;
  const check=(value,why)=>{if(!value)throw Error('Page editing: '+why);};
  const wait=async test=>{
    for(let i=0;i<100 && !test();i++)await new Promise(r=>setTimeout(r,12));
    check(test(),'page content did not update');
  };
  const select=(node,from,to=from)=>{
    root.focus({preventScroll:true});
    document.getSelection().setBaseAndExtent(node,from,node,to);
  };
  const input=(type,data)=>root.dispatchEvent(new InputEvent('beforeinput',{
    inputType:type,data,bubbles:true,cancelable:true,
  }));
  const key=(value,options={})=>root.dispatchEvent(new KeyboardEvent('keydown',{
    key:value,metaKey:false,bubbles:true,cancelable:true,...options,
  }));
  const first=()=>root.querySelector('.journal-band p');
  editor.chain()
    .setContent('<p>Before after</p><table><tr><td><p>Cell</p></td><td><p>Next</p></td></tr></table>')
    .command(({tr})=>{tr.setMeta('addToHistory',false);return true;}).run();
  id('pages-view').click();
  await wait(()=>first()?.textContent==='Before after');
  select(first().firstChild,7);
  check(!input('insertText','bright'),'browser could mutate the generated sheet');
  input('insertText','! ');
  await wait(()=>first()?.textContent==='Before bright! after');
  check(document.activeElement===root && document.getSelection().anchorOffset===15,'caret lost after typing');
  key('Backspace');
  await wait(()=>first()?.textContent==='Before bright!after');
  key('z',{metaKey:true});
  await wait(()=>first()?.textContent==='Before after');
  select(first().firstChild,0,6);
  id('text-tools-toggle').click();id('bold').click();
  await wait(()=>first()?.querySelector('strong')?.textContent==='Before');
  check(!root.hidden && document.getSelection().toString()==='Before','formatting lost view or selection');

  const oldBridge=window.Journal,requests=[];
  window.Journal={postMessage:message=>{const value=JSON.parse(message);if(value.paste)requests.push(value.paste);}};
  try{
    select(first().lastChild,1);
    id('paste').click();id('choice-menu').querySelector('button').click();
    window.finishJournalPaste(requests[0],'text','still ');
    await wait(()=>first()?.textContent==='Before still after');
    check(!root.hidden,'paste returned to continuous view');
  }finally{window.Journal=oldBridge;}
  const cell=root.querySelector('td p');
  select(cell.firstChild,4);
  id('table-tools-toggle').click();id('row').click();
  await wait(()=>root.querySelectorAll('tr').length===2);
  select(first().lastChild,first().lastChild.length);
  key('Enter');
  await wait(()=>root.querySelectorAll('.journal-band > p').length===2);
  const latest=root.querySelectorAll('.journal-band > p')[1];
  select(latest,0);
  root.dispatchEvent(new CompositionEvent('compositionstart',{bubbles:true}));
  root.dispatchEvent(new CompositionEvent('compositionend',{data:'文',bubbles:true}));
  await wait(()=>root.querySelectorAll('.journal-band > p')[1]?.textContent==='文');
  check(!root.hidden && editor.getText().includes('文'),'composition did not save to the document');

  const text=Array.from({length:360},(_,i)=>'word'+i).join(' ');
  window.setJournalPage({width:340,height:300,margin:24});
  editor.commands.setContent('<p><em>'+text+'</em></p>');
  await wait(()=>root.querySelector('.continued em'));
  const second=root.querySelector('.continued em').firstChild;
  const offset=text.indexOf(second.textContent);
  select(second,2);
  input('insertText','X');
  await wait(()=>root.textContent.includes(second.textContent.slice(0,2)+'X'));
  check(editor.getText()===text.slice(0,offset+2)+'X'+text.slice(offset+2),'typed at wrong position in a continued paragraph');
  editor.commands.setContent('<p></p>');
  await wait(()=>first()?.querySelector('[data-page-placeholder]'));
  select(first(),0);
  input('insertText','A new page');
  await wait(()=>first()?.textContent==='A new page');
  check(!editor.getHTML().includes('data-page-placeholder'),'editing placeholder leaked into saved text');
  id('view-options').click();id('menu-continuous').click();
  check(root.hidden && window.journalSnapshot().position.view.pages===false,'Continuous view was not saved');
  id('view-options').click();id('menu-pages').click();
  check(!root.hidden && window.journalSnapshot().position.view.pages===true,'Page view was not saved');

}

async function checkPictureDragReflow(){
  const editor=document.querySelector('.tiptap').editor;
  const id=name=>document.getElementById(name),root=id('picture-sheets');
  const check=(ok,reason)=>{if(!ok)throw Error('Picture drag reflow: '+reason);};
  const image=()=>root.querySelector('img[data-journal-anchor]');
  const waitForTop=async y=>{
    const top=()=>Number(image()?.dataset.journalAnchor.split(' ')[2]);
    for(let i=0;i<100 && !(Math.abs(top()-y)<.01);i++){
      await new Promise(r=>setTimeout(r,12));
    }
    check(Math.abs(top()-y)<.01,'picture did not land at '+y);
  };
  const bitmap=document.createElement('canvas');bitmap.width=286;bitmap.height=360;
  window.setJournalPage({width:612,height:792,margin:48});
  editor.commands.setContent('<p><br></p><p><img width="286" src="'+bitmap.toDataURL()+'" '+
    'data-journal-anchor="1 455 195" data-journal-flow="square"></p>'+'<p></p>'.repeat(4)+
    '<p style="text-align:center"><span style="font-size:36pt"><strong>Timeline</strong></span></p><p></p>'+
    '<p>A long passage follows the title. The lines should stay in reading order and wrap around the chart '+
    'as it moves down the page.</p><p style="text-align:right">Citation</p>');
  await editor.view.dom.querySelector('img[src]').decode();
  await waitForTop(195);
  root.setPointerCapture=()=>{};
  const pointer=(target,type,x,y)=>target.dispatchEvent(new PointerEvent(type,{
    pointerId:12,isPrimary:true,button:0,pointerType:'mouse',bubbles:true,cancelable:true,clientX:x,clientY:y,
  }));
  const textRect=element=>{
    const range=new Range();range.selectNodeContents(element);return range.getBoundingClientRect();
  };
  const inspect=(aroundPicture)=>{
    const page=image().closest('.journal-sheet'),paper=page.getBoundingClientRect();
    const scale=paper.width/816;
    const heading=textRect(page.querySelector('strong'));
    const body=[...page.querySelectorAll('.journal-band > p')]
      .filter(p=>p.textContent && !p.querySelector('strong')).map(textRect);
    for(const [i,text] of [heading,...body].entries()){
      const picture=image().getBoundingClientRect();
      check(text.bottom<=picture.top+.5 || text.top>=picture.bottom-.5 ||
        text.right<=picture.left+.5 || text.left>=picture.right-.5,'text overlaps the chart at '+i);
      if(i<body.length)check(text.bottom<=body[i].top+.5,'heading and paragraphs moved out of reading order');
    }
    const center=aroundPicture?(64+445)/2:408;
    check(Math.abs((heading.left+heading.width/2-paper.left)/scale-center)<1,'heading did not center in the available space');
    check(root.querySelectorAll('.journal-sheet').length===1,'drag changed the page count');
  };
  inspect(true);
  for(const [from,to] of [[195,253],[253,440],[440,195]]){
    const picture=image(),rect=picture.getBoundingClientRect(),scale=rect.width/286;
    const x=rect.left+14,y=rect.top+8,drop=y+(to-from)*scale;
    pointer(picture,'pointerdown',x,y);
    pointer(window,'pointermove',x,drop);
    const ghost=root.querySelector('.picture-move-ghost');
    check(ghost && Math.abs(parseFloat(ghost.style.top)-to)<.01,'drag preview jumped');
    pointer(window,'pointerup',x,drop);
    await waitForTop(to);
    inspect(to<440);
  }
}

async function checkPageTextSelection(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets');
  const editor=document.querySelector('.tiptap').editor;
  const delay=ms=>new Promise(resolve=>setTimeout(resolve,ms));
  const check=(ok,message)=>{if(!ok)throw Error('Page text selection: '+message);};
  window.setJournalPage({width:420,height:400,margin:36});
  editor.commands.setContent(Array.from({length:30},(_,index)=>
    '<p>Alpha bravo charlie delta. Line '+(index+1)+'.</p>').join(''));
  if(pages.hidden)id('pages-view').click();
  const target=()=>[...pages.querySelectorAll('.journal-band p')].find(block=>block.textContent.endsWith('Line 7.'));
  for(let i=0;i<60 && !target();i++)await delay(12);
  const block=target();
  check(block,'test text did not paginate');
  pages.style.maxHeight='220px';
  pages.scrollTop+=block.getBoundingClientRect().bottom-pages.getBoundingClientRect().bottom+6;
  const point=offset=>{
    const range=document.createRange();
    range.setStart(block.firstChild,offset);
    range.collapse(true);
    const rect=range.getBoundingClientRect();
    return [rect.left+.25,(rect.top+rect.bottom)/2];
  };
  const pointerId=321;
  const pointer=(where,type,[clientX,clientY])=>where.dispatchEvent(new PointerEvent(type,{
    pointerId,pointerType:'mouse',isPrimary:true,button:0,clientX,clientY,bubbles:true,cancelable:true,
  }));
  const press=(at,detail=1)=>{
    pointer(block,'pointerdown',at);
    return block.dispatchEvent(new MouseEvent('mousedown',{
      button:0,clientX:at[0],clientY:at[1],detail,bubbles:true,cancelable:true,
    }));
  };
  const start=point(0),end=point(11),bottom=pages.getBoundingClientRect().bottom,originalTop=pages.scrollTop;
  check(!press(start),'the native drag was not replaced on a plain text press');
  pointer(window,'pointermove',[point(5)[0],block.getBoundingClientRect().bottom+2]);
  check(document.getSelection().toString()==='Alpha','a small wobble selected the next line');
  pointer(window,'pointermove',[end[0],bottom+4]);
  await delay(250);
  pointer(window,'pointerup',[end[0],bottom+4]);
  check(pages.scrollTop===originalTop,'a slight drift below the viewport scrolled the page');
  check(document.getSelection().toString()==='Alpha bravo','a slight drift selected text outside the intended line');

  check(!press(start),'a repeat press did not begin text selection');
  const heldAt=performance.now();
  pointer(window,'pointermove',[end[0],bottom+50]);
  await delay(90);
  check(performance.now()-heldAt>=180 || pages.scrollTop===originalTop,
    'autoscroll began before the deliberate edge hold');
  for(let i=0;i<35 && pages.scrollTop===originalTop;i++)await delay(40);
  const moved=pages.scrollTop-originalTop;
  pointer(window,'pointerup',[end[0],bottom+50]);
  check(moved>0 && moved<=Math.max(0,performance.now()-heldAt-180)*.15+2,
    'a deliberate edge hold did not scroll slowly');
  const releasedTop=pages.scrollTop;
  await delay(80);
  check(pages.scrollTop===releasedTop,'scrolling continued after release');

  pages.scrollTop=originalTop;
  check(press(point(3),2),'native double-click word selection was intercepted');
  pages.style.removeProperty('max-height');
}

async function checkTableGestures(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets');
  const editor=document.querySelector('.tiptap').editor,root=editor.view.dom;
  const move=id('move-table'),resize=id('resize-table'),guide=id('table-drop-guide');
  const check=(ok,message)=>{if(!ok)throw Error('Table gestures: '+message);};
  id('table-tools-toggle').click();
  const wait=async(test,message)=>{
    for(let i=0;i<100 && !test();i++)await new Promise(r=>setTimeout(r,12));
    check(test(),message);
  };
  const pointer=(target,type,x,y)=>target.dispatchEvent(new PointerEvent(type,{
    pointerId:13,isPrimary:true,button:0,pointerType:'mouse',bubbles:true,cancelable:true,clientX:x,clientY:y,
  }));
  const drag=(handle,dx,dy,cancel=false)=>{
    const r=handle.getBoundingClientRect(),x=r.left+r.width/2,y=r.top+r.height/2;
    handle.setPointerCapture=()=>{};
    pointer(handle,'pointerdown',x,y);pointer(window,'pointermove',x+dx,y+dy);
    check(!guide.hidden,'missing drop preview for '+handle.id);
    const preview=guide.getBoundingClientRect();
    pointer(window,cancel?'pointercancel':'pointerup',x+dx,y+dy);
    check(guide.hidden,'drop preview stayed visible');
    return preview;
  };
  const choose=async table=>{
    pointer(table,'pointerover',table.getBoundingClientRect().x+5,table.getBoundingClientRect().y+5);
    await wait(()=>!id('table-frame').hidden,'handles did not appear');
    await new Promise(resolve=>setTimeout(resolve,20));
  };
  const pageTable=()=>pages.querySelector('table');
  const modelOrder=()=>editor.getHTML().replace(/<p><\/p>$/,'');
  const bitmap=document.createElement('canvas');bitmap.width=16;bitmap.height=12;
  const table='<table><tr><th colspan="2"><p><strong>Heading</strong></p></th></tr>'+
    '<tr><td><p>One <img width="22" src="'+bitmap.toDataURL()+'"></p></td><td><p>Two</p></td></tr></table>';
  const prose='Text near the table continues around its border when there is room on the side. '.repeat(7);
  window.setJournalPage({width:612,height:792,margin:48});
  editor.commands.setContent('<p>Lead</p>'+table+'<p>Tail</p>');
  id('write-view').click();
  await choose(root.querySelector('table'));
  const start=root.querySelector('table').getBoundingClientRect().width;
  drag(resize,-82,0);
  const resized=root.querySelector('table');
  check(resized.getBoundingClientRect().width<start-65,'Continuous width did not shrink');
  check(resized.rows[0].cells[0].getAttribute('colwidth')?.split(',').length===2 &&
    resized.rows[0].cells[0].colSpan===2 && resized.querySelector('img'),'merged header or picture changed');
  await choose(resized);
  const top=move.getBoundingClientRect(),tail=root.querySelector(':scope > p:last-child').getBoundingClientRect();
  drag(move,0,tail.bottom+4-(top.top+top.height/2));
  check(modelOrder().startsWith('<p>Lead</p><p>Tail</p><table'),'Continuous drop did not move the whole table');
  check(editor.commands.undo() && modelOrder().startsWith('<p>Lead</p><table'),'undo did not restore block order');

  editor.commands.setContent('<p>Lead</p>'+resized.outerHTML+'<p>'+prose+'</p>');
  await root.querySelector('img[src]').decode();
  id('pages-view').click();
  await wait(()=>pageTable(),'Page view table did not render');
  await choose(pageTable());
  const section=pageTable().closest('.journal-sheet');
  const paper=section.getBoundingClientRect(),scale=paper.width/816;
  const width=pageTable().getBoundingClientRect().width;
  drag(resize,-width/3,0);
  await wait(()=>pageTable().getBoundingClientRect().width<width-12,'Page width did not shrink');
  await choose(pageTable());
  const original=editor.getHTML();
  drag(move,80*scale,100*scale,true);
  check(editor.getHTML()===original,'cancelled move changed the document');
  await choose(pageTable());
  const target=drag(move,80*scale,100*scale);
  await wait(()=>pageTable()?.classList.contains('journal-placed-table'),'table did not become positioned on the page');
  const pinned=pageTable(),r=pinned.getBoundingClientRect();
  check(Math.abs(target.top-r.top)<1 && Math.abs(target.left-r.left)<1,'table jumped when dropped');
  check(pinned.querySelector('strong')?.textContent==='Heading' && pinned.querySelector('img'),'placing table changed contents');
  for(const p of pages.querySelectorAll('.journal-band p')){
    const range=new Range();range.selectNodeContents(p);
    for(const text of range.getClientRects())check(text.bottom<=r.top+.5 || text.top>=r.bottom-.5 ||
      text.right<=r.left+.5 || text.left>=r.right-.5,'text overlaps the placed table');
  }
  const anchored=editor.getHTML();
  const print=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+anchored+'</body>'),'text/html');
  const printed=print.querySelector('.journal-placed-table');
  check(printed?.style.left===pinned.style.left && printed?.style.top===pinned.style.top &&
    printed?.style.width===pinned.style.width,'print and page table geometry differ');
  editor.commands.setContent(anchored);
  const tableNode=()=>editor.state.doc.content.content.find(node=>node.type.name==='table');
  const stored=tableNode().attrs.anchor;
  check(stored===pinned.dataset.journalAnchor,'position did not survive reopening');
  const cell=root.querySelector('th p');
  editor.commands.setTextSelection(editor.view.posAtDOM(cell,0));
  await wait(()=>!id('inline-table').disabled,'inline command unavailable');
  id('inline-table').click();
  await wait(()=>!pageTable()?.classList.contains('journal-placed-table'),'inline command did not return the table to flow');
  check(!tableNode().attrs.anchor,'inline table saved a page anchor');
  check(editor.commands.undo() && tableNode().attrs.anchor===stored,'undo lost table position');

  // Reproduce the common case where a table appears in the lane beside a chart.
  const chart='<p><img width="235" alt="Chart" src="'+bitmap.toDataURL()+
    '" data-journal-anchor="1 450 64" data-journal-flow="square"></p>';
  editor.commands.setContent(chart+'<p>Lead by the chart.</p>'+table+'<p>End.</p>');
  await wait(()=>pages.querySelector('img[data-journal-anchor]'),'chart did not reflow');
  check(pageTable()?.rows.length===2 && pages.querySelectorAll('table').length===1,'table split unnecessarily beside the chart');
  await choose(pageTable());
  drag(move,12*scale,180*scale);
  await wait(()=>pageTable()?.classList.contains('journal-placed-table'),'could not move the whole table beside the chart');
  check(pageTable().rows.length===2,'move separated the header and the body row');
}

async function checkResizeRetainsHandle(){
  const editor=document.querySelector('.tiptap').editor;
  const id=name=>document.getElementById(name),pages=id('picture-sheets');
  const frame=id('table-frame'),resize=id('resize-table'),guide=id('table-drop-guide');
  const check=(ok,message)=>{if(!ok)throw Error('Table resize: '+message);};
  const tick=()=>new Promise(r=>setTimeout(r,25));
  const wait=async(test,message)=>{
    for(let i=0;i<30&&!test();i++)await tick();
    check(test(),message);
  };
  function pointer(target,type,x,y,id,buttons){
    target.dispatchEvent(new PointerEvent(type,{
      pointerId:id,pointerType:'mouse',isPrimary:true,button:0,buttons,bubbles:true,cancelable:true,clientX:x,clientY:y,
    }));
  }
  const row='<tr><td colwidth="90"><p>Table</p></td><td colwidth="90"><p>Second</p></td><td colwidth="90"><p>Third</p></td></tr>';
  editor.commands.setContent('<p>Nearby text.</p><table data-journal-anchor="1 350 118" data-journal-flow="text-left"><tbody>'+
    row.repeat(3)+'</tbody></table><p>Continue.</p>');
  id('pages-view').click();id('table-tools-toggle').click();
  const table=()=>pages.querySelector('.journal-placed-table');
  const width=()=>table().getBoundingClientRect().width;
  await wait(()=>table(),'fixed table did not render');
  let cell=table().rows[0].cells[0],box=cell.getBoundingClientRect();
  pointer(cell,'pointerover',box.left+8,box.top+8,21,0);
  await wait(()=>!frame.hidden,'table controls did not show');
  const text=pages.querySelector('.journal-band p'),textBox=text.getBoundingClientRect();
  pointer(text,'pointerdown',textBox.left+5,textBox.top+10,21,1);
  check(frame.hidden,'controls should give way to text while the pointer is down');
  // A previous drag can end outside the WebView. A new press in the table
  // must recover the controls even if it arrives with a different pointer ID.
  pointer(cell,'pointerdown',box.left+8,box.top+8,22,1);
  pointer(cell,'pointerup',box.left+8,box.top+8,22,0);
  await tick();
  check(!frame.hidden,'the previous drag left the resize handle hidden after a new cell click');
  const inside=cell.querySelector('p').firstChild;
  pages.focus({preventScroll:true});
  window.getSelection().setBaseAndExtent(inside,0,inside,0);
  await tick();
  function drag(delta,gesture,vertical=0){
    const r=resize.getBoundingClientRect(),x=r.left+r.width/2,y=r.top+r.height/2;
    resize.setPointerCapture=()=>{};
    pointer(resize,'pointerdown',x,y,gesture,1);
    pointer(window,'pointermove',x+delta,y+vertical,gesture,1);
    check(!guide.hidden,'resize did not start');
    pointer(window,'pointerup',x+delta,y+vertical,gesture,0);
  }
  const before=width(),scale=table().closest('.journal-sheet').getBoundingClientRect().width/816;
  drag(45*scale,23);
  await wait(()=>width()>before+25*scale,'drag did not widen the table');
  await wait(()=>!frame.hidden && resize.getBoundingClientRect().width>0,'handle disappeared after widening');
  const grown=width();
  drag(-45*scale,24);
  await wait(()=>width()<grown-25*scale,'immediate second drag could not shrink the table');
  check(Math.abs(width()-before)<2,'the original width was not recovered');

  const height=()=>table().getBoundingClientRect().height,originalHeight=height();
  await wait(()=>!frame.hidden,'resize handle disappeared before the vertical drag');
  drag(0,25,72*scale);
  await wait(()=>height()>originalHeight+60*scale,'dragging down did not increase table height');
  check(Math.abs(width()-before)<2,'vertical resize changed the table width');
  const tall=height(),saved=editor.getHTML();
  check((saved.match(/data-journal-row-height=/g) ?? []).length===3,'row heights were not saved');
  const printed=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+saved+'</body>'),'text/html');
  check([...printed.querySelectorAll('tr')].every(row=>parseFloat(row.style.height)>0),'row heights were lost in print layout');
  const oldTable=table();
  editor.commands.setContent('<p>Another document.</p>');
  editor.commands.setContent(saved);
  await wait(()=>table()!==oldTable,'table did not redraw after reopening');
  check(Math.abs(height()-tall)<2,'saved table height changed on reopen');
  const resizedCell=table().rows[0].cells[0],resizedBox=resizedCell.getBoundingClientRect();
  pointer(resizedCell,'pointerover',resizedBox.left+8,resizedBox.top+8,25,0);
  await wait(()=>!frame.hidden,'resize handle did not show on the taller table');
  drag(0,26,-250*scale);
  await wait(()=>height()<tall-60*scale,'dragging upward did not shrink the table');
  check(Math.abs(height()-originalHeight)<2,'the table did not stop at the room needed for its contents');
  check(editor.commands.undo(),'vertical resize could not be undone');
  await wait(()=>Math.abs(height()-tall)<2,'undo did not restore the taller table');

  const square=()=>Array.from(table().rows,(row,r)=>[...row.cells].map((cell,c)=>
    cell.classList.contains('selectedCell')?r+':'+c:null)).flat().filter(Boolean).join(' ');
  for(const direction of [1,-1]){
    const first=direction===1?0:1,last=1-first;
    const from=table().rows[first].cells[first],to=table().rows[last].cells[last];
    const start=from.getBoundingClientRect(),end=to.getBoundingClientRect();
    const sx=(start.left+start.right)/2,sy=(start.top+start.bottom)/2;
    const ex=(end.left+end.right)/2,ey=(end.top+end.bottom)/2;
    pointer(from,'pointerdown',sx,sy,30+first,1);
    pointer(to,'pointermove',ex,ey,30+first,1);
    pointer(to,'pointerup',ex,ey,30+first,0);
    await wait(()=>square()==='0:0 0:1 1:0 1:1','a diagonal drag did not select all four cells');
  }

  function setDimension(label,pixels){
    const text=table().rows[1].cells[1].querySelector('p').firstChild;
    pages.focus({preventScroll:true});
    window.getSelection().setBaseAndExtent(text,0,text,0);
    id('table-layout').click();
    const option=[...id('choice-menu').querySelectorAll('button')].find(button=>button.textContent===label);
    check(option,'Table Layout is missing '+label);option.click();
    const panel=id('table-size-panel');
    check(!panel.hidden,'the size field did not open for '+label);
    panel.elements.amount.value=pixels/96;
    panel.querySelector('[type=submit]').click();
    check(panel.hidden,'size rejected: '+id('table-size-error').textContent);
  }
  const rowSize=r=>table().rows[r].getBoundingClientRect().height/scale;
  const cellWidth=c=>table().rows[0].cells[c].getBoundingClientRect().width/scale;
  const untouchedRow=rowSize(0),newHeight=Math.round(rowSize(1)+24);
  setDimension('Row Height…',newHeight);
  await wait(()=>Math.abs(rowSize(1)-newHeight)<2,'height did not reach the requested row');
  check(Math.abs(rowSize(0)-untouchedRow)<2,'row sizing changed a neighboring row');
  const untouchedColumn=cellWidth(0),newWidth=Math.round(cellWidth(1)+22);
  setDimension('Column Width…',newWidth);
  await wait(()=>Math.abs(cellWidth(1)-newWidth)<2,'width did not reach the requested column');
  check(Math.abs(cellWidth(0)-untouchedColumn)<2,'column sizing changed a neighboring column');

  editor.commands.setContent('<p>Insert a uniform table here.</p>');
  await wait(()=>!table(),'previous table remained after replacing fixture');
  id('insert-tools-toggle').click();
  id('insert-table').click();
  const grid=id('table-insert-grid');
  check(!grid.hidden && grid.querySelectorAll('[data-highlight]').length===9,'picker did not start at three by three');
  grid.querySelector('[data-rows="2"][data-cols="4"]').click();
  await wait(()=>editor.view.dom.querySelector('table')?.rows.length===2,'grid did not insert two rows');
  const gridTable=editor.view.dom.querySelector('table');
  check([...gridTable.rows].every(row=>row.cells.length===4),'grid did not insert four columns');
}

async function checkTableEditing(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets');
  const editor=document.querySelector('.tiptap').editor,root=editor.view.dom;
  const check=(ok,reason)=>{if(!ok)throw Error('Table editing: '+reason);};
  const wait=async(test,reason)=>{
    for(let i=0;i<100 && !test();i++)await new Promise(r=>setTimeout(r,12));
    check(test(),reason);
  };
  const activeBold=()=>id('bold').getAttribute('aria-pressed')==='true';
  const cellAlignInTable=()=>id('context-align').hidden && id('table-tools').contains(id('cell-align'));
  const header=()=>pages.querySelector('th em');
  const textLeaf=element=>document.createTreeWalker(element,NodeFilter.SHOW_TEXT).nextNode();
  const regular=element=>element && textLeaf(element) && Number(getComputedStyle(textLeaf(element).parentElement).fontWeight)===400;
  const selectPage=(text,from,to=from)=>{
    pages.focus({preventScroll:true});
    document.getSelection().setBaseAndExtent(text,from,text,to);
  };

  await wait(()=>pages.querySelector('.journal-placed-table'),'anchored note did not reopen in Pages');
  check(id('picture-pages').hidden,'the competing view switch is shown for an anchored note');
  if(innerWidth>=520)check(id('pages-view').textContent.trim()==='Pages' && getComputedStyle(id('write-view')).display==='none','the active page layout is unclear');
  selectPage(textLeaf(header()),0,5);
  id('text-tools-toggle').click();
  await wait(cellAlignInTable,'cell alignment is duplicated in the primary toolbar');
  await wait(activeBold,'inherited header weight was not shown');
  id('bold').click();
  await wait(()=>regular(header()),'Bold could not make an inherited header regular');
  check(!activeBold() && getComputedStyle(header()).fontStyle==='italic','removing bold also removed italic');
  id('undo').click();
  await wait(()=>header() && !regular(header()),'undo did not restore header weight');
  id('redo').click();
  await wait(()=>regular(header()),'redo did not restore regular weight');
  const saved=editor.getHTML();
  const oldHeader=header();
  editor.commands.setContent(saved);
  await wait(()=>header()!==oldHeader && regular(header()),'regular weight was lost on reopening');
  selectPage(textLeaf(header()),5);
  pages.dispatchEvent(new InputEvent('beforeinput',{inputType:'formatBold',bubbles:true,cancelable:true}));
  check(activeBold(),'bold at the caret did not update the control');
  pages.dispatchEvent(new InputEvent('beforeinput',{inputType:'insertText',data:'!',bubbles:true,cancelable:true}));
  await wait(()=>pages.querySelector('th strong')?.textContent==='!','typed text did not use the selected weight');

  const pointer=(target,x,y)=>target.dispatchEvent(new PointerEvent('pointermove',{
    bubbles:true,pointerType:'mouse',clientX:x,clientY:y,
  }));
  const edge=(axis,index)=>document.querySelector('#table-frame [data-axis="'+axis+'"][data-index="'+index+'"]');
  const firstTable=()=>pages.querySelector('table');
  id('table-tools-toggle').click();
  const r=firstTable().rows[1].getBoundingClientRect();
  pointer(pages,r.left-7,(r.top+r.bottom)/2);
  await wait(()=>edge('row',1) && !id('table-frame').hidden,'hover beside the second row gave no selector');
  edge('row',1).click();
  await wait(()=>pages.querySelectorAll('tr:nth-child(2) .selectedCell').length===2,'row highlight missed cells');
  check(editor.state.selection.isRowSelection?.(),'row selector set a text selection');
  const c=firstTable().getBoundingClientRect();
  pointer(pages,c.right-10,c.top-8);
  await wait(()=>edge('column',1),'hover above the second column gave no selector');
  edge('column',1).click();
  await wait(()=>pages.querySelectorAll('tr > :nth-child(2).selectedCell').length===2,'column highlight missed cells');
  check(editor.state.selection.isColSelection?.(),'column selector set a text selection');
  const cellPointer=(type,cell)=>{
    const box=cell.getBoundingClientRect();
    cell.dispatchEvent(new PointerEvent(type,{
      bubbles:true,cancelable:true,pointerType:'mouse',pointerId:16,isPrimary:true,button:0,
      clientX:(box.left+box.right)/2,clientY:(box.top+box.bottom)/2,
    }));
  };
  for(const [from,to,isFullAxis] of [
    [[1,0],[1,1],'isRowSelection'],[[0,0],[1,0],'isColSelection'],
  ]){
    const start=firstTable().rows[from[0]].cells[from[1]],end=firstTable().rows[to[0]].cells[to[1]];
    cellPointer('pointerdown',start);
    cellPointer('pointermove',end);
    cellPointer('pointerup',end);
    await wait(()=>editor.state.selection[isFullAxis]?.() && pages.querySelectorAll('.selectedCell').length===2,
      'cell drag did not select exactly the requested row or column');
  }
  // A fast drag can cross the bottom edge before a move reaches the next cell.
  const start=firstTable().rows[0].cells[0],col=start.getBoundingClientRect();
  const footer=id('status'),below=footer.getBoundingClientRect().top+2;
  const outside=(type,x)=>footer.dispatchEvent(new PointerEvent(type,{
    bubbles:true,cancelable:true,pointerType:'mouse',pointerId:16,isPrimary:true,button:0,
    clientX:x,clientY:below,
  }));
  cellPointer('pointerdown',start);
  cellPointer('pointermove',start);
  check(!document.body.classList.contains('selecting-cells'),'a drag staying in one cell stopped selecting text');
  outside('pointermove',(col.left+col.right)/2);
  const column=editor.state.selection;
  check(column.isColSelection?.(),'dragging out below the table did not reach the last cell in the column');
  outside('pointermove',col.right+10);
  check(editor.state.selection.eq(column),'moving outside the table changed the selected column');
  outside('pointerup',col.right+10);
  await wait(()=>pages.querySelectorAll('tr > :first-child.selectedCell').length===2,'drag outside selected content beyond the column');
  check(!document.getSelection().rangeCount && !document.body.classList.contains('selecting-cells'),'release outside left a browser selection active');
  await wait(()=>{
    const grip=id('move-table').getBoundingClientRect();
    return Math.abs(grip.top+grip.height/2-firstTable().getBoundingClientRect().top)<1;
  },'table handle drifted after opening the toolbar');
  selectPage(firstTable().rows[1].cells[0].querySelector('p').firstChild,1);
  id('select-row').click();
  await wait(()=>pages.querySelectorAll('tr:nth-child(2) .selectedCell').length===2,'Select Row missed the active cell’s row');
  id('select-column').click();
  await wait(()=>editor.state.selection.isColSelection?.() && pages.querySelectorAll('.selectedCell').length===2,'Select Column did not select just the current column');
  id('row').click();
  await wait(()=>firstTable()?.rows.length===3,'the table toolbar could not use the cell selection');

  id('view-options').click();id('menu-continuous').click();
  check(pages.hidden,'Continuous was not available in View settings');
  check(regular(root.querySelector('th em')),'regular weight changed in Continuous');
  const wr=root.querySelector('table').rows[1].getBoundingClientRect();
  pointer(id('canvas'),wr.left-7,(wr.top+wr.bottom)/2);
  await wait(()=>edge('row',1) && Math.abs(edge('row',1).getBoundingClientRect().top-wr.top)<1,'Continuous row selector missing');
  edge('row',1).click();
  check(editor.state.selection.isRowSelection?.() && root.querySelectorAll('tr:nth-child(2) .selectedCell').length===2,
    'Continuous did not show a row selection');

  editor.commands.setContent('<h1><strong>Bold heading</strong></h1><p></p>');
  editor.commands.setTextSelection(13);
  id('table').click();
  id('table-size-panel').querySelector('[type=submit]').click();
  const newTable=root.querySelector('table');
  check(newTable && !newTable.querySelector('th'),'new table unexpectedly started with headers');
  editor.view.dispatch(editor.state.tr.insertText('Plain'));
  check(regular(root.querySelector('table td p')) && !root.querySelector('table strong'),'new table inherited bold');
  id('header-row').click();
  check(root.querySelector('table th'),'optional header row did not work');
}

async function checkTableDragBoundary(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets');
  const editor=document.querySelector('.tiptap').editor,root=editor.view.dom;
  const check=(value,message)=>{if(!value)throw Error('Table drag boundary: '+message);};
  const picture=document.createElement('canvas');
  picture.width=15;picture.height=8;
  window.setJournalPage({width:612,height:792,margin:48});
  editor.commands.setContent('<table><tr><td><p>Alpha</p></td><td><p>Beta</p></td></tr>'+
    '<tr><td><p>Gamma</p></td><td><p>Delta</p></td></tr></table>'+
    '<p><img width="300" src="'+picture.toDataURL()+'"></p><p>Below the picture</p>');
  await root.querySelector('img[src]').decode();
  const pointer=(target,type,x,y)=>target.dispatchEvent(new PointerEvent(type,{
    bubbles:true,cancelable:true,pointerType:'mouse',pointerId:42,isPrimary:true,
    clientX:x,clientY:y,button:0,buttons:type==='pointerup'?0:1,
  }));
  const center=target=>{
    const {left,top,width,height}=target.getBoundingClientRect();
    return [left+width/2,top+height/2];
  };
  for(const surface of [pages,root]){
    if(surface===pages){
      id('pages-view').click();
      for(let i=0;i<70 && !pages.querySelector('img');i++)await new Promise(r=>setTimeout(r,12));
    }else id('write-view').click();
    const first=surface.querySelector('td p'),last=surface.querySelector('tr:last-child td:last-child');
    const image=surface.querySelector('img[src]');
    check(first && last && image,'missing table or picture');
    const a=center(first),z=center(last),below=[z[0],center(image)[1]];
    pointer(first,'pointerdown',...a);
    // No pointermove reached WebKit before release over the picture.
    pointer(image,'pointerup',...below);
    const selection=editor.state.selection;
    check(selection.isRowSelection?.() && selection.isColSelection?.(),
      (surface===pages?'Pages':'Continuous')+' fast release missed the boundary cells');
    check(!document.body.classList.contains('selecting-cells'),'release left the gesture active');

    pointer(first,'pointerdown',...a);
    pointer(last,'pointermove',...z);
    document.getSelection().setBaseAndExtent(first.firstChild,0,image.parentNode,image.parentNode.childNodes.length);
    document.dispatchEvent(new Event('selectionchange'));
    pointer(image,'pointermove',...below);
    pointer(image,'pointerup',...below);
    check(editor.state.selection.isRowSelection?.() && editor.state.selection.isColSelection?.(),
      'native selection took over the rectangular selection');
    if(surface===pages)check(!document.getSelection().rangeCount,'native selection extended to the picture');
  }
}

async function checkPageObjectOrder(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets'),menu=id('choice-menu');
  const editor=document.querySelector('.tiptap').editor,root=editor.view.dom;
  const assert=(value,message)=>{if(!value)throw Error('Page object order: '+message);};
  const wait=async(test,message)=>{
    for(let i=0;i<140 && !test();i++)await new Promise(r=>setTimeout(r,12));
    assert(test(),message);
  };
  const pick=async label=>{
    const option=()=>[...menu.querySelectorAll('button')].find(b=>b.getAttribute('aria-label')===label);
    await wait(()=>!menu.hidden && option(),'missing option '+label);option().click();
  };
  const bitmap=document.createElement('canvas');bitmap.width=20;bitmap.height=20;
  window.setJournalPage({width:612,height:792,margin:48});
  editor.commands.setContent('<p>Above</p><table data-journal-anchor="1 220 176" data-journal-flow="text-left">'+
    '<tr><td colwidth="80"><p>Alpha</p></td><td colwidth="80"><p>Beta</p></td></tr></table>'+
    '<p><img width="130" src="'+bitmap.toDataURL()+'" data-journal-anchor="1 235 176" data-journal-flow="front"></p>');
  await root.querySelector('img[src]').decode();
  id('pages-view').click();
  const table=()=>pages.querySelector('.journal-placed-table'),picture=()=>pages.querySelector('img[data-picture-index]');
  await wait(()=>table() && picture(),'overlapping fixture did not render');
  function topAtOverlap(){
    const card=table().getBoundingClientRect(),art=picture().getBoundingClientRect();
    const x=(Math.max(card.left,art.left)+Math.min(card.right,art.right))/2;
    const y=(Math.max(card.top,art.top)+Math.min(card.bottom,art.bottom))/2;
    return document.elementFromPoint(x,y)
      ?.closest('table,img');
  }
  const pictureOrder=async action=>{
    picture().dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
    await pick('Layer Order…');await pick(action);
  };
  const tableOrder=async action=>{
    const text=root.querySelector('td p');
    editor.commands.setTextSelection(editor.view.posAtDOM(text,0));
    if(id('table-tools').hidden)id('table-tools-toggle').click();
    id('table-layout').click();
    await pick('Layer Order…');await pick(action);
  };
  await pictureOrder('Bring to Front');
  await wait(()=>topAtOverlap()===picture(),'Bring to Front did not raise the picture over the table');
  await pictureOrder('Send to Back');
  await wait(()=>topAtOverlap()===table(),'sending the picture back did not reveal the table');
  assert(getComputedStyle(table()).backgroundColor!=='rgba(0, 0, 0, 0)','foreground table is transparent');
  await tableOrder('Send to Back');
  await wait(()=>topAtOverlap()===picture(),'sending the table back did not reveal the picture');
  await tableOrder('Bring to Front');
  await wait(()=>topAtOverlap()===table(),'Bring to Front did not raise the table');
  editor.commands.undo();
  await wait(()=>topAtOverlap()===picture(),'undo did not restore the prior order');
  const saved=editor.getHTML();
  assert(saved.includes('data-journal-flow="front"') && saved.includes('data-journal-flow="text-left"'),'layering changed text wrapping');
  editor.commands.setContent(saved);
  await wait(()=>topAtOverlap()===picture(),'layer order did not survive a reopen');
  const printed=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+saved+'</body>'),'text/html');
  const layers=[...printed.querySelector('[data-journal-ordered]').children].filter(e=>e.matches('img,table'));
  assert(layers.map(e=>e.tagName).join(',')==='TABLE,IMG','print lost the page layer order');
}

async function checkShapesAndTransparentTables(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets'),menu=id('choice-menu');
  const editor=document.querySelector('.tiptap').editor,root=editor.view.dom;
  const check=(ok,message)=>{if(!ok)throw Error('Shape layers: '+message);};
  const wait=async(test,message)=>{
    for(let i=0;i<140 && !test();i++)await new Promise(r=>setTimeout(r,12));
    check(test(),message);
  };
  const choose=label=>{
    const option=[...menu.querySelectorAll('button')].find(b=>b.getAttribute('aria-label')===label);
    check(!menu.hidden && option,'missing '+label);
    option.click();
  };
  const shape=(kind,surface=pages)=>surface.querySelector('img[data-journal-shape^="'+kind+' "]');
  const textBox=()=>pages.querySelector('table[data-journal-text-box]');
  const table=()=>pages.querySelector('table:not([data-journal-text-box])');
  const insert=label=>{
    if(id('insert-tools').hidden)id('insert-tools-toggle').click();
    id('insert-shape').click();choose(label);
  };
  const order=()=>[...pages.querySelector('.journal-sheet').children]
    .filter(e=>e.matches('[data-journal-anchor]')).map(e=>e.dataset.journalShape?.split(' ')[0] ??
      (e.hasAttribute('data-journal-text-box')?'text-box':'table')).join(',');
  const shapeMenu=kind=>shape(kind).dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  const layout=()=>{
    if(id('table-tools').hidden)id('table-tools-toggle').click();
    id('table-layout').click();
  };
  const pointer=(target,type,x,y)=>target.dispatchEvent(new PointerEvent(type,{
    bubbles:true,cancelable:true,pointerId:82,pointerType:'mouse',isPrimary:true,button:0,clientX:x,clientY:y,
  }));
  Element.prototype.setPointerCapture=function(){};
  window.setJournalPage({width:612,height:792,margin:48});
  editor.commands.setContent('<p>Studio notes</p>');
  if(id('insert-tools').hidden)id('insert-tools-toggle').click();
  id('insert-text-box').click();
  await wait(()=>!pages.hidden && pages.querySelector('.journal-sheet'),'Text Box did not open Page View');
  pages.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));
  check(!textBox() && id('insert-text-box').getAttribute('aria-pressed')==='false','Escape did not cancel drawing');
  insert('Square');
  await wait(()=>shape('square'),'square did not insert on a numbered page');
  insert('Circle');
  await wait(()=>shape('circle'),'circle did not insert on a numbered page');
  if(id('insert-tools').hidden)id('insert-tools-toggle').click();
  id('insert-text-box').click();
  check(!textBox() && id('insert-text-box').getAttribute('aria-pressed')==='true','Text Box did not wait for drawing');
  const sheet=pages.querySelector('.journal-sheet');
  const paper=sheet.getBoundingClientRect(),scale=paper.width/816;
  const pagePoint=(x,y)=>[paper.left+x*scale,paper.top+y*scale];
  pointer(sheet,'pointerdown',...pagePoint(290,200));
  pointer(sheet,'pointermove',...pagePoint(110,90));
  const draft=sheet.querySelector('.text-box-drawing-guide');
  check(draft?.style.width==='180px' && draft.style.height==='110px','the drawing guide did not follow a reverse diagonal');
  pointer(sheet,'pointerup',...pagePoint(110,90));
  await wait(()=>textBox()?.classList.contains('journal-placed-table'),'text box is missing');
  check(textBox().dataset.journalAnchor==='1 110 90' &&
    textBox().querySelector('td').getAttribute('colwidth')==='180' &&
    textBox().rows[0].dataset.journalRowHeight==='110' &&
    !draft.isConnected,'the box did not save the drawn position and size');
  check(order()==='square,circle,text-box','new objects were not stacked in insertion order');
  check(getComputedStyle(textBox()).backgroundColor==='rgba(0, 0, 0, 0)' &&
    getComputedStyle(textBox().querySelector('td')).borderTopWidth==='0px','text box is not transparent and borderless');

  pages.dispatchEvent(new InputEvent('beforeinput',{inputType:'insertText',data:'Editable text',bubbles:true,cancelable:true}));
  await wait(()=>textBox().textContent==='Editable text','typing did not go into the text box');
  const range=document.createRange();
  range.selectNodeContents(textBox().querySelector('p'));
  document.getSelection().removeAllRanges();
  document.getSelection().addRange(range);
  id('text-tools-toggle').click();
  id('bold').click();
  id('font').click();choose('Georgia');
  id('size').value='22';
  id('size').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true,cancelable:true}));
  id('paragraph-tools-toggle').click();
  id('center').click();
  await wait(()=>textBox().querySelector('strong') && textBox().querySelector('p').style.textAlign==='center' &&
    textBox().querySelector('span[style*="font-family"]')?.style.fontSize==='22pt',
    'character or paragraph formatting did not apply inside the text box');
  layout();choose('Format Text Box…');
  const boxFormat=id('shape-format');
  check(!boxFormat.hidden && id('shape-rotation').hidden,'text box appearance did not open');
  boxFormat.elements.noFill.checked=false;
  boxFormat.elements.noFill.dispatchEvent(new Event('change'));
  boxFormat.elements.fill.value='#ead8ff';boxFormat.elements.stroke.value='#482575';boxFormat.elements.border.value='3';
  boxFormat.querySelector('[type=submit]').click();
  await wait(()=>textBox().dataset.journalTextBoxStyle==='#ead8ff #482575 3','text box appearance was not saved');
  check(getComputedStyle(textBox()).backgroundColor==='rgb(234, 216, 255)' &&
    getComputedStyle(textBox()).borderTopColor==='rgb(72, 37, 117)' &&
    getComputedStyle(textBox()).borderTopWidth==='3px','text box fill or border was not rendered');
  if(id('table-tools').hidden)id('table-tools-toggle').click();
  const move=id('move-table');
  await wait(()=>!id('table-frame').hidden && !move.hidden,'text box move handle is missing');
  const handle=move.getBoundingClientRect(),x=handle.left+handle.width/2,y=handle.top+handle.height/2;
  const dx=36*scale,dy=28*scale;
  const original=textBox();
  pointer(move,'pointerdown',x,y);
  pointer(window,'pointermove',x+dx,y+dy);
  const moving=pages.querySelector('.page-group-preview');
  check(moving?.querySelector('strong')?.textContent==='Editable text' &&
    moving.querySelector('table').style.backgroundColor===original.style.backgroundColor &&
    original.hasAttribute('data-group-moving'),'the moving box did not include formatted text and fill');
  pointer(window,'pointerup',x+dx,y+dy);
  const placed=new DOMParser().parseFromString(editor.getHTML(),'text/html').querySelector('[data-journal-text-box]');
  check(placed.dataset.journalAnchor==='1 146 118' && placed.textContent==='Editable text' &&
    !moving.isConnected && !original.hasAttribute('data-group-moving'),'dropping the box lost its position, text, or preview cleanup');
  await wait(()=>textBox()?.dataset.journalAnchor==='1 146 118','the moved text box did not render');
  layout();choose('Layer Order…');choose('Send Backward');
  await wait(()=>order()==='square,text-box,circle','Send Backward did not move the text box one slot');
  shapeMenu('square');choose('Layer Order…');choose('Bring Forward');
  await wait(()=>order()==='text-box,square,circle','Bring Forward skipped a layer');

  const circleSource=shape('circle').getAttribute('src');
  shapeMenu('circle');choose('Shape Fill…');choose('Green');
  await wait(()=>shape('circle').dataset.journalShape==='circle #43634e','fill did not change');
  check(shape('circle').getAttribute('src')!==circleSource,'shape image did not update with the color');

  const note=editor.getHTML()+'<table data-journal-anchor="1 300 240" data-journal-layer="4"><tr>'+
    '<td colwidth="100"><p>Table text</p></td></tr></table>';
  editor.commands.setContent(note);
  await wait(()=>table(),'foreground table did not render');
  const leaf=root.querySelector('table:not([data-journal-text-box]) td p');
  editor.commands.setTextSelection(editor.view.posAtDOM(leaf,0));
  layout();choose('Background…');choose('Transparent');
  await wait(()=>table().dataset.journalTableBackground==='transparent','background setting did not save');
  check(getComputedStyle(table()).backgroundColor==='rgba(0, 0, 0, 0)' &&
    getComputedStyle(table().querySelector('td')).borderTopWidth==='1px','transparent table lost its normal border');
  const html=editor.getHTML();
  editor.commands.setContent(html);
  await wait(()=>table()?.dataset.journalTableBackground==='transparent' && order()==='text-box,square,circle,table',
    'shape order or background was lost on reopen');
  const printed=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+html+'</body>'),'text/html');
  check(printed.querySelector('table[data-journal-table-background="transparent"]:not([data-journal-text-box])') &&
    printed.querySelector('table[data-journal-text-box]').textContent==='Editable text','print lost the table transparency or text box');
  const printedBox=printed.querySelector('table[data-journal-text-box]');
  check(printedBox.dataset.journalTextBoxStyle==='#ead8ff #482575 3' &&
    printedBox.style.borderTopWidth==='3px' && printedBox.querySelector('strong') &&
    printedBox.querySelector('p').style.textAlign==='center','reopen or print lost the text box formatting');

  insert('Triangle');
  await wait(()=>shape('triangle'),'triangle did not insert');
  const initialTriangle=shape('triangle').getAttribute('src');
  shapeMenu('triangle');choose('Format Shape…');
  const format=id('shape-format');
  check(!format.hidden,'Format Shape did not open');
  format.elements.fill.value='#324f6e';format.elements.stroke.value='#943d40';
  format.elements.border.value=12;format.elements.angle.value=90;
  format.querySelector('[type=submit]').click();
  await wait(()=>shape('triangle').dataset.journalShape==='triangle #324f6e #943d40 12 90',
    'fill, border, and rotation did not save together');
  check(shape('triangle').getAttribute('src')!==initialTriangle,'the rendered triangle did not change');
  insert('Oval');
  await wait(()=>shape('oval')?.complete,'oval did not insert');
  check(shape('oval').naturalWidth>shape('oval').naturalHeight,'oval should start wider than it is tall');
  editor.commands.setContent(editor.getHTML());
  await wait(()=>shape('oval')?.dataset.journalShape==='oval #324f6e','oval was lost on reopen');

}

async function checkObjectGroups(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets'),menu=id('choice-menu');
  const editor=document.querySelector('.tiptap').editor,root=editor.view.dom;
  const check=(ok,message)=>{if(!ok)throw Error('Object group: '+message);};
  const wait=async(test,message)=>{
    for(let i=0;i<140 && !test();i++)await new Promise(r=>setTimeout(r,12));
    check(test(),message);
  };
  const pick=label=>{
    const option=[...menu.querySelectorAll('button')].find(b=>b.getAttribute('aria-label')===label);
    check(!menu.hidden && option,'missing '+label);
    option.click();
  };
  const bitmap=document.createElement('canvas');bitmap.width=30;bitmap.height=30;
  const src=bitmap.toDataURL();
  const image=(name,x,y,shape='')=>'<p><img width="70" src="'+src+'" alt="'+name+'" data-journal-anchor="1 '+x+' '+y+
    '" data-journal-flow="front" '+shape+'></p>';
  const table=(name,x,y,attributes='')=>'<table data-journal-anchor="1 '+x+' '+y+'" '+attributes+
    '><tr><td colwidth="130"><p>'+name+'</p></td></tr></table>';
  window.setJournalPage({width:612,height:792,margin:48});
  editor.commands.setContent(image('Square',160,130,'data-journal-shape="square #324f6e"')+
    image('Circle',220,170,'data-journal-shape="circle #e3ac45"')+
    table('Table body',144,192)+table('Text box text',265,140,'data-journal-text-box="true" data-journal-flow="front"')+
    image('Unrelated',500,160));
  await Promise.all([...root.querySelectorAll('img[src]')].map(img=>img.decode()));
  id('pages-view').click();
  const square=()=>pages.querySelector('img[alt="Square"]');
  const cards=()=>[...pages.querySelectorAll('.journal-sheet > [data-journal-anchor]')];
  await wait(()=>cards().length===5,'fixture did not render five objects');
  const tableMenu=()=>{
    const text=root.querySelector('table:not([data-journal-text-box]) td p');
    editor.commands.setTextSelection(editor.view.posAtDOM(text,0));
    if(id('table-tools').hidden)id('table-tools-toggle').click();
    id('table-layout').click();
  };
  const anchors=(elements=cards())=>new Map([...elements].map(el=>[el.getAttribute('alt') || el.textContent,
    el.dataset.journalAnchor.split(' ').map(Number)]));
  const before=anchors();
  const pointer=(target,type,x,y,pointerType='mouse')=>target.dispatchEvent(new PointerEvent(type,{
    bubbles:true,cancelable:true,pointerId:72,pointerType,isPrimary:true,button:0,clientX:x,clientY:y,
  }));
  const groupControls=id('page-group-select'),apply=id('group-pick-apply'),undo=id('group-pick-undo');
  const scale=()=>square().closest('.journal-sheet').getBoundingClientRect().width/816;
  const point=(element,x=15,y=15)=>{
    const bounds=element.getBoundingClientRect();
    return [bounds.left+x*scale(),bounds.top+y*scale()];
  };
  function tap(element,coords){
    pointer(element,'pointerdown',...coords);
    pointer(element,'pointerup',...coords);
  }
  tap(square(),point(square()));
  check(groupControls.hidden && menu.hidden,'the first tap opened the picture menu');
  const blank=square().closest('.journal-sheet');
  pointer(blank,'pointerdown',...point(blank,8,90));
  pointer(blank,'pointerup',...point(blank,8,90));
  check(id('picture-frame').hidden && !editor.state.selection.node,
    'clicking blank page space did not deselect the picture');
  tap(square(),point(square()));
  check(menu.hidden,'clicking an object after blank space reopened its menu');
  const objectButton=id('context-align');
  check(!objectButton.hidden && objectButton.textContent.includes('Object'),
    'the selected object has no visible menu button');
  objectButton.click();
  check(!menu.hidden && menu.querySelector('[aria-label="Rotate…"]'),
    'the Object button did not open its actions');
  menu.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));
  const [contextX,contextY]=point(square());
  const context=new MouseEvent('contextmenu',{bubbles:true,cancelable:true,
    clientX:contextX,clientY:contextY});
  square().dispatchEvent(context);
  check(context.defaultPrevented && !menu.hidden,
    'right-click did not open the editor object menu');
  menu.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));
  await new Promise(resolve=>setTimeout(resolve,700));
  tap(square(),point(square()));
  check(!menu.hidden,'tapping the selected picture again did not open its menu');
  check(id('tip').hidden,'a tool label covered an object menu choice');
  pick('Layer Order…');
  const groupOption=[...menu.children].find(button=>button.textContent==='Group Objects…');
  const optionBox=groupOption.getBoundingClientRect(),statusTop=id('status').getBoundingClientRect().top;
  check(optionBox.bottom<=statusTop-4,'Group Objects was covered by the status bar');
  check(document.elementFromPoint(optionBox.left+optionBox.width/2,optionBox.top+optionBox.height/2)
    ?.closest('#choice-menu')===menu,'Group Objects could not receive a click');
  pick('Group Objects…');
  check(!groupControls.hidden,'Group Objects did not open selection');
  id('group-pick-cancel').click();
  menu.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true,cancelable:true}));
  pointer(square(),'pointerdown',...point(square()),'touch');
  await wait(()=>!groupControls.hidden,'touch hold did not select an object');
  pointer(square(),'pointerup',...point(square()),'touch');
  id('group-pick-cancel').click();
  check(groupControls.hidden && !pages.querySelector('[data-group-picked]') &&
    !cards().some(el=>el.dataset.journalGroup),'Cancel committed the draft or left selection active');
  async function pickGroup(){
    pointer(square(),'pointerdown',...point(square()));
    await wait(()=>!groupControls.hidden,'hold did not start direct group selection');
    pointer(square(),'pointerup',...point(square()));
    const table=pages.querySelector('table:not([data-journal-text-box])');
    tap(table,point(table,10,14));
    // Pick the circle beneath the already-selected table.
    tap(table,point(table,101,21));
    const box=pages.querySelector('table[data-journal-text-box]');
    tap(box,point(box,100,15));
    return {table,box};
  }
  const {table:openTable,box}=await pickGroup();
  for(let i=0;i<3;i++)undo.click();
  check(pages.querySelectorAll('[data-group-picked]').length===1 && apply.disabled,
    'Undo did not restore the initial selection');
  tap(openTable,point(openTable,10,14));
  check(openTable.hasAttribute('data-group-picked'),'clicking the table did not select it');
  // The circle is below the already-selected table at this point.
  tap(openTable,point(openTable,101,21));
  check(pages.querySelector('img[alt="Circle"]').hasAttribute('data-group-picked'),
    'clicking overlapping selected artwork did not reach the circle beneath it');
  tap(box,point(box,100,15));
  check(apply.textContent==='Save Group (4)' && !apply.disabled &&
    Boolean(apply.querySelector('svg')),'four selected objects were not ready for the Group button');
  apply.focus();
  check(document.activeElement===apply && !groupControls.hidden,'focusing Group cleared the object selection');
  window.dispatchEvent(new Event('blur'));
  check(!groupControls.hidden && !apply.disabled,'a temporary window focus change discarded the selection');
  apply.click();
  await wait(()=>cards().filter(el=>el.dataset.journalGroup==='g1').length===4,'group did not include four selected members');
  check(!cards().find(el=>el.getAttribute('alt')==='Unrelated').dataset.journalGroup,'unrelated picture joined automatically');
  check(undo.textContent==='Undo Group' && id('group-pick-cancel').textContent==='Done' &&
    !document.body.hasAttribute('data-picking-group'),'Save did not exit selection and offer Undo Group');
  id('group-pick-cancel').click();
  check(groupControls.hidden && cards().filter(el=>el.dataset.journalGroup==='g1').length===4,
    'Done changed the saved group');

  tableMenu();pick('Exact position…');
  const position=id('picture-position');
  await wait(()=>!position.hidden,'exact group position did not open');
  position.elements.left.value=2;position.elements.top.value=2.5;
  position.querySelector('[type=submit]').click();
  check(position.hidden,'exact placement failed: '+position.querySelector('.position-error').textContent);
  await wait(()=>anchors().get('Table body')[1]===192,'table did not move to the exact point');
  const expectShift=(previous,next,dx,dy)=>{
    for(const [key,origin] of previous){
      const moved=next.get(key),scale=key==='Unrelated'?0:1;
      check(moved[0]===origin[0] && Math.abs(moved[1]-origin[1]-dx*scale)<.05 &&
        Math.abs(moved[2]-origin[2]-dy*scale)<.05,key+' did not keep the same group offset');
    }
  };
  expectShift(before,anchors(),48,48);

  const old=anchors(),[x,y]=point(square()),zoom=scale();
  const grabBounds=square().getBoundingClientRect(),viewportTop=pages.getBoundingClientRect().top;
  pointer(square(),'pointerdown',x,y);
  const selectedBounds=square().getBoundingClientRect(),viewportShift=pages.getBoundingClientRect().top-viewportTop;
  check(Math.abs(selectedBounds.left-grabBounds.left)<.05 && Math.abs(selectedBounds.top-grabBounds.top)<.05,
    'selecting a grouped picture shifted its grab point when the toolbar moved '+viewportShift+'px');
  pointer(window,'pointermove',x+48*zoom,y+30*zoom);
  const preview=pages.querySelector('.page-group-preview');
  check(preview?.children.length===4 && preview.querySelectorAll('table').length===2 &&
    pages.querySelectorAll('[data-group-moving]').length===4,'all group members should follow the drag preview');
  pointer(window,'pointerup',x+48*zoom,y+30*zoom);
  check(!preview.isConnected && !pages.querySelector('[data-group-moving]'),'drag preview did not clean up');
  await wait(()=>Math.abs(anchors().get('Square')[1]-old.get('Square')[1]-48)<.05,'picture drag did not move group');
  expectShift(old,anchors(),48,30);
  check(editor.commands.undo(),'the group move was not undoable');
  const saved=new DOMParser().parseFromString(editor.getHTML(),'text/html');
  expectShift(old,anchors(saved.querySelectorAll('[data-journal-anchor]')),0,0);
  check(saved.querySelectorAll('[data-journal-group="g1"]').length===4,'undoing the drag also removed the group');

  // A grouped pair exposes one outline. Corner dragging keeps each picture's
  // scale and offset together, or stretches both when the aspect lock is off.
  editor.commands.setContent(image('Square',100,120).replace('width="70"','width="80"')
    .replace('data-journal-anchor','data-journal-group="g9" data-journal-anchor')+
    image('Circle',240,210).replace('width="70"','width="40"')
      .replace('data-journal-anchor','data-journal-group="g9" data-journal-anchor'));
  await Promise.all([...root.querySelectorAll('img[src]')].map(img=>img.decode()));
  id('pages-view').click();
  await wait(()=>pages.querySelectorAll('img[data-journal-group="g9"]').length===2,
    'the saved picture group did not render');
  const selectSquare=()=>editor.commands.setNodeSelection(editor.view.posAtDOM(root.querySelector('img[alt="Square"]'),0));
  const frame=id('picture-frame'),se=frame.querySelector('[data-corner="se"]');
  selectSquare();
  await wait(()=>!frame.hidden && frame.hasAttribute('data-group'),'the group did not get a shared outline');
  const members=[...pages.querySelectorAll('img[data-journal-group="g9"]')].map(img=>img.getBoundingClientRect());
  const outline=frame.getBoundingClientRect();
  check(Math.abs(outline.left-Math.min(...members.map(box=>box.left)))<2 &&
    Math.abs(outline.right-Math.max(...members.map(box=>box.right)))<2,
  'the frame outlined one picture instead of the group');
  const dragCorner=(dx,dy)=>{
    const box=se.getBoundingClientRect(),x=box.left+box.width/2,y=box.top+box.height/2;
    pointer(se,'pointerdown',x,y);
    pointer(window,'pointermove',x+dx,y+dy);
    pointer(window,'pointerup',x+dx,y+dy);
  };
  const values=()=>[...root.querySelectorAll('img[data-journal-group="g9"]')].map(img=>({
    width:Number(img.getAttribute('width')),height:Number(img.getAttribute('height'))||Number(img.getAttribute('width')),
    anchor:img.dataset.journalAnchor.split(' ').map(Number),
    rotation:Number(img.dataset.journalRotation)||0,
  }));
  const original=values();
  const waitForGroupPage=async widths=>{
    const matches=()=>[...pages.querySelectorAll('img[data-journal-group="g9"]')]
      .map(img=>Number(img.getAttribute('width'))).join(',')===widths.join(',');
    for(let i=0;i<400 && !matches();i++)await new Promise(resolve=>setTimeout(resolve,12));
    check(matches(),'group page did not refresh after the object changed');
  };
  dragCorner(44,18);
  await wait(()=>values()[0].width>original[0].width,'group resize did not change the first picture');
  const scaled=values();
  check(scaled[1].width>original[1].width &&
    Math.abs(scaled[0].width/original[0].width-scaled[1].width/original[1].width)<.03 &&
    scaled[1].anchor[1]>original[1].anchor[1],'group resize lost the second picture or its offset');
  await waitForGroupPage(scaled.map(item=>item.width));
  selectSquare();id('image-size').click();pick('Lock aspect ratio: On');
  await wait(()=>root.querySelectorAll('img[data-journal-aspect-lock="false"]').length===2,
    'unlocking the group did not update both pictures');
  selectSquare();await wait(()=>!frame.hidden && frame.hasAttribute('data-group'),'group outline disappeared');
  const beforeFree=values();
  dragCorner(32,0);
  await wait(()=>values()[0].width>beforeFree[0].width,'unlocked group resize did not change width');
  check(values().every((item,index)=>item.height===beforeFree[index].height),
    'unlocked group resize unexpectedly changed height');
  await waitForGroupPage(values().map(item=>item.width));
  selectSquare();id('image-size').click();pick('Rotate…');
  const rotation=id('picture-rotation');
  check(!rotation.hidden,'Rotate dialog did not open');
  rotation.elements.angle.value='15';
  rotation.querySelector('[type="submit"]').click();
  await wait(()=>values().every(item=>item.rotation===15),'rotation did not apply to the whole group');
  editor.commands.setContent(editor.getHTML());
  check([...root.querySelectorAll('img[data-journal-group="g9"]')].every(img=>
    img.getAttribute('height') && img.dataset.journalRotation==='15'),
  'stretched height or group rotation did not survive reopening');
  await wait(()=>[...pages.querySelectorAll('img[data-journal-group="g9"]')]
    .every(img=>img.dataset.journalRotation==='15'),
  'reopened group rotation did not reach the page view');
  selectSquare();
  await wait(()=>!frame.hidden && frame.hasAttribute('data-group'),'reopened group lost its frame');
  const turn=id('picture-rotate-handle');
  check(!turn.hidden,'the rotation handle was not available on the group');
  const frameBox=frame.getBoundingClientRect(),grip=turn.getBoundingClientRect();
  const centerX=frameBox.left+frameBox.width/2,centerY=frameBox.top+frameBox.height/2;
  const gripX=grip.left+grip.width/2,gripY=grip.top+grip.height/2;
  const distance=Math.hypot(gripX-centerX,gripY-centerY);
  pointer(turn,'pointerdown',gripX,gripY);
  pointer(window,'pointermove',centerX+distance,centerY);
  pointer(window,'pointerup',centerX+distance,centerY);
  await wait(()=>values().every(item=>item.rotation===105),
    'dragging the rotation handle did not turn both grouped pictures');
  await waitForGroupPage(values().map(item=>item.width));
  selectSquare();id('image-size').click();pick('Lock aspect ratio: Off');
  await wait(()=>root.querySelectorAll('img[data-journal-aspect-lock="true"]').length===2,
    'locking the rotated group did not update both pictures');
  selectSquare();await wait(()=>!frame.hidden && frame.hasAttribute('data-group'),
    'rotated group lost its shared outline');
  const rotated=values();
  dragCorner(-18,-18);
  await wait(()=>values()[0].width<rotated[0].width,
    'resizing the rotated group did not change the first picture');
  check(values()[1].width<rotated[1].width && values().every(item=>item.rotation===105),
    'resizing the rotated group changed its angle or only one member');
  await waitForGroupPage(values().map(item=>item.width));
  selectSquare();
  const visible=[...pages.querySelectorAll('img[data-journal-group="g9"]')]
    .map(img=>img.getBoundingClientRect());
  const frameAfter=frame.getBoundingClientRect();
  check(Math.abs(frameAfter.left-Math.min(...visible.map(box=>box.left)))<3 &&
    Math.abs(frameAfter.right-Math.max(...visible.map(box=>box.right)))<3,
    'rotated group frame did not match both members after resize');
  const printedGroup=new DOMParser().parseFromString(
    window.journalPrintablePages('<body>'+editor.getHTML()+'</body>'),'text/html');
  check([...printedGroup.querySelectorAll('img[data-journal-group="g9"]')].every(img=>
    img.style.transform==='rotate(105deg)' && img.getAttribute('width')),
  'printed pages lost group rotation or stretched height');
  editor.commands.setContent(image('Square',100,0).replace('data-journal-anchor',
    'data-journal-group="g9" data-journal-anchor')+
    image('Circle',200,0).replace('data-journal-anchor',
      'data-journal-group="g9" data-journal-anchor'));
  await Promise.all([...root.querySelectorAll('img[src]')].map(img=>img.decode()));
  id('pages-view').click();
  await wait(()=>pages.querySelectorAll('img[data-journal-group="g9"]').length===2,
    'edge group did not render');
  selectSquare();id('image-size').click();pick('Rotate…');
  rotation.elements.angle.value='90';
  rotation.querySelector('[type=submit]').click();
  await wait(()=>values().every(item=>item.rotation===90),
    'a page-edge rotation snapped back instead of saving');
  check(values().every(item=>item.anchor[1]>=0 && item.anchor[2]>=0),
    'rotation saved an invalid page anchor');

}

async function checkDirectUngroup(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets'),editor=document.querySelector('.tiptap').editor;
  const bitmap=document.createElement('canvas');bitmap.width=20;bitmap.height=20;
  const src=bitmap.toDataURL();
  const image=(name,x,y)=>'<p><img src="'+src+'" width="66" alt="'+name+
    '" data-journal-group="g7" data-journal-anchor="1 '+x+' '+y+'" data-journal-flow="front"></p>';
  editor.commands.setContent(image('Square',122,126)+image('Circle',248,185)+
    '<table data-journal-anchor="1 350 185" data-journal-group="g7"><tr><td colwidth="130"><p>Table</p></td></tr></table>');
  await Promise.all([...editor.view.dom.querySelectorAll('img[src]')].map(img=>img.decode()));
  id('pages-view').click();
  const check=(ok,message)=>{if(!ok)throw Error('Ungroup: '+message);};
  const wait=async(test,message)=>{
    for(let i=0;i<80 && !test();i++)await new Promise(r=>setTimeout(r,12));
    check(test(),message);
  };
  const square=()=>pages.querySelector('img[alt="Square"]');
  await wait(()=>square() && pages.querySelectorAll('.journal-sheet > [data-journal-group]').length===3,
    'saved group did not render');
  const positions=(elements=pages.querySelectorAll('.journal-sheet > [data-journal-anchor]'))=>new Map([...elements].map(el=>
    [el.getAttribute('alt') || 'Table',el.dataset.journalAnchor]));
  const before=positions();
  const point=()=>{
    const {left,top,width,height}=square().getBoundingClientRect();
    return [left+width/2,top+height/2];
  };
  const pointer=(target,type,x,y)=>target.dispatchEvent(new PointerEvent(type,{
    bubbles:true,cancelable:true,pointerId:74,pointerType:'mouse',isPrimary:true,button:0,clientX:x,clientY:y,
  }));
  const ungroup=id('group-pick-ungroup'),controls=id('page-group-select');
  pointer(square(),'pointerdown',...point());
  await wait(()=>!controls.hidden && !ungroup.hidden,'holding a group did not offer Ungroup');
  pointer(square(),'pointerup',...point());
  check(ungroup.textContent==='Ungroup 3 objects' && id('group-pick-apply').hidden &&
    pages.querySelectorAll('[data-group-picked]').length===3,'Ungroup should select every group member');
  ungroup.focus();
  check(!controls.hidden && document.activeElement===ungroup,'focusing Ungroup dismissed the selection');
  id('group-pick-cancel').click();
  check(controls.hidden && pages.querySelectorAll('.journal-sheet > [data-journal-group]').length===3,
    'Cancel released a saved group');
  async function releaseGroup(){
    pointer(square(),'pointerdown',...point());
    await wait(()=>!controls.hidden && !ungroup.hidden,'holding a group did not offer Ungroup');
    pointer(square(),'pointerup',...point());
    ungroup.click();
    await wait(()=>!pages.querySelector('.journal-sheet > [data-journal-group]'),'Ungroup did not release all objects');
  }
  await releaseGroup();
  const undo=id('group-pick-undo');
  check(undo.textContent==='Undo Ungroup','Ungroup did not offer Undo Ungroup');
  undo.click();
  await wait(()=>pages.querySelectorAll('.journal-sheet > [data-journal-group]').length===3,
    'Undo Ungroup did not restore all members');
  await releaseGroup();
  check(JSON.stringify([...positions()])===JSON.stringify([...before]),'Ungroup shifted a position');
  const [x,y]=point();
  pointer(square(),'pointerdown',x,y);
  pointer(window,'pointermove',x+30,y+20);
  check(!pages.querySelector('.page-group-preview'),'the first drag still previewed all objects as a group');
  pointer(window,'pointerup',x+30,y+20);
  const saved=new DOMParser().parseFromString(editor.getHTML(),'text/html');
  const after=positions(saved.querySelectorAll('[data-journal-anchor]'));
  check(after.get('Square')!==before.get('Square'),'the square did not move');
  check(after.get('Circle')===before.get('Circle') && after.get('Table')===before.get('Table'),
    'a different object moved with the square');
}

async function checkDocumentReferences(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets');
  const editor=document.querySelector('.tiptap').editor,root=editor.view.dom;
  const form=id('reference-editor');
  const check=(ok,message)=>{if(!ok)throw Error('Document references: '+message);};
  const wait=async(fn,message)=>{
    for(let attempt=0;attempt<80 && !fn();attempt++)await new Promise(resolve=>setTimeout(resolve,12));
    check(fn(),message);
  };
  const command=label=>{
    if(id('insert-tools').hidden)id('insert-tools-toggle').click();
    id('insert-reference').click();
    const item=[...id('choice-menu').children].find(option=>option.getAttribute('aria-label')===label);
    check(item,'missing '+label);item.click();
  };
  function addNote(after,commandName,text){
    const paragraph=[...root.querySelectorAll('p')].find(node=>node.textContent===after);
    editor.commands.setTextSelection(editor.view.posAtDOM(paragraph,paragraph.childNodes.length));
    command(commandName);
    check(!form.hidden,'the note editor did not open');form.elements.text.value=text;
    form.querySelector('[type=submit]').click();
  }
  const visibleEntry=(selector,text)=>[...pages.querySelectorAll(selector)].find(entry=>{
    const bounds=entry.getBoundingClientRect(),viewport=pages.getBoundingClientRect();
    return entry.textContent===text && bounds.top>=viewport.top-1 && bounds.bottom<=viewport.bottom+1;
  });
  const visibleFootnote=text=>visibleEntry('.journal-footnotes .journal-note-entry',text);
  window.setJournalPage({width:420,height:360,margin:36});
  editor.commands.setContent('<h1>Study Outline</h1><p>First <span style="font-size:22pt">passage.</span></p><p>'+
    'Study the first passage and its context. '.repeat(55)+
    '</p><h2 data-journal-section="true">Applications</h2><p>Second passage.</p>');
  pages.style.maxHeight='190px';
  addNote('First passage.','Footnote…','Compare Daniel 7 and 8.');
  await wait(()=>!pages.hidden && visibleFootnote('1. Compare Daniel 7 and 8.'),
    'saving from Continuous did not reveal the numbered footnote');
  id('write-view').click();
  addNote('Second passage.','Footnote…','Review the parallel passage.');
  await wait(()=>visibleFootnote('2. Review the parallel passage.'),
    'saving the second footnote did not reveal its numbered entry');
  visibleFootnote('2. Review the parallel passage.').firstElementChild.click();
  check(!form.hidden && form.elements.text.value==='Review the parallel passage.',
    'the number at the foot of the page did not open its note');
  form.elements.text.value='See the parallel passage.';
  form.querySelector('[type=submit]').click();
  await wait(()=>visibleFootnote('2. See the parallel passage.'),
    'saving an edit did not reveal the existing numbered footnote');
  check(form.hidden,'the note editor did not close on save');
  id('write-view').click();
  addNote('First passage.','Chapter Endnote…','Read the study notes for the first chapter.');
  await wait(()=>visibleEntry('.journal-chapter-endnote','i. Read the study notes for the first chapter.'),
    'saving an endnote did not reveal its entry at the end of the chapter');
  id('write-view').click();
  addNote('Second passage.','Chapter Endnote…','See the closing study notes.');
  await wait(()=>visibleEntry('.journal-chapter-endnote','ii. See the closing study notes.'),
    'saving another endnote did not reveal its own entry');
  pages.style.removeProperty('max-height');
  id('write-view').click();
  const checkNumber=(marker,points)=>{
    const style=getComputedStyle(marker);
    check(Math.abs(parseFloat(style.fontSize)*.75-points)<.02 && style.verticalAlign==='super',
      'footnote marker did not use two points less than its insertion font in superscript');
  };
  checkNumber(root.querySelector('sup[data-journal-note=footnote]'),20);
  editor.commands.setTextSelection(1);
  command('Table of Contents');
  const entries=()=>[...pages.querySelectorAll('.journal-contents li a')];
  await wait(()=>entries().length===2 && pages.querySelectorAll('.journal-footnotes sup, .journal-footnotes p').length===2,
    'the contents or page footnotes did not appear');
  const pageOf=element=>element.closest('.journal-sheet').dataset.page;
  const footnotes=[...pages.querySelectorAll('sup[data-journal-note=footnote]')];
  checkNumber(footnotes[0],20);
  checkNumber(footnotes[1],parseFloat(getComputedStyle(footnotes[1].closest('p')).fontSize)*.75-2);
  for(const link of entries()){
    const target=pages.querySelector(link.getAttribute('href'));
    check(target && link.lastElementChild.textContent===pageOf(target),'a contents entry has the wrong destination or page');
  }
  for(const [index,note] of [...pages.querySelectorAll('sup[data-journal-note=footnote]')].entries()){
    const sheet=note.closest('.journal-sheet'),footer=sheet.querySelector('.journal-footnotes');
    check(note.dataset.journalNoteNumber===String(index+1) && footer?.textContent.startsWith((index+1)+'.'),
      'a footnote was misplaced or misnumbered');
    const footTop=footer.getBoundingClientRect().top;
    check([...sheet.querySelectorAll(':scope > .journal-band')].every(band=>band.getBoundingClientRect().bottom<=footTop+1),
      'footnotes overlapped body text');
  }
  const chapterNotes=[...pages.querySelectorAll('.journal-chapter-endnote')];
  const nextChapter=[...pages.querySelectorAll('h2')].find(node=>node.textContent==='Applications');
  check(chapterNotes.length===2 && Number(pageOf(chapterNotes[0]))<Number(pageOf(nextChapter)) &&
    Number(pageOf(chapterNotes[1]))>=Number(pageOf(nextChapter)),
    'chapter endnotes did not stay with their chapters');
  command('Go to Notes Index');
  const indexHeading=()=>id('journal-notes-index');
  await wait(()=>indexHeading() && document.activeElement===indexHeading(),'the Notes Index command did not open the index');
  const indexLinks=[...pages.querySelectorAll('.journal-note-source')];
  check(indexLinks.length===4 && indexLinks.every(link=>{
    const reference=id(link.dataset.journalReferenceLink);
    return reference && link.textContent==='Page '+pageOf(reference) &&
      Number(pageOf(link))>Number(pageOf(reference));
  }), 'the Notes Index did not combine footnotes and chapter endnotes with source page links');
  indexLinks[0].click();
  check(document.activeElement===id(indexLinks[0].dataset.journalReferenceLink),'index link did not jump to its reference');
  const endnote=()=>pages.querySelector('sup[data-journal-note=endnote]');
  const firstEndnoteIndex=()=>pages.querySelector('[data-journal-index-note][href="#journal-endnote-i"]');
  endnote().click();
  await wait(()=>firstEndnoteIndex() && document.activeElement===firstEndnoteIndex(),
    'a chapter endnote number did not jump to its own index entry');
  firstEndnoteIndex().click();
  check(document.activeElement===endnote(),'the index number did not jump back to the exact endnote reference');
  pages.querySelector('.journal-chapter-endnote [data-journal-endnote-index]').click();
  await wait(()=>document.activeElement===firstEndnoteIndex(),
    'the number at the end of the chapter did not jump to the index');
  firstEndnoteIndex().closest('.journal-note-entry').querySelector('.journal-note-edit').click();
  check(!form.hidden && form.elements.text.value==='Read the study notes for the first chapter.',
    'the Notes Index did not offer a way to edit a chapter endnote');
  id('reference-cancel').click();
  id('write-view').click();
  root.querySelector('sup[data-journal-note=endnote]').click();
  await wait(()=>!pages.hidden && firstEndnoteIndex() && document.activeElement===firstEndnoteIndex(),
    'the endnote number in Continuous view did not jump to the index');
  const first=pages.querySelector('sup[data-journal-note=footnote]');
  first.click();
  check(form.elements.text.value==='Compare Daniel 7 and 8.','the marker did not open its own note');
  id('reference-remove').click();
  await wait(()=>pages.querySelectorAll('sup[data-journal-note=footnote]').length===1 &&
    pages.querySelector('sup[data-journal-note=footnote]').dataset.journalNoteNumber==='1','the surviving footnote did not renumber');
  const saved=editor.getHTML();
  editor.commands.setContent(saved);
  check(root.querySelectorAll('sup[data-journal-note]').length===3,'reopening stripped saved note markers');
  await wait(()=>pages.querySelectorAll('.journal-footnotes .journal-note-entry').length===1 &&
    pages.querySelectorAll('.journal-chapter-endnote').length===2 &&
    pages.querySelectorAll('.journal-note-source').length===3,
    'reopening lost the numbered note entries or Notes Index');
  const printed=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+saved+'</body>'),'text/html');
  check(printed.querySelector('.journal-footnotes')?.textContent.includes('1. See the parallel passage.') &&
    printed.querySelector('.journal-contents a')?.lastElementChild.textContent &&
    printed.querySelectorAll('.journal-chapter-endnote').length===2 &&
    printed.querySelectorAll('.journal-note-source').length===3,'print layout lost references, index, or contents');

  id('write-view').click();
  window.setJournalPage({width:420,height:360,margin:36,pageNumbers:'both',chapterHeaders:true});
  editor.commands.setContent('<h1>First Chapter</h1><p>BeforeAfter</p><p>Section text.</p>');
  const finalParagraph=root.querySelector('p:last-child');
  editor.commands.setTextSelection(editor.view.posAtDOM(finalParagraph.firstChild,2));
  command('New Chapter…');
  form.elements.text.value='Second Chapter';
  form.querySelector('[type=submit]').click();
  command('Add Page Break Before Heading');
  await wait(()=>pages.querySelectorAll('.journal-sheet').length===2,'the explicit chapter break did not start a second page');
  id('write-view').click();
  const split=root.querySelector('p').firstChild;
  editor.commands.setTextSelection(editor.view.posAtDOM(split,6));
  if(id('insert-tools').hidden)id('insert-tools-toggle').click();
  id('insert-page-break').click();
  await wait(()=>pages.querySelectorAll('.journal-sheet').length===3,'the manual break did not add a page');
  const sheets=[...pages.querySelectorAll('.journal-sheet')];
  check(!pages.querySelector('.picture-page>span') &&
    sheets.map(sheet=>sheet.getAttribute('aria-label')).join(',')==='Page 1,Page 2,Page 3',
    'sheets should retain accessible names without duplicate visible labels');
  check(sheets[0].querySelector('.journal-band p')?.textContent==='Before' &&
    sheets[1].querySelector('.journal-band p')?.textContent==='After' &&
    sheets[2].querySelector('.journal-band [data-journal-outline="chapter"]')?.textContent==='Second Chapter',
    'the page or chapter break lost text or used the wrong page');
  check(sheets.map(sheet=>sheet.querySelector('.journal-running-title')?.textContent).join(',')===
    'First Chapter,First Chapter,Second Chapter','chapter headers did not carry forward');
  check(sheets.every((sheet,index)=>[...sheet.querySelectorAll('.journal-page-number')]
    .map(element=>element.textContent).join(',')===(index+1)+','+(index+1)),
    'header and footer page numbers were missing or out of order');
  const bridge=window.Journal,messages=[];
  window.Journal={postMessage:message=>messages.push(JSON.parse(message))};
  try{
    for(const [selector,region,content] of [
      ['.journal-running-title','Header','Study Header'],
      ['.journal-page-footer','Footer','Editor Footer'],
    ]){
      const target=pages.querySelector(selector);
      check(!target.isContentEditable && getComputedStyle(target).webkitUserSelect==='none',
        'generated header or footer text shared the editable body region');
      const press=new PointerEvent('pointerdown',{bubbles:true,cancelable:true,button:0,pointerType:'mouse'});
      check(!target.dispatchEvent(press),'a drag could start in the header or footer');
      const select=new Event('selectstart',{bubbles:true,cancelable:true});
      check(!target.dispatchEvent(select),'native text selection could start in the header or footer');
      target.dispatchEvent(new MouseEvent('dblclick',{bubbles:true,cancelable:true}));
      const dialog=id('page-text-editor');
      check(dialog.open && id('page-text-title').textContent==='Edit '+region,'double-click did not open '+region+' editing');
      check(id('page-text-number').querySelector('span').textContent==='1' &&
        (region==='Footer' || id('page-text-chapter').querySelector('span').textContent==='First Chapter'),
        'the editor did not show its actual running fields');
      id('page-text-sample-color').click();
      check(!dialog.open,'Header/footer eyedropper did not reveal the page');
      const colorSource=pages.querySelector('.journal-band p');
      colorSource.dispatchEvent(new PointerEvent('pointerdown',{bubbles:true,cancelable:true,pointerId:91,pointerType:'mouse',isPrimary:true,button:0}));
      window.dispatchEvent(new PointerEvent('pointerup',{bubbles:true,cancelable:true,pointerId:91,pointerType:'mouse',isPrimary:true,button:0}));
      colorSource.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true}));
      check(dialog.open && id('page-text-color').value==='#28251f','Header/footer eyedropper missed the page text color');
      id('page-text-custom').click();
      const body=editor.getHTML(),draft=dialog.querySelector('.tiptap').editor;
      draft.commands.setContent('<p>'+content+'</p>');
      draft.commands.setTextSelection({from:1,to:6});
      id('page-text-bold').click();
      id('page-text-right').click();
      dialog.querySelector('[type=submit]').click();
      await wait(()=>!dialog.open && pages.querySelectorAll('.journal-'+
        (region==='Header'?'running-header':'page-footer')+' .journal-page-text').length===3,
        'saving '+region+' did not repeat it on each page');
      check(editor.getHTML()===body,'editing '+region+' changed the document body');
      const html=messages.filter(message=>message.pageText).at(-1).pageText[region.toLowerCase()];
      check(html.includes('text-align: right;') && html.includes('<strong>'+content.slice(0,5)+'</strong>'),
        'selected text formatting and paragraph alignment were not saved');
    }
    check(messages.filter(message=>message.pageText).at(-1).pageText.header.includes('Study'),
      'saving the footer discarded the saved header');
  }finally{
    window.Journal=bridge;
  }
  const numberedPrint=new DOMParser().parseFromString(window.journalPrintablePages(editor.getHTML()),'text/html');
  check(numberedPrint.querySelectorAll('.journal-page-footer').length===3 &&
    [...numberedPrint.querySelectorAll('.journal-running-title')].at(-1).textContent==='Second Chapter' &&
    numberedPrint.querySelector('.journal-running-header .journal-page-text strong')?.textContent==='Study' &&
    numberedPrint.querySelector('.journal-page-footer .journal-page-text strong')?.textContent==='Edito',
    'printing disagreed with the page view headers and footers');
  const sheet=number=>pages.querySelector('.journal-sheet[data-page="'+number+'"]');
  const begin=target=>target.dispatchEvent(new MouseEvent('dblclick',{bubbles:true,cancelable:true}));
  const saveFields=()=>id('page-text-editor').querySelector('[type=submit]').click();
  begin(sheet(3).querySelector('.journal-running-title'));
  check(id('page-text-chapter').querySelector('span').textContent==='Second Chapter' &&
    id('page-text-chapter').getAttribute('aria-pressed')==='true' &&
    id('page-text-number').querySelector('span').textContent==='3',
    'opening directly on a title did not select its field or show its page number');
  const chapterDraft=()=>id('page-text-chapter-draft').querySelector('.tiptap').editor;
  const bodyBefore=editor.getHTML();
  chapterDraft().commands.setTextSelection({from:1,to:7});
  id('page-text-bold').click();
  id('page-text-increase-size').click();
  id('page-text-increase-size').click();
  id('page-text-decrease-size').click();
  chapterDraft().commands.setTextSelection({from:8,to:15});
  id('page-text-underline').click();
  chapterDraft().commands.insertContent('Changed');
  check(chapterDraft().getText()==='Second Chapter','formatting the automatic title changed its wording');
  id('page-text-number').click();
  id('page-text-italic').click();
  id('page-text-hide-first').click();
  saveFields();
  await wait(()=>sheet(1).querySelectorAll('.journal-page-number').length===0 &&
    sheet(3).querySelector('.journal-running-title strong')?.textContent==='Second' &&
    sheet(2).querySelector('.journal-running-header .journal-page-number').style.fontStyle==='italic' &&
    sheet(3).querySelectorAll('.journal-page-number').length===2,
    'first-page suppression or automatic field formatting failed');
  const title=sheet(3).querySelector('.journal-running-title');
  check(title.querySelector('u')?.textContent==='Chapter' &&
    [...title.querySelectorAll('span[style]')].some(span=>span.textContent==='Second' && span.style.fontSize==='10pt') &&
    !sheet(2).querySelector('.journal-running-title strong') && editor.getHTML()===bodyBefore,
    'partial chapter styling, font-size steps, or body isolation failed');
  begin(sheet(3).querySelector('.journal-page-footer .journal-page-number'));
  check(id('page-text-number').getAttribute('aria-pressed')==='true' &&
    id('page-text-number').querySelector('span').textContent==='3','footer number did not open as an editable field');
  id('page-text-hide-chapter').click();
  check(!id('page-text-number-status').hidden,'the editor did not show that this number is hidden');
  saveFields();
  await wait(()=>!sheet(3).querySelector('.journal-page-number'),'chapter-opening page numbers remained visible');
  check([...sheet(2).querySelectorAll('.journal-page-number')].every(number=>number.textContent==='2'),
    'suppressing a page number renumbered the following page');
  const suppressed=new DOMParser().parseFromString(window.journalPrintablePages(editor.getHTML()),'text/html');
  check([...suppressed.querySelectorAll('.journal-page-number')].map(node=>node.textContent).join(',')==='2,2',
    'the print layout ignored skipped page numbers');
  check(suppressed.querySelector('.journal-running-title strong')?.textContent==='Second' &&
    suppressed.querySelector('.journal-running-title u')?.textContent==='Chapter',
    'the print layout lost partial title formatting');
  const reopenedSetup=JSON.parse(JSON.stringify(window.JournalInitial.page));
  window.setJournalPage(reopenedSetup);
  await wait(()=>sheet(3).querySelector('.journal-running-title u')?.textContent==='Chapter',
    'serialized chapter formatting did not render');
  begin(sheet(3).querySelector('.journal-running-title'));
  check(chapterDraft().getHTML().includes('<u>Chapter</u>'),'reopened editor lost the selected-word formatting');
  id('page-text-cancel').click();
  id('write-view').click();
  const end=root.querySelector('p:last-child').firstChild;
  editor.commands.setTextSelection(editor.view.posAtDOM(end,end.length));
  id('insert-page-break').click();
  check(editor.state.selection.$from.parent.type.name==='paragraph' &&
    editor.state.selection.$from.parent.textContent==='','the last page break did not leave a place to type');
  await wait(()=>pages.querySelectorAll('.journal-sheet').length===4,'the page break at the end did not produce a page');
}

async function checkOutlineHeadings(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets');
  const editor=document.querySelector('.tiptap').editor,root=editor.view.dom;
  const form=id('reference-editor');
  const check=(ok,message)=>{if(!ok)throw Error('Outline headings: '+message);};
  const wait=async(fn,message)=>{
    for(let attempt=0;attempt<80 && !fn();attempt++)await new Promise(resolve=>setTimeout(resolve,12));
    check(fn(),message);
  };
  const option=label=>{
    const item=[...id('choice-menu').children].find(button=>button.getAttribute('aria-label')===label);
    check(item,'missing '+label);item.click();
  };
  const command=label=>{
    if(id('insert-tools').hidden)id('insert-tools-toggle').click();
    id('insert-reference').click();
    option(label);
  };
  const entries=()=>[...pages.querySelectorAll('.journal-contents li a')];
  editor.commands.setContent('<p>Chapter text.</p><p>Existing subchapter</p>');
  window.setJournalPage({width:420,height:660,margin:36,chapterHeaders:true});
  for(const [role,caption] of [['Section','Volume section'],['Chapter','Study chapter'],['Subchapter','Study topic']]){
    if(!pages.hidden)id('write-view').click();
    const paragraph=root.querySelector('p');
    editor.commands.setTextSelection(editor.view.posAtDOM(paragraph,0));
    command('New '+role+'…');
    form.elements.text.value=caption;
    form.querySelector('[type=submit]').click();
    const heading=root.querySelector('[data-journal-outline="'+role.toLowerCase()+'"]');
    check(heading?.textContent===caption && !heading.hasAttribute('data-journal-section'),
      'a named outline heading was missing or forced a page break');
  }
  const existing=root.querySelector('p:last-child');
  editor.commands.setTextSelection(editor.view.posAtDOM(existing,0));
  id('paragraph-tools-toggle').click();
  id('block').click();
  option('Chapter title');
  const converted=[...root.querySelectorAll('h2')].find(heading=>heading.textContent==='Existing subchapter');
  check(converted?.textContent==='Existing subchapter' && converted.dataset.journalOutline==='chapter' &&
    !converted.hasAttribute('data-journal-section'),'styling the existing text as a chapter added a break or changed its text');
  id('block').click();
  option('Subchapter title');
  check([...root.querySelectorAll('h3[data-journal-outline="subchapter"]')]
    .some(heading=>heading.textContent==='Existing subchapter'),
    'applying an outline style changed the existing heading text');
  editor.commands.setTextSelection(1);
  id('insert-tools-toggle').click();
  check(!id('insert-tools').hidden,'the Insert tools did not open');
  id('insert-contents').click();
  await wait(()=>entries().length===4,'the three-level contents did not appear');
  check(entries().map(link=>link.parentElement.style.getPropertyValue('--heading-indent')).join(',')==='0,1,2,2',
    'section, chapter, and subchapter entries had the wrong hierarchy');
  check(entries().every(link=>link.lastElementChild.textContent==='1'),
    'an outline heading forced a new page');
  id('insert-contents').click();
  check(root.querySelectorAll('[data-journal-toc]').length===1,'the direct button inserted a duplicate contents');
  id('write-view').click();
  const chapter=root.querySelector('[data-journal-outline="chapter"]');
  editor.commands.setTextSelection(editor.view.posAtDOM(chapter,0));
  command('Add Page Break Before Heading');
  id('insert-contents').click();
  await wait(()=>entries()[1]?.lastElementChild.textContent==='2','the explicit break did not move the chapter to page two');
  check(pages.querySelector('.journal-sheet[data-page="2"]').dataset.chapterTitle==='Study chapter',
    'the running header lost the chapter name');
  id('write-view').click();
  command('Remove Page Break Before Heading');
  id('insert-contents').click();
  await wait(()=>entries().length===4 && entries().every(link=>link.lastElementChild.textContent==='1'),
    'removing the break changed the outline or left the chapter on a separate page');
  check(root.querySelector('[data-journal-outline="chapter"]').textContent==='Study chapter',
    'editing the break changed the chapter name');
  const outlineHtml=editor.getHTML();
  editor.commands.setContent(outlineHtml);
  check(root.querySelectorAll('[data-journal-outline]').length===4,
    'the outline roles were lost on reload');
}

async function checkNestedGroups(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets');
  const editor=document.querySelector('.tiptap').editor;
  const bitmap=document.createElement('canvas');bitmap.width=20;bitmap.height=20;
  const src=bitmap.toDataURL();
  const picture=(name,group,x)=>'<p><img src="'+src+'" width="80" alt="'+name+
    '" data-journal-group="'+group+'" data-journal-anchor="1 '+x+' 130" data-journal-flow="front"></p>';
  const table=(name,group,x,y,extra='')=>'<table data-journal-group="'+group+'" data-journal-anchor="1 '+x+' '+y+
    '" data-journal-flow="front" '+extra+'><tr><td colwidth="100"><p>'+name+'</p></td></tr></table>';
  editor.commands.setContent(picture('Triangle','g3',135)+
    table('Label','g3',135,150,'data-journal-text-box="true" data-journal-table-background="transparent"')+
    picture('Oval','g5',385)+table('Table','g5',385,215));
  await Promise.all([...editor.view.dom.querySelectorAll('img[src]')].map(img=>img.decode()));
  id('pages-view').click();
  const check=(ok,message)=>{if(!ok)throw Error('Nested groups: '+message);};
  const wait=async(test,message)=>{
    for(let i=0;i<80 && !test();i++)await new Promise(r=>setTimeout(r,12));
    check(test(),message);
  };
  const controls=id('page-group-select'),save=id('group-pick-apply'),ungroup=id('group-pick-ungroup');
  const triangle=()=>pages.querySelector('img[alt="Triangle"]'),oval=()=>pages.querySelector('img[alt="Oval"]');
  const paths=()=>[...editor.getHTML().matchAll(/data-journal-group="([^"]+)"/g)].map(match=>match[1]).join(',');
  const pointer=(target,type,x,y)=>target.dispatchEvent(new PointerEvent(type,{
    bubbles:true,cancelable:true,pointerId:80,pointerType:'mouse',isPrimary:true,button:0,clientX:x,clientY:y,
  }));
  const center=element=>{
    const {left,top,width,height}=element.getBoundingClientRect();
    return [left+width/2,top+height/2];
  };
  const hold=async element=>{
    const at=center(element);
    pointer(element,'pointerdown',...at);
    await wait(()=>document.body.hasAttribute('data-picking-group') && !controls.hidden,'could not hold object');
    pointer(element,'pointerup',...at);
  };
  await wait(()=>triangle() && oval(),'nested group fixture did not render');
  const box=pages.querySelector('[data-journal-text-box]');
  check(getComputedStyle(box).backgroundColor==='rgba(0, 0, 0, 0)','the label obscured the shape underneath');
  await hold(box);
  check(pages.querySelectorAll('[data-group-picked]').length===2,'hold did not select the transparent box and shape');
  pointer(oval(),'pointerdown',...center(oval()));
  pointer(oval(),'pointerup',...center(oval()));
  check(save.textContent==='Save Group (4)' && !save.disabled,'could not select the two groups together');
  save.click();
  check(paths()==='g1 g3,g1 g3,g1 g5,g1 g5','saving discarded the original groups');
  id('group-pick-undo').click();
  check(paths()==='g3,g3,g5,g5','Undo Group discarded the original groups');
  check(editor.commands.redo() && paths()==='g1 g3,g1 g3,g1 g5,g1 g5','redo did not restore the combined group');
  editor.commands.setContent(editor.getHTML());
  await wait(()=>triangle().dataset.journalGroup==='g1 g3','nested groups did not survive reopening');
  await hold(oval());
  check(ungroup.textContent==='Ungroup Outer Layer' && pages.querySelectorAll('[data-group-picked]').length===4,
    'outer group did not select as one unit');
  ungroup.click();
  check(paths()==='g3,g3,g5,g5','ungroup did not restore the original groups');
  id('group-pick-undo').click();
  check(paths()==='g1 g3,g1 g3,g1 g5,g1 g5','Undo Ungroup did not restore the outer layer');
}

async function checkTableLayout(){
  const id=name=>document.getElementById(name),pages=id('picture-sheets');
  const editor=document.querySelector('.tiptap').editor,root=editor.view.dom;
  const menu=id('choice-menu');
  const check=(value,message)=>{if(!value)throw Error('Table layout: '+message);};
  const wait=async(test,message)=>{
    for(let i=0;i<140 && !test();i++)await new Promise(r=>setTimeout(r,12));
    check(test(),message);
  };
  const option=label=>[...menu.querySelectorAll('button')].find(b=>b.getAttribute('aria-label')===label);
  const pick=async label=>{
    await wait(()=>!menu.hidden && option(label),'missing menu option '+label);
    option(label).click();
  };
  const formatted=Array.from({length:112},(_,i)=>'word'+(i+1)).join(' ');
  const table='<table data-journal-anchor="1 340 176"><tr><td colwidth="150"><p>One</p></td><td colwidth="100"><p>Two</p></td></tr>'+
    '<tr><td colwidth="150"><p>Three</p></td><td colwidth="100"><p>Four</p></td></tr></table>';
  window.setJournalPage({width:612,height:792,margin:48});
  editor.commands.setContent('<h1>Journal layout</h1><p>'+formatted+'</p>'+table);
  id('pages-view').click();
  const placed=()=>pages.querySelector('.journal-placed-table');
  const pieces=()=>[...pages.querySelectorAll('.journal-band p')].filter(p=>p.textContent.includes('word'));
  await wait(()=>placed() && pieces().length>1,'fixture did not wrap around a table');
  const selectTable=()=>{
    const cell=root.querySelector('td p');
    editor.commands.setTextSelection(editor.view.posAtDOM(cell,0));
    if(id('table-tools').hidden)id('table-tools-toggle').click();
  };
  const open=()=>{selectTable();id('table-layout').click();};
  open();await pick('Keep Paragraphs Together');
  await wait(()=>placed()?.dataset.journalKeepParagraphs==='true' && pieces().length===1,'paragraph split beside a protected table');
  check(pieces()[0].textContent===formatted,'keeping the paragraph together changed its content');
  open();await pick('Allow Paragraph Splits');
  await wait(()=>pieces().length>1,'allowing splits did not restore wrapping');

  open();await pick('Text wrapping…');await pick('Text on left');
  await wait(()=>placed()?.dataset.journalFlow==='text-left','left-only wrapping did not save');
  const sideGap=()=>{
    const table=placed().getBoundingClientRect(),sheet=placed().closest('.journal-sheet');
    const scale=sheet.getBoundingClientRect().width/816;
    const beside=pieces().map(p=>p.getBoundingClientRect()).filter(r=>r.top<table.bottom && r.bottom>table.top);
    check(beside.length>0,'fixture did not put any text beside the table');
    check(beside.every(r=>r.right<=table.left+.5),'text appeared on the blocked side');
    return (table.left-Math.max(...beside.map(r=>r.right)))/scale;
  };
  open();await pick('Space Around Table…');await pick('Roomy');
  await wait(()=>placed()?.dataset.journalGap==='roomy','roomy spacing not saved');
  check(Math.abs(sideGap()-20)<1,'wrong clearance at the table edge');
  const cell=index=>placed().querySelectorAll('td')[index];
  const inset=index=>cell(index).firstElementChild.getBoundingClientRect().top-cell(index).getBoundingClientRect().top;
  const oldInset=inset(0),neighborInset=inset(1);
  open();await pick('Cell Padding…');
  const padding=id('table-size-panel');
  const applyPadding=()=>padding.querySelector('[type=submit]').click();
  check(!padding.hidden && !id('table-padding-fields').hidden,'Cell Padding panel did not open');
  padding.elements['pad-top'].value='0';padding.elements['pad-left'].value='8';
  applyPadding();
  await wait(()=>cell(0).dataset.journalCellPadding==='0 5.25 5.25 8','cell padding did not save');
  check(inset(0)<oldInset-5,'cell padding did not bring the first paragraph closer to the top edge');
  check(getComputedStyle(cell(0)).paddingTop==='0px','top cell padding is not zero');
  check(inset(1)===neighborInset && !cell(1).hasAttribute('data-journal-cell-padding'),
    'editing one cell changed its neighbor');
  check(Math.abs(sideGap()-20)<1,'inside padding changed outside clearance');

  selectTable();id('select-row').click();id('table-layout').click();await pick('Cell Padding…');
  check(id('table-size-title').textContent.includes('2 cells'),'selected row scope is missing');
  check(padding.elements['pad-top'].value==='' && padding.elements['pad-left'].value==='',
    'different padding values were replaced in the form');
  padding.elements['pad-top'].value='2';applyPadding();
  await wait(()=>cell(0).dataset.journalCellPadding==='2 5.25 5.25 8' &&
    cell(1).dataset.journalCellPadding==='2 5.25 5.25 5.25','row padding lost distinct left insets');
  check(!cell(2).hasAttribute('data-journal-cell-padding'),'row padding changed another row');
  editor.commands.undo();
  await wait(()=>cell(0).dataset.journalCellPadding==='0 5.25 5.25 8' &&
    !cell(1).hasAttribute('data-journal-cell-padding'),'undo did not restore the cell padding');
  open();await pick('Space Around Table…');await pick('Tight');
  await wait(()=>placed()?.dataset.journalGap==='tight','tight spacing not saved');
  check(Math.abs(sideGap()-3)<1,'tight spacing did not reduce the gap');
  check(cell(0).dataset.journalCellPadding==='0 5.25 5.25 8','outside clearance changed cell padding');

  open();await pick('Text wrapping…');await pick('Top and bottom');
  await wait(()=>placed()?.dataset.journalFlow==='top-bottom','top and bottom wrapping did not save');
  const t=placed().getBoundingClientRect();
  for(const p of pieces()){
    const r=p.getBoundingClientRect();
    check(r.bottom<=t.top+.5 || r.top>=t.bottom-.5,'top and bottom allowed text beside the table');
  }
  open();await pick('Alignment…');await pick('Position table on page — top right');
  await wait(()=>placed()?.style.left==='502px' && placed()?.style.top==='64px','page alignment did not use the table dimensions');
  open();await pick('Exact position…');
  const form=id('picture-position');
  await wait(()=>!form.hidden && form.getAttribute('aria-label')==='Exact table position','table position form did not open');
  form.elements.left.value='2';form.elements.top.value='2';
  form.dispatchEvent(new Event('submit',{bubbles:true,cancelable:true}));
  await wait(()=>placed()?.dataset.journalAnchor==='1 192 192','the table did not move to the exact coordinates');
  const saved=editor.getHTML();
  const print=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+saved+'</body>'),'text/html');
  const printed=print.querySelector('.journal-placed-table');
  check(printed?.style.top==='192px' && printed.dataset.journalFlow==='top-bottom' &&
    printed.dataset.journalGap==='tight','print did not use the saved alignment, wrapping and space');
  const [printedCell,printedNeighbor]=printed.querySelectorAll('td');
  check(printedCell.dataset.journalCellPadding==='0 5.25 5.25 8' &&
    printedCell.style.getPropertyValue('--journal-cell-padding')==='0pt 5.25pt 5.25pt 8pt' &&
    !printedNeighbor.hasAttribute('data-journal-cell-padding'),'print lost per-cell padding');

  editor.commands.setContent(saved);
  await wait(()=>placed()?.dataset.journalGap==='tight' && placed()?.dataset.journalFlow==='top-bottom','table layout did not survive reopening');
  check(cell(0).dataset.journalCellPadding==='0 5.25 5.25 8' && !cell(1).hasAttribute('data-journal-cell-padding'),
    'reopening changed which cell had padding');
  open();await pick('Text wrapping…');await pick('In text flow');
  await wait(()=>!placed() && pages.querySelector('.journal-band table'),'returning to text flow kept the page anchor');

  const cellText='leftleftleftleft';
  editor.commands.setContent('<p>Before the table</p><table data-journal-anchor="1 340 176" data-journal-cell-padding="8 5.25 5.25 5.25">'+
    '<tr><td colwidth="76" style="text-align:center" data-journal-cell-padding="8 5.25 5.25 8">'+
    '<p>'+cellText+'</p></td><td colwidth="77"><p>Neighbor</p></td></tr></table>');
  await wait(()=>placed()?.querySelector('p')?.textContent===cellText,'narrow reset fixture did not render');
  const rect=cell(0).getBoundingClientRect(),style=getComputedStyle(cell(0));
  const zoom=placed().closest('.journal-sheet').getBoundingClientRect().width/816;
  const range=document.createRange();
  range.selectNodeContents(cell(0).firstElementChild);
  const lines=[...range.getClientRects()];
  check(lines.length>1 && lines.every(line=>
    line.left>=rect.left+parseFloat(style.paddingLeft)*zoom-.5 &&
    line.right<=rect.right-parseFloat(style.paddingRight)*zoom+.5),
    'the long centered string did not wrap inside its padding');
  open();await pick('Cell Padding…');
  padding.elements['pad-left'].value='55';applyPadding();
  check(!padding.hidden && id('table-size-error').textContent.includes('leave room for text'),
    'large horizontal padding should leave the form open with guidance');
  check(cell(0).dataset.journalCellPadding==='8 5.25 5.25 8','oversized padding was saved');
  id('table-padding-reset').click();
  await wait(()=>cell(0).dataset.journalCellPadding==='5.25 5.25 5.25 5.25','selected reset did not restore normal padding');
  check(!cell(1).hasAttribute('data-journal-cell-padding') && placed().dataset.journalCellPadding==='8 5.25 5.25 5.25',
    'selected reset changed the neighboring cell or table default');
  selectTable();id('select-row').click();id('table-layout').click();await pick('Cell Padding…');
  id('table-padding-reset').click();
  const resetHtml=editor.getHTML();
  check(!resetHtml.includes('data-journal-cell-padding') && resetHtml.includes('data-journal-anchor'),
    'resetting the whole table did not clear its legacy padding while keeping its anchor');
  editor.commands.undo();
  check(editor.getHTML().includes('data-journal-cell-padding="8 5.25 5.25 5.25"'),'whole table reset did not undo');

  const chart=document.createElement('canvas');chart.width=40;chart.height=36;
  editor.commands.setContent('<p><img width="250" src="'+chart.toDataURL()+
    '" data-journal-anchor="1 340 176" data-journal-flow="square"></p><p>'+formatted+'</p>');
  const image=root.querySelector('img[src]');
  await image.decode();editor.commands.setNodeSelection(editor.view.posAtDOM(image,0));
  id('image-size').click();await pick('Text spacing…');await pick('Roomy');
  await wait(()=>pages.querySelector('img[data-journal-gap="roomy"]'),'picture spacing did not render');
  const picture=pages.querySelector('img[data-journal-gap="roomy"]').getBoundingClientRect();
  const sheet=pages.querySelector('.journal-sheet'),scale=sheet.getBoundingClientRect().width/816;
  const beside=pieces().map(p=>p.getBoundingClientRect()).filter(r=>r.top<picture.bottom && r.bottom>picture.top);
  check(beside.some(r=>Math.abs((picture.left-r.right)/scale-20)<1),'picture spacing did not change text clearance');
}

async function checkPictureZoom(){
  const id=name=>document.getElementById(name);
  const check=(ok,reason)=>{if(!ok)throw Error(reason);};
  const editor=document.querySelector('.tiptap').editor;
  const bitmap=document.createElement('canvas');bitmap.width=40;bitmap.height=26;
  editor.commands.setContent('<p><img width="460" alt="Chart" src="'+bitmap.toDataURL()+'"></p>');
  await editor.view.dom.querySelector('img[src]').decode();
  const saved=editor.getHTML(),compact=innerWidth<520;
  const setZoom=value=>{
    const input=id(compact?'compact-zoom':'view-zoom');
    input.value=String(value);
    input.dispatchEvent(new Event(compact?'change':'input',{bubbles:true}));
  };
  const wait=async fn=>{
    for(let i=0;i<100 && !fn();i++)await new Promise(r=>setTimeout(r,12));
    check(fn(),'Timed out waiting for the chart preview');
  };
  const values=compact?[100,150,200,250]:[100,150,180,230];
  for(const view of ['Write','Pages']){
    const pages=view==='Pages';
    if(pages){
      id('pages-view').click();
      await wait(()=>id('picture-sheets').querySelector('img[src]'));
    }
    const viewport=id(pages?'picture-sheets':'canvas');
    const surface=viewport.querySelector(pages?'.journal-sheet':'.writing-surface');
    const chart=surface.querySelector('img[src]');
    setZoom(100);
    const pageWidth=surface.getBoundingClientRect().width;
    const chartWidth=chart.getBoundingClientRect().width;
    const chartHeight=chart.getBoundingClientRect().height;
    for(const value of values.slice(1)){
      if(compact)setZoom(value);
      else for(let step=Number(id('zoom-value').textContent.slice(0,-1));step<value;step+=10)id('zoom-in').click();
      check(id('zoom-value').textContent===value+'%',view+' zoom readout '+value);
      const scale=value/100;
      const rect=chart.getBoundingClientRect();
      check(Math.abs(rect.width/chartWidth-scale)<.01 &&
        Math.abs(rect.height/chartHeight-scale)<.01,
        view+' chart failed to magnify at '+value+'%');
      check(Math.abs(surface.getBoundingClientRect().width-pageWidth*scale)<1,view+' page failed to magnify at '+value+'%');
    }
    check(viewport.scrollWidth>viewport.clientWidth,'Zoomed '+view+' could not scroll horizontally');
    const scrollBar=id('journal-horizontal-scroll');
    await wait(()=>!scrollBar.hidden && scrollBar.getAttribute('aria-controls')===viewport.id);
    scrollBar.value=scrollBar.max;
    scrollBar.dispatchEvent(new Event('input',{bubbles:true}));
    check(Math.abs(viewport.scrollLeft-(viewport.scrollWidth-viewport.clientWidth))<1,
      'The horizontal scrollbar did not reach the end in '+view);
    check(chart.getBoundingClientRect().right<=viewport.getBoundingClientRect().right+1,'Right edge of the '+view+' chart is unreachable');
    viewport.scrollLeft=0;
    await wait(()=>Number(scrollBar.value)===0);
    id('zoom-value').click();
    await wait(()=>scrollBar.hidden);
    check(editor.getHTML()===saved,'Zoom changed the saved picture');
  }

  editor.commands.setContent('<h1>Page heading</h1>'+'<p>Line in the Journal</p>'.repeat(19)+
    '<table><tr><td><p>End cell</p></td><td><p>Another cell</p></td></tr></table>');
  const viewport=id('picture-sheets');
  await wait(()=>viewport.querySelector('td'));
  setZoom(compact?75:70);
  const cell=viewport.querySelector('td'),paper=cell.closest('.journal-sheet'),frame=paper.parentElement;
  const heading=paper.querySelector('h1');
  const checkScroll=()=>{
    viewport.scrollTop=0;viewport.scrollLeft=0;
    const headingTop=heading.getBoundingClientRect().top;
    cell.scrollIntoView({block:'center'});
    check(viewport.scrollTop>10,'Revealing the bottom cell did not scroll the document');
    check(frame.scrollTop===0 && paper.scrollTop===0,'Paper scrolled separately from the document');
    viewport.scrollTop=0;
    check(Math.abs(heading.getBoundingClientRect().top-headingTop)<1 &&
      heading.getBoundingClientRect().top>=viewport.getBoundingClientRect().top,
      'Scrolling back to the top left the heading clipped');
  };
  checkScroll();
  // Exercise the CSS fallback used when overflow: clip is unavailable.
  for(const element of [frame,paper])Object.assign(element.style,{overflow:'visible',clipPath:'inset(0)'});
  checkScroll();
  id('write-view').click();
}

async function checkViewControls() {
  const id = name => document.getElementById(name);
  const check = (ok, reason) => { if (!ok) throw Error(reason); };
  const editor = document.querySelector('.tiptap').editor;
  const visible = node => node.getClientRects().length > 0;
  const waitFor = async predicate => {
    for (let i = 0; i < 150 && !predicate(); i++) await new Promise(resolve => setTimeout(resolve,15));
    check(predicate(), 'timed out waiting for page layout');
  };
  const change = (node, type) => node.dispatchEvent(new Event(type,{bubbles:true}));
  const compact = window.innerWidth < 520;
  window.setJournalPage({title:'Measurements',width:612,height:792,margin:48});
  editor.commands.setContent('<p>Alpha Beta</p><table><tr><td><p>Cell</p></td><td><p>Next</p></td></tr></table>');
  check(!visible(id('horizontal-ruler')) && !visible(id('vertical-ruler')), 'rulers should start closed');
  check(visible(id('zoom-tools')) === !compact, 'zoom slider width adaptation');
  const bridge=window.Journal,messages=[];
  window.Journal={postMessage:message=>messages.push(JSON.parse(message))};
  check(!id('tools').contains(id('page-setup')),'Page Setup still occupies top toolbar space');
  id('view-options').click();
  check(visible(id('page-setup')),'Page Setup is missing from View settings');
  id('page-setup').click();
  check(messages.some(message=>message.pageSetup) && id('status-panel').hidden,'Page Setup did not open from the bottom menu');
  window.Journal=bridge;

  const tip=id('tip'),tool=id('copy'),controls=id('status-actions');
  const hover=()=>tool.dispatchEvent(new PointerEvent('pointerover',{bubbles:true,pointerType:'mouse'}));
  const actionsLeft=controls.getBoundingClientRect().left;
  hover();
  const label=tip.getBoundingClientRect(),button=tool.getBoundingClientRect();
  check(!tip.hidden && tip.textContent==='Copy' && label.top>=id('tools').getBoundingClientRect().bottom+10,'tool description should appear below the toolbar');
  check(label.left<=button.right && controls.getBoundingClientRect().left===actionsLeft,'help moved away from the icon or shifted the status controls');
  id('view-options').dispatchEvent(new PointerEvent('pointerover',{bubbles:true,pointerType:'mouse'}));
  check(tip.getBoundingClientRect().bottom<=id('status').getBoundingClientRect().top-10,'status tool description should stay above the bottom edge');
  if(innerWidth>=960)check(getComputedStyle(id('status-summary')).visibility==='visible','wide status bar hid the document counts');
  id('view-options').click();id('tool-descriptions').click();hover();
  check(tip.hidden && window.journalSnapshot().position.view.descriptions===false,'tool descriptions can be disabled');
  id('tool-descriptions').click();hover();check(!tip.hidden,'re-enable tool descriptions');
  check(visible(id('compact-options')) === compact, 'compact view menu');
  id('ruler-x').click(); check(visible(id('horizontal-ruler')) && !visible(id('vertical-ruler')), 'horizontal only');
  id('ruler-y').click(); check(visible(id('vertical-ruler')), 'vertical ruler did not open');
  id('writing-language').value='fr'; change(id('writing-language'),'change');
  check(document.documentElement.lang==='fr','writing language');
  id('check-spelling').click();check(!editor.view.dom.spellcheck,'spelling toggle');
  id('close-status').click();
  if(compact){
    id('view-options').click();id('compact-zoom').value='150';change(id('compact-zoom'),'change');id('close-status').click();
  }else{
    id('view-zoom').value='150';change(id('view-zoom'),'input');
  }
  check(id('zoom-value').textContent==='150%','zoom readout');
  const savedView=window.journalSnapshot().position.view;
  check(savedView.horizontal && savedView.vertical,'ruler preferences');
  editor.commands.setTextSelection(6);editor.view.focus();
  const tab=()=>editor.view.dom.dispatchEvent(new KeyboardEvent('keydown',{key:'Tab',keyCode:9,bubbles:true,cancelable:true}));
  tab();
  check(editor.getHTML().includes('data-journal-tab="true"'),'Tab inserts a tab stop');
  const tabbed=editor.getHTML();
  editor.commands.setContent(tabbed);
  check(editor.getHTML()===tabbed,'tab stop survived reopening');
  const cell=editor.view.dom.querySelector('td p');editor.commands.setTextSelection(editor.view.posAtDOM(cell,0));tab();
  check(editor.isActive('table') && editor.view.dom.querySelectorAll('[data-journal-tab]').length===1,'Tab in a table navigates');
  id('pages-view').click();await waitFor(()=>!!document.querySelector('.picture-page .journal-sheet'));
  const sheet=document.querySelector('.picture-page .journal-sheet');
  await waitFor(()=>id('page-count').textContent==='Page 1 of 1');
  check(visible(id('page-count')) && !document.querySelector('.picture-page>span'),
    'a single-page note should show only the status bar page label');
  check(Math.abs(sheet.getBoundingClientRect().width-816*1.5)<1,'page zoom should be absolute');
  const b=sheet.getBoundingClientRect();
  const tabSpan=sheet.querySelector('[data-journal-tab]'),p=tabSpan.closest('p').getBoundingClientRect();
  check(Math.abs((tabSpan.getBoundingClientRect().right-p.left)/1.5/48-Math.round((tabSpan.getBoundingClientRect().right-p.left)/1.5/48))<.03, 'tab stops use half inches');
  check(editor.getHTML()===tabbed && b.width>0,'zoom changed document');
  id('review-document').click();check(id('access-results').textContent.includes('Table has no header cells'),'table accessibility finding');
  id('close-status').click();id('focus-view').click();check(!visible(id('tools')) && id('focus-view').textContent==='Exit focus','focus entry');
  document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
  check(visible(id('tools')),'escape from focus');
  const imageCanvas=document.createElement('canvas');imageCanvas.width=4;imageCanvas.height=3;
  editor.commands.setContent('<p><img src="'+imageCanvas.toDataURL()+'" width="70" data-journal-anchor="1 96 64"></p>');
  await editor.view.dom.querySelector('img[src]').decode();
  await waitFor(()=>!!pagesImage());
  function pagesImage(){return document.querySelector('.picture-page img[data-journal-anchor]');}
  const area=id('picture-sheets'),image=pagesImage();
  area.setPointerCapture=()=>{};
  const rect=image.getBoundingClientRect(),x=rect.left+10,y=rect.top+10;
  const pointer=(target,type,px,py)=>target.dispatchEvent(new PointerEvent(type,{pointerId:1,isPrimary:true,button:0,pointerType:'mouse',bubbles:true,cancelable:true,clientX:px,clientY:py}));
  pointer(image,'pointerdown',x,y);pointer(window,'pointermove',x+30,y+15);pointer(window,'pointerup',x+30,y+15);
  const coords=editor.view.dom.querySelector('img[src]').dataset.journalAnchor.split(' ').map(Number);
  check(Math.abs(coords[1]-116)<.1 && Math.abs(coords[2]-74)<.1,'150% drag stores coordinates in page units');
  id('undo').click();await waitFor(()=>pagesImage()?.dataset.journalAnchor==='1 96 64');
  id('zoom-value').click();
  check(document.querySelector('.picture-page .journal-sheet').getBoundingClientRect().width<=id('picture-sheets').clientWidth,'fit width');
  id('write-view').click();
  id('view-options').click();id('ruler-x').click();id('ruler-y').click();id('close-status').click();
  check(!visible(id('horizontal-ruler')) && !visible(id('vertical-ruler')),'rulers can be hidden');
}

async function checkRulerEditing(){
  const editor=document.querySelector('.tiptap').editor, id=n=>document.getElementById(n);
  const check=(v,m)=>{if(!v)throw Error('Ruler: '+m);};
  const wait=async(f,m)=>{for(let i=0;i<40;i++){if(f())return;await new Promise(resolve=>setTimeout(resolve,12));}throw Error('Ruler: '+m);};
  const fixture='<h1>Page heading</h1><p>Lead<span data-journal-tab="true">\t</span>column</p><p>Unaffected</p>';
  window.setJournalPage({title:'Saved name',width:612,height:792,margin:48});
  editor.commands.setContent(fixture);
  const p=editor.view.dom.querySelector('p');editor.commands.setTextSelection(editor.view.posAtDOM(p,0)+1);
  id('view-options').click();id('ruler-x').click();id('ruler-y').click();id('close-status').click();
  const marker=n=>document.querySelector('[data-marker="'+n+'"]');
  const center=n=>{const b=n.getBoundingClientRect();return [b.left+b.width/2,b.top+b.height/2];};
  const send=(node,type,x,y)=>node.dispatchEvent(new PointerEvent(type,{pointerId:11,isPrimary:true,button:0,pointerType:'mouse',bubbles:true,cancelable:true,clientX:x,clientY:y}));
  const gesture=(node,x,y,dx=0,dy=0)=>{send(node,'pointerdown',x,y);send(window,'pointermove',x+dx,y+dy);send(window,'pointerup',x+dx,y+dy);};
  await wait(()=>marker('left-0'),'write margin missing');
  const ruler=id('horizontal-ruler'),base=center(marker('left-0'))[0],y=ruler.getBoundingClientRect().top+21;
  for(const key of ['first','hanging','indent','end']){
    const b=marker(key);
    check(document.elementFromPoint(...center(b))?.closest('button')===b,key+' handle is obscured');
  }
  check(document.elementFromPoint(base-12,y)?.closest('button')===marker('left-0'),'shaded margin edge is obscured');
  gesture(ruler,base+114,y);
  await wait(()=>marker('tab-114'),'click did not set left tab');
  const last=editor.view.dom.querySelector('p:last-child');
  const width=()=>{const block=editor.view.dom.querySelector('p');return block.querySelector('[data-journal-tab]').getBoundingClientRect().right-block.getBoundingClientRect().left;};
  await wait(()=>Math.abs(width()-114)<1,'text did not align with clicked stop: '+width());
  check(!last.dataset.journalStops,'unselected paragraph changed');
  gesture(marker('tab-114'),...center(marker('tab-114')),36,0);
  await wait(()=>marker('tab-150') && Math.abs(width()-150)<1,'dragging stop did not move text');
  const charBefore=editor.getText();
  for(const [key,dx,attribute,expect] of [['indent',24,'indent',24],['first',12,'firstIndent',12],['hanging',6,'firstIndent',6],['end',-12,'rightIndent',12]]){
    gesture(marker(key),...center(marker(key)),dx,0);
    await wait(()=>editor.getAttributes('paragraph')[attribute]===expect,key+' drag failed');
    await new Promise(resolve=>setTimeout(resolve,20));
  }
  const serialized=editor.getHTML();editor.commands.setContent(serialized);
  check(editor.getHTML()===serialized && editor.getText()===charBefore,'reopen changed formatting or text');
  const pp=editor.view.dom.querySelector('p');editor.commands.setTextSelection(editor.view.posAtDOM(pp,0)+1);
  id('pages-view').click();
  await wait(()=>marker('left-0') && document.querySelector('.picture-page [data-journal-stops]'),'pages or handle missing');
  const sheet=()=>document.querySelector('.picture-page .journal-sheet');
  const scale=()=>sheet().getBoundingClientRect().width/816;
  const band=()=>sheet().querySelector('.journal-band');
  for(const [key,dx,dy,prop,target] of [['left-0',32,0,'left',96],['top-1',0,32,'top',96]]){
    await wait(()=>marker(key),key+' missing');
    gesture(marker(key),...center(marker(key)),dx*scale(),dy*scale());
    await wait(()=>Math.abs(parseFloat(band().style[prop])-target)<.1,key+' page margin did not reflow: '+band().style[prop]);
  }
  const area=id('picture-sheets');
  const printed=()=>new DOMParser().parseFromString(window.journalPrintablePages('<body>'+editor.getHTML()+'</body>'),'text/html');
  check(printed().querySelector('.journal-band').style.left==='96px' && printed().querySelector('.journal-band').style.top==='96px','print margins differ');
  const pageBlock=sheet().querySelector('[data-journal-stops]'),span=pageBlock.querySelector('[data-journal-tab]');
  check(Math.abs((span.getBoundingClientRect().right-pageBlock.getBoundingClientRect().left)/scale()+30-150)<1,'printed tab alignment');
  const widthBefore=parseFloat(band().style.width);
  gesture(marker('right-0'),...center(marker('right-0')),-24*scale(),0);
  await wait(()=>Math.abs(parseFloat(band().style.width)-widthBefore+26)<.1,'right margin');
  area.scrollTop=area.scrollHeight;
  await wait(()=>marker('bottom-1'),'bottom margin missing');
  const bottom=marker('bottom-1'),beforeBottom=center(bottom)[1];
  gesture(bottom,...center(bottom),0,-24*scale());
  await wait(()=>Math.abs((beforeBottom-center(marker('bottom-1'))[1])/scale()-26)<1,'bottom margin');
  area.scrollTop=0;await wait(()=>marker('tab-150'),'tab missing after page scroll');
  const tab=marker('tab-150');gesture(tab,...center(tab),0,60);
  await wait(()=>!editor.getHTML().includes('data-journal-stops'),'drag-off did not remove tab');
  id('undo').click();await wait(()=>editor.getHTML().includes('data-journal-stops="150"'),'undo tab removal');
  window.setJournalPage({title:'Renamed file',width:612,height:792,margin:48});
  check(sheet().querySelector('h1').textContent==='Page heading','renaming changed the heading');
  id('write-view').click();
  editor.commands.setTextSelection({from:1,to:13});editor.commands.insertContent('New heading');
  check(!editor.getHTML().includes('Page heading') && editor.view.dom.querySelector('h1').textContent==='New heading','heading edit');
}

async function checkPictureWrapping(){
  const editor=document.querySelector('.tiptap').editor,id=n=>document.getElementById(n);
  const check=(value,reason)=>{if(!value)throw Error('Wrapping: '+reason);};
  const wait=async(f,m)=>{for(let i=0;i<90;i++){if(f())return;await new Promise(r=>setTimeout(r,12));}check(false,m);};
  const c=document.createElement('canvas');c.width=340;c.height=210;
  const ctx=c.getContext('2d');ctx.fillStyle='#222';
  ctx.fillRect(38,10,264,190);ctx.clearRect(78,40,184,130);
  const src=c.toDataURL();
  const words=Array.from({length:195},(_,i)=>'w'+i).join(' ');
  const content='<p>'+words+'</p><p><img width="340" alt="Open frame" src="'+src+'" data-journal-anchor="1 235 120"></p>';
  window.setJournalPage({width:612,height:792,margin:48});editor.commands.setContent(content);
  await editor.view.dom.querySelector('img[src]').decode();
  id('pages-view').click();
  const sheet=()=>document.querySelector('.picture-page .journal-sheet');
  await wait(()=>sheet()?.querySelector('img[src]'),'missing picture');
  const labels=['Square','Tight','Through','Top and bottom','Behind text','In front of text','In line with text'];
  const modes=['square','tight','through','top-bottom','behind','front','inline'];
  function inspect(page){
    const image=page.querySelector('img[src]'),ir=image.getBoundingClientRect();
    const scale=page.getBoundingClientRect().width/816;
    const words=[];
    for(const block of page.querySelectorAll('.journal-band p')){
      const walker=document.createTreeWalker(block,NodeFilter.SHOW_TEXT);
      for(let n=walker.nextNode();n;n=walker.nextNode()){
        for(const m of n.textContent.matchAll(/w\d+/g)){
          const range=new Range();range.setStart(n,m.index);range.setEnd(n,m.index+m[0].length);
          const b=range.getBoundingClientRect();
          words.push({x:(b.left-ir.left)/scale,y:(b.top-ir.top)/scale,right:(b.right-ir.left)/scale,bottom:(b.bottom-ir.top)/scale});
        }
      }
    }
    return words;
  }
  async function openPicker(){
    const element=editor.view.dom.querySelector('img[src]');
    editor.commands.setNodeSelection(editor.view.posAtDOM(element,0));
    id('image-size').click();
    [...id('choice-menu').children].find(b=>b.textContent==='Text wrapping…').click();
    check([...id('choice-menu').children].map(b=>b.textContent).join('|')===labels.join('|'),'seven labelled choices');
  }
  for(const [i,mode] of modes.entries()){
    await openPicker();id('choice-menu').children[i].click();
    const pinned=mode!=='inline';
    await wait(()=>pinned?sheet()?.querySelector('img[src]')?.dataset.journalFlow===mode:sheet()?.querySelector('.journal-band img'),'picker did not apply '+mode);
    const pic=sheet().querySelector('img[src]'),wordsNow=inspect(sheet());
    const selected=editor.view.dom.querySelector('img[src]');
    check(pinned===!!selected.dataset.journalAnchor,mode+' anchor');
    if(pinned){
      const saved=editor.getHTML();
      const print=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+saved+'</body>'),'text/html');
      const layouts=root=>[...root.querySelectorAll('.journal-band')].map(b=>[b.style.top,b.style.left,b.style.width,b.textContent]);
      check(JSON.stringify(layouts(print))===JSON.stringify(layouts(id('picture-sheets'))),'preview/print geometry differs: '+mode);
      check(print.querySelector('img[src]').dataset.journalFlow===mode,'print style '+mode);
      check([...id('picture-sheets').querySelectorAll('.journal-band')].map(b=>b.textContent).join('')===words,'missing or repeated text: '+mode);
    }
    const middle=wordsNow.filter(b=>b.y>50 && b.bottom<160);
    if(mode==='square'){
      check(middle.some(b=>b.right<0) && middle.some(b=>b.x>340),'square needs words on both sides');
      check(middle.every(b=>b.right<=0 || b.x>=340),'square entered bounding box');
    }
    if(mode==='tight'){
      check(middle.some(b=>(b.x>=0 && b.right<38) || (b.x>302 && b.x<340) || (b.right>0 && b.right<38)),'tight did not use outer transparent pixels');
      check(middle.every(b=>b.right<=38 || b.x>=302),'tight entered interior opening');
    }
    if(mode==='through')check(middle.some(b=>b.x>=78 && b.right<=262),'through did not fill transparent opening');
    if(mode==='top-bottom')check(!wordsNow.some(b=>b.y<210 && b.bottom>0),'text beside top-and-bottom picture');
    if(['behind','front'].includes(mode)){
      check(middle.some(b=>b.x>=0 && b.right<340),'text should cross layered image');
      const textZ=Number(getComputedStyle(sheet().querySelector('.journal-band')).zIndex);
      check((Number(getComputedStyle(pic).zIndex)>textZ)===(mode==='front'),'layer order');
    }
    if(mode==='inline')check(!selected.dataset.journalFlow && !selected.dataset.journalAnchor,'inline restores text flow');
  }
  // Switching an inline picture to a floating style keeps its current page.
  await openPicker();id('choice-menu').children[0].click();
  await wait(()=>sheet()?.querySelector('img[src]')?.dataset.journalFlow==='square','convert inline to floating');
  editor.commands.undo();await wait(()=>!!document.querySelector('.journal-band img'),'undo wrap');
}

async function checkAlignmentControls(){
  const id=name=>document.getElementById(name),editor=document.querySelector('.tiptap').editor,root=editor.view.dom;
  const check=(ok,why)=>{if(!ok)throw Error('Alignment: '+why);};
  const wait=async(fn,why)=>{for(let n=0;n<100;n++){if(fn())return;await new Promise(r=>setTimeout(r,12));}check(false,why);};
  const bitmap=document.createElement('canvas');bitmap.width=40;bitmap.height=24;
  const img='<img width="40" alt="Illustration" src="'+bitmap.toDataURL()+'">';
  const menu=id('choice-menu'),button=id('context-align');
  const selectImage=()=>editor.commands.setNodeSelection(editor.view.posAtDOM(root.querySelector('img[src]'),0));
  const clickLabel=label=>[...menu.children].find(b=>b.textContent===label).click();
  const open=()=>{
    if(editor.isActive('table')){
      if(id('table-tools').hidden)id('table-tools-toggle').click();
      id('cell-align').click();
    }else if(button.getClientRects().length){
      // The Object button opens the object options; Alignment… is one of them.
      button.click();
      if([...menu.children].some(b=>b.textContent==='Alignment…'))clickLabel('Alignment…');
    }else{
      if(id('insert-tools').hidden)id('insert-tools-toggle').click();
      id('image-size').click();clickLabel('Alignment…');
    }
  };
  const table='<table><tr><td><p>'+img+'</p></td><td><p>One<br>Two<br>Three<br>Four<br>Five<br>Six</p></td></tr></table>';
  window.setJournalPage({width:612,height:792,edges:{left:36,right:60,top:24,bottom:48}});
  editor.commands.setContent(table);
  await root.querySelector('img[src]').decode();selectImage();
  const cell=root.querySelector('td');
  let previousTop=-Infinity;
  for(let row=0;row<3;row++){
    let previousLeft=-Infinity,top=0;
    for(let col=0;col<3;col++){
      open();check(menu.children.length===9,'nine grid positions');const option=menu.children[row*3+col];
      option.focus();check(!id('tip').hidden && id('tip').textContent===option.getAttribute('aria-label'),'alignment option help');
      option.click();check(editor.state.selection.node?.type.name==='journalImage','cell lost picture selection');
      const r=root.querySelector('img[src]').getBoundingClientRect();top=r.top;
      check(r.left>previousLeft+1,'horizontal geometry');previousLeft=r.left;
    }
    check(top>previousTop+1,'vertical geometry');previousTop=top;
  }
  open();check(menu.lastElementChild.getAttribute('aria-checked')==='true','checked cell position');
  menu.lastElementChild.click();
  id('pages-view').click();
  await wait(()=>id('picture-sheets').querySelector('td img'),'paged table');
  const paged=id('picture-sheets').querySelector('td');
  check(getComputedStyle(paged).verticalAlign==='bottom' && getComputedStyle(paged).textAlign==='right','paged cell alignment');
  const cellPrint=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+editor.getHTML()+'</body>'),'text/html').querySelector('td');
  check(cellPrint.style.verticalAlign==='bottom' && cellPrint.style.textAlign==='right','printed cell alignment');
  id('write-view').click();
  editor.commands.setContent('<p>Lead '+img+' tail</p><p>Next</p>');
  await root.querySelector('img[src]').decode();selectImage();
  open();clickLabel('Center paragraph');check(root.querySelector('p').style.textAlign==='center','inline paragraph');
  check(!root.querySelector('img[src]').dataset.journalAnchor && editor.state.selection.node?.type.name==='journalImage','inline placement retained');
  const before=editor.getHTML();
  open();clickLabel('Position on page…');
  const rows=['top','middle','bottom'],cols=['left','center','right'];
  for(let i=0;i<9;i++){
    if(i)open();
    menu.children[i].click();
    const pageImage=()=>id('picture-sheets').querySelector('.journal-sheet > img');
    const x=[48,372,696][i%3],y=[32,500,968][Math.floor(i/3)];
    await wait(()=>pageImage()?.dataset.journalAnchor===`1 ${x} ${y}`,'page '+rows[Math.floor(i/3)]+' '+cols[i%3]);
    if(!i){editor.commands.undo();await wait(()=>id('picture-sheets').querySelector('.journal-band img'),'undo page conversion');
      check(editor.getHTML()===before,'undo restored original inline picture');editor.commands.redo();await wait(()=>pageImage(),'redo position');}
  }
  open();check(menu.lastElementChild.getAttribute('aria-checked')==='true','checked page position');menu.lastElementChild.click();
  const pagePrint=new DOMParser().parseFromString(window.journalPrintablePages('<body>'+editor.getHTML()+'</body>'),'text/html').querySelector('.journal-sheet > img');
  check(pagePrint.style.left==='696px' && pagePrint.style.top==='968px','printed page position');
  id('write-view').click();window.setJournalPage({width:612,height:792,margin:48});
}

async function checkPictureBaseline(){
  const editor=document.querySelector('.tiptap').editor,id=n=>document.getElementById(n);
  const bitmap=document.createElement('canvas');bitmap.width=135;bitmap.height=90;
  const body='<p>Before the picture<br>stayed<img alt="Bear" width="135" src="'+bitmap.toDataURL()+'">visible<br>Next line<br>Final line</p>';
  editor.commands.setContent(body);
  const snapshot=editor.getHTML();
  const check=(ok,reason)=>{if(!ok)throw Error('Inline baseline: '+reason);};
  function inspect(block){
    const picture=block.querySelector('img[src]'),box=picture.getBoundingClientRect();
    const words=[...block.childNodes].filter(n=>n.nodeType===3);
    const rect=n=>{const range=document.createRange();range.selectNodeContents(n);return range.getBoundingClientRect();};
    const [before,left,right,next,final]=words.map(rect);
    check(left.right<=box.left+1 && right.left>=box.right-1 && Math.abs(left.top-right.top)<1,'words on both sides of image');
    check(Math.abs(box.bottom-right.bottom)<right.height*.32 && box.top<right.top-right.height,'picture should rest on the text baseline');
    check(Math.abs((next.top-right.top)-(final.top-next.top))<1.5,'extra spacing after picture');
    check(box.top>=before.bottom-1,'previous line overlaps the picture');
  }
  await editor.view.dom.querySelector('img[src]').decode();
  function checkHandle(picture){
    const handle=id('inline-picture-handle'),r=handle.getBoundingClientRect(),b=picture.getBoundingClientRect();
    const hit=box=>document.elementFromPoint(box.left+box.width/2,box.top+box.height/2)?.closest('button');
    check(Math.abs(r.bottom-b.bottom)<1 && r.left>=b.left && r.left-b.left<17,'move handle should sit on the leading baseline');
    check(hit(r)===handle,'baseline move handle is obscured');
    const corner=id('picture-frame').querySelector('[data-corner="sw"]');
    check(hit(corner.getBoundingClientRect())===corner,'bottom-left resize grip is obscured');
  }
  const original=editor.view.dom.querySelector('img[src]');
  editor.commands.setNodeSelection(editor.view.posAtDOM(original,0));await new Promise(r=>setTimeout(r,25));
  inspect(editor.view.dom.querySelector('p'));checkHandle(original);
  for(let i=0;i<2;i++){
    id('paragraph-tools-toggle').click();
    const b=original.getBoundingClientRect(),frame=id('picture-frame');
    for(let n=0;n<60 && Math.abs(frame.getBoundingClientRect().top-b.top)>1;n++)await new Promise(r=>setTimeout(r,12));
    check(Math.abs(frame.getBoundingClientRect().top-b.top)<1,'selection frame drifted when a toolbar row changed');
    checkHandle(original);
  }
  id('pages-view').click();
  let block;
  for(let n=0;n<100;n++){
    block=id('picture-sheets').querySelector('.journal-band p');if(block?.querySelector('img[src]'))break;
    await new Promise(r=>setTimeout(r,12));
  }
  inspect(block);checkHandle(block.querySelector('img[src]'));
  const html=window.journalPrintablePages('<html><body>'+snapshot+'</body></html>');
  const frame=document.createElement('iframe');
  frame.style.cssText='position:fixed;left:-2000px;width:1000px;height:1000px;visibility:hidden';
  const loaded=new Promise(r=>frame.onload=r);frame.srcdoc=html;document.body.append(frame);await loaded;
  const printed=frame.contentDocument.querySelector('.journal-band p');await printed.querySelector('img[src]').decode();inspect(printed);frame.remove();
  check(editor.getHTML()===snapshot,'layout changed the saved paragraph');
  id('write-view').click();
}

async function checkPicturePaste(){
  const editor=document.querySelector('.tiptap').editor, pane=editor.view.dom;
  const id=n=>document.getElementById(n),check=(ok,message)=>{if(!ok)throw Error('Clipboard: '+message);};
  const oldBridge=window.Journal,requests=[];
  window.Journal={postMessage:message=>{const r=JSON.parse(message);if(r.paste)requests.push(r.paste);}};
  const pic=document.createElement('canvas');pic.width=8;pic.height=6;
  const image={src:pic.toDataURL('image/png'),width:8};
  const original='<p>Earlier paragraph</p><p>Here again</p>';
  try{
    for(const action of ['keyboard','toolbar','native']){
      editor.commands.setContent(original);editor.commands.setTextSelection(8);editor.view.focus();
      const count=requests.length;
      if(action==='toolbar'){id('paste').click();id('choice-menu').querySelector('button').click();}
      else if(action==='keyboard'){
        const key=new KeyboardEvent('keydown',{key:'v',metaKey:true,bubbles:true,cancelable:true});pane.dispatchEvent(key);
        check(key.defaultPrevented,'Command-V fell through');
      }else{
        const event=new Event('paste',{bubbles:true,cancelable:true});
        Object.defineProperty(event,'clipboardData',{value:{items:[{kind:'file',type:'image/png'}]}});
        pane.dispatchEvent(event);check(event.defaultPrevented,'native image paste fell through');
      }
      check(requests.length===count+1,action+' should request one paste');
      const request=requests.at(-1);
      check(!window.finishJournalPaste(request,'html','<p><img src="file:///copy/photo.png"></p>'),'image-only HTML prevented bitmap fallback');
      editor.commands.setTextSelection('end');
      window.finishJournalPaste(request,'image',image);
      window.finishJournalPaste(request,'image',image);
      const inserted=pane.querySelector('img[src]');await inserted.decode();
      check(pane.querySelectorAll('img[src]').length===1 && inserted.naturalWidth===8 && inserted.previousSibling.textContent==='Earlier' && inserted.nextSibling.textContent===' paragraph','wrong image or caret via '+action);
      const saved=editor.getHTML();check(editor.commands.undo() && editor.getHTML()===original,'single undo');
      check(editor.commands.redo() && editor.getHTML()===saved,'redo');editor.commands.setContent(saved);
      check(editor.getHTML()===saved && !pane.querySelector('img[data-journal-anchor]'),'persisted inline picture');
    }
    editor.commands.setContent('<table><tr><td><p>Left</p></td><td><p>Right</p></td></tr></table>');
    const cell=pane.querySelectorAll('td p')[1],pos=editor.view.posAtDOM(cell.firstChild,0);
    editor.commands.setTextSelection({from:pos,to:pos+5});id('paste').click();id('choice-menu').querySelector('button').click();
    window.finishJournalPaste(requests.at(-1),'image',image);
    check(pane.querySelectorAll('td')[1].querySelector('img[src]') && editor.getText().includes('Left') && !editor.getText().includes('Right'),'selection replacement in a cell');
    id('paste').click();id('choice-menu').querySelector('button').click();const stale=requests.at(-1);editor.commands.setContent(original);
    window.finishJournalPaste(stale,'image',image);check(editor.getHTML()===original,'late response edited a changed note');
    id('paste').click();id('choice-menu').querySelector('button').click();window.finishJournalPaste(requests.at(-1),'notice','Clipboard is empty.');
    check(editor.getHTML()===original,'empty clipboard changed body');
  }finally{window.Journal=oldBridge;}
}

async function checkInlinePlacement(){
  const id=n=>document.getElementById(n),editor=document.querySelector('.tiptap').editor;
  const check=(ok,reason)=>{if(!ok)throw Error('Inline image: '+reason);};
  const wait=async(f,m)=>{for(let n=0;n<120;n++){if(f())return;await new Promise(r=>setTimeout(r,12));}check(false,m);};
  const pointer=(node,type,x,y)=>node.dispatchEvent(new PointerEvent(type,{pointerId:12,isPrimary:true,button:0,pointerType:'mouse',bubbles:true,cancelable:true,clientX:x,clientY:y}));
  const center=node=>{const b=node.getBoundingClientRect();return [b.left+b.width/2,b.top+b.height/2];};
  const picture=document.createElement('canvas');picture.width=16;picture.height=12;
  const src=picture.toDataURL(),img='<img width="46" src="'+src+'" alt="Original artwork">';
  // Synthetic PointerEvents have no OS-level capture.
  editor.view.dom.setPointerCapture=()=>{};id('canvas').setPointerCapture=()=>{};
  id('picture-sheets').setPointerCapture=()=>{};
  const body='<p><em>Earlier</em><br>left<strong>middle</strong>right</p><p>Second'+img+' paragraph</p>';
  function atChar(text,offset){
    const range=document.createRange();
    range.setStart(text,offset);range.setEnd(text,offset+1);
    const b=range.getBoundingClientRect();return [b.left+Math.min(1,b.width/10),b.top+b.height/2];
  }
  for(const pages of [false,true]){
    id('write-view').click();editor.commands.setContent(body);
    const original=editor.getHTML(),photo=editor.view.dom.querySelector('img[src]');
    await photo.decode();
    if(pages){id('pages-view').click();await wait(()=>id('picture-sheets').querySelector('img[src]'),'pages did not render');}
    const root=pages?id('picture-sheets'):editor.view.dom;
    const source=root.querySelector('img[src]'),point=atChar(root.querySelector('strong').firstChild,3);
    pointer(source,'pointerdown',...center(source));pointer(window,'pointermove',...point);
    const caret=id('inline-picture-caret'),mark=caret.getBoundingClientRect();
    check(!caret.hidden && Math.abs(point[0]-mark.left)<6 && point[1]>=mark.top && point[1]<=mark.bottom,'caret at specific letter in '+(pages?'Pages':'Write'));
    check(editor.getHTML()===original,'drag changed content before drop');
    pointer(window,'pointerup',...point);
    const first=editor.view.dom.querySelector('p');
    check(first.querySelector('img')?.alt==='Original artwork' && first.innerHTML.indexOf('mid')<first.innerHTML.indexOf('<img') && first.innerHTML.indexOf('dle')>first.innerHTML.indexOf('<img'),'wrong character after hard break in '+(pages?'Pages':'Write'));
    check(caret.hidden && root.hidden!==true && (pages===!id('picture-sheets').hidden),'drop changed the view');
    check(photo.getAttribute('width')==='46' && !first.querySelector('img').hasAttribute('data-journal-anchor'),'inline width or mode changed');
    const saved=editor.getHTML();check(editor.commands.undo() && editor.getHTML()===original,'single undo');
    check(editor.commands.redo() && editor.getHTML()===saved,'single redo');editor.commands.setContent(saved);
    check(editor.getHTML()===saved,'reopen changed inline placement');
  }
  // Select the handle, then click between characters to move forward.
  id('write-view').click();editor.commands.setContent(body);
  const photo=editor.view.dom.querySelector('img[src]'),where=editor.view.posAtDOM(photo,0);
  editor.commands.setNodeSelection(where);
  const handle=id('inline-picture-handle');await wait(()=>!id('picture-frame').hidden && !handle.hidden,'missing inline handle');
  const xy=center(handle);pointer(handle,'pointerdown',...xy);pointer(window,'pointerup',...xy);
  check(handle.getAttribute('aria-pressed')==='true','handle did not enter placement mode');
  const p=editor.view.dom.querySelector('p:last-child'),point=atChar(p.lastChild,4);
  pointer(window,'pointermove',...point);
  check(!id('inline-picture-caret').hidden,'click-to-place caret');
  pointer(p,'pointerdown',...point);pointer(window,'pointerup',...point);
  check(editor.view.dom.querySelector('img[src]').previousSibling.textContent.endsWith(' par'),'forward drop offset did not map through deletion');
  const before=editor.getHTML(),source=editor.view.dom.querySelector('img[src]');
  pointer(source,'pointerdown',...center(source));pointer(window,'pointermove',...atChar(editor.view.dom.querySelector('strong').firstChild,1));
  document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
  pointer(window,'pointerup',...point);check(editor.getHTML()===before && id('inline-picture-caret').hidden,'Escape changed content');
  // A legacy floating image can live in the last paragraph of the model even
  // when the page displays it over the first paragraph.
  window.setJournalPage({title:'Inline test',width:612,height:792,margin:48});
  const pinned=img.replace('<img','<img data-journal-anchor="1 100 66" data-journal-flow="front"');
  editor.commands.setContent('<p>Earlier words in the first paragraph to receive the picture.<br>Words on the baseline below the upper line.</p><p>Later words.</p><p>'+pinned+'</p>');
  const stored=editor.view.dom.querySelector('img[src]');await stored.decode();
  id('pages-view').click();await wait(()=>id('picture-sheets').querySelector('img[data-journal-anchor]'),'floating fixture');
  editor.commands.setNodeSelection(editor.view.posAtDOM(stored,0));
  id('image-size').click();[...id('choice-menu').children].find(b=>b.textContent==='Text wrapping…').click();
  [...id('choice-menu').children].find(b=>b.textContent==='In line with text').click();
  check(editor.view.dom.querySelector('p:first-child img') && !editor.view.dom.querySelector('img[data-journal-anchor]'),'conversion returned to stored end of document');
  const firstBlock=editor.view.dom.querySelector('p');
  check(firstBlock.querySelector('br').compareDocumentPosition(firstBlock.querySelector('img[src]')) & Node.DOCUMENT_POSITION_FOLLOWING,'conversion used the top edge instead of the bottom baseline');
  check(editor.commands.undo() && editor.view.dom.querySelector('p:last-child img[data-journal-anchor]'),'undo inline conversion');
  id('write-view').click();

  // Drag across a page break into a second fragment of a formatted paragraph.
  const words=Array.from({length:340},(_,i)=>'word'+i).join(' ');
  window.setJournalPage({width:340,height:300,margin:24});
  editor.commands.setContent('<p>'+img+'</p><p>Beginning<br><strong>'+words+'</strong></p>');
  await editor.view.dom.querySelector('img[src]').decode();id('pages-view').click();
  await wait(()=>id('picture-sheets').querySelector('.continued strong'),'split paragraph');
  const sheets=id('picture-sheets'),moving=sheets.querySelector('img[src]'),piece=sheets.querySelector('.continued strong');
  const word=piece.textContent.match(/word\d+/)[0],offset=piece.firstChild.textContent.indexOf(word)+2;
  pointer(moving,'pointerdown',...center(moving));piece.scrollIntoView({block:'center'});
  const aim=atChar(piece.firstChild,offset);pointer(window,'pointermove',...aim);
  check(!id('inline-picture-caret').hidden,'no caret on next page');pointer(window,'pointerup',...aim);
  const dest=editor.view.dom.querySelector('p:nth-child(2) img');
  check(!!dest && dest.previousSibling.textContent.endsWith(words.slice(0,words.indexOf(word)+2)),'wrong model offset in continued paragraph');
  id('write-view').click();
}

test('WebKit wraps varied Journal documents across pictures and pages', {
  skip: process.platform !== 'darwin' && 'This test uses macOS WebKit',
}, async () => {
  const directory = path.dirname(fileURLToPath(import.meta.url));
  const scratch = await mkdtemp(path.join(tmpdir(), 'journal-webkit-'));
  try {
    const bundle = await build({entryPoints:[path.join(directory,'editor.mjs')],bundle:true,write:false,format:'iife',target:'safari15'});
    const alignmentFixture = path.join(scratch,'alignment.html');
    const editingFixture = path.join(scratch,'editing.html');
    const textSelectionFixture = path.join(scratch,'text-selection.html');
    const tableFixture = path.join(scratch,'tables.html');
    const tableEditingFixture = path.join(scratch,'table-editing.html');
    const tableLayoutFixture = path.join(scratch,'table-layout.html');
    const tableBoundaryFixture = path.join(scratch,'table-boundary.html');
    const objectOrderFixture = path.join(scratch,'object-order.html');
    const shapesFixture = path.join(scratch,'shape-layers.html');
    const groupsFixture = path.join(scratch,'object-groups.html');
    const ungroupFixture = path.join(scratch,'direct-ungroup.html');
    const nestedGroupsFixture = path.join(scratch,'nested-groups.html');
    const referencesFixture = path.join(scratch,'references.html');
    const outlineFixture = path.join(scratch,'outline.html');
    const inlineFixture = path.join(scratch,'inline-pictures-and-clipboard.html');
    const fixture = path.join(scratch,'pagination-and-controls.html');
    const painterFixture = path.join(scratch,'paint.html');
    const resizeFixture = path.join(scratch,'resize.html');
    const mixedSizeFixture = path.join(scratch,'mixed-size.html');
    const script = bundle.outputFiles[0].text.replace(/<\/script/gi, '<\\/script');
    // An offscreen WKWebView suspends display-link callbacks. Advance its UI
    // frames on the event loop while WebKit performs the actual page layout.
    const frames='window.JournalInitial={html:"<p></p>",position:\'{"view":{"pages":false}}\',useEditorContextMenu:true};window.requestAnimationFrame=fn=>setTimeout(()=>fn(performance.now()),8);window.cancelAnimationFrame=clearTimeout;';
    const documentStart='<!doctype html><meta charset="utf-8"><body><script>'+frames+script+'</script><script>';
    // The fixtures dispatch synthetic pointer events, which cannot own native capture.
    const groupStart=documentStart+'Element.prototype.setPointerCapture=function(){};';
    const result='value=>window.webkit.messageHandlers.layoutTest.postMessage(value)';
    const finish='().then(()=>report("passed"),e=>report(String(e)+"\\n"+e.stack));</script>';
    await writeFile(alignmentFixture, documentStart+'const report='+result+';const align='+checkAlignmentControls.toString()+
      ';const zoom='+checkPictureZoom.toString()+';(async()=>{await align();await zoom();})'+finish);
    await writeFile(editingFixture, documentStart+'const report='+result+';const edit='+checkPageEditing.toString()+
      ';const drag='+checkPictureDragReflow.toString()+';(async()=>{await edit();await drag();})'+finish);
    await writeFile(textSelectionFixture, groupStart+'const report='+result+';('+checkPageTextSelection.toString()+')'+finish);
    await writeFile(painterFixture, documentStart+'const report='+result+';('+checkFormatPainter.toString()+')'+finish);
    await writeFile(resizeFixture, documentStart+'const report='+result+';('+checkResizeRetainsHandle.toString()+')'+finish);
    await writeFile(mixedSizeFixture, documentStart+'const report='+result+';('+checkMixedSizeWrappedLine.toString()+')'+finish);
    await writeFile(tableFixture, documentStart+'const report='+result+';('+checkTableGestures.toString()+')'+finish);
    await writeFile(ungroupFixture, groupStart+'const report='+result+';('+checkDirectUngroup.toString()+')'+finish);
    await writeFile(nestedGroupsFixture, groupStart+'const report='+result+';('+checkNestedGroups.toString()+')'+finish);
    await writeFile(referencesFixture, documentStart+'const report='+result+';('+checkDocumentReferences.toString()+')'+finish);
    await writeFile(outlineFixture, documentStart+'const report='+result+';('+checkOutlineHeadings.toString()+')'+finish);
    await writeFile(groupsFixture, groupStart+'const report='+result+';('+checkObjectGroups.toString()+')'+finish);
    await writeFile(shapesFixture, documentStart+'const report='+result+';('+checkShapesAndTransparentTables.toString()+')'+finish);
    await writeFile(objectOrderFixture, documentStart+'const report='+result+';('+checkPageObjectOrder.toString()+')'+finish);
    await writeFile(tableBoundaryFixture, documentStart+'const report='+result+';('+checkTableDragBoundary.toString()+')'+finish);
    await writeFile(tableLayoutFixture, documentStart+'const report='+result+';('+checkTableLayout.toString()+')'+finish);
    const legacyTable='<table data-journal-anchor="1 126 105"><tbody><tr><th><p><em>Alpha</em></p></th><th><p>Beta</p></th></tr>'+
      '<tr><td><p>Gamma</p></td><td><p>Delta</p></td></tr></tbody></table>';
    const tableStart=documentStart.replace('html:"<p></p>"','html:'+JSON.stringify(legacyTable));
    await writeFile(tableEditingFixture, tableStart+'const report='+result+';('+checkTableEditing.toString()+')'+finish);
    // Each fixture keeps the native 45-second deadline. Clipboard/inline
    // gestures and pagination controls do not share state; isolate their work
    // rather than accumulating eight expensive scenarios under one timer.
    await writeFile(inlineFixture, documentStart +
      'const report='+result+';const baseline='+checkPictureBaseline.toString()+
      ';const paste='+checkPicturePaste.toString()+';const inline='+checkInlinePlacement.toString()+';' +
      '(async()=>{await baseline();await paste();await inline();})'+finish);
    await writeFile(fixture, documentStart +
      'const report='+result+';const layouts='+checkLayouts.toString()+
      ';const controls='+checkViewControls.toString()+';const rulers='+checkRulerEditing.toString()+
      ';const wrapping='+checkPictureWrapping.toString()+';const gutter='+checkBinderGutter.toString()+';' +
      '(async()=>{if(innerWidth>=520)await layouts();await controls();await rulers();await wrapping();await gutter();})'+finish);
    for(const width of [1073,900,390]){
      for(const file of [referencesFixture,outlineFixture,textSelectionFixture,resizeFixture,mixedSizeFixture,painterFixture,tableLayoutFixture,tableBoundaryFixture,objectOrderFixture,shapesFixture,groupsFixture,ungroupFixture,nestedGroupsFixture,tableEditingFixture,tableFixture,alignmentFixture,editingFixture,inlineFixture,fixture]){
        execFileSync('swift', [path.join(directory,'layout_webkit.swift'),file,String(width)], {encoding:'utf8',timeout:90000,stdio:['ignore','pipe','inherit']});
      }
    }
  } finally {
    await rm(scratch, {recursive:true,force:true});
  }
});

test('WebKit phone typing reclaims writing space and keeps formatting available', {
  skip: process.platform !== 'darwin' && 'This test uses macOS WebKit',
}, async () => {
  const directory = path.dirname(fileURLToPath(import.meta.url));
  const scratch = await mkdtemp(path.join(tmpdir(), 'journal-typing-'));
  try {
    const bundle = await build({entryPoints:[path.join(directory,'editor.mjs')],bundle:true,write:false,format:'iife',target:'safari15'});
    const script = bundle.outputFiles[0].text.replace(/<\/script/gi, '<\\/script');
    const fixture = path.join(scratch,'typing.html');
    await writeFile(fixture, `<!doctype html><meta charset="utf-8"><body><script>
      window.JournalInitial={html:'<p>Writing a note.</p>'.repeat(30),position:'{"view":{"pages":false}}'};
      window.requestAnimationFrame=fn=>setTimeout(()=>fn(performance.now()),8);
      window.cancelAnimationFrame=clearTimeout;
      ${script}</script><script>
      (async()=>{
        const id=value=>document.getElementById(value);
        const check=(ok,message)=>{if(!ok)throw Error(message);};
        const editor=document.querySelector('.tiptap').editor;
        const canvas=id('canvas'),row=id('primary-tools');
        const originalHeight=canvas.clientHeight;
        const text=id('text-tools-toggle'),paragraph=id('paragraph-tools-toggle');
        editor.view.focus();
        editor.commands.setTextSelection(editor.state.doc.content.size-1);
        const position=editor.state.selection.from, html=editor.getHTML();
        window.setJournalTyping(true);
        // Phones keep a compact, separately scrolling toolbar at all times, so the
        // writing area is already reserved before typing starts.
        check(canvas.clientHeight>=originalHeight && canvas.clientHeight>=window.innerHeight*.6,
          'Writing area is too small while typing: '+canvas.clientHeight+' of '+window.innerHeight);
        check(row.scrollWidth>row.clientWidth,'Tools cannot scroll horizontally');
        check(text.offsetTop===paragraph.offsetTop && paragraph.getBoundingClientRect().right<=row.getBoundingClientRect().right,
          'Text and Paragraph tools should appear at the start of the strip');
        check(getComputedStyle(id('status-info')).display==='none','Word count remains visible while typing');
        id('notice').textContent='A warning remains available';
        check(id('notice').getBoundingClientRect().height>0,'Typing hides important notices');
        id('notice').textContent='';
        canvas.scrollTop=0;
        document.body.style.height='360px';
        window.dispatchEvent(new Event('resize'));
        await new Promise(resolve=>setTimeout(resolve,50));
        check(canvas.scrollTop>0 && editor.state.selection.from===position,'Keyboard resize lost the caret');
        const caret=document.getSelection().getRangeAt(0).getBoundingClientRect();
        check(caret.bottom<=canvas.getBoundingClientRect().bottom,'Caret stayed below the visible writing area');
        text.click();
        const formatting=id('text-tools').querySelector('.row');
        check(!id('text-tools').hidden && formatting.scrollWidth>formatting.clientWidth,'Formatting panel is not reachable');
        id('bold').click();
        check(id('bold').getAttribute('aria-pressed')==='true','Formatting action no longer applies to the caret');
        row.scrollLeft=row.scrollWidth;
        window.setJournalTyping(false);
        check(row.scrollLeft===0 && getComputedStyle(id('status-info')).display!=='none','Normal toolbar did not return');
        check(editor.state.selection.from===position && editor.getHTML()===html,'Changing layout modified the document');
      })().then(()=>window.webkit.messageHandlers.layoutTest.postMessage('passed'),
        error=>window.webkit.messageHandlers.layoutTest.postMessage(String(error)));
      </script>`);
    execFileSync('swift',[path.join(directory,'layout_webkit.swift'),fixture,'390'],{timeout:90000,stdio:['ignore','pipe','inherit']});
  } finally {
    await rm(scratch,{recursive:true,force:true});
  }
});
