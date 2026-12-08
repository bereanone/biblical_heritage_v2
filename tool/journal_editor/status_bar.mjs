import {interactiveRulers} from './ruler_controls.mjs';
import {selectedParagraphs,tabStops} from './ruler_format.mjs';
export function journalStatusBar({editor,canvas,sheets,isPages,showPages,pageSize,refit,saveView,button,icon,changeMargin,syncPageSelection}){
  const el=id=>document.getElementById(id), status=el('status');
  const surface=canvas.querySelector('.writing-surface');
  const shell=canvas.parentElement;
  const horizontalScroll=document.createElement('input');
  horizontalScroll.id='journal-horizontal-scroll';horizontalScroll.type='range';
  horizontalScroll.min='0';horizontalScroll.step='any';horizontalScroll.hidden=true;
  horizontalScroll.setAttribute('aria-label','Scroll document horizontally');
  shell.after(horizontalScroll);
  const viewport=()=>isPages()?sheets:canvas;
  horizontalScroll.oninput=()=>{viewport().scrollLeft=Number(horizontalScroll.value);};
  const rulerX=document.createElement('canvas'),rulerY=document.createElement('canvas');
  rulerX.id='horizontal-ruler';rulerY.id='vertical-ruler';
  rulerX.setAttribute('aria-label','Click to add a tab stop. Drag a stop off to remove it.');
  rulerY.setAttribute('aria-label','Drag a margin. Double-click for Page Setup.');
  shell.before(rulerX);shell.prepend(rulerY);
  const controls=interactiveRulers({editor,rulerX,rulerY,pageSize,changeMargin,syncPageSelection,schedule});
  const focusIcon=icon('M9 3H3v6m12-6h6v6M3 15v6h6m12-6v6h-6');
  const pencil=icon('m4 16 11-11 4 4L8 20l-5 1zM13 7l4 4');
  const sheet=icon('M5 2h10l4 4v16H5zM14 2v6h5M8 12h8m-8 4h8');
  const options=icon('M3 6h18M3 12h18M3 18h18M8 3v6m8 0v6m-9 0v6');
  const access=icon('M12 3a2 2 0 1 0 .01 0M3 9l9 2 9-2m-9 2v4m0 0-4 6m4-6 4 6');
  status.insertAdjacentHTML('beforeend','<div id="status-actions">'+
    button('review-document',access,'Check document accessibility')+
    button('focus-view',focusIcon,'Focus mode')+
    button('write-view',pencil+' Continuous','Continuous view')+button('pages-view',sheet+' Pages','Page view')+
    button('view-options',options+' View','View settings and rulers')+
    '<div id="zoom-tools">'+button('zoom-out','−','Zoom out')+
    '<input type="range" id="view-zoom" aria-label="Document zoom" min="25" max="250" step="5">'+
    button('zoom-in','+','Zoom in')+button('zoom-value','100%','Reset zoom to fit')+'</div></div>');
  const panel=document.createElement('section');
  panel.id='status-panel';panel.hidden=true;panel.setAttribute('role','dialog');
  panel.innerHTML='<div id="status-panel-head"><strong></strong>'+button('close-status','×','Close settings')+'</div>'+
    '<div id="view-settings"><div id="view-modes" role="group" aria-label="Document view">'+
    button('menu-continuous','Continuous','Continuous view')+' '+button('menu-pages','Page view','Page view')+
    '</div>'+button('page-setup','Page Setup…','Page Setup')+'<fieldset><legend>Rulers</legend><label><input id="ruler-x" type="checkbox"> Horizontal · margins, indents and tabs</label><label><input id="ruler-y" type="checkbox"> Vertical</label><small>Drag the edge of the shaded area to change a page margin. Click the horizontal ruler to add a tab stop.</small></fieldset>'+
    '<label><input id="tool-descriptions" type="checkbox" checked> Show tool descriptions near controls</label>'+
    '<label>Writing language <select id="writing-language"><option value="">System language</option><option value="en-US">English (US)</option><option value="en-GB">English (UK)</option><option value="es">Español</option><option value="fr">Français</option><option value="de">Deutsch</option><option value="el">Ελληνικά</option><option value="he">עברית</option></select></label>'+
    '<label><input id="check-spelling" type="checkbox" checked> Check spelling while writing</label>'+
    '<div id="compact-options"><label>Zoom <select id="compact-zoom"><option value="">Fit</option><option>50</option><option>75</option><option>100</option><option>125</option><option>150</option><option>200</option><option>250</option></select></label><div>'+button('compact-focus','Focus','Focus mode')+'</div>'+button('compact-review','Accessibility checks','Check document accessibility')+'</div>'+
    '<button type="button" id="fit-view">Reset zoom to fit</button></div><div id="access-results"></div>';
  document.body.append(panel);
  const prefs={zoom:null,compactZoom:null,horizontal:false,vertical:false,language:'',spelling:true,descriptions:true};
  let focus=false,opener=null,frame=0,writingPages=0;
  const compact=()=>window.innerWidth<520;
  const zoomKey=()=>compact()?'compactZoom':'zoom';
  const actualScale=fit=>prefs[zoomKey()]===null?fit:prefs[zoomKey()]/100;
  const writeScale=()=>actualScale(1);
  function activePage(){
    const items=sheets.children;
    if(!items.length)return null;
    const r=sheets.getBoundingClientRect(),point=r.top+r.height*.33;
    let lo=0,hi=items.length-1;
    while(lo<hi){const mid=(lo+hi)>>1;if(items[mid].getBoundingClientRect().bottom<=point)lo=mid+1;else hi=mid;}
    return items[lo];
  }
  function drawRuler(node,horizontal,areas,scale,lastStop=0){
    if(node.hidden || !node.clientWidth || !node.clientHeight)return;
    const w=node.clientWidth,h=node.clientHeight,dpr=window.devicePixelRatio || 1;
    if(node.width!==Math.round(w*dpr))node.width=Math.round(w*dpr);
    if(node.height!==Math.round(h*dpr))node.height=Math.round(h*dpr);
    const ctx=node.getContext('2d');if(!ctx)return;
    ctx.setTransform(dpr,0,0,dpr,0,0);ctx.clearRect(0,0,w,h);
    const css=getComputedStyle(document.body),color=k=>css.getPropertyValue(k).trim();
    ctx.font='10px system-ui';ctx.textBaseline='top';
    for(const [edge,end,start,stop] of areas){
      const rect=(a,b,c,d)=>horizontal?ctx.fillRect(a,b,c,d):ctx.fillRect(b,a,d,c);
      ctx.fillStyle=color('--toolbar');rect(edge,0,end-edge,horizontal?h:w);
      ctx.fillStyle=color('--paper');rect(start,0,Math.max(0,stop-start),horizontal?h:w);
      const step=12*scale,limit=horizontal?w:h;
      ctx.fillStyle=color('--text');
      const first=Math.ceil((Math.max(0,edge)-start)/step),last=Math.floor((Math.min(limit,end)-start)/step);
      for(let k=first;k<=last;k++){
        const p=Math.round(start+k*step);
        const len=k%8===0?8:k%4===0?6:k%2===0?4:2;
        rect(p,(horizontal?h:w)-len,1,len);
        if(k>0 && k%8===0 && p<=stop){
          if(horizontal)ctx.fillText(String(k/8),p+3,1);else ctx.fillText(String(k/8),1,p+1);
        }
        if(horizontal && k>0 && k%4===0 && p<stop && k*12>lastStop){ctx.fillRect(p,h-3,5,2);}
      }
    }
  }
  function refresh(){
    if(editor.isDestroyed || !status.isConnected)return;
    const scroller=viewport(),overflow=scroller.scrollWidth-scroller.clientWidth;
    horizontalScroll.hidden=overflow<1;
    if(!horizontalScroll.hidden){
      horizontalScroll.setAttribute('aria-controls',scroller.id);
      horizontalScroll.max=String(overflow);
      horizontalScroll.value=String(scroller.scrollLeft);
      horizontalScroll.style.marginInlineStart=scroller.offsetLeft+'px';
      horizontalScroll.style.width=scroller.offsetWidth+'px';
      const thumbWidth=Math.max(24,Math.round((scroller.offsetWidth-4)*scroller.clientWidth/scroller.scrollWidth));
      horizontalScroll.style.setProperty('--journal-scroll-thumb',thumbWidth+'px');
    }
    const page=isPages()?activePage():null;
    const count=el('page-count');
    count.hidden=!page && !writingPages;
    count.textContent=page?'Page '+page.querySelector('.journal-sheet').dataset.page+' of '+sheets.childElementCount:
      writingPages ? writingPages+(writingPages===1?' page':' pages'):'';
    for(const id of ['write-view','menu-continuous'])el(id).setAttribute('aria-pressed',String(!isPages()));
    for(const id of ['pages-view','menu-pages'])el(id).setAttribute('aria-pressed',String(isPages()));
    const sheet=page?.querySelector('.journal-sheet'),number=Number(sheet?.dataset.page || 0);
    const size=pageSize(number),paper=sheet?.getBoundingClientRect();
    const scale=paper?.width?paper.width/size.width:writeScale();
    const percent=Math.round(scale*100);
    el('zoom-value').textContent=percent+'%';el('view-zoom').value=percent;
    el('compact-zoom').value=prefs.compactZoom===null?'':String(prefs.compactZoom);
    el('view-zoom').setAttribute('aria-valuetext',percent+' percent');
    el('zoom-out').disabled=percent<=25;el('zoom-in').disabled=percent>=250;
    rulerX.hidden=!prefs.horizontal;
    rulerY.hidden=!prefs.vertical;
    const visibleX=prefs.horizontal,visibleY=prefs.vertical;
    controls.horizontal.wrap.hidden=!visibleX;controls.vertical.wrap.hidden=!visibleY;
    if(!visibleX && !visibleY)return;
    const xr=rulerX.getBoundingClientRect(),yr=rulerY.getBoundingClientRect();
    const xAreas=[],yAreas=[];
    let block=null;
    const active=selectedParagraphs(editor)[0];
    if(page && paper){
      xAreas.push([paper.left-xr.left,paper.right-xr.left,paper.left-xr.left+size.left*scale,paper.right-xr.left-size.right*scale,number,0]);
      for(const box of sheets.children){
        const r=box.getBoundingClientRect();if(r.bottom<yr.top)continue;if(r.top>yr.bottom)break;
        const sheet=box.querySelector('.journal-sheet'),b=sheet.getBoundingClientRect();
        yAreas.push([b.top-yr.top,b.bottom-yr.top,b.top-yr.top+size.top*scale,b.bottom-yr.top-size.bottom*scale,sheet.dataset.page]);
      }
      if(active)block=page.querySelector('[data-writing-pos="'+active.pos+'"]');
    }else if(!isPages()){
      const b=editor.view.dom.getBoundingClientRect(),css=getComputedStyle(editor.view.dom);
      xAreas.push([b.left-xr.left,b.right-xr.left,b.left-xr.left+parseFloat(css.paddingLeft)*scale,b.right-xr.left-parseFloat(css.paddingRight)*scale]);
      yAreas.push([b.top-yr.top,b.bottom-yr.top,b.top-yr.top+parseFloat(css.paddingTop)*scale,b.bottom-yr.top-parseFloat(css.paddingBottom)*scale]);
      if(active)block=editor.view.nodeDOM(active.pos);
    }
    let paragraph=active ? {attrs:active.node.attrs} : null;
    if(paragraph && block) {
      const b=block.getBoundingClientRect();
      paragraph.origin=b.left-xr.left-(paragraph.attrs.indent||0)*scale;
      paragraph.end=b.right-xr.left+(paragraph.attrs.rightIndent||0)*scale;
    }
    const stops=tabStops(paragraph?.attrs.tabStops);
    drawRuler(rulerX,true,xAreas,scale,stops.at(-1)||0);drawRuler(rulerY,false,yAreas,scale);
    controls.paint({xAreas,yAreas,scale,paragraph,visibleX,visibleY});
  }
  function schedule(){cancelAnimationFrame(frame);frame=requestAnimationFrame(refresh);}
  function fitWritingWidth(){
    // Lay out the writing surface at 100% width before magnifying it.
    // Auto width would narrow the content box as zoom rises and reflow text
    // or shrink a picture constrained by max-width:100%.
    const width=canvas.offsetWidth;
    if(width)surface.style.width=width+'px';
  }
  function applyView(){
    rulerX.hidden=!prefs.horizontal;rulerY.hidden=!prefs.vertical;
    controls.horizontal.wrap.hidden=!prefs.horizontal;controls.vertical.wrap.hidden=!prefs.vertical;
    fitWritingWidth();
    surface.style.zoom=String(writeScale());
    document.documentElement.lang=prefs.language || navigator.language || 'en';
    editor.view.dom.spellcheck=prefs.spelling;
    el('tool-descriptions').checked=prefs.descriptions;
    if(!prefs.descriptions)el('tip').hidden=true;
    el('writing-language').value=prefs.language;el('check-spelling').checked=prefs.spelling;
    el('ruler-x').checked=prefs.horizontal;el('ruler-y').checked=prefs.vertical;
    refit();refresh();
  }
  function setZoom(value){
    const box=isPages()?activePage()?.querySelector('.journal-sheet'):null;
    const old=box?.getBoundingClientRect(),area=sheets.getBoundingClientRect();
    const previousScale=writeScale(),left=canvas.scrollLeft,top=canvas.scrollTop;
    prefs[zoomKey()]=value===null?null:Math.max(25,Math.min(250,value));
    applyView();
    if(!isPages()){
      const ratio=writeScale()/previousScale;
      canvas.scrollLeft=left*ratio;
      canvas.scrollTop=top*ratio;
    }
    if(old?.height && box && sheets.scrollTop>0){
      const now=box.getBoundingClientRect();
      sheets.scrollTop+=now.top+(area.top-old.top)*now.height/old.height-area.top;
    }
    schedule();saveView();
  }
  function closePanel(restore=false){
    panel.hidden=true;opener?.setAttribute('aria-expanded','false');
    if(restore)opener?.focus();
    opener=null;
  }
  function issues(){
    const results=[];let lastHeading=1;
    editor.state.doc.descendants((node,pos)=>{
      if(node.type.name==='journalImage' && !node.attrs.alt?.trim())results.push(['Picture needs a description',pos]);
      if(node.type.name==='heading'){if(node.attrs.level>lastHeading+1)results.push(['Skipped heading level',pos]);lastHeading=node.attrs.level;}
      if(node.type.name==='table'){let header=false;node.descendants(child=>{if(child.type.name==='tableHeader')header=true;});if(!header)results.push(['Table has no header cells',pos]);}
    });
    return results;
  }
  function showReview(){
    const list=el('access-results');
    list.replaceChildren();
    const intro=document.createElement('p');
    intro.textContent='Checks picture descriptions, heading order and table headers.';list.append(intro);
    const doc=editor.state.doc,results=issues();
    if(!results.length){const ok=document.createElement('p');ok.textContent='No issues found in these checks.';list.append(ok);}
    for(const [label,pos] of results){
      const item=document.createElement('button');item.type='button';item.textContent=label;
      item.onclick=()=>{if(doc!==editor.state.doc){showReview();return;}
        closePanel();if(isPages())showPages(false);
        const node=doc.nodeAt(pos);
        if(node.isAtom)editor.commands.setNodeSelection(pos);else editor.commands.setTextSelection(pos+1);
        editor.commands.focus();editor.view.nodeDOM(pos)?.scrollIntoView?.({block:'center'});
      };list.append(item);
    }
  }
  function openPanel(id){
    const trigger=el(id);if(opener===trigger){closePanel(true);return;}
    closePanel();opener=trigger;trigger.setAttribute('aria-expanded','true');
    const review=id==='review-document',label=review?'Accessibility checks':'View settings';
    panel.querySelector('strong').textContent=label;panel.setAttribute('aria-label',label);
    el('view-settings').hidden=review;el('access-results').hidden=!review;
    if(review)showReview();
    panel.hidden=false;el('close-status').focus();
  }
  function setFocus(value){
    focus=value;closePanel();document.body.classList.toggle('journal-focus',focus);
    const b=el('focus-view');b.setAttribute('aria-pressed',String(focus));
    b.setAttribute('aria-label',focus?'Exit focus mode':'Focus mode');
    b.innerHTML=focus?'Exit focus':focusIcon;
    window.Journal?.postMessage(JSON.stringify({journalFocus:focus}));schedule();
  }
  for(const [id,run] of Object.entries({
    'zoom-out':()=>setZoom((Math.ceil(parseInt(el('zoom-value').textContent)/10)-1)*10),
    'zoom-in':()=>setZoom((Math.floor(parseInt(el('zoom-value').textContent)/10)+1)*10),
    'zoom-value':()=>setZoom(null),'fit-view':()=>setZoom(null),
    'write-view':()=>{if(isPages())showPages(false);},'pages-view':()=>{if(!isPages())showPages(true);},
    'focus-view':()=>setFocus(!focus),'view-options':()=>openPanel('view-options'),
    'review-document':()=>openPanel('review-document'),'close-status':()=>closePanel(true),
    'page-setup':()=>{
      syncPageSelection();closePanel();
      window.Journal?.postMessage(JSON.stringify({pageSetup:true}));
    },
  })){
    const b=el(id);b.addEventListener('mousedown',e=>e.preventDefault());b.onclick=run;
  }
  for(const id of ['view-options','review-document']){
    el(id).setAttribute('aria-haspopup','dialog');el(id).setAttribute('aria-expanded','false');el(id).setAttribute('aria-controls',panel.id);
  }
  el('compact-zoom').onchange=e=>setZoom(e.target.value===''?null:Number(e.target.value));
  for(const [source,target] of [['menu-continuous','write-view'],['menu-pages','pages-view'],['compact-focus','focus-view'],['compact-review','review-document']]){
    el(source).onclick=()=>{closePanel();el(target).click();};
  }
  el('view-zoom').oninput=e=>setZoom(Number(e.target.value));
  for(const [id,key] of [['ruler-x','horizontal'],['ruler-y','vertical'],['check-spelling','spelling'],['tool-descriptions','descriptions'],['writing-language','language']]){
    el(id).onchange=e=>{prefs[key]=key==='language'?e.target.value:e.target.checked;applyView();saveView();};
  }
  document.addEventListener('pointerdown',e=>{if(!panel.hidden && !panel.contains(e.target) && !opener?.contains(e.target))closePanel();},true);
  document.addEventListener('keydown',e=>{
    if(e.key!=='Escape')return;
    if(!panel.hidden){e.preventDefault();e.stopImmediatePropagation();closePanel(true);}
    else if(focus && el('picture-position').hidden && el('choice-menu').hidden){e.preventDefault();e.stopImmediatePropagation();setFocus(false);}
  },true);
  for(const area of [sheets,canvas])area.addEventListener('scroll',schedule,{passive:true});
  const writeResize=window.ResizeObserver ? new ResizeObserver(()=>{fitWritingWidth();schedule();}) : null;
  writeResize?.observe(canvas);
  writeResize?.observe(sheets);
  window.addEventListener('resize',applyView);
  window.addEventListener('journal-theme',schedule);
  editor.on('destroy',()=>{
    cancelAnimationFrame(frame);
    writeResize?.disconnect();
    horizontalScroll.remove();
    window.removeEventListener('resize',applyView);
    window.removeEventListener('journal-theme',schedule);
  });
  window.setJournalFocus=setFocus;
  editor.on('selectionUpdate',schedule);editor.on('transaction',schedule);
  const restore=value=>{
    if(value && typeof value==='object'){
      prefs.zoom=Number.isFinite(value.zoom)?Math.max(25,Math.min(250,value.zoom)):null;
      prefs.compactZoom=Number.isFinite(value.compactZoom)?Math.max(25,Math.min(250,value.compactZoom)):null;
      prefs.horizontal=value.horizontal===true;prefs.vertical=value.vertical===true;
      prefs.language=[...el('writing-language').options].some(o=>o.value===value.language)?value.language:'';
      prefs.spelling=value.spelling!==false;prefs.descriptions=value.descriptions!==false;
    }
    applyView();
  };
  return {actualScale,writeScale,schedule,restore,setPageCount:n=>{writingPages=n;schedule();},preferences:()=>({...prefs})};
}
