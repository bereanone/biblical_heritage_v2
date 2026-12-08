const clamp=(value,low,high)=>Math.max(low,Math.min(high,value));
const coordinate=value=>Number(value.toFixed(3));
const instructions='Drag to draw a text box. Press Enter for a default box, or Esc to cancel.';

export function enableTextBoxDrawing(editor,{pages,pictures,button,notice,prepare,insert}){
  let armed=false,drag=null;
  const guide=document.createElement('div');
  guide.className='text-box-drawing-guide';
  guide.setAttribute('aria-hidden','true');

  function close(){
    if(!armed)return;
    armed=false;
    const id=drag?.id;
    drag=null;
    guide.remove();
    if(id!==undefined && pages.hasPointerCapture?.(id))pages.releasePointerCapture(id);
    document.body.removeAttribute('data-drawing-text-box');
    button.setAttribute('aria-pressed','false');
    if(notice.textContent===instructions)notice.textContent='';
  }

  function begin(){
    if(armed){close();return;}
    prepare();
    if(!pictures.isPreview())pictures.showPages(true);
    armed=true;
    notice.textContent=instructions;
    document.body.setAttribute('data-drawing-text-box','');
    button.setAttribute('aria-pressed','true');
    pages.focus({preventScroll:true});
  }

  function point(sheet,size,event){
    const rect=sheet.getBoundingClientRect(),scale=size.width/rect.width;
    return {
      x:clamp((event.clientX-rect.left)*scale,size.left,size.width-size.right),
      y:clamp((event.clientY-rect.top)*scale,size.top,size.height-size.bottom),
    };
  }

  function bounds(event){
    const {sheet,page,size,start,moved}=drag,to=point(sheet,size,event);
    const right=size.width-size.right,bottom=size.height-size.bottom;
    const width=Math.min(10000,Math.floor(right-size.left),
      moved?Math.max(40,Math.round(Math.abs(to.x-start.x))):224);
    const height=Math.min(12000,Math.floor(bottom-size.top),
      moved?Math.max(48,Math.round(Math.abs(to.y-start.y))):48);
    return {
      page,width,height,
      x:coordinate(clamp(moved?Math.min(start.x,to.x):start.x,size.left,right-width)),
      y:coordinate(clamp(moved?Math.min(start.y,to.y):start.y,size.top,bottom-height)),
    };
  }

  function start(event){
    if(!armed)return;
    if(!pages.contains(event.target)){
      if(!button.contains(event.target))close();
      return;
    }
    if(event.button!==0 || event.isPrimary===false || drag)return;
    const sheet=event.target.closest?.('.journal-sheet');
    if(!sheet || !pictures.pagesCurrent())return;
    const page=Number(sheet.dataset.page),size=pictures.pageSize(page);
    drag={id:event.pointerId,sheet,page,size,start:point(sheet,size,event),x:event.clientX,y:event.clientY,moved:false};
    event.preventDefault();event.stopImmediatePropagation();
    if(event.isTrusted)pages.setPointerCapture?.(event.pointerId);
  }

  function track(event){
    if(drag?.id!==event.pointerId)return;
    if(!drag.sheet.isConnected){close();return;}
    event.preventDefault();event.stopImmediatePropagation();
    drag.moved ||= Math.hypot(event.clientX-drag.x,event.clientY-drag.y)>=4;
    if(!drag.moved)return;
    const {x,y,width,height}=bounds(event);
    Object.assign(guide.style,{left:x+'px',top:y+'px',width:width+'px',height:height+'px'});
    if(!guide.isConnected)drag.sheet.append(guide);
  }

  function release(event){
    if(drag?.id!==event.pointerId)return;
    event.preventDefault();event.stopImmediatePropagation();
    drag.moved ||= Math.hypot(event.clientX-drag.x,event.clientY-drag.y)>=4;
    const placement=drag.sheet.isConnected?bounds(event):null;
    close();
    if(placement?.width>0 && placement.height>0)insert(placement);
  }

  function cancelPointer(event){
    if(drag?.id===event.pointerId)close();
  }

  function key(event){
    if(!armed || (event.key!=='Escape' && event.key!=='Enter'))return;
    if(event.key==='Enter' && !pages.contains(event.target))return;
    event.preventDefault();event.stopImmediatePropagation();
    const defaultBox=event.key==='Enter' && !drag;
    close();
    if(defaultBox)insert();
  }

  const listeners=[
    [document,'pointerdown',start],[document,'pointermove',track],[document,'pointerup',release],
    [document,'pointercancel',cancelPointer],[pages,'lostpointercapture',cancelPointer],
    [window,'keydown',key],[window,'blur',event=>{if(event.target===window)close();}],
  ];
  for(const [target,type,listener] of listeners)target.addEventListener(type,listener,true);
  editor.on('update',close);
  editor.on('destroy',()=>{
    close();
    for(const [target,type,listener] of listeners)target.removeEventListener(type,listener,true);
  });
  return {begin};
}
