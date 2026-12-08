import {browserCaret,nearestTextCaret} from './inline_picture.mjs';
import {caretAtTableEdge} from './table_gestures.mjs';

const textBlock='.journal-band [data-writing-pos]';
const nonTextTarget='table,img,button,a,input,select,textarea,[contenteditable="false"]';
const clamp=(value,min,max)=>Math.max(min,Math.min(max,value));
const scrollBuffer=12,lineTolerance=5,scrollDelay=180,maxScrollSpeed=150;

export function enablePagedTextSelection(sheets,{ready,position,sync}){
  let pointer=null,drag=null,frame=0;

  function finish(){
    if(!drag)return;
    const id=drag.id;
    drag=null;cancelAnimationFrame(frame);frame=0;
    if(sheets.hasPointerCapture?.(id))sheets.releasePointerCapture(id);
    sync();
  }

  function updateSelection(x,y,drag){
    const viewport=sheets.getBoundingClientRect();
    x=clamp(x,viewport.left+1,viewport.right-1);
    const line=drag.head.getBoundingClientRect();
    if(line.height && line.bottom>viewport.top && line.top<viewport.bottom){
      const slippedPastEdge=y<viewport.top && y>=viewport.top-scrollBuffer ||
        y>viewport.bottom && y<=viewport.bottom+scrollBuffer;
      if(slippedPastEdge || y>=line.top-lineTolerance && y<=line.bottom+lineTolerance)
        y=clamp(y,line.top+.5,line.bottom-.5);
    }
    y=clamp(y,viewport.top+1,viewport.bottom-1);
    let caret=caretAtTableEdge(drag.block,x,y);
    if(!caret){
      const hit=document.elementFromPoint(x,y);
      let block=hit?.closest(textBlock);
      if(block?.closest('table'))return;
      if(!block){
        // Keep the previous line when the pointer crosses a small gap.
        block=drag.lastBlock;
        const bounds=block.getBoundingClientRect();
        if(y<bounds.top-scrollBuffer || y>bounds.bottom+scrollBuffer)return;
        if(line.height)y=clamp(y,line.top+.5,line.bottom-.5);
      }
      if(!sheets.contains(block))return;
      const bounds=block.getBoundingClientRect();
      caret=browserCaret(clamp(x,bounds.left+.5,bounds.right-.5),
        clamp(y,bounds.top+.5,bounds.bottom-.5));
      if(!caret || !block.contains(caret.startContainer))caret=nearestTextCaret(block,x,y);
      if(!caret)return;
      drag.lastBlock=block;
    }
    if(position(caret.startContainer,caret.startOffset,false)===null)return;
    const endpoint=caret.getBoundingClientRect();
    if(endpoint.height && (endpoint.bottom<=viewport.top || endpoint.top>=viewport.bottom))return;
    drag.head=caret;
    const {anchor}=drag,native=document.getSelection();
    if(!native || (native.focusNode===caret.startContainer && native.focusOffset===caret.startOffset))return;
    native.setBaseAndExtent(anchor.startContainer,anchor.startOffset,caret.startContainer,caret.startOffset);
    sync();
  }

  function overshoot({x,y}){
    const viewport=sheets.getBoundingClientRect();
    if(x<viewport.left-scrollBuffer || x>viewport.right+scrollBuffer)return 0;
    if(y<viewport.top-scrollBuffer)return y-viewport.top+scrollBuffer;
    if(y>viewport.bottom+scrollBuffer)return y-viewport.bottom-scrollBuffer;
    return 0;
  }

  function scroll(time){
    frame=0;
    if(!drag || !ready())return finish();
    const distance=overshoot(drag);
    if(!distance)return;
    if(time-drag.edgeSince>=scrollDelay){
      const speed=Math.min(maxScrollSpeed,40+Math.abs(distance)*5);
      const delta=Math.min(32,time-(drag.lastFrame ?? time))*speed/1000;
      drag.scrollRemainder+=Math.sign(distance)*delta;
      const pixels=Math.trunc(drag.scrollRemainder);
      drag.scrollRemainder-=pixels;
      const oldTop=sheets.scrollTop;
      if(pixels)sheets.scrollTop+=pixels;
      if(pixels && oldTop===sheets.scrollTop && (distance<0?sheets.scrollTop===0:
        sheets.scrollHeight-sheets.clientHeight-sheets.scrollTop<1))return;
      if(sheets.scrollTop!==oldTop)updateSelection(drag.x,drag.y,drag);
    }
    drag.lastFrame=time;
    frame=requestAnimationFrame(scroll);
  }

  sheets.addEventListener('pointerdown',event=>{
    finish();
    pointer=event.pointerType==='mouse' && event.isPrimary!==false?event.pointerId:null;
  },true);
  sheets.addEventListener('mousedown',event=>{
    if(pointer===null || !ready() || event.defaultPrevented || event.detail!==1 || event.button!==0 ||
       event.altKey || event.ctrlKey || event.metaKey || event.shiftKey || event.target.closest?.(nonTextTarget))return;
    const block=event.target.closest?.(textBlock),anchor=block && browserCaret(event.clientX,event.clientY);
    if(!anchor || !block.contains(anchor.startContainer) || position(anchor.startContainer,anchor.startOffset,false)===null)return;
    event.preventDefault();
    sheets.focus({preventScroll:true});
    document.getSelection()?.collapse(anchor.startContainer,anchor.startOffset);
    sync();
    drag={id:pointer,anchor,head:anchor,block,lastBlock:block,
      startX:event.clientX,startY:event.clientY,x:event.clientX,y:event.clientY,edge:0,moved:false};
  },true);

  function move(event){
    if(drag?.id!==event.pointerId)return;
    if(!ready() || !drag.block.isConnected)return finish();
    event.preventDefault();
    drag.x=event.clientX;drag.y=event.clientY;
    if(!drag.moved){
      if(Math.hypot(drag.x-drag.startX,drag.y-drag.startY)<3)return;
      drag.moved=true;
      if(event.type==='pointermove'){
        try{sheets.setPointerCapture?.(drag.id);}catch{/* Capture may be unavailable. */}
      }
    }
    const direction=Math.sign(overshoot(drag));
    if(direction!==drag.edge){
      cancelAnimationFrame(frame);frame=0;
      drag.edge=direction;drag.edgeSince=performance.now();drag.lastFrame=null;drag.scrollRemainder=0;
    }
    updateSelection(drag.x,drag.y,drag);
    if(direction && !frame && event.type==='pointermove')frame=requestAnimationFrame(scroll);
  }
  window.addEventListener('pointermove',move,true);
  window.addEventListener('pointerup',event=>{
    if(drag?.id===event.pointerId){move(event);finish();}
  },true);
  for(const type of ['pointercancel','lostpointercapture']){
    sheets.addEventListener(type,event=>{if(drag?.id===event.pointerId)finish();});
  }
  window.addEventListener('blur',finish);
}
