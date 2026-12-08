import {resizedShapeBox,shapeDimensions} from './shape_picture.mjs';
import {layoutTabs} from './ruler_format.mjs';
import {applyGroupMove,clearGroupPreview,fitGroupMove,measureGroup,renderGroupPreview,rotateGroup,scaleGroup} from './page_groups.mjs';
import {groupMembers,groupObjectLabel} from './page_groups.mjs';
import {flattenPictureGroup,nearbyCopyAnchor} from './group_clipboard.mjs';
import {contourRows} from './picture_wrap.mjs';
import {journalStatusBar} from './status_bar.mjs';
import {inlinePicturePlacement,isInlinePicture} from './inline_picture.mjs';
import {enablePictureMove} from './picture_move.mjs';
import {cleanHTML} from './core.mjs';
import {enablePagedInput} from './paged_input.mjs';
import {NodeSelection,TextSelection} from '@tiptap/pm/state';
import {closeHistory} from '@tiptap/pm/history';
import {validAnchor,pageCSS,pageSize,paginate} from './picture_pages.mjs';
import {isOutlineBoundary,noteSelector} from './document_references.mjs';
import {chapterTitleParagraph,pageTextEditor} from './page_text.mjs';

const rounded = n => Number(n.toFixed(3));
const clamp = (n,min,max) => Math.max(min,Math.min(max,n));
const anchorValue = (page,x,y) => [page,rounded(x),rounded(y)].join(' ');
const aspectLocked=node=>node.attrs.aspectLock===null?!node.attrs.shape:node.attrs.aspectLock==='true';
const pageHeaderOrFooter=':is(.journal-running-header,.journal-page-footer)';

