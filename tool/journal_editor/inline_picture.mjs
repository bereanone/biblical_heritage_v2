import {NodeSelection} from '@tiptap/pm/state';
import {closeHistory} from '@tiptap/pm/history';

export const isInlinePicture = node => !node.attrs.anchor && !node.attrs.wrap;
const characters=typeof Intl.Segmenter==='function'?new Intl.Segmenter(undefined,{granularity:'grapheme'}):null;
const clamp=(v,min,max)=>Math.max(min,Math.min(max,v));
const distance=(r,x,y)=>Math.hypot(x-clamp(x,r.left,r.right),y-clamp(y,r.top,r.bottom));

// The same transaction handles both an inline move and converting a floating
// picture at a chosen character. Map the destination through removal of the source.
function place(editor,{from,node},pos) {
  const {state,view}=editor;
  if(state.doc.nodeAt(from)!==node || !Number.isInteger(pos) || pos<0 || pos>state.doc.content.size)return false;
  const $pos=state.doc.resolve(pos),index=$pos.index();
  if(!$pos.parent.inlineContent || !$pos.parent.canReplaceWith(index,index,node.type,node.marks))return false;
  const tr=closeHistory(state.tr);
  const inline=isInlinePicture(node)?node:node.type.create({...node.attrs,anchor:null,wrap:null,flow:null,layer:0,group:null},null,node.marks);
  if(pos>=from && pos<=from+node.nodeSize){
    if(inline===node)return true;
    tr.setNodeMarkup(from,undefined,inline.attrs,inline.marks);pos=from;
  }else{
    tr.delete(from,from+node.nodeSize);pos=tr.mapping.map(pos);tr.insert(pos,inline);
  }
  tr.setSelection(NodeSelection.create(tr.doc,pos));view.dispatch(tr);
  view.dispatch(closeHistory(view.state.tr));return true;
}

export function browserCaret(x,y) {
  const hit=document.caretPositionFromPoint?.(x,y);
  if(!hit)return document.caretRangeFromPoint?.(x,y);
  const range=document.createRange();range.setStart(hit.offsetNode,hit.offset);range.collapse(true);return range;
}


// A fixed picture or its selection frame can cover the line below it. Measure
// the rendered text itself when the browser's pointer hit test cannot reach it.
export function nearestTextCaret(block,x,y){
  const walker=document.createTreeWalker(block,NodeFilter.SHOW_TEXT);
  const probe=document.createRange();
  function score(text,from,to){
    probe.setStart(text,from);probe.setEnd(text,to);
    let nearest=Infinity;
    for(const rect of probe.getClientRects())if(rect.height)nearest=Math.min(nearest,distance(rect,x,y));
    return nearest;
  }
  let text=null,best=Infinity;
  for(let n=walker.nextNode();n;n=walker.nextNode()){
    const d=score(n,0,n.length);if(d<best){best=d;text=n;}
  }
  if(!text)return null;
  let lo=0,hi=text.length;
  while(hi-lo>12){
    const mid=lo+Math.floor((hi-lo)/2);
    if(score(text,lo,mid)<=score(text,mid,hi))hi=mid;else lo=mid;
  }
  const boundaries=characters?.segment(text.data);
  best=Infinity;let offset=boundaries?.containing(lo)?.index ?? lo;
  for(let i=lo;i<=hi;i++){
    if(i<text.length && (boundaries?boundaries.containing(i).index!==i:/[\uDC00-\uDFFF]/.test(text.data.charAt(i))))continue;
    const d=score(text,i,i);if(d<best){best=d;offset=i;}
  }
  probe.setStart(text,offset);probe.collapse(true);return probe;
}

