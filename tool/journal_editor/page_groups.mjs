import {validAnchor} from './picture_pages.mjs';
import {pageGroup} from './picture_wrap.mjs';

export function pageObjects(doc,number){
  const objects=[];
  doc.descendants((node,pos)=>{
    const anchor=validAnchor(node.attrs.anchor);
    if(anchor?.page===number)objects.push({node,pos,anchor});
  });
  return objects;
}

export function groupMembers(doc,node){
  const number=validAnchor(node.attrs.anchor)?.page,id=outerGroup(node);
  return id && number ? pageObjects(doc,number).filter(object=>outerGroup(object.node)===id) : [];
}

export function groupObjectLabel(node){
  const name=node?.attrs?.alt || (node?.type?.name==='table'?'Table':node?.attrs?.shape || 'Picture');
  return String(name).replace(/[-_]+/g,' ').trim().slice(0,36) || 'Picture';
}

export const outerGroup=node=>pageGroup(node.attrs.group)?.split(' ',1)[0];
export const hasSubgroups=objects=>objects.some(({node})=>node.attrs.group?.includes(' '));

export function availableGroupId(doc){
  const used=new Set();
  doc.descendants(node=>{
    for(const id of pageGroup(node.attrs.group)?.split(' ') ?? [])used.add(id);
  });
  let suffix=1;
  while(used.has('g'+suffix))suffix++;
  return 'g'+suffix;
}

const quantize=value=>Number(value.toFixed(3));
const clamp=(value,min,max)=>Math.min(max,Math.max(min,value));

const visualBox=box=>{
  const angle=(Number(box.rotation)||0)*Math.PI/180;
  const width=Math.abs(box.width*Math.cos(angle))+Math.abs(box.height*Math.sin(angle));
  const height=Math.abs(box.width*Math.sin(angle))+Math.abs(box.height*Math.cos(angle));
  return {left:box.x+(box.width-width)/2,top:box.y+(box.height-height)/2,width,height};
};
const boundsFor=boxes=>{
  const visual=boxes.map(visualBox);
  const left=Math.min(...visual.map(box=>box.left)),top=Math.min(...visual.map(box=>box.top));
  const right=Math.max(...visual.map(box=>box.left+box.width));
  const bottom=Math.max(...visual.map(box=>box.top+box.height));
  return {left,top,width:right-left,height:bottom-top};
};

export function measureGroup(view,sheets,pageSize,item){
  const members=groupMembers(view.state.doc,item.node);
  if(members.length<2)return null;
  const boxes=members.map(({node,pos,anchor:before})=>{
    const section=sheets.querySelector('.journal-sheet[data-page="'+before.page+'"]');
    const object=section?.querySelector(':scope > :is(img[data-object-pos],table[data-block-pos])'+
      (node.type.name==='table'?'[data-block-pos="'+pos+'"]':'[data-object-pos="'+pos+'"]'));
    if(!object)return null;
    const scale=section.getBoundingClientRect().width/pageSize(before.page).width;
    if(!scale)return null;
    const rect=object.getBoundingClientRect();
    const width=parseFloat(object.style.width),height=parseFloat(object.style.height);
    return {node,pos,element:object,x:parseFloat(object.style.left),y:parseFloat(object.style.top),
      width:Number.isFinite(width)?width:rect.width/scale,
      height:Number.isFinite(height)?height:rect.height/scale,
      rotation:Number(node.attrs.rotation)||0};
  });
  const selected=boxes.find(box=>box?.pos===item.from);
  if(!selected || boxes.some(box=>!box))return {error:'Fit every group member on the page before moving the group.'};
  return {page:validAnchor(item.node.attrs.anchor).page,boxes,target:selected,...boundsFor(boxes)};
}

export function fitGroupMove(view,sheets,pageSize,item,anchor){
  const measured=measureGroup(view,sheets,pageSize,item);
  if(!measured || measured.error)return measured;
  const boxes=measured.boxes,selected=measured.target;
  const page=pageSize(anchor.page);
  let minX=-Infinity,minY=-Infinity,maxX=Infinity,maxY=Infinity;
  for(const box of boxes){
    const table=box.node.type.name==='table';
    const visual=visualBox(box);
    minX=Math.max(minX,(table?page.left:page.imageLeft)-visual.left);
    minY=Math.max(minY,(table?page.top:0)-visual.top);
    maxX=Math.min(maxX,(table?page.width-page.right:page.imageRight)-visual.left-visual.width);
    maxY=Math.min(maxY,page.height-(table?page.bottom:0)-visual.top-visual.height);
  }
  if(maxX<minX-.05 || maxY<minY-.05)return {error:'The group is too large to fit on this page.'};
  const dx=clamp(anchor.x-selected.x,minX,Math.max(minX,maxX));
  const dy=clamp(anchor.y-selected.y,minY,Math.max(minY,maxY));
  const moved=boxes.map(box=>({...box,x:quantize(box.x+dx),y:quantize(box.y+dy)}));
  const target=moved.find(box=>box.pos===item.from);
  return {page:anchor.page,boxes:moved,target,...boundsFor(moved)};
}