export function pictureControls(editor,initial,openMenu,statusOptions) {
  const el=id=>document.getElementById(id), canvas=el('canvas'), toggle=el('picture-pages');
  let setup=initial.page || {},preview=false,displayed=null,drag=null,pendingForm=null,frame,revision=0;
  const sheetArea=document.createElement('main');sheetArea.id='picture-sheets';sheetArea.tabIndex=0;sheetArea.hidden=true;
  canvas.after(sheetArea);
  let displayedDoc=null;
  let pendingReference=null;
  const pieceOffsets=new WeakMap();
  const inlineUnits='br:not([data-page-placeholder]),img,'+noteSelector;
  const visibleUnits=root=>root.textContent.length+root.querySelectorAll(inlineUnits).length;
  const frameBox=document.createElement('div');frameBox.id='picture-frame';frameBox.hidden=true;
  const handle=document.createElement('button');handle.type='button';handle.id='inline-picture-handle';
  handle.setAttribute('aria-label','Move inline picture');handle.setAttribute('aria-pressed','false');
  handle.innerHTML='<svg viewBox="0 0 16 16" width="15" height="15" aria-hidden="true"><path d="M5 2h6M8 2v12m-3 0h6" fill="none" stroke="currentColor" stroke-width="1.8"/></svg>';
  frameBox.append(handle);
  const rotateHandle=document.createElement('button');rotateHandle.type='button';
  rotateHandle.id='picture-rotate-handle';rotateHandle.setAttribute('aria-label','Drag to rotate picture');
  rotateHandle.innerHTML='<svg viewBox="0 0 24 24" width="17" height="17" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M20 7v5h-5M20 12a8 8 0 1 0-3 6"/></svg>';
  frameBox.append(rotateHandle);
  const panel=document.createElement('form');panel.id='picture-position';panel.hidden=true;panel.setAttribute('role','dialog');panel.setAttribute('aria-label','Exact picture position');
  panel.innerHTML='<strong>Exact position</strong><label>Page <input name="page" type="number" min="1" max="999" step="1" required></label><label>From left edge (in) <input name="left" type="number" min="0" step="any" required></label><label>From top edge (in) <input name="top" type="number" min="0" step="any" required></label><span class="position-error" role="alert"></span><div><button type="submit">Place picture</button> <button type="button">Cancel</button></div>';
  const rotationPanel=document.createElement('form');rotationPanel.id='picture-rotation';rotationPanel.hidden=true;
  rotationPanel.setAttribute('role','dialog');rotationPanel.setAttribute('aria-label','Rotate object');
  rotationPanel.innerHTML='<strong>Rotate object</strong><label>Angle (degrees) <input name="angle" type="number" min="-360" max="360" step="1" required></label><div><button type="button" data-turn="-90">Left 90°</button> <button type="button" data-turn="90">Right 90°</button></div><div><button type="submit">Apply rotation</button> <button type="button" data-cancel>Cancel</button></div>';
  document.body.append(panel,rotationPanel,frameBox);
  const style=document.createElement('style');
  style.textContent=pageCSS+`
#picture-sheets{outline:none;flex:1;min-height:0;overflow:auto;padding:12px;background:var(--toolbar);overscroll-behavior:contain}
#picture-sheets .journal-sheet > ${pageHeaderOrFooter}{user-select:none;-webkit-user-select:none;cursor:default}
.picture-page{margin:0 auto 16px}.picture-page .journal-sheet{box-shadow:0 0 0 1px var(--outline)}
/* Only the document viewport scrolls. A hidden overflow frame can still scroll
   when WebKit reveals a caret, shifting the paper inside its scaled frame. */
.picture-page-frame,.picture-page .journal-sheet{overflow:clip}
@supports not (overflow:clip){
  .picture-page-frame,.picture-page .journal-sheet{overflow:visible;clip-path:inset(0)}
}
@media screen{
  .picture-page .journal-sheet{background-color:var(--paper);color:var(--text)}
  .picture-page .journal-band a{color:var(--accent)}
  .picture-page .journal-sheet :is(td,th){border-color:var(--outline)}
}
.journal-sheet img[data-picture-index],.tiptap img[src]{cursor:grab;touch-action:none;user-select:none;-webkit-user-drag:none}
.page-group-preview{pointer-events:none;z-index:4;outline:2px dashed var(--accent)}
.journal-sheet>.page-group-preview{position:absolute}
body>.page-group-preview{position:fixed;padding:0}
.page-group-preview>:is(img,table){position:absolute;margin:0;max-width:none;max-height:none;pointer-events:none;z-index:auto}
.journal-sheet>[data-group-moving],.tiptap table[data-group-moving]{visibility:hidden}
.journal-sheet>.picture-move-ghost{position:absolute;max-width:none;max-height:none;pointer-events:none;z-index:4;outline:2px solid #0769c8;box-shadow:0 0 0 3px white}
.journal-measure{position:fixed;left:-20000px;top:0;visibility:hidden;pointer-events:none}
#picture-frame{position:fixed;z-index:3;outline:2px solid #0769c8;box-shadow:0 0 0 3px white;pointer-events:none}
#picture-frame button{position:absolute;pointer-events:auto;touch-action:none;width:26px;height:26px;min-width:0;min-height:0;background:transparent;border:0;padding:0;transform:translate(-50%,-50%)}
#picture-frame:not([data-shape]) button[data-edge]{display:none}
#picture-frame[data-group] button[data-edge]{display:none}
#picture-frame button[data-corner]::after{content:'';display:block;width:10px;height:10px;margin:auto;border-radius:2px;background:white;border:2px solid #075ca8;box-shadow:0 0 0 1px white}
#picture-frame button:focus-visible{outline:2px solid #1987f4}
#picture-rotate-handle{left:50%;top:-34px;background:var(--paper)!important;border:1px solid #075ca8!important;border-radius:50%;display:grid;place-items:center;cursor:grab}
#picture-rotate-handle::after{content:'';position:absolute;top:100%;height:8px;border-left:2px solid #075ca8}
#picture-frame[data-inline]:not([data-narrow]) [data-corner^=s]{width:15px;height:21px;transform:translate(0,-100%)}
#picture-frame[data-inline]:not([data-narrow]) [data-corner=se]{transform:translate(-100%,-100%)}
#picture-frame[data-inline]:not([data-narrow]) [data-corner^=s]::after{position:absolute;bottom:0}
#picture-frame[data-inline]:not([data-narrow]) [data-corner=sw]::after{left:0}
#picture-frame[data-inline]:not([data-narrow]) [data-corner=se]::after{right:0}
#picture-frame #inline-picture-handle{inset-inline-start:16px;bottom:0;transform:none;display:grid;place-items:center;width:20px;height:21px;border:1px solid #075ca8;border-radius:4px 4px 0 0;background:#fff;color:#075ca8;cursor:grab}
#inline-picture-handle::before{content:'';position:absolute;pointer-events:none;inset-inline-end:100%;bottom:-1px;width:17px;border-bottom:2px solid #0769c8}
#picture-frame[data-narrow] #inline-picture-handle{inset-inline-start:0;top:calc(100% + 14px);bottom:auto}
#picture-frame[data-narrow] #inline-picture-handle::before{inset-inline-start:-1px;top:-15px;width:0;height:14px;border:0;border-inline-start:2px solid #0769c8}
#picture-frame #inline-picture-handle[aria-pressed=true]{background:#075ca8;color:#fff}
#inline-picture-caret{position:fixed;z-index:8;width:3px;background:#086ecb;box-shadow:0 0 0 1px white;pointer-events:none;transform:translateX(-50%)}
#inline-picture-caret::before,#inline-picture-caret::after{content:'';position:absolute;left:-2px;width:7px;height:2px;background:#086ecb;box-shadow:0 0 0 1px white}
#inline-picture-caret::before{top:0}#inline-picture-caret::after{bottom:0}
.placing-inline-picture :is(.tiptap,.journal-sheet,.journal-band){cursor:text}
@media print{#inline-picture-caret{display:none!important}}
#picture-position,#picture-rotation{position:fixed;top:50%;left:50%;transform:translate(-50%,-50%);z-index:9;display:grid;gap:10px;width:min(290px,94vw);max-height:94vh;overflow:auto;padding:16px;border:2px solid var(--outline);border-radius:8px;background:var(--toolbar);color:var(--text);font:14px system-ui}
#picture-position label,#picture-rotation label{display:flex;align-items:center;justify-content:space-between;gap:8px}
#picture-position input,#picture-rotation input{width:86px}.position-error:empty{display:none}
.tiptap img[data-journal-anchor]{outline:1px dashed var(--accent)}.tiptap img[src]{-webkit-touch-callout:none}
@media print{#picture-frame,#picture-position,#picture-rotation{display:none!important}}
`;document.head.append(style);

  function selected(){
    const s=editor.state.selection;
    return s instanceof NodeSelection && s.node.type.name==='journalImage'?s:null;
  }
  async function copyGroupPicture(selection){
    // Any member may be the selected one, a text box included.
    if(!(selection instanceof NodeSelection))return {error:'Select the group, then copy again.'};
    const members=groupMembers(editor.state.doc,selection.node);
    if(members.length<2)return {error:'Select the group, then copy again.'};
    if(!preview || displayedDoc!==editor.state.doc)
      return {error:'Open Pages view to copy this group as one picture.'};
    const plan=measureGroup(editor.view,sheetArea,number=>pageSize(setup,number),
      {from:selection.from,node:selection.node});
    if(plan?.error)return {error:plan.error};
    try{
      const image=await flattenPictureGroup(plan);
      const copy=document.createElement('img');
      copy.src=image.src;
      copy.alt='Copied picture group';
      copy.setAttribute('width',String(image.width));
      copy.setAttribute('height',String(image.height));
      copy.setAttribute('data-journal-anchor',nearbyCopyAnchor(plan,pageSize(setup,plan.page)));
      copy.setAttribute('data-journal-flow','front');
      copy.setAttribute('data-journal-group-copy','1');
      return {html:'<p>'+copy.outerHTML+'</p>',text:'[Copied picture group]',
        members:members.map(member=>member.pos),labels:members.map(member=>groupObjectLabel(member.node))};
    }catch(error){return {error:error.message || 'Could not copy this group.'};}
  }
  const groupDestination=(item,anchor)=>fitGroupMove(editor.view,sheetArea,number=>pageSize(setup,number),item,anchor);
  function commit(from,node,changes,moveGroup=false){
    if(editor.state.doc.nodeAt(from)!==node)return false;
    const group=moveGroup && groupDestination({from,node},validAnchor(changes.anchor));
    if(group?.error){el('notice').textContent=group.error;return false;}
    const tr=closeHistory(editor.state.tr);
    if(group)applyGroupMove(tr,group,from,changes);
    else tr.setNodeMarkup(from,undefined,{...node.attrs,...changes});
    tr.setSelection(NodeSelection.create(tr.doc,from));editor.view.dispatch(tr);
    editor.view.dispatch(closeHistory(editor.state.tr));return true;
  }
  function commitGroupResize(from,doc,plan){
    if(editor.state.doc!==doc)return false;
    const tr=closeHistory(editor.state.tr);
    for(const {node,pos,x,y,width,height} of plan.boxes){
      if(node.type.name!=='journalImage')return false;
      const w=Math.max(1,Math.round(width)),h=Math.max(1,Math.round(height));
      const shape=node.attrs.shape?statusOptions.resizeShape(node,w,h):{};
      const stretched=Math.abs(plan.scaleX-plan.scaleY)>.001;
      tr.setNodeMarkup(pos,undefined,{...node.attrs,...shape,width:w,
        height:node.attrs.shape?null:stretched || node.attrs.height?h:null,
        anchor:anchorValue(plan.page,x,y)});
    }
    tr.setSelection(NodeSelection.create(tr.doc,from));
    editor.view.dispatch(tr);editor.view.dispatch(closeHistory(editor.state.tr));
    return true;
  }
  let rotationTarget=null;
  function applyRotation(item,angle){
    const {from,node}=item;
    if(editor.state.doc.nodeAt(from)!==node)return;
    const target=((angle%360)+360)%360;
    const previous=((Number(node.attrs.rotation)||0)%360+360)%360;
    const delta=target-previous;
    if(!delta)return;
    const group=preview?measureGroup(editor.view,sheetArea,number=>pageSize(setup,number),item):null;
    if(group?.boxes?.length>1){
      if(group.boxes.some(box=>box.node.type.name!=='journalImage')){
        el('notice').textContent='This group includes a table. Rotate pictures after ungrouping.';
        return;
      }
      const plan=rotateGroup(group,delta),page=pageSize(setup,plan.page);
      // Keep every anchor valid even when a rotated visual edge extends past
      // the paper. A large group may crop at the page edge, but the requested
      // rotation must still save instead of snapping back on pointer release.
      let shiftX=Math.max(0,-Math.min(...plan.boxes.map(box=>box.x)));
      let shiftY=Math.max(0,-Math.min(...plan.boxes.map(box=>box.y)));
      if(plan.width<=page.imageRight-page.imageLeft){
        if(plan.left+shiftX<page.imageLeft)shiftX+=page.imageLeft-plan.left-shiftX;
        else if(plan.left+plan.width+shiftX>page.imageRight)
          shiftX+=page.imageRight-plan.left-plan.width-shiftX;
      }
      if(plan.height<=page.height){
        if(plan.top+shiftY<0)shiftY-=plan.top+shiftY;
        else if(plan.top+plan.height+shiftY>page.height)
          shiftY+=page.height-plan.top-plan.height-shiftY;
      }
      shiftX=Math.max(shiftX,-Math.min(...plan.boxes.map(box=>box.x)));
      shiftY=Math.max(shiftY,-Math.min(...plan.boxes.map(box=>box.y)));
      const tr=closeHistory(editor.state.tr);
      for(const box of plan.boxes)tr.setNodeMarkup(box.pos,undefined,
        {...box.node.attrs,anchor:anchorValue(plan.page,box.x+shiftX,box.y+shiftY),
          rotation:box.rotation});
      tr.setSelection(NodeSelection.create(tr.doc,from));
      editor.view.dispatch(tr);editor.view.dispatch(closeHistory(editor.state.tr));
      return;
    }
    commit(from,node,{rotation:target});
  }
  function openRotation(item){
    rotationTarget=item;
    rotationPanel.elements.angle.value=String(Number(item.node.attrs.rotation)||0);
    rotationPanel.hidden=false;
    rotationPanel.elements.angle.focus();
  }
  rotationPanel.onsubmit=event=>{
    event.preventDefault();
    if(rotationTarget && rotationPanel.reportValidity())applyRotation(rotationTarget,
      rotationPanel.elements.angle.valueAsNumber);
    rotationPanel.hidden=true;rotationTarget=null;
  };
  rotationPanel.querySelector('[data-cancel]').onclick=()=>{rotationPanel.hidden=true;rotationTarget=null;schedule();};
  for(const button of rotationPanel.querySelectorAll('[data-turn]'))button.onclick=()=>{
    if(rotationTarget)applyRotation(rotationTarget,
      (Number(rotationTarget.node.attrs.rotation)||0)+Number(button.dataset.turn));
    rotationPanel.hidden=true;rotationTarget=null;
  };
  function sourcePictures(){return [...editor.view.dom.querySelectorAll('img[src]')];}
  function ratio(img){return img?.naturalWidth ? img.naturalHeight/img.naturalWidth : 1;}
  function objectRatio(node,img){return node.attrs.height ? node.attrs.height/node.attrs.width : ratio(img);}
  const contourCache=new WeakMap();
  function makeSheets(source,forPreview){
    const original=sourcePictures(),ratios=new Map(original.filter(i=>i.naturalWidth).map(i=>[i.getAttribute('src'),ratio(i)]));
    [...source.querySelectorAll('img[src]')].forEach((img,index)=>{
      if(forPreview){img.dataset.pictureIndex=index;img.tabIndex=0;}
      const r=ratios.get(img.getAttribute('src'));
      if(!r)throw Error('The picture is still loading. Try again in a moment.');
      const height=Number(img.getAttribute('height')),width=Number(img.getAttribute('width'));
      img.style.aspectRatio='1 / '+(height>0 && width>0?height/width:r);
    });
    const host=document.createElement('div');host.className='journal-measure';document.body.append(host);
    const contourFor=src=>{
      const image=original.find(i=>i.getAttribute('src')===src);
      if(!image?.naturalWidth)return null;
      const cached=contourCache.get(image);
      if(cached?.src===src)return cached.rows;
      const rows=contourRows(image);contourCache.set(image,{src,rows});return rows;
    };
    try{paginate(host,source,setup,ratios,contourFor);return [...host.children];}finally{host.remove();}
  }
  function fitSheets(){
    for(const sheet of sheetArea.querySelectorAll('.journal-sheet')){
      const scale=bar.actualScale(Math.min(1,Math.max(1,sheetArea.clientWidth-26)/pageSize(setup).width));
      const holder=sheet.parentElement,box=holder.parentElement;
      sheet.style.transform='scale('+scale+')';sheet.style.transformOrigin='top left';
      holder.style.height=pageSize(setup).height*scale+'px';box.style.width=pageSize(setup).width*scale+'px';
    }
    placeHandles();bar.schedule();
    sheetArea.dispatchEvent(new window.Event('journal-layout'));
  }
  async function render(pageToShow){
    const token=++revision;
    try{
      await Promise.all(sourcePictures().map(i=>i.decode?.().catch(()=>{})));await document.fonts?.ready;
      if(!preview || token!==revision || pageInput.isComposing())return;
      drawSheets(pageToShow);
    }catch(error){el('notice').textContent=error.message;}
  }
  function pageContent(){
      const content=document.createElement('div');content.innerHTML=editor.getHTML();
      const children=Array.from(content.children);
      editor.state.doc.forEach((_node,pos,index)=>{if(children[index])children[index].dataset.blockPos=String(pos);});
      // Pagination clones or splits text blocks. Keep their model positions on the preview only.
      const blocks=content.querySelectorAll('p,h1,h2,h3,h4,h5,h6,pre');
      const rows=content.querySelectorAll('tr'),cells=content.querySelectorAll('td,th');
      const images=content.querySelectorAll('img[src]');
      const notes=content.querySelectorAll(noteSelector);
      let index=0,row=0,cell=0,picture=0,note=0;
      editor.state.doc.descendants((node,pos)=>{
        const role=node.type.spec.tableRole;
        if(role==='row' && rows[row])rows[row++].dataset.rowPos=String(pos);
        if((role==='cell' || role==='header_cell') && cells[cell])cells[cell++].dataset.cellPos=String(pos);
        if(node.isTextblock){
          node.forEach((child,offset)=>{
            if(child.type.name==='journalImage' && images[picture])images[picture++].dataset.objectPos=String(pos+1+offset);
            if(child.type.name==='journalNote' && notes[note])notes[note++].dataset.notePos=String(pos+1+offset);
          });
          const block=blocks[index++];
          if(block && block.textContent===node.textBetween(0,node.content.size,'',child=>child.type.name==='journalTab'?'\t':''))block.dataset.writingPos=String(pos);
          return false;
        }
      });
      return content;
  }
  let countTimer,countRevision=0;
  function countWritingPages(){
    const token=++countRevision;
    clearTimeout(countTimer);
    bar.setPageCount(0);
    if(preview || window.innerWidth<520)return;
    countTimer=setTimeout(async()=>{
      try{
        await Promise.all(sourcePictures().map(i=>i.decode?.().catch(()=>{})));await document.fonts?.ready;
        if(!preview && token===countRevision && !editor.isDestroyed)bar.setPageCount(makeSheets(pageContent(),true).length);
      }catch{ /* A picture may still be loading; its load event retries the count. */ }
    },700);
  }
  function drawSheets(pageToShow){
      const pages=makeSheets(pageContent(),true),top=sheetArea.scrollTop,left=sheetArea.scrollLeft;
      const active=document.activeElement===sheetArea;
      bar.setPageCount(pages.length);
      const boxes=pages.map(sheet=>{
        const box=document.createElement('div'),holder=document.createElement('div');
        for(const region of sheet.querySelectorAll(':scope > '+pageHeaderOrFooter)){
          region.contentEditable='false';
          region.title=region.matches('.journal-running-header')?'Double-click to edit header':'Double-click to edit footer';
        }
        box.className='picture-page';holder.className='picture-page-frame';holder.append(sheet);box.append(holder);return box;
      });
      const offsets=new Map();
      for(const sheet of pages)for(const piece of sheet.querySelectorAll('[data-writing-pos]')){
        const key=piece.dataset.writingPos,start=offsets.get(key)||0;
        pieceOffsets.set(piece,start);
        offsets.set(key,start+visibleUnits(piece));
      }
      sheetArea.replaceChildren(...boxes);
      displayedDoc=editor.state.doc;
      fitSheets();
      sheetArea.scrollTop=top;
      sheetArea.scrollLeft=left;
      const reference=pendingReference?.doc===displayedDoc
        ? sheetArea.querySelector(pendingReference.selector)
        : null;
      pendingReference=null;
      if(reference){
        const entry=reference.closest('.journal-note-entry');
        (entry ?? reference).scrollIntoView({block:entry?'nearest':'start',inline:'nearest'});
        reference.focus({preventScroll:true});
      }else if(pageToShow)boxes[pageToShow-1]?.scrollIntoView({block:'start'});
      else if(active)restorePageSelection(true);
      placeHandles();
  }
  function refreshViewChoices(){
    let anchored=false;
    editor.state.doc.descendants(node=>{
      if(node.attrs.anchor)anchored=true;
      return !anchored;
    });
    document.body.toggleAttribute('data-page-positions',anchored);
    toggle.hidden=anchored && preview;
    return anchored;
  }
  function showPages(on,page,immediate=false){
    preview=on;canvas.hidden=on;sheetArea.hidden=!on;toggle.innerHTML=statusOptions.icon('M4 3h16v18H4zM7 7h10M7 11h10M7 15h6');
    refreshViewChoices();
    toggle.setAttribute('aria-label',on?'Switch to continuous view':'Switch to page view');toggle.setAttribute('aria-pressed',String(on));
    bar.schedule();
    if(on){if(immediate){revision++;drawSheets(page);}else render(page);}else {revision++;pendingReference=null;sheetArea.replaceChildren();sheetArea.dispatchEvent(new window.Event('journal-layout'));editor.view.focus();schedule();countWritingPages();}
    statusOptions.saveView();
  }
  function revealReference(selector){
    pendingReference={doc:editor.state.doc,selector};
    if(preview)render();
    else showPages(true);
  }
  // Map a selection on a numbered page to the same text in Write, including split paragraphs.
  function writingPosition(container,offset,preferPrevious){
    const element=container.nodeType===3?container.parentElement:container;
    const block=element.closest?.('[data-writing-pos]');
    if(!block || !sheetArea.contains(block))return null;
    const start=Number(block.dataset.writingPos),model=editor.state.doc.nodeAt(start);
    if(!model?.isTextblock)return null;
    const prefix=document.createRange();prefix.selectNodeContents(block);prefix.setEnd(container,offset);
    let remaining=visibleUnits(prefix.cloneContents())+(pieceOffsets.get(block)||0);
    let result=start+1+model.content.size;
    model.forEach((child,pos)=>{
      const length=child.type.name==='journalImage' && child.attrs.anchor?0:child.nodeSize;
      if(!length || remaining<0)return;
      if(remaining<length || (preferPrevious && remaining===length)){
        result=start+1+pos+remaining;remaining=-1;
      }else remaining-=length;
    });
    return result;
  }
  // Restoring a selection uses the same units as writingPosition. A split
  // paragraph may have several visible fragments of a single model node.
  function pagePoint($pos,preferPrevious){
    if(!$pos.parent.isTextblock)return null;
    let offset=0;
    $pos.parent.forEach((node,start)=>{
      if(start<$pos.parentOffset && !(node.type.name==='journalImage' && node.attrs.anchor)){
        offset+=Math.min(node.nodeSize,$pos.parentOffset-start);
      }
    });
    const pieces=[...sheetArea.querySelectorAll('[data-writing-pos="'+$pos.before()+'"]')];
    for(const [index,piece] of pieces.entries()){
      let remaining=offset-(pieceOffsets.get(piece) || 0);
      const length=visibleUnits(piece);
      if(remaining<0 || remaining>length ||
        (remaining===length && !preferPrevious && index<pieces.length-1))continue;
      if(!length)return [piece,0];
      const walk=document.createTreeWalker(piece,NodeFilter.SHOW_TEXT|NodeFilter.SHOW_ELEMENT);
      for(let node=walk.nextNode();node;node=walk.nextNode()){
        const text=node.nodeType===Node.TEXT_NODE;
        if(!text && !node.matches(inlineUnits))continue;
        const units=text?node.length:1;
        if(remaining<=units){
          if(text)return [node,remaining];
          return [node.parentNode,[...node.parentNode.childNodes].indexOf(node)+remaining];
        }
        remaining-=units;
      }
    }
    return null;
  }
  function restorePageSelection(reveal=false){
    if(!preview || displayedDoc!==editor.state.doc || pageInput.isComposing())return;
    const selection=editor.state.selection;
    if(!(selection instanceof TextSelection))return;
    const anchor=pagePoint(selection.$anchor,!selection.empty && selection.anchor>selection.head);
    const head=selection.empty?anchor:pagePoint(selection.$head,selection.head>selection.anchor);
    if(!anchor || !head)return;
    const native=document.getSelection();
    native.setBaseAndExtent(...anchor,...head);
    if(reveal){
      const range=document.createRange();
      range.setStart(...head);range.collapse(true);
      const caret=range.getBoundingClientRect(),area=sheetArea.getBoundingClientRect();
      if(caret.height && caret.bottom>area.bottom-6)sheetArea.scrollTop+=caret.bottom-area.bottom+12;
      if(caret.height && caret.top<area.top+6)sheetArea.scrollTop+=caret.top-area.top-12;
    }
  }
  function focusPage(){
    sheetArea.focus({preventScroll:true});
    restorePageSelection(true);
  }
  function syncPageSelection(){
    if(!preview || displayedDoc!==editor.state.doc || pageInput.isComposing() || document.body.classList.contains('selecting-cells'))return;
    const selection=document.getSelection();
    if(!selection?.rangeCount)return;
    const range=selection.getRangeAt(0);
    const from=writingPosition(range.startContainer,range.startOffset,false);
    const to=range.collapsed?from:writingPosition(range.endContainer,range.endOffset,true);
    if(from!==null && to!==null && (from!==editor.state.selection.from || to!==editor.state.selection.to)){
      editor.commands.setTextSelection({from,to});
    }
  }
  const pageInput=enablePagedInput({editor,sheets:sheetArea,syncSelection:syncPageSelection,
    position:writingPosition,repaint:render,restoreSelection:restorePageSelection});
  // Generated page text shares the page element with editable body text.
  // Stop a drag here before WebKit treats it as a document selection.
  for(const type of ['pointerdown','selectstart','dblclick']){
    sheetArea.addEventListener(type,event=>{
      const target=event.target.closest?.(pageHeaderOrFooter);
      let region=target?.matches('.journal-running-header')?'header':target?'footer':null;
      if(!region && type==='dblclick' && event.target.matches?.('.journal-sheet')){
        const sheet=event.target,bounds=sheet.getBoundingClientRect();
        const page=pageSize(setup,Number(sheet.dataset.page));
        const y=(event.clientY-bounds.top)*page.height/bounds.height;
        if(y<page.top)region='header';
        else if(y>page.height-page.bottom)region='footer';
      }
      if(!region)return;
      event.preventDefault();
      event.stopImmediatePropagation();
      if(type==='dblclick'){
        const field=event.target.closest('.journal-page-number')?'number':
          event.target.closest('.journal-running-title')?'chapter':'custom';
        editPageText(region,event.target.closest('.journal-sheet'),field);
      }
    },true);
  }
  document.addEventListener('selectionchange',syncPageSelection);
  el('tools').addEventListener('pointerdown',()=>{
    if(!(editor.state.selection instanceof NodeSelection))syncPageSelection();
  },true);
  toggle.addEventListener('mousedown',event=>event.preventDefault());
  toggle.onclick=()=>showPages(!preview);
  function applyPage(value) {
    const gutterAdded=!setup.gutter && value.gutter>0;
    setup=value;initial.page=value;
    const surface=canvas.querySelector('.writing-surface');
    for (const [edge,length] of Object.entries(pageSize(setup,0)))
      if (['left','right','top','bottom'].includes(edge)) surface.style.setProperty('--margin-'+edge,length+'px');
    if(gutterAdded && !preview)showPages(true);
    else if(preview)render();else countWritingPages();
    bar.schedule();
  }
  window.setJournalPage=applyPage;
  const displayPageText=pageTextEditor({...statusOptions,save(region,html,fields){
    const key=region==='header'?'headerHtml':'footerHtml';
    const inHeader=region==='header'?fields.showNumber:['header','both'].includes(setup.pageNumbers);
    const inFooter=region==='footer'?fields.showNumber:['footer','both'].includes(setup.pageNumbers);
    const chapterTitleFormats=fields.chapterFormat
      ? {...setup.chapterTitleFormats,[fields.chapterTitle]:fields.chapterFormat}
      : setup.chapterTitleFormats;
    const patch={
      [key]:html,
      pageNumbers:inHeader?(inFooter?'both':'header'):(inFooter?'footer':'none'),
      hideFirstNumber:fields.hideFirst,hideChapterNumbers:fields.hideChapter,
      ...(region==='header'?{
        chapterHeaders:fields.showChapter,chapterTitleStyle:fields.chapterStyle,headerNumberStyle:fields.numberStyle,
        chapterTitleFormats,
      }:{footerNumberStyle:fields.numberStyle}),
    };
    applyPage({...setup,...patch});
    if(!preview)showPages(true);
    window.Journal?.postMessage(JSON.stringify({pageText:{
      header:setup.headerHtml ?? '',footer:setup.footerHtml ?? '',
      pageNumbers:setup.pageNumbers,chapterHeaders:setup.chapterHeaders===true,
      hideFirstNumber:setup.hideFirstNumber===true,hideChapterNumbers:setup.hideChapterNumbers===true,
      chapterTitleStyle:setup.chapterTitleStyle,headerNumberStyle:setup.headerNumberStyle,footerNumberStyle:setup.footerNumberStyle,
      chapterTitleFormats:setup.chapterTitleFormats,
    }}));
  }});
  function editPageText(region,sheet=null,target='custom'){
    syncPageSelection();
    if(!sheet){
      const viewport=sheetArea.getBoundingClientRect();
      sheet=[...sheetArea.querySelectorAll('.journal-sheet')].find(page=>{
        const rect=page.getBoundingClientRect();
        return rect.bottom>viewport.top && rect.top<viewport.bottom;
      });
    }
    const number=Number(sheet?.dataset.page ?? 1);
    let title=sheet?.dataset.chapterTitle ?? '';
    if(!sheet){
      editor.state.doc.forEach((node,position)=>{
        if(position<editor.state.selection.to && node.type.name==='heading' && node.attrs.outlineRole!=='subchapter' &&
           (node.attrs.level===1 || node.attrs.sectionStart || isOutlineBoundary(node.attrs.outlineRole)))title=node.textContent.replace(/\s+/gu,' ').trim();
      });
    }
    displayPageText(region,region==='header'?setup.headerHtml:setup.footerHtml,{
      target,title,number,first:number===1,
      chapterStart:sheet?.dataset.chapterStart==='true',
      showChapter:setup.chapterHeaders===true,
      showNumber:[region,'both'].includes(setup.pageNumbers),
      hideFirst:setup.hideFirstNumber===true,hideChapter:setup.hideChapterNumbers===true,
      chapterStyle:setup.chapterTitleStyle,
      chapterFormat:chapterTitleParagraph(title,setup.chapterTitleFormats),
      numberStyle:region==='header'?setup.headerNumberStyle:setup.footerNumberStyle,
    });
  }
  window.journalPrintablePages=html=>{
    const d=new DOMParser().parseFromString(html,'text/html');
    d.body.innerHTML=cleanHTML(d.body.innerHTML);
    const pages=makeSheets(d.body,false);d.body.replaceChildren(...pages);
    const s=d.createElement('style');s.textContent=pageCSS+'@page{size:'+setup.width+'pt '+setup.height+'pt;margin:0}html,body{display:block;margin:0!important;padding:0!important;max-width:none!important}';d.head.append(s);
    d.documentElement.lang=document.documentElement.lang;d.body.setAttribute('data-journal-pages','true');return '<!doctype html>'+d.documentElement.outerHTML;
  };
  function selectPagePicture(img){
    const original=sourcePictures()[Number(img.dataset.pictureIndex)];
    if(!original)return null;
    const selection=document.getSelection();
    if(selection && sheetArea.contains(selection.anchorNode))selection.removeAllRanges();
    const from=editor.view.posAtDOM(original,0);
    editor.view.dispatch(editor.state.tr.setSelection(NodeSelection.create(editor.state.doc,from)));
    placeHandles();return selected();
  }
  function placeHandles(){
    const s=selected(),source=s && editor.view.nodeDOM(s.from);
    const index=source && preview?sourcePictures().indexOf(source):-1;
    displayed=preview?sheetArea.querySelector('img[data-picture-index="'+index+'"]'):source;
    if(!displayed || (preview && displayedDoc!==editor.state.doc) ||
      !panel.hidden || !rotationPanel.hidden || bodyMove.active() || inlineMove.active()){
      frameBox.hidden=true;return;
    }
    const group=preview && displayed.closest('.journal-sheet')
      ? measureGroup(editor.view,sheetArea,number=>pageSize(setup,number),{from:s.from,node:s.node}):null;
    const grouped=group?.boxes?.length>1;
    const rectangles=drag?.groupPreview
      ? [...drag.groupPreview.copies.values()].map(entry=>entry.copy.getBoundingClientRect())
      : grouped?group.boxes.map(box=>box.element.getBoundingClientRect()):null;
    const r=rectangles?{left:Math.min(...rectangles.map(box=>box.left)),top:Math.min(...rectangles.map(box=>box.top)),
        right:Math.max(...rectangles.map(box=>box.right)),bottom:Math.max(...rectangles.map(box=>box.bottom)),
        width:Math.max(...rectangles.map(box=>box.right))-Math.min(...rectangles.map(box=>box.left)),
        height:Math.max(...rectangles.map(box=>box.bottom))-Math.min(...rectangles.map(box=>box.top))}
      :(drag?.ghost || displayed).getBoundingClientRect();
    const v=(preview?sheetArea:canvas).getBoundingClientRect();
    frameBox.hidden=!r.width || r.bottom<v.top || r.top>v.bottom || r.right<v.left || r.left>v.right;
    // Clip the selection outline to the writing area when a corner is offscreen.
    const narrow=r.width<54 || r.height<35;
    frameBox.toggleAttribute('data-group',Boolean(grouped));
    frameBox.toggleAttribute('data-shape',Boolean(s.node.attrs.shape) && !grouped);
    frameBox.toggleAttribute('data-inline',isInlinePicture(s.node) && !grouped);
    frameBox.toggleAttribute('data-narrow',narrow);
    const crop=[v.top-r.top,r.right-v.right,r.bottom-v.bottom,v.left-r.left]
      .map((n,i)=>Math.max(i===0?-45:narrow && i===2?-36:-17,n)+'px');
    frameBox.style.clipPath='inset('+crop.join(' ')+')';
    Object.assign(frameBox.style,{left:r.left+'px',top:r.top+'px',width:r.width+'px',height:r.height+'px'});
    handle.hidden=grouped || !isInlinePicture(s.node) || r.bottom<v.top || r.bottom>v.bottom;
    rotateHandle.hidden=(grouped && group.boxes.some(box=>box.node.type.name!=='journalImage')) ||
      r.top-35<v.top;
    rotateHandle.setAttribute('aria-label','Drag to rotate '+(grouped?'group':'picture'));
    frameBox.dir=getComputedStyle(displayed).direction;
    for(const handle of frameBox.querySelectorAll('[data-corner]')){
      const side=handle.dataset.corner;
      const y=side.includes('n')?r.top:side.includes('s')?r.bottom:r.top+r.height/2;
      handle.setAttribute('aria-label','Resize '+(grouped?'group':'picture')+' from '+handle.dataset.label);
      handle.hidden=(handle.hasAttribute('data-edge') && (grouped || !s.node.attrs.shape)) ||
        (grouped && group.boxes.some(box=>box.node.type.name!=='journalImage')) || y<v.top || y>v.bottom;
    }
  }
  function schedule(){cancelAnimationFrame(frame);frame=requestAnimationFrame(placeHandles);}
  // The formatting toolbar can gain a row without changing the WebView window.
  const frameObserver=window.ResizeObserver ? new ResizeObserver(schedule) : null;
  for(const surface of [el('tools'),canvas,sheetArea])frameObserver?.observe(surface);
  editor.on('destroy',()=>{frameObserver?.disconnect();cancelAnimationFrame(frame);});
  // The saved width and page margins use unscaled page pixels in every view.
  function marginPositions(s,number){
    const image=editor.view.nodeDOM(s.from);
    if(!image?.naturalWidth)return null;
    const page=pageSize(setup,number),width=s.node.attrs.width,height=width*ratio(image);
    const dx=page.width-page.left-page.right-width,dy=page.height-page.top-page.bottom-height;
    if(dx<0 || dy<0)return null;
    return {x:{left:page.left,center:page.left+dx/2,right:page.left+dx},
            y:{top:page.top,middle:page.top+dy/2,bottom:page.top+dy}};
  }
  function pageAlignment(s){
    const a=validAnchor(s.node.attrs.anchor);
    if(!a)return null;
    const positions=marginPositions(s,a.page);
    if(!positions)return null;
    const near=(values,p)=>Object.keys(values).find(key=>Math.abs(values[key]-p)<.01);
    const row=near(positions.y,a.y),column=near(positions.x,a.x);
    return row && column ? row+' '+column : null;
  }
  async function wrapPicture(s,mode,placement=null){
    const {from,node}=s;
    if(editor.state.doc.nodeAt(from)!==node)return;
    if(mode==='inline'){
      if(isInlinePicture(node))return;
      const copy=preview && sheetArea.querySelector('img[data-picture-index="'+sourcePictures().indexOf(editor.view.nodeDOM(from))+'"]');
      inlineMove.convert(s,copy || null);return;
    }
    let anchor=validAnchor(node.attrs.anchor);
    if(placement){
      const image=editor.view.nodeDOM(from);
      try{await image.decode();}catch{el('notice').textContent='The picture could not be loaded.';return;}
      if(editor.state.doc.nodeAt(from)!==node || selected()?.from!==from)return;
    }
    if(!anchor){
      const image=editor.view.nodeDOM(from),index=sourcePictures().indexOf(image);
      try {
        await Promise.all(sourcePictures().map(i=>i.decode()));
        if(editor.state.doc.nodeAt(from)!==node || (placement && selected()?.from!==from))return;
        if(!preview || displayedDoc!==editor.state.doc)showPages(true,null,true);
      } catch {el('notice').textContent='Wait for the picture to load, then choose its wrapping again.';return;}
      const copy=sheetArea.querySelector('img[data-picture-index="'+index+'"]'),sheet=copy?.closest('.journal-sheet');
      if(!sheet)return;
      const frame=sheet.getBoundingClientRect(),rect=copy.getBoundingClientRect(),size=pageSize(setup),scale=frame.width/size.width;
      anchor={page:Number(sheet.dataset.page),x:clamp((rect.left-frame.left)/scale,0,size.width-1),y:clamp((rect.top-frame.top)/scale,0,size.height-1)};
    }
    if(placement){
      const positions=marginPositions(s,anchor.page);
      if(!positions){el('notice').textContent='Resize the picture to fit inside the page margins first.';return;}
      const [row,column]=placement.split(' ');
      anchor.x=positions.x[column];anchor.y=positions.y[row];
    }
    if(commit(from,node,{anchor:anchorValue(anchor.page,anchor.x,anchor.y),wrap:null,flow:mode},Boolean(placement)))showPages(true,anchor.page);
  }
  async function tableOnPage({from,node}){
    await Promise.all(sourcePictures().map(image=>image.decode()));
    if(editor.state.doc.nodeAt(from)!==node)return null;
    if(!preview || displayedDoc!==editor.state.doc)showPages(true,null,true);
    return sheetArea.querySelector('table[data-block-pos="'+from+'"]');
  }
  function position(s,tablePlacement=null){
    const a=tablePlacement?.anchor ?? validAnchor(s.node.attrs.anchor),m=pageSize(setup,a?.page);
    const shown=m.binding && displayed?.closest('.journal-sheet') && a && !tablePlacement;
    const x=shown ? parseFloat(displayed.style.left) : (a?.x ?? m.left);
    pendingForm={node:s.node,from:s.from,tablePlacement};
    panel.setAttribute('aria-label',tablePlacement?'Exact table position':'Exact picture position');
    panel.querySelector('[type=submit]').textContent=tablePlacement?'Place table':'Place picture';
    panel.elements.page.value=a?.page || 1;panel.elements.left.value=rounded(x/96);
    panel.elements.top.value=rounded((a?.y ?? m.top)/96);
    panel.querySelector('.position-error').textContent='';panel.hidden=false;placeHandles();panel.elements.page.focus();panel.elements.page.select();
  }
  function closeForm(){panel.hidden=true;pendingForm=null;schedule();}
  panel.querySelector('[type=button]').onclick=closeForm;
  panel.onkeydown=e=>{if(e.key==='Escape'){e.preventDefault();e.stopPropagation();closeForm();}};
  panel.onsubmit=e=>{
    e.preventDefault();if(!pendingForm || !panel.reportValidity())return;
    const {from,node,tablePlacement}=pendingForm,p=Number(panel.elements.page.value),x=rounded(Number(panel.elements.left.value)*96),y=rounded(Number(panel.elements.top.value)*96);
    if(tablePlacement){
      const error=tablePlacement.place({page:p,x,y});
      if(error){panel.querySelector('.position-error').textContent=error;return;}
      closeForm();return;
    }
    const size=pageSize(setup,p),r=ratio(editor.view.nodeDOM(from));
    if(x>=size.width || y>=size.height){panel.querySelector('.position-error').textContent='Choose a point inside the page.';return;}
    if(size.binding && (x<size.imageLeft-.05 || x>=size.imageRight)){
      panel.querySelector('.position-error').textContent='Place the picture outside the binder margin.';return;
    }
    const left=Math.max(x,size.imageLeft);
    const width=Math.min(node.attrs.width,Math.floor(size.imageRight-left),Math.floor((size.height-y)/r));
    if(width<1){panel.querySelector('.position-error').textContent='There is no room for the picture at that point.';return;}
    if(width<node.attrs.width){
      panel.querySelector('.position-error').textContent='Resize the picture first, or move it farther from the bottom or right edge.';return;
    }
    const group=groupDestination({from,node},{page:p,x:left,y});
    const groupError=group?.error || (group && (Math.abs(group.target.x-left)>.05 || Math.abs(group.target.y-y)>.05)
      ?'Place the full group inside the page.' : '');
    if(groupError){panel.querySelector('.position-error').textContent=groupError;return;}
    const ok=commit(from,node,{anchor:anchorValue(p,left,y),wrap:null},true);
    if(ok){closeForm();showPages(true,p);}
  };
  function start(e,corner){
    const s=selected();if(!s || !displayed || e.button!==0 || e.isPrimary===false)return;
    const rect=displayed.getBoundingClientRect(),a=validAnchor(s.node.attrs.anchor),size=pageSize(setup,a?.page);
    const sheet=displayed.closest('.journal-sheet'),scale=sheet?sheet.getBoundingClientRect().width/size.width:bar.writeScale();
    e.preventDefault();e.stopPropagation();
    const original=editor.view.nodeDOM(s.from);
    if(a && sheet){a.x=parseFloat(displayed.style.left);a.y=parseFloat(displayed.style.top);}
    const group=a && sheet?measureGroup(editor.view,sheetArea,number=>pageSize(setup,number),{from:s.from,node:s.node}):null;
    if(group?.boxes?.length>1 && group.boxes.some(box=>box.node.type.name!=='journalImage')){
      el('notice').textContent='This group includes a table. Resize its pictures individually after ungrouping.';
      return;
    }
    drag={from:s.from,node:s.node,doc:editor.state.doc,id:e.pointerId,corner,x:e.clientX,y:e.clientY,
      w:rect.width/scale,h:rect.height/scale,lock:aspectLocked(s.node),r:objectRatio(s.node,original),scale,a,size,
      img:displayed,oldStyle:displayed.getAttribute('style'),changes:null};
    if(group?.boxes?.length>1){drag.group=group;drag.sheet=sheet;}
    if(!sheet){
      const ghost=displayed.cloneNode(false);
      ghost.removeAttribute('class');ghost.setAttribute('aria-hidden','true');
      Object.assign(ghost.style,{position:'fixed',zIndex:3,top:rect.top+'px',left:rect.left+'px',width:rect.width+'px',height:rect.height+'px',pointerEvents:'none',margin:0,float:'none',maxWidth:'none',opacity:.84});
      drag.ghost=ghost;drag.rect=rect;document.body.append(ghost);
    }
    e.currentTarget.setPointerCapture?.(e.pointerId);
  }
  rotateHandle.addEventListener('pointerdown',e=>{
    const s=selected();
    if(!s || !displayed || e.button!==0 || e.isPrimary===false)return;
    const sheet=displayed.closest('.journal-sheet');
    const group=sheet?measureGroup(editor.view,sheetArea,number=>pageSize(setup,number),
      {from:s.from,node:s.node}):null;
    if(group?.boxes?.some(box=>box.node.type.name!=='journalImage'))return;
    const frame=frameBox.getBoundingClientRect(),cx=frame.left+frame.width/2,cy=frame.top+frame.height/2;
    e.preventDefault();e.stopPropagation();
    drag={rotate:true,from:s.from,node:s.node,doc:editor.state.doc,id:e.pointerId,
      cx,cy,startAngle:Math.atan2(e.clientY-cy,e.clientX-cx),
      originalAngle:Number(s.node.attrs.rotation)||0,targetAngle:null,
      img:displayed,oldStyle:displayed.getAttribute('style'),group,sheet,groupPreview:null};
    e.currentTarget.setPointerCapture?.(e.pointerId);
  });
  rotateHandle.addEventListener('keydown',e=>{
    if(!['ArrowLeft','ArrowRight'].includes(e.key))return;
    const s=selected();if(!s)return;
    e.preventDefault();
    applyRotation({from:s.from,node:s.node},(Number(s.node.attrs.rotation)||0)+
      (e.key==='ArrowRight'?1:-1)*(e.shiftKey?15:1));
  });
  function update(e){
    if(!drag || e.pointerId!==drag.id)return;
    const d=drag;
    if(d.rotate){
      let delta=(Math.atan2(e.clientY-d.cy,e.clientX-d.cx)-d.startAngle)*180/Math.PI;
      if(e.shiftKey)delta=Math.round(delta/15)*15;
      if(Math.abs(delta)<.5 && d.targetAngle===null)return;
      d.targetAngle=d.originalAngle+Math.round(delta);
      if(d.group?.boxes?.length>1){
        const plan=rotateGroup(d.group,d.targetAngle-d.originalAngle);
        d.groupPreview=renderGroupPreview(d.sheet,plan,d.groupPreview);
      }else d.img.style.transform='rotate('+d.targetAngle+'deg)';
      placeHandles();e.preventDefault();return;
    }
    const dx=(e.clientX-d.x)/d.scale,dy=(e.clientY-d.y)/d.scale;
    if(Math.abs(dx)+Math.abs(dy)<1 && !d.changes)return;
    if(d.group){
      const next=scaleGroup(d.group,d.corner,dx,dy,{minX:d.size.imageLeft,minY:0,
        maxX:d.size.imageRight,maxY:d.size.height},d.lock || e.shiftKey);
      if(Math.abs(next.scaleX-1)+Math.abs(next.scaleY-1)<.001)return;
      d.changes=next;
      d.groupPreview=renderGroupPreview(d.sheet,next,d.groupPreview);
      placeHandles();e.preventDefault();return;
    }
    const west=d.corner?.includes('w'),north=d.corner?.includes('n');
    let w=d.w,h=d.h,x=d.a?.x ?? 0,y=d.a?.y ?? 0;
    const free=!d.lock && !e.shiftKey;
    if(free){
      const container=d.img.closest('td,th,.journal-band') || editor.view.dom;
      const css=getComputedStyle(container),bounds=container.getBoundingClientRect();
      const maxWidth=d.a?1200:bounds.width/d.scale-parseFloat(css.paddingLeft || 0)-parseFloat(css.paddingRight || 0);
      const box=resizedShapeBox({width:w,height:h,left:x,top:y,side:d.corner,dx,dy,
        minLeft:d.a?d.size.imageLeft:0,maxRight:d.a?d.size.imageRight:Math.max(1,maxWidth),
        maxBottom:d.a?d.size.height:1200});
      w=box.width;h=box.height;x=box.left;y=box.top;
    }else{
      let max=1200;
      if(d.a)max=Math.min(max,west?x+w-d.size.imageLeft:d.size.imageRight-x,(north?y+w*d.r:d.size.height-y)/d.r);
      else{
        const container=d.img.closest('td,th,.journal-band') || editor.view.dom;
        const css=getComputedStyle(container),box=container.getBoundingClientRect();
        if(box.width)max=Math.min(max,box.width/d.scale-parseFloat(css.paddingLeft || 0)-parseFloat(css.paddingRight || 0));
      }
      const delta=((west?-dx:dx)+(north?-dy:dy)*d.r)/(1+d.r*d.r);
      w=Math.round(clamp(d.w+delta,Math.min(8,max),Math.floor(max)));
      if(d.a){if(west)x+=d.w-w;if(north)y+=(d.w-w)*d.r;}
    }
    if(!free)h=w*d.r;
    d.height=h;
    d.changes={width:Math.max(1,Math.round(w)),
      height:d.node.attrs.shape?null:(free || d.node.attrs.height?Math.max(1,Math.round(h)):null)};
    if(d.a)d.changes.anchor=anchorValue(d.a.page,Math.max(0,x),Math.max(0,y));
    if(preview && d.a)Object.assign(d.img.style,{left:x+'px',top:y+'px',height:h+'px'});
    if(d.ghost){
      Object.assign(d.ghost.style,{width:w*d.scale+'px',height:h*d.scale+'px',left:(d.rect.left+(west?(d.w-w)*d.scale:0))+'px',top:(d.rect.top+(north?(d.h-h)*d.scale:0))+'px'});
    }else d.img.style.width=w+'px';
    placeHandles();e.preventDefault();
  }
  function end(e,cancel){
    const d=drag;if(!d || (e.pointerId!==undefined && e.pointerId!==d.id))return;
    drag=null;
    if(d.rotate){
      clearGroupPreview(d.groupPreview);
      if(d.oldStyle===null)d.img.removeAttribute('style');else d.img.setAttribute('style',d.oldStyle);
      if(!cancel && d.targetAngle!==null && editor.state.doc===d.doc)
        applyRotation({from:d.from,node:d.node},d.targetAngle);
      if(preview && !cancel && d.targetAngle!==null)render();else schedule();
      return;
    }
    if(d.group){
      clearGroupPreview(d.groupPreview);
      if(!cancel && d.changes)commitGroupResize(d.from,d.doc,d.changes);
      if(preview && !cancel && d.changes)render();else schedule();
      return;
    }
    d.ghost?.remove();
    if(!d.ghost){if(d.oldStyle===null)d.img.removeAttribute('style');else d.img.setAttribute('style',d.oldStyle);}
    if(!cancel && d.changes && editor.state.doc===d.doc){
      if(d.node.attrs.shape)Object.assign(d.changes,statusOptions.resizeShape(d.node,d.changes.width,d.height));
      commit(d.from,d.node,d.changes);
    }
    if(preview && !cancel && d.changes)render();else schedule();
  }
  for(const [corner,label] of [['nw','top left'],['n','top'],['ne','top right'],['e','right'],['se','bottom right'],['s','bottom'],['sw','bottom left'],['w','left']]){
    const b=document.createElement('button');b.type='button';b.dataset.corner=corner;b.setAttribute('aria-label','Resize picture from '+label);
    b.dataset.label=label;
    if(corner.length===1)b.dataset.edge='true';
    Object.assign(b.style,{left:corner.includes('w')?'0':corner.includes('e')?'100%':'50%',
      top:corner.includes('n')?'0':corner.includes('s')?'100%':'50%',
      cursor:corner.length===1?(corner==='n' || corner==='s'?'ns-resize':'ew-resize'):
        ['nw','se'].includes(corner)?'nwse-resize':'nesw-resize'});
    b.addEventListener('pointerdown',e=>start(e,corner));
    b.onkeydown=e=>{
      if(!['ArrowUp','ArrowRight','ArrowDown','ArrowLeft'].includes(e.key))return;
      const s=selected();if(!s)return;e.preventDefault();
      if(s.node.attrs.shape){
        const a=validAnchor(s.node.attrs.anchor),page=pageSize(setup,a?.page),dimensions=shapeDimensions(s.node);
        const step=e.shiftKey?10:1;
        const box=resizedShapeBox({...dimensions,left:a?.x ?? 0,top:a?.y ?? 0,side:corner,
          dx:e.key==='ArrowRight'?step:e.key==='ArrowLeft'?-step:0,
          dy:e.key==='ArrowDown'?step:e.key==='ArrowUp'?-step:0,
          minLeft:a?page.imageLeft:0,maxRight:a?page.imageRight:1200,maxBottom:a?page.height:1200});
        const changes={width:box.width,...statusOptions.resizeShape(s.node,box.width,box.height)};
        if(a)changes.anchor=anchorValue(a.page,box.left,box.top);
        commit(s.from,s.node,changes);if(preview)render();return;
      }
      const step=(e.shiftKey?10:1)*(['ArrowUp','ArrowRight'].includes(e.key)?1:-1);
      const a=validAnchor(s.node.attrs.anchor),page=pageSize(setup,a?.page);
      const x=displayed?.closest('.journal-sheet') && a ? parseFloat(displayed.style.left) : a?.x;
      const max=a?Math.min(page.imageRight-x,(page.height-a.y)/ratio(editor.view.nodeDOM(s.from))):1200;
      commit(s.from,s.node,{width:clamp(s.node.attrs.width+step,1,Math.floor(max))});
      if(preview)render();
    };frameBox.append(b);
  }
  sheetArea.addEventListener('contextmenu',e=>{
    const image=e.target.closest?.('img[data-picture-index]') ||
      document.elementsFromPoint(e.clientX,e.clientY).find(el=>
        el.matches('img[data-journal-flow="behind"][data-picture-index]') && sheetArea.contains(el));
    if(!image)return;
    e.preventDefault();e.stopPropagation();
    const selected=selectPagePicture(image);
    if(selected)openMenu({x:e.clientX,y:e.clientY},selected);
  });
  sheetArea.addEventListener('pointerdown',e=>{
    if(!preview || e.button!==0 || e.isPrimary===false ||
      e.target.closest?.('img[data-picture-index],table[data-block-pos]'))return;
    const selection=editor.state.selection;
    if(!(selection instanceof NodeSelection))return;
    editor.view.dispatch(editor.state.tr.setSelection(
      TextSelection.near(editor.state.doc.resolve(selection.from))));
    frameBox.hidden=true;
  },true);
  sheetArea.addEventListener('keydown',e=>{
    if(e.key!=='Enter' && e.key!==' ')return;
    const img=e.target.closest('img[data-picture-index]');
    if(!img)return;
    e.preventDefault();const s=selectPagePicture(img),r=img.getBoundingClientRect();
    if(s)openMenu({x:r.left,y:r.top},s);
  });
  const inlineMove=inlinePicturePlacement({editor,canvas,sheets:sheetArea,frame:frameBox,handle,
    pagePosition:writingPosition,pagesCurrent:()=>displayedDoc===editor.state.doc,refreshHandles:schedule});
  const bodyMove=enablePictureMove({inlineMove,
    editor,canvas,sheetArea,frameBox,selectPicture:selectPagePicture,openMenu,groupDestination,
    commit:(from,node,changes)=>commit(from,node,changes,true),
    pageSize:number=>pageSize(setup,number),refreshHandles:schedule,leavePages:()=>showPages(false),
    beginPages(original){
      const index=sourcePictures().indexOf(original);
      try{showPages(true,null,true);}catch(error){el('notice').textContent=error.message;return null;}
      return sheetArea.querySelector('img[data-picture-index="'+index+'"]');
    }
  });
  window.addEventListener('pointermove',update,{passive:false});
  window.addEventListener('pointerup',e=>end(e,false));
  window.addEventListener('pointercancel',e=>end(e,true));
  window.addEventListener('blur',()=>end({},true));
  document.addEventListener('keydown',e=>{if(drag && e.key==='Escape'){e.preventDefault();end({},true);}},true);
  let tapped=null;
  canvas.addEventListener('pointerdown',e=>{
    const img=e.target.closest('img[src]');
    tapped=img && e.button===0?{img,id:e.pointerId,x:e.clientX,y:e.clientY,time:Date.now()}:null;
  },true);
  window.addEventListener('pointerup',e=>{
    const t=tapped;tapped=null;
    if(!t || t.id!==e.pointerId || Date.now()-t.time>450 || Math.hypot(e.clientX-t.x,e.clientY-t.y)>6)return;
    const rect=t.img.getBoundingClientRect(),area=canvas.getBoundingClientRect();
    if(rect.height+32<area.height && (rect.top<area.top+13 || rect.bottom>area.bottom-13)){
      canvas.scrollTop+=(rect.top+rect.bottom-area.top-area.bottom)/2;
      schedule();
    }
  });
  editor.on('selectionUpdate',placeHandles);editor.on('transaction',schedule);
  canvas.addEventListener('scroll',schedule);sheetArea.addEventListener('scroll',schedule);
  editor.view.dom.addEventListener('load',schedule,true);
  editor.on('update',()=>{
    refreshViewChoices();
    if(preview && !drag)render();else if(!preview)countWritingPages();
  });
  const bar=journalStatusBar({editor,canvas,sheets:sheetArea,isPages:()=>preview,showPages,pageSize:number=>pageSize(setup,number),
    refit:()=>{if(preview)fitSheets();else {schedule();sheetArea.dispatchEvent(new window.Event('journal-layout'));}},
    syncPageSelection,
    changeMargin:(edge,pixels,number)=>{
      const base=pageSize(setup,0),shown=pageSize(setup,number ?? 0);
      const margin=Math.max(0,pixels-(shown.binding===edge?shown.gutter:0));
      const edges=Object.fromEntries(['left','right','top','bottom'].map(k=>[k,(k===edge?margin:base[k])*0.75]));
      applyPage({...setup,edges});
      window.Journal?.postMessage(JSON.stringify({rulerMargins:edges}));
    },...statusOptions});
  applyPage(setup);
  let tabFrame=0;
  const measureTabs=()=>{
    cancelAnimationFrame(tabFrame);
    if (!preview) tabFrame=requestAnimationFrame(()=>layoutTabs(editor.view.dom,bar.writeScale()));
  };
  const tabObserver=window.ResizeObserver ? new ResizeObserver(measureTabs) : null;
  tabObserver?.observe(editor.view.dom);
  editor.on('transaction',measureTabs);document.fonts?.ready.then(measureTabs);
  editor.on('destroy',()=>{tabObserver?.disconnect();cancelAnimationFrame(tabFrame);});
  countWritingPages();
  editor.view.dom.addEventListener('load',()=>{if(!preview)countWritingPages();},true);
  editor.on('destroy',()=>{clearTimeout(countTimer);countRevision++;});
  function restore(view,fresh){
    bar.restore(view);
    if(refreshViewChoices() || view?.pages===true || (view?.pages!==false && fresh && innerWidth>=700))showPages(true);
  }
  return {wrapPicture,pageAlignment,syncPageSelection,focusPage,restore,tableOnPage,restorePageSelection,editPageText,
    pagePosition:writingPosition,groupDestination,copyGroupPicture,cancelPendingMove:bodyMove.cancel,
    preferences:()=>({...bar.preferences(),pages:preview}),position,openRotation,commit,showPages,revealReference,
    refit:()=>{if(preview)fitSheets();},
    moveToPage:bodyMove.fromWriting,isPreview:()=>preview,
    pagesCurrent:()=>displayedDoc===editor.state.doc,pageSize:number=>pageSize(setup,number),
    // The text between two document positions as drawn on the pages, for
    // find highlights.
    pageRange(from,to){
      if(!preview || displayedDoc!==editor.state.doc)return null;
      try{
        const start=pagePoint(editor.state.doc.resolve(from),false),end=pagePoint(editor.state.doc.resolve(to),true);
        if(!start || !end)return null;
        const range=document.createRange();range.setStart(...start);range.setEnd(...end);
        return range;
      }catch{return null;}
    }};
}