export function inlinePicturePlacement({editor,canvas,sheets,frame,handle,pagePosition,pagesCurrent,refreshHandles}) {
  const caret=document.createElement('div');caret.id='inline-picture-caret';caret.hidden=true;
  caret.setAttribute('aria-hidden','true');document.body.append(caret);
  let gesture=null,armed=null,scrolling=0;
  const area=()=>sheets.hidden?canvas:sheets;
  const pageSelector='[data-writing-pos]',writeSelector='p,h1,h2,h3,h4,h5,h6';
  function target(x,y,page=null) {
    const onPage=!sheets.hidden;
    if(onPage && !pagesCurrent())return null;
    const viewport=area().getBoundingClientRect();
    if(!page && (x<viewport.left || x>=viewport.right || y<viewport.top || y>=viewport.bottom))return null;
    const hit=document.elementFromPoint(x,y);
    const scope=onPage?(page || hit?.closest('.journal-sheet')):editor.view.dom;
    if(!scope)return null;
    const selector=onPage?pageSelector:writeSelector;
    let block=hit?.closest(selector);
    if(!block || !scope.contains(block)){
      let best=Infinity;
      for(const candidate of scope.querySelectorAll(selector)){
        const d=distance(candidate.getBoundingClientRect(),x,y);
        if(d<best){best=d;block=candidate;}
      }
      // A drop in the blank part of the sheet has no text insertion point.
      if(!block || (!page && best>18))return null;
    }
    const rect=block.getBoundingClientRect();
    if(!rect.width || !rect.height)return null;
    let range=browserCaret(clamp(x,rect.left+.5,rect.right-.5),clamp(y,rect.top+.5,rect.bottom-.5));
    if(!range || !block.contains(range.startContainer)){
      range=nearestTextCaret(block,x,y);
      if(!range || !block.contains(range.startContainer)){
        if(block.textContent || block.querySelector('img'))return null;
        range=document.createRange();range.setStart(block,0);range.collapse(true);
      }
    }
    const pos=onPage?pagePosition(range.startContainer,range.startOffset,false):
      editor.view.posAtDOM(range.startContainer,range.startOffset);
    if(pos===null || pos<0)return null;
    const resolved=editor.state.doc.resolve(pos),index=resolved.index();
    if(!resolved.parent.inlineContent || !resolved.parent.canReplaceWith(index,index,editor.schema.nodes.journalImage))return null;
    let box=range.getBoundingClientRect();
    if(!box.height && !onPage)box=editor.view.coordsAtPos(pos);
    const height=Math.max(12,Math.min(34,(box.bottom-box.top)||parseFloat(getComputedStyle(block).lineHeight)||18));
    return {pos,x:box.bottom>box.top?box.left:rect.left,y:box.bottom>box.top?clamp(y-height/2,box.top,Math.max(box.top,box.bottom-height)):rect.top,height};
  }

  function draw(g){
    const dest=target(g.x,g.y);caret.hidden=!dest;
    if(dest)Object.assign(caret.style,{left:dest.x+'px',top:dest.y+'px',height:dest.height+'px'});
    return dest;
  }
  function scroll(){
    scrolling=0;if(!gesture?.moved)return;
    const surface=area(),b=surface.getBoundingClientRect(),{x,y}=gesture;
    if(x<b.left || x>b.right || y<b.top || y>b.bottom)return;
    const inset=Math.min(40,b.height/5);
    const dy=y<b.top+inset?y-b.top-inset:y>b.bottom-inset?y-b.bottom+inset:0;
    const before=surface.scrollTop;surface.scrollTop+=Math.sign(dy)*Math.ceil(Math.abs(dy)/3);
    if(surface.scrollTop!==before){draw(gesture);scrolling=requestAnimationFrame(scroll);}
  }
  function clear(){
    const g=gesture;gesture=null;armed=null;
    cancelAnimationFrame(scrolling);scrolling=0;caret.hidden=true;
    document.body.classList.remove('placing-inline-picture');handle.setAttribute('aria-pressed','false');
    if(g?.capture.hasPointerCapture?.(g.id))g.capture.releasePointerCapture(g.id);
    refreshHandles();
  }
  function arm(selection){
    clear();armed={...selection,doc:editor.state.doc};
    document.body.classList.add('placing-inline-picture');handle.setAttribute('aria-pressed','true');
  }
  function move(e) {
    const g=gesture || armed;if(!g || (gesture && g.id!==e.pointerId))return;
    if(g.doc!==editor.state.doc){clear();return;}
    g.x=e.clientX;g.y=e.clientY;
    if(gesture && !g.moved){
      if(Math.hypot(g.x-g.startX,g.y-g.startY)<6)return;
      g.moved=true;frame.hidden=true;
    }
    draw(g);
    if(gesture && !scrolling)scrolling=requestAnimationFrame(scroll);
    if(gesture)e.preventDefault();
  }
  function begin(event,selection,startX,startY,onTap){
    if(!selection || !isInlinePicture(selection.node))return;
    clear();
    const capture=area();
    gesture={...selection,id:event.pointerId,doc:editor.state.doc,capture,startX,startY,onTap};
    try{capture.setPointerCapture(event.pointerId);}catch{}
    event.preventDefault();move(event);
  }
  function end(e){
    const g=gesture;if(!g || e.pointerId!==g.id)return;
    const dest=g.moved && g.doc===editor.state.doc && target(e.clientX,e.clientY);
    clear();
    if(dest)place(editor,g,dest.pos);
    else if(!g.moved && g.doc===editor.state.doc)g.onTap?.(e,g);
  }
  function clickPlace(e){
    if(!armed || e.target.closest?.('#inline-picture-handle'))return;
    const selection=armed,inside=area().contains(e.target),dest=inside && target(e.clientX,e.clientY);
    clear();
    if(!dest || selection.doc!==editor.state.doc)return;
    e.preventDefault();e.stopImmediatePropagation();place(editor,selection,dest.pos);
  }
  function cancelPointer(e){if(gesture?.id===e.pointerId)clear();}
  function escape(e){if((gesture || armed) && e.key==='Escape'){e.preventDefault();e.stopImmediatePropagation();clear();}}
  const selection=()=>editor.state.selection instanceof NodeSelection?editor.state.selection:null;
  handle.onpointerdown=e=>{
    if(e.button!==0 || e.isPrimary===false)return;
    e.stopPropagation();const s=selection();if(s)begin(e,{from:s.from,node:s.node},e.clientX,e.clientY,(_,g)=>arm(g));
  };
  handle.onclick=e=>{const s=selection();if(e.detail===0 && s)arm({from:s.from,node:s.node});};
  handle.onkeydown=e=>{
    const s=selection();if(!s || !['ArrowLeft','ArrowRight'].includes(e.key))return;
    const direction=e.key==='ArrowLeft'?-1:1;
    const neighbor=direction<0?s.$from.nodeBefore:s.$to.nodeAfter;
    let step=1;
    if(neighbor?.isText){
      const text=neighbor.text,part=characters?.segment(text).containing(direction<0?text.length-1:0);
      step=(part?.segment || [...text].at(direction<0?-1:0)).length;
    }
    let pos=direction<0?s.from-step:s.to+step;
    while(pos>=0 && pos<=editor.state.doc.content.size && !editor.state.doc.resolve(pos).parent.inlineContent)pos+=direction;
    e.preventDefault();clear();place(editor,s,pos);
  };
  function redraw(){const active=gesture || armed;if(active && Number.isFinite(active.x) && (armed || active.moved))draw(active);}
  for(const surface of [canvas,sheets])surface.addEventListener('scroll',redraw,{passive:true});
  function deactivate(){if(gesture || armed)clear();}
  document.addEventListener('pointerdown',clickPlace,true);
  document.addEventListener('keydown',escape,true);
  window.addEventListener('pointermove',move,{passive:false});
  window.addEventListener('pointerup',end);
  window.addEventListener('pointercancel',cancelPointer);window.addEventListener('blur',deactivate);
  editor.on('update',deactivate);
  editor.on('destroy',()=>{
    for(const surface of [canvas,sheets])surface.removeEventListener('scroll',redraw);
    deactivate();document.removeEventListener('pointerdown',clickPlace,true);document.removeEventListener('keydown',escape,true);
    window.removeEventListener('pointermove',move);window.removeEventListener('pointerup',end);
    window.removeEventListener('pointercancel',cancelPointer);window.removeEventListener('blur',deactivate);
  });
  function convert(selection,image){
    let pos=selection.from;
    const page=image?.closest('.journal-sheet');
    if(page && pagesCurrent()){
      const r=image.getBoundingClientRect(),old=image.style.pointerEvents;
      const wasHidden=frame.hidden;frame.hidden=true;image.style.pointerEvents='none';
      const leading=getComputedStyle(image).direction==='rtl'?r.right:r.left;
      try{pos=target(leading,r.bottom-.5,page)?.pos ?? pos;}
      finally{image.style.pointerEvents=old;frame.hidden=wasHidden;}
    }
    return place(editor,selection,pos);
  }
  return {begin,convert,active:()=>Boolean(gesture?.moved)};
}