// A corner scales the whole group around the opposite corner. With the aspect
// lock on, every member receives the same factor in both directions.
export function scaleGroup(plan,corner,dx,dy,{minX=0,minY=0,maxX=1200,maxY=1200}={},lock=true){
  const west=corner.includes('w'),north=corner.includes('n');
  const horizontal=(west?-dx:dx)/plan.width,vertical=(north?-dy:dy)/plan.height;
  const requestedX=1+horizontal,requestedY=1+vertical;
  const fixedX=west?plan.left+plan.width:plan.left;
  const fixedY=north?plan.top+plan.height:plan.top;
  const desired=Math.abs(horizontal)>=Math.abs(vertical)?requestedX:requestedY;
  let scaleX=lock?desired:requestedX,scaleY=lock?desired:requestedY;
  const minScaleX=Math.max(...plan.boxes.map(box=>1/box.width));
  const minScaleY=Math.max(...plan.boxes.map(box=>1/box.height));
  scaleX=clamp(scaleX,minScaleX,Math.min(...plan.boxes.map(box=>1200/box.width)));
  scaleY=clamp(scaleY,minScaleY,Math.min(...plan.boxes.map(box=>1200/box.height)));
  if(lock){const common=Math.max(scaleX,scaleY);scaleX=common;scaleY=common;}
  const geometry=(sx,sy)=>{
    const boxes=plan.boxes.map(box=>{
      const width=box.width*sx,height=box.height*sy;
      const cx=fixedX+(box.x+box.width/2-fixedX)*sx;
      const cy=fixedY+(box.y+box.height/2-fixedY)*sy;
      return {...box,x:quantize(cx-width/2),y:quantize(cy-height/2),width,height};
    });
    return {boxes,...boundsFor(boxes)};
  };
  let scaled=geometry(scaleX,scaleY);
  const fits=value=>value.left>=minX-.05 && value.top>=minY-.05 &&
    value.left+value.width<=maxX+.05 && value.top+value.height<=maxY+.05;
  if(!fits(scaled)){
    // Keep the original geometry as the boundary and reduce only the requested
    // change. Rotated members can enlarge a visual bound in either direction.
    let low=0,high=1;
    for(let i=0;i<35;i++){
      const mid=(low+high)/2,candidate=geometry(1+(scaleX-1)*mid,1+(scaleY-1)*mid);
      if(fits(candidate)){low=mid;scaled=candidate;}else high=mid;
    }
    scaleX=1+(scaleX-1)*low;scaleY=1+(scaleY-1)*low;
  }
  return {page:plan.page,...scaled,target:scaled.boxes.find(box=>box.pos===plan.target.pos),scaleX,scaleY};
}

export function rotateGroup(plan,degrees){
  const radians=degrees*Math.PI/180,cos=Math.cos(radians),sin=Math.sin(radians);
  const cx=plan.left+plan.width/2,cy=plan.top+plan.height/2;
  const boxes=plan.boxes.map(box=>{
    const x=box.x+box.width/2-cx,y=box.y+box.height/2-cy;
    return {...box,x:quantize(cx+x*cos-y*sin-box.width/2),
      y:quantize(cy+x*sin+y*cos-box.height/2),
      rotation:((Number(box.node.attrs.rotation)||0)+degrees)%360};
  });
  return {page:plan.page,boxes,target:boxes.find(box=>box.pos===plan.target.pos),...boundsFor(boxes)};
}

export function applyGroupMove(transaction,plan,from,attributes={}){
  for(const {node,pos,x,y} of plan.boxes){
    transaction.setNodeMarkup(pos,undefined,{
      ...node.attrs,...(pos===from?attributes:{}),anchor:[plan.page,x,y].join(' '),
    });
  }
}

const previewPositionAttributes=['data-object-pos','data-block-pos','data-row-pos','data-cell-pos','data-writing-pos','data-picture-index'];

export function renderGroupPreview(sheet,plan,preview){
  if(!preview){
    const frame=document.createElement('div');
    frame.className='page-group-preview';
    frame.setAttribute('aria-hidden','true');
    frame.contentEditable='false';
    const copies=new Map();
    const ordered=[...plan.boxes].sort((a,b)=>{
      const depth=Number(b.node.attrs.flow==='behind')-Number(a.node.attrs.flow==='behind');
      return depth || (a.element.compareDocumentPosition(b.element)&Node.DOCUMENT_POSITION_FOLLOWING?-1:1);
    });
    for(const {element,pos} of ordered){
      const copy=element.cloneNode(true),selector=previewPositionAttributes.map(name=>'['+name+']').join(',');
      for(const child of [copy,...copy.querySelectorAll(selector)]){
        for(const name of previewPositionAttributes)child.removeAttribute(name);
        child.removeAttribute('tabindex');
      }
      copy.style.backgroundColor=getComputedStyle(element).backgroundColor;
      copy.style.opacity='1';
      element.setAttribute('data-group-moving','');
      frame.append(copy);
      copies.set(pos,{copy,element});
    }
    preview={frame,copies};
  }
  if(preview.frame.parentElement!==sheet)sheet.append(preview.frame);
  Object.assign(preview.frame.style,{left:plan.left+'px',top:plan.top+'px',width:plan.width+'px',height:plan.height+'px'});
  for(const {pos,x,y,width,height,rotation} of plan.boxes){
    const entry=preview.copies.get(pos);
    Object.assign(entry.copy.style,{left:x-plan.left+'px',top:y-plan.top+'px',width:width+'px',height:height+'px'});
    if(rotation!==undefined)entry.copy.style.transform='rotate('+rotation+'deg)';
  }
  return preview;
}

export function clearGroupPreview(preview){
  if(!preview)return;
  preview.frame.remove();
  for(const {element} of preview.copies.values())element.removeAttribute('data-group-moving');
}
