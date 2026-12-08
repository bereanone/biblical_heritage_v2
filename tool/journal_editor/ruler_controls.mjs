import {closeHistory} from '@tiptap/pm/history';
import {selectedParagraphs,tabStops} from './ruler_format.mjs';

const names={left:'Left page margin',right:'Right page margin',top:'Top page margin',bottom:'Bottom page margin',
  first:'First-line indent',hanging:'Hanging indent',indent:'Left paragraph indent',end:'Right paragraph indent',tab:'Left tab stop'};
const clamp=(n,min,max)=>Math.max(min,Math.min(max,n));
const inches=px=>Number((px/96).toFixed(3))+' in';

export function interactiveRulers({editor,rulerX,rulerY,pageSize,changeMargin,syncPageSelection,schedule}) {
  function track(canvas,axis) {
    const wrap=document.createElement('div');
    wrap.className='ruler-track '+axis;
    canvas.before(wrap);wrap.append(canvas);
    const layer=document.createElement('div');layer.className='ruler-handles';wrap.append(layer);
    return {wrap,canvas,layer,axis};
  }
  const horizontal=track(rulerX,'horizontal'), vertical=track(rulerY,'vertical');
  const guide=document.createElement('div'),readout=document.getElementById('ruler-measure');
  guide.className='ruler-guide';guide.hidden=true;document.body.append(guide);
  let drag=null;
  const points=new Map();
  // All three pieces use the same width so the hanging marker and base meet.
  const upper='M.5.5h11v3L6 9.5.5 3.5z';
  const lower='M.5 6 6 .5 11.5 6v4.5H.5z';
  const indentGlyphs={first:[upper,10],hanging:[lower,11],end:[lower,11],indent:['M.5.5h11v6H.5z',7]};
  function marker(track,key,kind,at,origin,direction,max,value,scale,min=0,page=0) {
    let button=track.layer.querySelector('[data-marker="'+key+'"]');
    if (!button) {
      button=document.createElement('button');button.type='button';button.dataset.marker=key;button.dataset.kind=kind;
      if(indentGlyphs[kind]){
        const svg=document.createElementNS('http://www.w3.org/2000/svg','svg'),path=document.createElementNS(svg.namespaceURI,'path');
        const [shape,height]=indentGlyphs[kind];
        svg.setAttribute('viewBox','0 0 12 '+height);svg.setAttribute('aria-hidden','true');
        path.setAttribute('d',shape);svg.append(path);button.append(svg);
      }
      track.layer.append(button);
    }
    button.style.setProperty('--at',at+'px');
    const label=names[kind]+' · '+inches(value);
    button.setAttribute('aria-label',label);
    points.set(key,{key,kind,at,origin,direction,min,max,value,scale,button,track,page});
  }
  function paint({xAreas,yAreas,scale,paragraph,visibleX,visibleY}) {
    horizontal.wrap.hidden=!visibleX;vertical.wrap.hidden=!visibleY;
    const sets=[[horizontal,xAreas,visibleX],[vertical,yAreas,visibleY]];
    points.clear();
    for (const [track,areas,visible] of sets) {
      const x=track===horizontal,limit=x?track.wrap.clientWidth:track.wrap.clientHeight;
      for (const [index,[edge,end,start,stop,page=0,key=page || index]] of (visible?areas:[]).entries()) {
        const size=pageSize(Number(page));
        const sides=x?['left','right']:['top','bottom'];
        for(const [i,kind] of sides.entries()) {
          const at=i?stop:start;
          if(at<0 || at>limit)continue;
          const min=kind===size.binding?size.gutter:0;
          const max=Math.max(min,(x?size.width:size.height)-size[sides[1-i]]-60-(x && !page?size.gutter:0));
          marker(track,kind+'-'+key,kind,at,i?end:edge,i?-1:1,max,size[kind],scale,min,Number(page));
        }
        if(!x || !paragraph) continue;
        const {attrs,origin=start,end:bound=stop}=paragraph;
        const width=(bound-origin)/scale,left=attrs.indent||0,right=attrs.rightIndent||0,first=attrs.firstIndent||0;
        if(width<24)continue;
        const add=(key,kind,value,direction,max)=>{
          const base=direction===1?origin:bound,at=base+direction*value*scale;
          if(at>=0 && at<=limit)marker(track,key,kind,at,base,direction,max,value,scale);
        };
        add('first','first',left+first,1,width-right-16);
        add('hanging','hanging',left,1,width-right-16);
        add('indent','indent',left,1,width-right-Math.max(0,first)-16);
        add('end','end',right,-1,width-Math.max(left,left+first)-16);
        for(const stop of tabStops(attrs.tabStops)) if(stop<=width) add('tab-'+stop,'tab',stop,1,width);
        horizontal.text={origin,width,scale};
      }
      for(const item of [...track.layer.children]) if(!points.has(item.dataset.marker))item.remove();
    }
    if(!paragraph || !visibleX || !xAreas.length)horizontal.text=null;
  }
  function apply(point,value,remove=false) {
    const {kind}=point;
    if(['left','right','top','bottom'].includes(kind)) {changeMargin(kind,value,point.page);return;}
    const tr=closeHistory(editor.state.tr);
    for(const {node,pos} of selectedParagraphs(editor)){
      const attrs={...node.attrs};
      if(kind==='tab'){
        const stops=tabStops(attrs.tabStops).filter(n=>n!==point.value);
        if(!remove && value>0)stops.push(value);
        attrs.tabStops=[...new Set(stops)].sort((a,b)=>a-b).slice(0,64).join(' ');
      }else if(kind==='first')attrs.firstIndent=value-attrs.indent;
      else if(kind==='hanging'){attrs.firstIndent+=attrs.indent-value;attrs.indent=value;}
      else if(kind==='indent')attrs.indent=value;
      else if(kind==='end')attrs.rightIndent=value;
      tr.setNodeMarkup(pos,undefined,attrs);
    }
    if(tr.docChanged){editor.view.dispatch(tr);editor.view.dispatch(closeHistory(editor.state.tr));}
    schedule();
  }
  const axisPoint=(track,e)=> track===horizontal?e.clientX-track.wrap.getBoundingClientRect().left:e.clientY-track.wrap.getBoundingClientRect().top;
  function valueAt(p,e,dragOffset) {
    const grid=e.altKey?1:6;
    return clamp(Math.round((axisPoint(p.track,e)-dragOffset-p.origin)*p.direction/p.scale/grid)*grid,p.min ?? 0,Math.max(p.min ?? 0,Math.floor(p.max)));
  }
  function offRuler(p,e) {
    const b=p.track.wrap.getBoundingClientRect();
    return p.kind==='tab' && (e.clientY>b.bottom+12 || e.clientY<b.top-12);
  }
  function preview(e) {
    if(!drag || e.pointerId!==drag.id)return;
    const p=drag.point,h=p.track===horizontal,b=p.track.wrap.getBoundingClientRect();
    const value=valueAt(p,e,drag.offset),at=p.origin+p.direction*value*p.scale;
    guide.className='ruler-guide '+(h?'horizontal':'vertical');
    guide.style.left=(h?b.left+at:b.right)+'px';guide.style.top=(h?b.bottom:b.top+at)+'px';
    readout.textContent=offRuler(p,e)?'Remove tab stop':names[p.kind]+' · '+inches(value);
    guide.hidden=false;readout.hidden=false;
  }
  function finish(e,cancel=false) {
    if(!drag || (e?.pointerId!=null && e.pointerId!==drag.id))return;
    const {point,startX,startY,added,doc,offset}=drag;drag=null;guide.hidden=true;readout.hidden=true;
    if(!cancel && doc===editor.state.doc && (added || Math.hypot(e.clientX-startX,e.clientY-startY)>=2))
      apply(point,valueAt(point,e,offset),offRuler(point,e));
    schedule();
  }
  for (const t of [horizontal,vertical]){
    t.wrap.addEventListener('pointerdown',e=>{
      if(e.button!==0 || drag)return;
      syncPageSelection();e.preventDefault();
      const button=e.target.closest('button'),info=button && points.get(button.dataset.marker);
      let point=info;
      if(!point && t===horizontal && horizontal.text){
        const {origin,width,scale}=horizontal.text;
        const x=(axisPoint(t,e)-origin)/scale;
        if(x>0 && x<width)point={kind:'tab',value:null,origin,direction:1,max:width,scale,track:t};
      }
      if(!point)return;
      const offset=info ? axisPoint(t,e)-info.at : 0;
      drag={id:e.pointerId,point,offset,startX:e.clientX,startY:e.clientY,added:!info,doc:editor.state.doc};
      try{t.wrap.setPointerCapture(e.pointerId);}catch{}
      preview(e);
    });
    t.wrap.addEventListener('dblclick',e=>{
      if(t===vertical || ['left','right','top','bottom'].includes(e.target.closest('button')?.dataset.kind)){
        e.preventDefault();window.Journal?.postMessage(JSON.stringify({pageSetup:true}));
      }
    });
    t.wrap.addEventListener('keydown',e=>{
      const p=points.get(e.target.dataset.marker);
      if(!p)return;
      const delta={ArrowLeft:-1,ArrowUp:-1,ArrowRight:1,ArrowDown:1}[e.key];
      if(delta){e.preventDefault();apply(p,clamp(p.value+delta*p.direction*(e.altKey?1:6),p.min,p.max));}
      if(p.kind==='tab' && ['Backspace','Delete'].includes(e.key)){e.preventDefault();apply(p,0,true);}
    });
  }
  window.addEventListener('pointermove',preview);
  window.addEventListener('pointerup',e=>finish(e));
  window.addEventListener('pointercancel',e=>finish(e,true));
  window.addEventListener('blur',()=>finish(null,true));
  document.addEventListener('keydown',e=>{if(drag && e.key==='Escape'){e.preventDefault();finish(null,true);}},true);
  return {paint,horizontal,vertical};
}
