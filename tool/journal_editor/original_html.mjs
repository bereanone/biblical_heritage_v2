import {installOriginalHtmlTools} from './original_html_tools.mjs';
import {cleanOriginalHtmlMaterial,safeMaterialLink} from './original_html_material.mjs';
import {createColorSampler,eyedropperPath} from './color_sampler.mjs';
export const isCompleteHtml=source=>/^\s*(?:<!doctype\s+html[^>]*>\s*)?<html\b/i.test(source);

export function openOriginalHtml(initial){
  document.body.innerHTML=`<style>
    html,body{margin:0;height:100%;overflow:hidden;font:14px system-ui,sans-serif;background:#efefef;color:#222}
    #html-tools{flex-shrink:0;display:flex;align-items:center;gap:6px;padding:8px;flex-wrap:wrap;border-bottom:1px solid #bbb;background:var(--toolbar,#fafafa);color:var(--text,#222)}
    #html-tools button,#html-tools select{font:inherit;min-height:32px;border:1px solid #aaa;border-radius:5px;padding:4px 10px;background:transparent;color:inherit}
    #html-tools button[aria-pressed=true]{background:#dce8ff;color:#162e60}
    #html-tools input{width:30px;height:30px;border:0;background:transparent}
    #html-pick-color{width:32px;padding:4px;display:grid;place-items:center}#html-pick-color svg{width:18px;height:18px}
    [hidden]{display:none!important}
    #html-format{display:flex;align-items:center;gap:5px;flex-wrap:wrap}
    #html-format input[type=number]{width:48px;height:30px;border:1px solid #999;border-radius:4px;color:inherit;background:transparent;padding:0 4px}
    #html-workspace{display:flex;flex:1;min-height:0}
    #html-contents-panel{width:220px;flex-shrink:0;overflow:auto;background:var(--toolbar,#fafafa);color:var(--text,#222);border-right:1px solid #aaa}
    #html-contents-panel strong{display:block;padding:10px}
    #html-section-filter{box-sizing:border-box;width:calc(100% - 16px);margin:0 8px 8px;padding:7px;border:1px solid #999;border-radius:4px;font:inherit}
    #html-sections button{display:block;width:100%;padding:8px 10px;text-align:left;border:0;border-radius:0;background:transparent;color:inherit;font:13px system-ui;line-height:1.4;cursor:pointer}
    #html-sections button:hover,#html-sections button:focus{background:#dce8ff;color:#162e60}
    #html-sections button[data-level="1"],#html-sections button[data-level="2"]{font-weight:bold}
    #html-find-panel,#html-paragraph-tools{flex-shrink:0;display:flex;align-items:center;gap:6px;flex-wrap:wrap;padding:6px 8px;background:var(--toolbar,#fafafa);color:var(--text,#222);border-bottom:1px solid #aaa}
    #html-find-panel input{flex:1;min-width:80px;padding:7px;font:inherit}
    #html-find-panel button,#html-paragraph-tools button{min-height:30px;padding:4px 8px;border:1px solid #aaa;border-radius:4px;font:inherit;background:transparent;color:inherit}
    #html-status{flex-shrink:0}
    @media(max-width:600px){#html-contents-panel{width:175px}#html-tools{padding:5px}}
    #html-frame{display:block;width:0;min-width:0;min-height:0;flex:1;border:0;background:white}
    #html-status{font-size:12px;padding:3px 8px;background:var(--toolbar,#fafafa);color:var(--text,#222)}
    body{display:flex;flex-direction:column}
  </style><div id="html-tools" role="toolbar" aria-label="Document tools">
    <button id="html-contents" aria-expanded="false">Contents</button>
    <button id="html-back" aria-label="Back to previous section" disabled>←</button><button id="html-forward" aria-label="Forward to next section" disabled>→</button>
    <button id="html-find">Find</button>
    <button id="html-edit" aria-pressed="false">Edit text</button>
    <span id="html-format" hidden>
      <button data-command="undo" aria-label="Undo">Undo</button><button data-command="redo" aria-label="Redo">Redo</button>
      <button data-command="bold" aria-label="Bold"><b>B</b></button><button data-command="italic" aria-label="Italic"><i>I</i></button>
      <button data-command="underline" aria-label="Underline"><u>U</u></button>
      <select id="html-font" aria-label="Font"><option value="">Font</option><option>Georgia</option><option>Times New Roman</option><option>Arial</option><option>Helvetica</option></select>
      <label>Size <input id="html-size" aria-label="Font size in points" type="number" min="6" max="144" step="0.5" value="12"> pt</label>
      <select id="html-block" aria-label="Paragraph style"><option value="p">Paragraph</option>${Array.from({length:6},(_,i)=>`<option value="h${i+1}">Heading ${i+1}</option>`).join('')}</select>
      <button id="html-paragraph-toggle" aria-expanded="false">Paragraph tools</button>
      <input id="html-color" type="color" aria-label="Text color" value="#222222">
      <button id="html-pick-color" aria-label="Pick text color from another item" title="Pick text color from another item"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="${eyedropperPath}"/></svg></button><span id="html-color-notice" role="status"></span>
    </span>
  </div><div id="html-paragraph-tools" hidden>
    <button data-command="justifyLeft">Align left</button><button data-command="justifyCenter">Center</button><button data-command="justifyRight">Align right</button><button data-command="justifyFull">Justify</button>
    <button data-command="insertUnorderedList">Bullets</button><button data-command="insertOrderedList">Numbering</button><button data-command="outdent">Decrease indent</button><button data-command="indent">Increase indent</button>
  </div><div id="html-find-panel" hidden><input id="html-find-query" aria-label="Find in document" placeholder="Find in document"><span id="html-find-count"></span><button id="html-find-previous" aria-label="Previous match">↑</button><button id="html-find-next" aria-label="Next match">↓</button><button id="html-find-close">Close find</button></div>
  <div id="html-workspace"><aside id="html-contents-panel" hidden><strong>Contents</strong><input id="html-section-filter" aria-label="Filter headings" placeholder="Filter headings"><nav id="html-sections" aria-label="Document headings"></nav></aside><iframe id="html-frame" title="Document" sandbox="allow-same-origin allow-scripts"></iframe></div><div id="html-status" role="status">Original HTML layout</div>`;
  const frame=document.getElementById('html-frame'),edit=document.getElementById('html-edit');
  const format=document.getElementById('html-format'),status=document.getElementById('html-status');
  const policy="default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:; script-src 'none'; frame-src 'none'; form-action 'none'; base-uri 'none'";
  const source=initial.html;
  const parsed=new DOMParser().parseFromString(source,'text/html');
  const guard=parsed.createElement('meta');guard.httpEquiv='Content-Security-Policy';guard.content=policy;guard.dataset.journalRuntime='policy';
  parsed.head.prepend(guard);
  // CSP blocks all authored scripts and external resources before any content
  // is parsed. WebKit requires allow-scripts for parent-owned event callbacks
  // in a same-origin srcdoc frame (WebKit #218086); CSP still forbids document
  // scripts. The sandbox continues to block popups, forms and downloads.
  let doc,dirty=false,editing=false,savedRange=null,colorSampler=null;
  let position={};try{position=JSON.parse(initial.position||'{}');}catch{}
  const post=value=>window.Journal?.postMessage(JSON.stringify(value));
  function currentHtml(){
    if(!dirty || !doc)return source;
    const copy=doc.documentElement.cloneNode(true);
    copy.querySelectorAll('[data-journal-runtime]').forEach(node=>node.remove());
    copy.querySelector('body')?.removeAttribute('data-color-sampling');
    copy.querySelectorAll('.journal-color-sample-surface').forEach(node=>node.classList.remove('journal-color-sample-surface'));
    return '<!doctype html>\n'+copy.outerHTML;
  }
  function snapshot(){return {html:currentHtml(),position:{...position,independentHeading:true,scrollY:frame.contentWindow?.scrollY||0}};}
  const report=()=>{if(doc)post(snapshot());};
  function selectSaved(){
    if(!doc)return;
    frame.contentWindow.focus();
    if(savedRange){const selection=frame.contentWindow.getSelection();selection.removeAllRanges();selection.addRange(savedRange);}
  }
  function command(name,value=null,after=null){
    if(!doc || !editing)return false;
    selectSaved();
    const before=doc.documentElement.outerHTML;
    const result=doc.execCommand(name,false,value);
    after?.();
    if(doc.documentElement.outerHTML!==before){dirty=true;report();}
    return result;
  }
  edit.onclick=()=>{
    editing=!editing;doc.designMode=editing?'on':'off';edit.setAttribute('aria-pressed',String(editing));
    edit.textContent=editing?'Finish editing':'Edit text';format.hidden=!editing;
    if(!editing)document.getElementById('html-paragraph-tools').hidden=true;
    status.textContent=editing?'Editing text · original layout retained':'Original HTML layout';
    if(editing)frame.contentWindow.focus();else {savedRange=null;report();}
  };
  format.addEventListener('pointerdown',event=>{if(event.target.closest('button'))event.preventDefault();});
  format.addEventListener('click',event=>{const button=event.target.closest('[data-command]');if(button)command(button.dataset.command);});
  document.getElementById('html-font').onchange=event=>{if(event.target.value)command('fontName',event.target.value);};
  document.getElementById('html-color').onchange=event=>command('foreColor',event.target.value);
  document.getElementById('html-pick-color').onclick=()=>{
    if(!editing || !colorSampler)return;
    colorSampler.arm({channel:'text',onPick:color=>{
      if(color==='none')return;
      document.getElementById('html-color').value=color;
      command('foreColor',color);
    },onCancel:selectSaved});
  };
  frame.onload=()=>{
    doc=frame.contentDocument;
    colorSampler=createColorSampler({hostWindow:frame.contentWindow,hostDocument:doc,
      surfaces:()=>[doc.body],notice:document.getElementById('html-color-notice')});
    const tools=installOriginalHtmlTools({frame,getDocument:()=>doc,isEditing:()=>editing,command,report});
    doc.addEventListener('input',()=>{dirty=true;report();});
    doc.addEventListener('selectionchange',()=>{
      const selection=frame.contentWindow.getSelection();
      if(selection.rangeCount)savedRange=selection.getRangeAt(0).cloneRange();
    });
    doc.addEventListener('focusin',()=>post({journalFocus:true}));
    doc.addEventListener('focusout',()=>post({journalFocus:false}));
    doc.addEventListener('pointerdown',()=>post({editorInteraction:true}));
    doc.addEventListener('click',event=>{
      const link=event.target.closest('a[href]');if(!link)return;
      event.preventDefault();
      const href=link.getAttribute('href');
      if(href?.startsWith('#') && (!editing || frame.contentWindow.getSelection()?.isCollapsed)){
        let target;try{target=doc.getElementById(decodeURIComponent(href.slice(1)));}catch{}
        tools.navigate(target);
      }
    });
    // Keep pasted active markup out of the editable document. Normal typing
    // and formatting preserve all surrounding authored wrappers and styles.
    doc.addEventListener('paste',event=>{
      if(!editing)return;event.preventDefault();command('insertText',event.clipboardData?.getData('text/plain')||'');
    });
    frame.contentWindow.addEventListener('scroll',report,{passive:true});
    frame.contentWindow.scrollTo(0,Number(position.scrollY)||0);
    post({ready:true});
  };
  window.journalSnapshot=snapshot;window.flushJournal=report;
  window.journalPrintablePages=()=>currentHtml();
  window.setJournalPage=()=>{}; // The authored HTML already defines its pages.
  window.setJournalTheme=colors=>{
    for(const key of ['toolbar','text'])if(/^#[\da-f]{6}$/i.test(colors?.[key]||''))document.body.style.setProperty('--'+key,colors[key]);
  };
  window.setJournalTyping=enabled=>{if(enabled && !editing)edit.click();};
  window.pasteJournalText=text=>{if(!editing)edit.click();return command('insertText',text);};
  window.pasteJournalHtml=html=>{
    const material=cleanOriginalHtmlMaterial(html);
    if(!material.trim())return false;
    if(!editing)edit.click();
    return command('insertHTML',material);
  };
  window.insertJournalLink=(label,url)=>{
    if(!safeMaterialLink(url))return false;
    if(!editing)edit.click();
    const link=doc.createElement('a');link.href=url;link.textContent=label;
    return command('insertHTML',link.outerHTML);
  };
  window.setJournalTheme(initial.colors);
  frame.srcdoc='<!doctype html>\n'+parsed.documentElement.outerHTML;
}
