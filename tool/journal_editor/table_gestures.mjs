import {browserCaret} from './inline_picture.mjs';
import {validAnchor} from './picture_pages.mjs';
import {applyGroupMove,renderGroupPreview,clearGroupPreview} from './page_groups.mjs';
import {defaultCellPadding,tableCellPadding} from './picture_wrap.mjs';
import {closeHistory} from '@tiptap/pm/history';
import {Selection,NodeSelection} from '@tiptap/pm/state';
import {cellAround,CellSelection,inSameTable,TableMap} from '@tiptap/pm/tables';

const clamp=(value,min,max)=>Math.max(min,Math.min(value,max));
const px=n=>n+'px';
const pageCoordinate=n=>Math.round(n*1000)/1000;

export function caretAtTableEdge(block,x,y){
  if(!block?.isConnected)return null;
  const r=block.getBoundingClientRect(),slop=Math.min(12,r.height/2);
  if(y<r.top-slop || y>r.bottom+slop || (x>r.left && x<r.right))return null;
  const onLeft=x<=r.left,sheet=block.closest('.journal-sheet');
  const adjacent=Array.from(sheet?.querySelectorAll(':scope > .journal-placed-table') ?? []).some(table=>{
    const b=table.getBoundingClientRect();
    return y>=b.top-slop && y<=b.bottom+slop && (onLeft?x>=b.left && b.right<=r.left:x<=b.right && b.left>=r.right);
  });
  if(!adjacent)return null;
  const edge=onLeft?r.left+.5:r.right-.5;
  const line=clamp(y,r.top+slop,r.bottom-slop),caret=browserCaret(edge,line);
  return caret && block.contains(caret.startContainer)?caret:null;
}


function tableAtSelection({selection}) {
  if(selection instanceof NodeSelection && selection.node.type.spec.tableRole==='table')return selection.from;
  const $pos=selection.$from;
  for(let depth=$pos.depth;depth>0;depth--){
    if($pos.node(depth).type.spec.tableRole==='table')return $pos.before(depth);
  }
  return null;
}

function columnWidths({widths,node},total) {
  const count=TableMap.get(node).width;
  const prior=widths.length===count?widths.reduce((sum,width)=>sum+width,0):0;
  const min=Math.max(1,Math.min(40,Math.floor(total/count)));
  let used=0,passed=0;
  return Array.from({length:count},(_,index)=>{
    passed+=prior?widths[index]/prior:1/count;
    const end=index===count-1?total:clamp(Math.round(total*passed),used+min,total-min*(count-index-1));
    const width=end-used;used=end;return width;
  });
}

function setWidth(tr,{from,node},widths) {
  const map=TableMap.get(node);
  for(const cellOffset of new Set(map.map)){
    const {left,right}=map.findCell(cellOffset);
    const pos=from+1+cellOffset,cell=tr.doc.nodeAt(pos);
    tr.setNodeMarkup(pos,undefined,{...cell.attrs,colwidth:widths.slice(left,right)});
  }
}

