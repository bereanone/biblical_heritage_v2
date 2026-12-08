// Navigation belongs to the editable Journal document, not its PDF reading copy.
export function enableJournalNavigation({editor,view,canvas,pages,pictures,toolbar}) {
  const toggle=document.createElement('button');
  toggle.id='document-navigation-toggle';
  toggle.type='button';
  toggle.className='icon primary-tool-icon';
  toggle.innerHTML='<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M3 4h18v16H3zM9 4v16M5 8h2M5 12h2"/></svg>';
  toggle.setAttribute('aria-label','Show document navigation');
  toggle.setAttribute('aria-controls','document-navigation');
  toggle.setAttribute('aria-expanded','false');
  toolbar.insertBefore(toggle,toolbar.querySelector('#find'));

  const panel=document.createElement('aside');
  panel.id='document-navigation';
  panel.setAttribute('aria-label','Document navigation');
  panel.innerHTML='<div class="document-navigation-header"><strong>Navigation</strong><button type="button" id="close-document-navigation" aria-label="Close navigation">×</button></div>'+
    '<div class="document-navigation-tabs" role="tablist" aria-label="Navigate by">'+
    '<button type="button" id="document-nav-headings" role="tab" aria-selected="true">Headings</button>'+
    '<button type="button" id="document-nav-pages" role="tab" aria-selected="false">Pages</button></div>'+
    '<div id="document-navigation-list" role="list"></div>';
  panel.hidden=true;
  view.prepend(panel);
  const list=panel.querySelector('#document-navigation-list');
  const headingTab=panel.querySelector('#document-nav-headings');
  const pageTab=panel.querySelector('#document-nav-pages');
  let tab='headings';

  function headings(){
    const entries=[];
    editor.state.doc.descendants((node,pos)=>{
      if(node.type.name==='heading' && node.textContent.trim()){
        entries.push({pos,level:Number(node.attrs.level)||1,title:node.textContent.trim()});
      }
    });
    list.replaceChildren();
    if(!entries.length){
      const empty=document.createElement('p');
      empty.className='document-navigation-empty';
      empty.textContent='No headings yet. Apply a heading or a saved style included in the table of contents.';
      list.append(empty);
    }
    for(const entry of entries){
      const item=document.createElement('button');
      item.type='button';item.className='document-navigation-item';
      item.style.paddingInlineStart=`${10+Math.min(entry.level-1,5)*12}px`;
      item.textContent=entry.title;
      item.setAttribute('aria-label',`Go to heading: ${entry.title}`);
      item.addEventListener('click',()=>{
        if(pictures.isPreview()){
          const piece=[...pages.querySelectorAll('[data-writing-pos]')]
            .find(node=>Number(node.dataset.writingPos)===entry.pos);
          if(piece){piece.scrollIntoView({block:'start'});return;}
          pictures.showPages(false);
        }
        editor.commands.setTextSelection(entry.pos+1);
        (editor.view.nodeDOM(entry.pos) ?? canvas).scrollIntoView({block:'start'});
      });
      list.append(item);
    }
  }
  function pageList(){
    list.replaceChildren();
    const sheets=[...pages.querySelectorAll('.journal-sheet')];
    if(!sheets.length){
      const pending=document.createElement('p');
      pending.className='document-navigation-empty';
      pending.textContent='Preparing pages…';
      list.append(pending);
    }
    for(const sheet of sheets){
      const number=Number(sheet.dataset.page)||1;
      const firstBlock=[...sheet.querySelectorAll('.journal-band > *')]
        .find(block=>block.textContent?.trim());
      const snippet=(firstBlock?.textContent||'')
        .replace(/\s+/gu,' ').trim().slice(0,60);
      const item=document.createElement('button');
      item.type='button';item.className='document-navigation-item';
      item.textContent=`Page ${number}${snippet?' · '+snippet:''}`;
      item.setAttribute('aria-label',`Go to page ${number}`);
      item.addEventListener('click',()=>sheet.scrollIntoView({block:'start'}));
      list.append(item);
    }
  }
  function render(){if(tab==='pages')pageList();else headings();}
  function selectTab(value){
    tab=value;
    headingTab.setAttribute('aria-selected',String(tab==='headings'));
    pageTab.setAttribute('aria-selected',String(tab==='pages'));
    if(tab==='pages' && !pictures.isPreview())pictures.showPages(true);
    render();
  }
  function setOpen(open){
    panel.hidden=!open;
    toggle.setAttribute('aria-expanded',String(open));
    toggle.setAttribute('aria-label',open?'Hide document navigation':'Show document navigation');
    if(open)render();
    requestAnimationFrame(()=>pictures.refit?.());
  }
  toggle.addEventListener('click',()=>setOpen(panel.hidden));
  panel.querySelector('#close-document-navigation').addEventListener('click',()=>setOpen(false));
  headingTab.addEventListener('click',()=>selectTab('headings'));
  pageTab.addEventListener('click',()=>selectTab('pages'));
  pages.addEventListener('journal-layout',()=>{if(!panel.hidden && tab==='pages')pageList();});
  editor.on('update',()=>{if(!panel.hidden && tab==='headings')headings();});
  panel.addEventListener('keydown',event=>{
    if(event.key==='Escape'){
      event.preventDefault();event.stopPropagation();
      setOpen(false);toggle.focus();
    }
  });
  return {toggle,panel,selectTab};
}

export const journalNavigationCSS=`
#document-navigation{flex:none;width:238px;max-width:40vw;min-height:0;overflow:auto;border-right:1px solid var(--outline);background:var(--toolbar);color:var(--text);font:13px/1.4 system-ui}
.document-navigation-header{display:flex;align-items:center;justify-content:space-between;padding:8px 10px;border-bottom:1px solid var(--outline)}
.document-navigation-header button{min-width:28px;min-height:28px;padding:0 6px;font-size:20px}
.document-navigation-tabs{display:flex;padding:6px;gap:4px}
.document-navigation-tabs button{flex:1;min-width:0}
.document-navigation-tabs button[aria-selected=true]{background:var(--active);border-color:var(--accent)}
#document-navigation-list{padding:4px 6px 16px;display:grid;gap:2px}
.document-navigation-item{width:100%;min-height:32px;text-align:left;white-space:normal;overflow-wrap:anywhere;border-color:transparent;background:transparent;padding-block:6px}
.document-navigation-item:hover,.document-navigation-item:focus-visible{background:var(--hover)}
.document-navigation-empty{padding:6px 9px;margin:0;color:var(--text)}
@media(max-width:700px){#document-view{position:relative}#document-navigation{position:absolute;z-index:5;inset:0 auto 0 0;width:min(280px,80vw);max-width:none;box-shadow:3px 0 12px #0004}}
.journal-focus #document-navigation{display:none!important}
@media print{#document-navigation{display:none!important}}
`;