export function enableTableGestures(editor,surfaces,pictures,controls) {
  const {view}=editor,{canvas,pages}=surfaces,{frame,move,resize,selectBox,indicator,returnInline,openSettings,toolsVisible,painterActive}=controls;
  const root=view.dom;
  const selectors=document.createElement('div');selectors.className='table-selectors';frame.prepend(selectors);
  let active=null,hover=null,gesture=null,cellDrag=null,cellRelease=null,textPointer=null,textDrag=null,nextFrame=0,scrollFrame=0;
  const area=()=>pictures.isPreview()?pages:canvas;

  function tableFor(element) {
    const table=element?.closest?.('table');
    if(!table)return null;
    if(pictures.isPreview()){
      if(!pictures.pagesCurrent() || !pages.contains(table) || table.dataset.blockPos===undefined)return null;
      return {from:Number(table.dataset.blockPos),table};
    }
    if(!root.contains(table) || !table.tBodies[0])return null;
    const from=view.posAtDOM(table.tBodies[0],0)-1;
    return {from,table};
  }

  function reflectSelection() {
    for(const box of pages.querySelectorAll('[data-box-selected]'))box.removeAttribute('data-box-selected');
    for(const cell of pages.querySelectorAll('.selectedCell'))cell.classList.remove('selectedCell');
    const {selection}=view.state;
    if(selection instanceof NodeSelection && selection.node.attrs.textBox){
      pages.querySelector('table[data-block-pos="'+selection.from+'"]')?.setAttribute('data-box-selected','true');
    }
    if(selection instanceof CellSelection){
      selection.forEachCell((_node,pos)=>pages.querySelector('[data-cell-pos="'+pos+'"]')?.classList.add('selectedCell'));
    }
  }

  function selectAxis(from,axis,index) {
    const {doc}=view.state;
    const table=from==null?null:doc.nodeAt(from);
    if(table?.type.spec.tableRole!=='table')return;
    const map=TableMap.get(table),row=axis==='row';
    if(index<0 || index>=(row?map.height:map.width))return;
    const start=from+1;
    const first=start+map.map[row?index*map.width:index];
    const last=start+map.map[row?(index+1)*map.width-1:(map.height-1)*map.width+index];
    if(pictures.isPreview()){
      pages.focus({preventScroll:true});
      document.getSelection()?.removeAllRanges();
    }else view.focus();
    view.dispatch(view.state.tr.setSelection(CellSelection.create(doc,first,last)));
  }

  function drawSelectors(table,bounds,rect,text) {
    const node=view.state.doc.nodeAt(active.from),map=TableMap.get(node);
    const present=new Map(Array.from(selectors.children,button=>[button.dataset.axis+button.dataset.index,button]));
    function show(axis,index,left,top,right,bottom) {
      left=Math.max(left,bounds.left);top=Math.max(top,bounds.top);
      right=Math.min(right,bounds.right);bottom=Math.min(bottom,bounds.bottom);
      for(const box of text){
        if(box.right<=left || box.left>=right || box.bottom<=top || box.top>=bottom)continue;
        if(axis==='row')left=Math.max(left,box.right);
        else top=Math.max(top,box.bottom);
      }
      if(right-left<6 || bottom-top<6)return;
      const key=axis+index;
      let button=present.get(key);
      if(!button){
        button=document.createElement('button');button.type='button';
        button.dataset.axis=axis;button.dataset.index=String(index);
        button.setAttribute('aria-label','Select '+axis+' '+(index+1));
        button.addEventListener('mousedown',event=>event.preventDefault());
        button.onclick=()=>selectAxis(active && tableFor(active.table)?.from,axis,index);
        selectors.append(button);
      }
      present.delete(key);
      Object.assign(button.style,{left:px(left),top:px(top),width:px(right-left),height:px(bottom-top)});
    }

    const gutter=14,corner=17;
    for(const row of table.rows){
      const writingPos=pictures.isPreview()?Number(row.dataset.rowPos):view.posAtDOM(row,0)-1;
      if(!Number.isInteger(writingPos))continue;
      const position=view.state.doc.resolve(writingPos);
      if(position.parent!==node)continue;
      const box=row.getBoundingClientRect();
      show('row',position.index(),rect.left-gutter,Math.max(box.top,rect.top+corner),rect.left,box.bottom);
    }
    const cols=table.querySelector(':scope > colgroup')?.children || [];
    for(let index=0;index<map.width;index++){
      const box=cols[index]?.getBoundingClientRect();
      const left=box?.width?box.left:rect.left+rect.width*index/map.width;
      const right=box?.width?box.right:rect.left+rect.width*(index+1)/map.width;
      show('column',index,Math.max(left,rect.left+corner),rect.top-gutter,right,rect.top);
    }
    for(const button of present.values())button.remove();
  }

  function drawHandles() {
    nextFrame=0;
    if(gesture || textPointer!==null || (pictures.isPreview() && !pictures.pagesCurrent())){
      if(textPointer!==null)frame.hidden=true;
      return;
    }
    if(pictures.isPreview())reflectSelection();
    const from=tableAtSelection(view.state);
    returnInline.disabled=from==null || !view.state.doc.nodeAt(from)?.attrs.anchor;
    const over=hover?.isConnected?tableFor(hover):null;
    const table=over?.table ?? (from==null?null:pictures.isPreview()
      ? pages.querySelector('table[data-block-pos="'+from+'"]')
      : view.nodeDOM(from)?.querySelector('table'));
    active=tableFor(table);
    const textBox=Boolean(active && view.state.doc.nodeAt(active.from)?.attrs.textBox);
    const show=toolsVisible() || textBox;
    const docArea=area().getBoundingClientRect(),r=table?.getBoundingClientRect();
    frame.hidden=!show || !active || view.state.doc.nodeAt(active.from)?.type.spec.tableRole!=='table' || !r?.width || r.right<docArea.left || r.left>=docArea.right ||
      r.bottom<docArea.top || r.top>=docArea.bottom;
    if(frame.hidden)return;
    move.setAttribute('aria-label',textBox?'Move text box':'Move table');
    resize.setAttribute('aria-label',textBox?'Resize text box. Drag sideways for width or vertically for height.':'Resize table. Drag sideways for width or vertically for height.');
    if(selectBox){
      selectBox.hidden=!textBox;
      selectBox.setAttribute('aria-pressed',String(textBox && view.state.selection instanceof NodeSelection && view.state.selection.from===active.from));
    }
    move.hidden=view.state.doc.resolve(active.from).depth!==0;
    // A handle stays reachable at the edge when a zoomed or long table scrolls.
    const inset=resize.offsetWidth/2+2;
    const text=table.classList.contains('journal-placed-table')
      ? [...table.closest('.journal-sheet').querySelectorAll('.journal-band [data-writing-pos]')]
          .filter(block=>block.textContent.trim()).map(block=>block.getBoundingClientRect())
      : [];
    const overlapsText=(x,y)=>text.some(box=>box.left<x+inset && box.right>x-inset &&
      box.top<y+inset && box.bottom>y-inset);
    const moveOverlap=overlapsText(r.left,r.top),resizeOverlap=overlapsText(r.right,r.bottom);
    move.style.left=px(clamp(r.left+(moveOverlap?inset:0),docArea.left+inset,docArea.right-inset));
    move.style.top=px(clamp(r.top+(moveOverlap?inset:0),docArea.top+inset,docArea.bottom-inset));
    resize.style.left=px(clamp(r.right-(resizeOverlap?inset:0),docArea.left+inset,docArea.right-inset));
    resize.style.top=px(clamp(r.bottom-(resizeOverlap?inset:0),docArea.top+inset,docArea.bottom-inset));
    if(selectBox){
      selectBox.style.left=px(clamp(r.left+76,docArea.left+52,docArea.right-52));
      selectBox.style.top=px(clamp(r.top-18,docArea.top+14,docArea.bottom-14));
    }
    drawSelectors(table,docArea,r,text);
  }

  function selectTextBox(hit=active){
    if(!hit || !view.state.doc.nodeAt(hit.from)?.attrs.textBox)return false;
    hover=hit.table;
    document.getSelection()?.removeAllRanges();
    view.dispatch(view.state.tr.setSelection(NodeSelection.create(view.state.doc,hit.from)));
    if(pictures.isPreview())pages.focus({preventScroll:true});else view.focus();
    refresh();return true;
  }
  if(selectBox){
    selectBox.onmousedown=event=>event.preventDefault();
    selectBox.onclick=()=>selectTextBox();
  }

  function refresh() {
    if(!nextFrame)nextFrame=requestAnimationFrame(drawHandles);
  }

  function selectMoved(tr,from,node) {
    const {selection}=view.state;
    if(selection.from>from && selection.to<from+node.nodeSize)return;
    tr.setSelection(Selection.near(tr.doc.resolve(from+1),1));
  }

  function commit(g,destination) {
    const {state}=view;
    if(!destination || state.doc!==g.doc || state.doc.nodeAt(g.from)!==g.node)return;
    const tr=closeHistory(state.tr),properties=destination.properties || {};
    const changed=Object.entries(properties).some(([name,value])=>g.node.attrs[name]!==value);
    if(destination.tableWidth!==undefined || destination.columnWidths || destination.rowHeights){
      if(destination.columnWidths)setWidth(tr,g,destination.columnWidths);
      else if(destination.tableWidth!==undefined)setWidth(tr,g,columnWidths(g,destination.tableWidth));
      if(destination.rowHeights)g.node.forEach((row,pos,index)=>{
        tr.setNodeMarkup(g.from+1+pos,undefined,{...row.attrs,rowHeight:destination.rowHeights[index]});
      });
      selectMoved(tr,g.from,g.node);
    }else if(destination.anchor){
      if(!changed && g.node.attrs.anchor===destination.anchor && g.table.classList.contains('journal-placed-table'))return true;
      const plan=pictures.groupDestination(g,validAnchor(destination.anchor));
      if(plan?.error)return false;
      if(plan)applyGroupMove(tr,plan,g.from,properties);
      else tr.setNodeMarkup(g.from,undefined,{...g.node.attrs,...properties,anchor:destination.anchor});
      if(!g.table.classList.contains('journal-placed-table'))setWidth(tr,g,columnWidths(g,Math.round(g.width)));
      selectMoved(tr,g.from,g.node);
    }else if(destination.properties){
      if(!changed)return true;
      tr.setNodeMarkup(g.from,undefined,{...g.node.attrs,...properties});
      selectMoved(tr,g.from,g.node);
    }else{
      const from=g.from,to=from+g.node.nodeSize;
      if(destination.pos>=from && destination.pos<=to){
        if(!g.node.attrs.anchor)return;
        tr.setNodeMarkup(from,undefined,{...g.node.attrs,anchor:null,flow:null,layer:0,group:null,keepParagraphs:false});
        selectMoved(tr,from,g.node);
      }else{
        const {type,attrs,content,marks}=g.node;
        tr.delete(from,to);
        const pos=tr.mapping.map(destination.pos);
        tr.insert(pos,type.create({...attrs,anchor:null,flow:null,layer:0,group:null,keepParagraphs:false},content,marks));
        tr.setSelection(Selection.near(tr.doc.resolve(pos+1),1));
      }
    }
    view.dispatch(tr);
    view.dispatch(closeHistory(view.state.tr));
    return true;
  }

  function blockDrop(g,x,y) {
    const bounds=area().getBoundingClientRect();
    if(x<bounds.left || x>bounds.right || y<bounds.top || y>bounds.bottom)return null;
    const items=[];
    if(pictures.isPreview()){
      if(!pictures.pagesCurrent())return null;
      const sheet=document.elementFromPoint(x,y)?.closest('.journal-sheet');
      if(!sheet)return null;
      for(const block of sheet.querySelectorAll('[data-block-pos]')){
        if(block.matches('.journal-placed-table'))continue;
        items.push({pos:Number(block.dataset.blockPos),element:block});
      }
    }else{
      g.doc.forEach((_node,pos)=>items.push({pos,element:view.nodeDOM(pos)}));
    }
    let best=null,distance=Infinity;
    for(const {pos,element} of items){
      if(pos===g.from || !element?.getBoundingClientRect)continue;
      const r=element.getBoundingClientRect(),node=g.doc.nodeAt(pos);
      if(!node || r.bottom<bounds.top || r.top>bounds.bottom)continue;
      for(const edge of [{pos,y:r.top},{pos:pos+node.nodeSize,y:r.bottom}]){
        if(Math.abs(edge.y-y)>=distance)continue;
        distance=Math.abs(edge.y-y);
        best={pos:edge.pos,left:Math.max(bounds.left,r.left),top:edge.y,width:Math.min(bounds.right,r.right)-Math.max(bounds.left,r.left),height:0};
      }
    }
    return best;
  }

  function rowMetrics(g){
    const table=g.table,copy=table.cloneNode(true);
    Object.assign(copy.style,{position:'absolute',visibility:'hidden',pointerEvents:'none',width:px(g.width)});
    copy.removeAttribute('data-block-pos');
    for(const row of copy.rows)row.style.removeProperty('height');
    table.parentNode.append(copy);
    try{
      const minimum=Array.from(copy.rows,row=>row.getBoundingClientRect().height/g.scale);
      const current=Array.from(table.rows,row=>row.getBoundingClientRect().height/g.scale);
      const natural=minimum.reduce((sum,height)=>sum+height,0);
      const borders=Math.max(0,g.height-current.reduce((sum,height)=>sum+height,0));
      const surplus=current.map((height,index)=>Math.max(0,height-minimum[index]));
      const prior=surplus.reduce((sum,height)=>sum+height,0);
      const weights=prior>.5?surplus:current;
      return {minimum,natural,borders,weights,total:weights.reduce((sum,height)=>sum+height,0)};
    }finally{copy.remove();}
  }

  function resizeRows(g,dy,maxHeight){
    const {minimum,natural,borders,weights,total}=g.rows ??= rowMetrics(g);
    const floor=Math.ceil(natural+borders);
    const height=clamp(Math.round(g.height+dy),floor,Math.max(floor,Math.floor(maxHeight)));
    const extra=height-borders-natural;
    let sum=0,pixels=0;
    const rows=minimum.map((size,i)=>{
      sum+=size+extra*weights[i]/total;
      const end=Math.round(sum),height=end-pixels;
      pixels=end;
      return Math.max(1,height);
    });
    return {rows,height};
  }

  function destination(g,x,y) {
    const surface=area().getBoundingClientRect();
    if(g.handle===resize){
      const size=pictures.pageSize(Number(g.sheet?.dataset.page || 0));
      const maxWidth=pictures.isPreview()?size.width-size.right-g.left:
        view.dom.clientWidth-parseFloat(getComputedStyle(root).paddingLeft)-parseFloat(getComputedStyle(root).paddingRight);
      const count=TableMap.get(g.node).width;
      const max=Math.floor(Math.max(count,Math.min(maxWidth,12000)));
      const changeX=Math.abs(x-g.x)>=(g.id===undefined?Number.EPSILON:2);
      const changeY=Math.abs(y-g.y)>=(g.id===undefined?Number.EPSILON:2);
      const width=changeX?Math.round(clamp(g.width+(x-g.x)/g.scale,Math.min(count*40,max),max)):g.width;
      const table=g.table.getBoundingClientRect();
      const maxHeight=g.table.classList.contains('journal-placed-table')
        ? size.height-size.bottom-(g.r.top-g.paper.top)/g.scale : 12000;
      const rows=changeY && g.table.rows.length===g.node.childCount
        ? resizeRows(g,(y-g.y)/g.scale,maxHeight) : null;
      if(!changeX && !rows)return null;
      return {
        tableWidth:changeX?width:undefined,rowHeights:rows?.rows,
        left:table.left,top:table.top,width:width*g.scale,height:(rows?.height ?? g.height)*g.scale,
      };
    }
    if(!g.canPin)return blockDrop(g,x,y);
    if(x<surface.left || x>surface.right || y<surface.top || y>surface.bottom)return null;
    for(const sheet of pages.querySelectorAll('.journal-sheet')){
      const r=sheet.getBoundingClientRect();
      if(x<r.left || x>r.right || y<r.top || y>r.bottom)continue;
      const page=pictures.pageSize(Number(sheet.dataset.page)),scale=r.width/page.width;
      const left=clamp((x-r.left)/scale-g.grabX,page.left,page.width-page.right-g.width);
      const top=clamp((y-r.top)/scale-g.grabY,page.top,page.height-page.bottom-g.height);
      const plan=pictures.groupDestination(g,{page:Number(sheet.dataset.page),x:left,y:top});
      if(plan?.error)return null;
      return {
        anchor:[sheet.dataset.page,pageCoordinate(plan?.target.x ?? left),pageCoordinate(plan?.target.y ?? top)].join(' '),
        sheet,group:plan,left:r.left+left*scale,top:r.top+top*scale,width:g.width*scale,height:g.height*scale,
      };
    }
    return null;
  }

  function paint(g) {
    const dest=destination(g,g.pointerX,g.pointerY);
    let plan=dest?.group,sheet=dest?.sheet;
    if(dest && !plan && g.handle===move && g.node.attrs.textBox){
      const anchor=validAnchor(dest.anchor);
      const left=anchor?.x ?? g.pointerX-(g.x-g.r.left);
      const top=anchor?.y ?? g.pointerY-(g.y-g.r.top);
      const width=anchor?g.width:g.r.width,height=anchor?g.height:g.r.height;
      plan={left,top,width,height,boxes:[{element:g.table,node:g.node,pos:g.from,x:left,y:top,width,height}]};
    }
    if(plan){
      g.preview=renderGroupPreview(sheet ?? document.body,plan,g.preview);
      g.preview.frame.classList.toggle('tiptap',!sheet);
    }else{
      clearGroupPreview(g.preview);g.preview=null;
    }
    indicator.hidden=!dest || Boolean(plan && sheet);
    if(indicator.hidden)return;
    Object.assign(indicator.style,{left:px(dest.left),top:px(dest.top),width:px(dest.width),height:px(dest.height)});
  }

  function autoscroll() {
    scrollFrame=0;
    const g=gesture;
    if(!g?.moved || g.handle!==move)return;
    const surface=area(),r=surface.getBoundingClientRect(),{pointerX:x,pointerY:y}=g;
    if(x<r.left || x>r.right || y<r.top || y>r.bottom)return;
    const inset=Math.min(36,r.height/5),previous=surface.scrollTop;
    const dy=y<r.top+inset?y-r.top-inset:y>r.bottom-inset?y-r.bottom+inset:0;
    surface.scrollTop+=Math.sign(dy)*Math.ceil(Math.abs(dy)/3);
    if(previous!==surface.scrollTop){paint(g);scrollFrame=requestAnimationFrame(autoscroll);}
  }

  function measure(hit){
    const node=hit && view.state.doc.nodeAt(hit.from);
    if(node?.type.spec.tableRole!=='table')return null;
    const {table}=hit,r=table.getBoundingClientRect(),sheet=table.closest('.journal-sheet');
    const page=pictures.pageSize(Number(sheet?.dataset.page || 0)),paper=sheet?.getBoundingClientRect();
    const scale=paper?paper.width/page.width:root.getBoundingClientRect().width/root.offsetWidth;
    if(!(scale>0 && r.width>0))return null;
    const width=r.width/scale,height=r.height/scale;
    const actualLeft=paper?(r.left-paper.left)/scale:0;
    const left=table.classList.contains('journal-placed-table')?actualLeft:page.left;
    const cols=table.querySelector(':scope > colgroup')?.children ?? [];
    const widths=Array.from(cols,col=>col.getBoundingClientRect().width/scale);
    const canPin=Boolean(paper) && table.rows.length===node.childCount &&
      width<=page.width-page.left-page.right+.5 && height<=page.height-page.top-page.bottom+.5;
    return {...hit,node,doc:view.state.doc,scale,width,height,widths,left,canPin,r,paper,sheet};
  }

  function begin(handle) {
    const measured=measure(active && tableFor(active.table));
    if(!measured || (handle===move && measured.doc.resolve(measured.from).depth!==0))return null;
    return {...measured,handle,x:0,y:0,grabX:0,grabY:0};
  }

  function start(event) {
    if(gesture || event.button!==0 || event.isPrimary===false)return;
    const g=begin(event.currentTarget);
    if(!g)return;
    g.id=event.pointerId;g.x=g.pointerX=event.clientX;g.y=g.pointerY=event.clientY;
    g.grabX=(g.x-g.r.left)/g.scale;g.grabY=(g.y-g.r.top)/g.scale;
    gesture=g;
    event.preventDefault();
    g.handle.setPointerCapture?.(g.id);
  }

  function track(event) {
    const g=gesture;
    if(!g || event.pointerId!==g.id)return;
    if(view.state.doc!==g.doc){finish(null);return;}
    g.pointerX=event.clientX;g.pointerY=event.clientY;
    if(!g.moved && Math.hypot(g.pointerX-g.x,g.pointerY-g.y)<5)return;
    g.moved=true;paint(g);
    if(!scrollFrame)scrollFrame=requestAnimationFrame(autoscroll);
    event.preventDefault();
  }

  function finish(event) {
    const g=gesture;
    if(!g || (event && g.id!==event.pointerId))return;
    gesture=null;
    cancelAnimationFrame(scrollFrame);scrollFrame=0;
    indicator.hidden=true;
    clearGroupPreview(g.preview);
    if(g.handle.hasPointerCapture?.(g.id))g.handle.releasePointerCapture(g.id);
    if(event?.type==='pointerup'){
      if(g.moved)commit(g,destination(g,event.clientX,event.clientY));
      else if(g.handle===move)openSettings(move,g,{x:event.clientX,y:event.clientY});
    }
    refresh();
  }

  function arrow(event) {
    const dir={ArrowLeft:[-1,0],ArrowRight:[1,0],ArrowUp:[0,-1],ArrowDown:[0,1]}[event.key];
    if(!dir)return;
    const g=begin(event.currentTarget);
    if(!g)return;
    const step=event.shiftKey?10:2;
    if(g.handle===resize){
      const dest=destination(g,step*dir[0]*g.scale,step*dir[1]*g.scale);
      commit(g,dest);
    }else if(g.canPin){
      const page=g.sheet,size=pictures.pageSize(Number(page.dataset.page));
      const r=page.getBoundingClientRect();
      const left=clamp((g.r.left-r.left)/g.scale+step*dir[0],size.left,size.width-size.right-g.width);
      const top=clamp((g.r.top-r.top)/g.scale+step*dir[1],size.top,size.height-size.bottom-g.height);
      commit(g,{anchor:[page.dataset.page,pageCoordinate(left),pageCoordinate(top)].join(' ')});
    }else if(dir[1]){
      const $pos=g.doc.resolve(g.from),sibling=dir[1]<0?$pos.nodeBefore:g.doc.nodeAt(g.from+g.node.nodeSize);
      if(sibling)commit(g,{pos:dir[1]<0?g.from-sibling.nodeSize:g.from+g.node.nodeSize+sibling.nodeSize});
    }
    event.preventDefault();refresh();
  }

  function startSurfacePress(event){
    if(event.button!==0 || event.isPrimary===false)return;
    // A fresh press can follow a release outside the WebView. Clear any
    // previous gesture before routing this press to text or to a table cell.
    finish(null);finishCellDrag();finishTextSelection();cellRelease=null;
    if(!painterActive() && !document.body.matches('[data-picking-group],[data-drawing-text-box]')){
      const box=event.target.closest('table[data-journal-text-box]');
      if(box){
        const r=box.getBoundingClientRect(),css=getComputedStyle(box);
        const border=Math.max(6,parseFloat(css.borderLeftWidth || 0)+2);
        const nearEdge=Math.min(Math.abs(event.clientX-r.left),Math.abs(event.clientX-r.right),
          Math.abs(event.clientY-r.top),Math.abs(event.clientY-r.bottom))<=border;
        if(nearEdge && selectTextBox(tableFor(box))){
          event.preventDefault();event.stopImmediatePropagation();return;
        }
      }
    }
    const block=event.target.closest('.journal-band [data-writing-pos]');
    if(!block || event.target.closest('table,img'))return;
    textPointer=event.pointerId;hover=null;frame.hidden=true;
    if(event.pointerType==='touch' || event.shiftKey || painterActive())return;
    const anchor=browserCaret(event.clientX,event.clientY);
    if(anchor && block.contains(anchor.startContainer))textDrag={block,anchor};
  }

  function keepSelectionBesideTable(event){
    if(!textDrag || (event.pointerId!=null && event.pointerId!==textPointer))return;
    const {block,anchor}=textDrag;
    const head=caretAtTableEdge(block,event.clientX,event.clientY);
    if(!head)return;
    event.preventDefault();
    const selection=document.getSelection();
    if(selection && (selection.anchorNode!==anchor.startContainer || selection.anchorOffset!==anchor.startOffset ||
      selection.focusNode!==head.startContainer || selection.focusOffset!==head.startOffset)){
      selection.setBaseAndExtent(anchor.startContainer,anchor.startOffset,head.startContainer,head.startOffset);
    }
  }

  function finishTextSelection(event){
    if(textPointer===null || (event && event.pointerId!==textPointer))return;
    textPointer=null;textDrag=null;refresh();
  }

  function endTextSelection(event){
    keepSelectionBesideTable(event);finishTextSelection(event);
  }

  function hoverTable(event) {
    if(gesture || textPointer!==null)return;
    let table=event.target.closest?.('table');
    if(!table && event.type==='pointermove' && event.pointerType!=='touch'){
      const {clientX:x,clientY:y}=event;
      for(const [dx,dy] of [[14,0],[0,14]]){
        const nearby=document.elementFromPoint(x+dx,y+dy)?.closest('table');
        if(!nearby || !area().contains(nearby))continue;
        const r=nearby.getBoundingClientRect();
        if(dx?x<=r.left && x>=r.left-dx:x>=r.left && x<=r.right && y<=r.top && y>=r.top-dy){
          table=nearby;break;
        }
      }
    }
    if(hover===table)return;
    hover=table;refresh();
  }

  function cellPosition(cell,surface){
    return surface===pages?Number(cell.dataset.cellPos):view.posAtDOM(cell,0)-1;
  }

  function startCellDrag(event) {
    const surface=event.currentTarget;
    if((surface===pages && !pictures.pagesCurrent()) || event.pointerType==='touch' ||
      event.button!==0 || event.isPrimary===false || event.altKey || event.ctrlKey ||
      event.metaKey || event.shiftKey || event.target.closest('img'))return;
    const cell=event.target.closest('td,th');
    if(!cell || !surface.contains(cell))return;
    const {doc}=view.state,from=cellPosition(cell,surface);
    if(!Number.isInteger(from) || !['cell','header_cell'].includes(doc.nodeAt(from)?.type.spec.tableRole))return;
    cellDrag={doc,surface,pointer:event.pointerId,from,table:cell.closest('table'),selected:false,outside:false};
  }

  function clearCrossTableSelection(drag){
    const native=document.getSelection();
    if(!native?.rangeCount)return;
    if(drag.surface===pages || !drag.table.contains(native.anchorNode) || !drag.table.contains(native.focusNode)){
      native.removeAllRanges();
    }
  }

  function extendCellDrag(event) {
    const drag=cellDrag;
    if(!drag || event.pointerId!==drag.pointer)return;
    if(drag.doc!==view.state.doc || (drag.surface===pages)!==pictures.isPreview()){
      finishCellDrag();return;
    }
    const anchor=drag.doc.resolve(drag.from);
    const cellAt=(x,y)=>document.elementsFromPoint(x,y)
      .map(element=>element.closest('td,th'))
      .find(cell=>cell && drag.surface.contains(cell) &&
        inSameTable(anchor,drag.doc.resolve(cellPosition(cell,drag.surface))));
    let cell=cellAt(event.clientX,event.clientY);
    if(cell){
      drag.table=cell.closest('table');
      drag.outside=false;
      if(!drag.selected && cellPosition(cell,drag.surface)===drag.from)return;
    }else if(!drag.outside){
      // Keep the last cell on the table edge even if the first event outside
      // the table is release over a picture, another table, or the footer.
      const table=drag.table.getBoundingClientRect(),viewport=drag.surface.getBoundingClientRect();
      const left=Math.max(table.left,viewport.left),right=Math.min(table.right,viewport.right);
      const top=Math.max(table.top,viewport.top),bottom=Math.min(table.bottom,viewport.bottom);
      if(right-left>2 && bottom-top>2){
        cell=cellAt(clamp(event.clientX,left+1,right-1),clamp(event.clientY,top+1,bottom-1));
      }
      drag.outside=true;
    }
    if(!drag.selected){
      drag.selected=true;
      document.body.classList.add('selecting-cells');
      if(event.type==='pointermove'){
        try{drag.surface.setPointerCapture?.(drag.pointer);}catch{/* The pointer may already be released. */}
      }
    }
    event.preventDefault();
    clearCrossTableSelection(drag);
    if(!cell && view.state.selection instanceof CellSelection &&
      view.state.selection.$anchorCell.pos===drag.from)return;
    const selection=CellSelection.create(drag.doc,drag.from,cell?cellPosition(cell,drag.surface):drag.from);
    if(!view.state.selection.eq(selection))view.dispatch(view.state.tr.setSelection(selection));
  }

  function finishCellDrag(event) {
    if(!cellDrag || (event && event.pointerId!==cellDrag.pointer))return;
    const drag=cellDrag;
    cellDrag=null;
    if(drag.surface.hasPointerCapture?.(drag.pointer))drag.surface.releasePointerCapture(drag.pointer);
    if(drag.selected){
      event?.preventDefault();
      clearCrossTableSelection(drag);
      document.body.classList.remove('selecting-cells');
    }
  }

  function releaseCellDrag(event){
    extendCellDrag(event);
    const drag=cellDrag;
    if(drag?.selected && event.pointerId===drag.pointer){
      cellRelease=drag;
      requestAnimationFrame(()=>{if(cellRelease===drag)cellRelease=null;});
    }
    finishCellDrag(event);
  }

  function guardCellMouseSelection(event){
    const drag=cellDrag?.selected?cellDrag:cellRelease;
    if(!drag)return;
    event.preventDefault();
    if(event.type==='mousemove')event.stopPropagation();
    clearCrossTableSelection(drag);
  }

  function guardCellNativeSelection(){
    const drag=cellDrag?.selected?cellDrag:cellRelease;
    if(drag)clearCrossTableSelection(drag);
  }

  function selectedTable() {
    const {doc}=view.state,from=tableAtSelection(view.state);
    return from===null?null:{from,doc,node:doc.nodeAt(from)};
  }

  function selectedCellPadding(table){
    const {doc,selection}=view.state;
    if(doc!==table.doc)return null;
    const selected=[];
    const inherited=tableCellPadding(table.node.attrs.cellPadding) ?? defaultCellPadding;
    const add=(node,pos)=>{
      if(pos>table.from && pos<table.from+table.node.nodeSize){
        selected.push({node,pos,sides:tableCellPadding(node.attrs.cellPadding) ?? inherited});
      }
    };
    if(selection instanceof CellSelection){
      selection.forEachCell(add);
    }else{
      const $cell=cellAround(selection.$head);
      if($cell && $cell.node(-1)===table.node)add($cell.nodeAfter,$cell.pos);
    }
    if(!selected.length)return null;
    const values=selected[0].sides.map((value,index)=>
      selected.every(cell=>cell.sides[index]===value)?value:null);
    const wholeTable=selected.length===new Set(TableMap.get(table.node).map).size;
    const defaultInsets=inherited.every((value,index)=>value===defaultCellPadding[index]);
    function availableWidth(pos){
      const cell=pictures.isPreview()
        ? pages.querySelector('[data-cell-pos="'+pos+'"]')
        : view.nodeDOM(pos);
      if(!cell?.offsetWidth)return null;
      return cell.offsetWidth-(parseFloat(getComputedStyle(cell).fontSize) || 18);
    }
    return {count:selected.length,values,apply(changes){
      if(view.state.doc!==doc)return 'The document changed. Open Cell Padding again.';
      const reset=changes===null;
      const updated=selected.map(cell=>({...cell,next:reset?defaultCellPadding:
        cell.sides.map((value,index)=>changes[index] ?? value)}));
      for(const {pos,sides,next} of updated){
        if(reset || (next[1]===sides[1] && next[3]===sides[3]))continue;
        const width=availableWidth(pos);
        if(width!==null && (next[1]+next[3])*4/3>width){
          return 'Reduce left or right padding, or widen the column to leave room for text.';
        }
      }
      const tr=closeHistory(view.state.tr);
      if(reset && wholeTable && table.node.attrs.cellPadding){
        tr.setNodeMarkup(table.from,undefined,{...table.node.attrs,cellPadding:null});
      }
      for(const {node,pos,sides,next} of updated){
        const cellPadding=reset && (wholeTable || defaultInsets)
          ? null : next.join(' ');
        if(node.attrs.cellPadding!==cellPadding && (reset || next.some((value,index)=>value!==sides[index]))){
          tr.setNodeMarkup(pos,undefined,{...node.attrs,cellPadding});
        }
      }
      if(tr.docChanged){
        view.dispatch(tr);
        view.dispatch(closeHistory(view.state.tr));
      }
      return '';
    }};
  }

  function dimension(table,axis){
    const {selection,doc}=view.state, $cell=selection.$headCell ?? cellAround(selection.$head);
    if(!$cell || table.doc!==doc || $cell.pos<=table.from || $cell.pos>=table.from+table.node.nodeSize)return null;
    const map=TableMap.get(table.node),cell=map.findCell($cell.pos-table.from-1);
    const row=axis==='row',index=row?cell.top:cell.left;
    const rowPosition=$cell.before();
    const rendered=pictures.isPreview()
      ? pages.querySelector('tr[data-row-pos="'+rowPosition+'"]')?.closest('table')
      : view.nodeDOM(table.from)?.querySelector('table');
    const g=rendered && measure({from:table.from,table:rendered});
    if(!g)return null;
    const widths=columnWidths(g,Math.round(g.width));
    const domRow=pictures.isPreview()?rendered.querySelector('tr[data-row-pos="'+rowPosition+'"]'):rendered.rows[index];
    const value=row ? domRow?.getBoundingClientRect().height/g.scale : widths[index];
    if(!(value>0))return null;
    const page=pictures.pageSize(Number(g.sheet?.dataset.page || 0));
    const fixed=g.table.classList.contains('journal-placed-table');
    const limit=Math.floor(row
      ? (fixed?page.height-page.bottom-(g.r.bottom-g.paper.top)/g.scale+value:12000)
      : (pictures.isPreview()?page.width-page.right-g.left:root.clientWidth-parseFloat(getComputedStyle(root).paddingLeft)-
        parseFloat(getComputedStyle(root).paddingRight))-g.width+widths[index]);
    return {value,apply(size){
      if(view.state.doc!==doc)return 'The table changed. Open Table Layout again.';
      if(size<1 || size>Math.min(12000,Math.max(Math.ceil(value),limit)))return 'Choose a size that fits the table here.';
      if(row){
        const rowHeights=[];
        table.node.forEach((item,_offset,i)=>rowHeights.push(i===index?size:item.attrs.rowHeight));
        commit(g,{rowHeights});
      }else{
        widths[index]=size;commit(g,{columnWidths:widths});
      }
      return '';
    }};
  }

  function inline(table){
    if(table)commit(table,{pos:table.from});
  }

  async function layoutFor(table) {
    const rendered=await pictures.tableOnPage(table);
    const g=rendered && measure({from:table.from,table:rendered});
    if(!g?.canPin || g.node!==table.node)return null;
    const {r,paper,scale,sheet}=g,number=Number(sheet.dataset.page),size=pictures.pageSize(number);
    const horizontal=page=>{
      const {width,left,right}=pictures.pageSize(page);
      const end=width-right-g.width;
      return {left,center:(left+end)/2,right:end};
    };
    const x=horizontal(number);
    const y={top:size.top,middle:(size.top+size.height-size.bottom-g.height)/2,bottom:size.height-size.bottom-g.height};
    const anchor={
      page:number,
      x:clamp((r.left-paper.left)/scale,x.left,x.right),
      y:clamp((r.top-paper.top)/scale,y.top,y.bottom),
    };
    const near=(values,value)=>Object.keys(values).find(key=>Math.abs(values[key]-value)<1);
    const row=near(y,anchor.y),column=near(x,anchor.x);
    return {anchor,x,y,alignment:g.node.attrs.anchor && row && column ? row+' '+column:null,
      place(point,properties){
        if(view.state.doc!==g.doc)return 'Open Table Layout again to position the updated table.';
        const x=horizontal(point.page);
        if(point.x<x.left-.06 || point.x>x.right+.06 || point.y<y.top-.06 || point.y>y.bottom+.06)
          return 'Place the full table inside the page margins.';
        const group=pictures.groupDestination(g,point);
        if(group?.error)return group.error;
        if(group && (Math.abs(group.target.x-point.x)>.05 || Math.abs(group.target.y-point.y)>.05))
          return 'Place the full group inside the page.';
        const coords=[point.page,pageCoordinate(clamp(point.x,x.left,x.right)),pageCoordinate(clamp(point.y,y.top,y.bottom))].join(' ');
        if(commit(g,{anchor:coords,properties}) && point.page!==anchor.page)pictures.showPages(true,point.page);
        return '';
      },
    };
  }

  returnInline.onclick=()=>inline(selectedTable());
  move.onclick=event=>{
    if(event.detail!==0)return;
    const g=begin(move);
    if(g)openSettings(move,g);
  };

  const escape=event=>{
    if(event.key!=='Escape')return;
    finishTextSelection();
    if(!gesture && !cellDrag)return;
    finish(null);finishCellDrag();event.preventDefault();event.stopImmediatePropagation();
  };
  const blur=()=>{finish(null);finishCellDrag();finishTextSelection();};
  for(const handle of [move,resize]){
    handle.addEventListener('pointerdown',start);handle.addEventListener('keydown',arrow);
    handle.addEventListener('lostpointercapture',finish);handle.addEventListener('mousedown',event=>event.preventDefault());
  }
  const viewportObserver=window.ResizeObserver?new window.ResizeObserver(refresh):null;
  for(const surface of [canvas,pages]){
    viewportObserver?.observe(surface);
    surface.addEventListener('pointerover',hoverTable);surface.addEventListener('pointerdown',hoverTable);
    surface.addEventListener('pointerdown',startSurfacePress,true);
    surface.addEventListener('pointerdown',startCellDrag);
    surface.addEventListener('pointermove',hoverTable,{passive:true});
    surface.addEventListener('scroll',refresh,{passive:true});
  }
  pages.addEventListener('journal-layout',refresh);
  window.addEventListener('pointermove',keepSelectionBesideTable,true);
  window.addEventListener('mousemove',keepSelectionBesideTable,true);
  window.addEventListener('pointerup',endTextSelection,true);
  window.addEventListener('pointercancel',finishTextSelection);
  window.addEventListener('pointermove',extendCellDrag,{capture:true,passive:false});
  window.addEventListener('pointerup',releaseCellDrag,true);
  for(const type of ['mousemove','mouseup','dragstart'])window.addEventListener(type,guardCellMouseSelection,true);
  document.addEventListener('selectionchange',guardCellNativeSelection,true);
  window.addEventListener('pointercancel',finishCellDrag);
  window.addEventListener('resize',refresh);
  window.addEventListener('pointermove',track,{passive:false});
  window.addEventListener('pointerup',finish);window.addEventListener('pointercancel',finish);
  window.addEventListener('blur',blur);document.addEventListener('keydown',escape,true);
  editor.on('transaction',refresh);
  editor.on('destroy',()=>{
    finish(null);finishCellDrag();cancelAnimationFrame(nextFrame);viewportObserver?.disconnect();
    window.removeEventListener('pointermove',keepSelectionBesideTable,true);
    window.removeEventListener('mousemove',keepSelectionBesideTable,true);
    window.removeEventListener('pointerup',endTextSelection,true);
    window.removeEventListener('pointercancel',finishTextSelection);
    window.removeEventListener('pointermove',extendCellDrag,true);
    window.removeEventListener('pointerup',releaseCellDrag,true);
    for(const type of ['mousemove','mouseup','dragstart'])window.removeEventListener(type,guardCellMouseSelection,true);
    document.removeEventListener('selectionchange',guardCellNativeSelection,true);
    window.removeEventListener('pointercancel',finishCellDrag);
    window.removeEventListener('resize',refresh);window.removeEventListener('blur',blur);
    window.removeEventListener('pointermove',track);window.removeEventListener('pointerup',finish);
    window.removeEventListener('pointercancel',finish);document.removeEventListener('keydown',escape,true);
    for(const surface of [canvas,pages]){
      surface.removeEventListener('pointerover',hoverTable);surface.removeEventListener('pointerdown',hoverTable);
      surface.removeEventListener('pointerdown',startSurfacePress,true);
      surface.removeEventListener('pointerdown',startCellDrag);
      surface.removeEventListener('pointermove',hoverTable);
      surface.removeEventListener('scroll',refresh);
    }
    pages.removeEventListener('journal-layout',refresh);frame.remove();indicator.remove();
  });
  refresh();
  return {
    selectedTable,selectedCellPadding,inline,layoutFor,dimension,refresh,cancelPendingSelection:blur,
    update:(table,properties)=>commit(table,{properties}),
    select(axis){
      const {selection}=view.state;
      const cell=selection.$headCell ?? cellAround(selection.$from);
      if(!cell)return;
      const start=cell.start(-1);
      const rect=TableMap.get(cell.node(-1)).findCell(cell.pos-start);
      selectAxis(start-1,axis,axis==='row'?rect.top:rect.left);
    },
  };
}
