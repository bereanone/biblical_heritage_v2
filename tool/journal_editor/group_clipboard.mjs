// A copied picture group is one transparent PNG. This keeps the visible
// arrangement and rotation independent of the editable source group.
const rounded=value=>Number(value.toFixed(3));

import {textBoxImage} from './group_snapshot.mjs';

const drawable=box=>['journalImage','table'].includes(box.node.type.name);

export async function flattenPictureGroup(plan,{createCanvas=()=>document.createElement('canvas'),
  drawTextBox=box=>textBoxImage(box.element,box.width,box.height)}={}){
  if(!plan?.boxes?.length || !plan.boxes.every(drawable))
    throw Error('Only pictures, shapes and text boxes can be copied as one picture.');
  if(!(plan.width>0 && plan.height>0) || plan.width>1200 || plan.height>1200)
    throw Error('This group is too large to copy as one picture.');
  const boxes=[...plan.boxes].sort((a,b)=>{
    const depth=Number(b.node.attrs.flow==='behind')-Number(a.node.attrs.flow==='behind');
    if(depth)return depth;
    if(a.element===b.element)return 0;
    return a.element.compareDocumentPosition(b.element)&Node.DOCUMENT_POSITION_FOLLOWING?-1:1;
  });
  // Text boxes are drawn from a snapshot of the page table; pictures draw directly.
  const sources=new Map();
  for(const box of boxes){
    if(box.node.type.name==='table'){sources.set(box,await drawTextBox(box));continue;}
    await box.element.decode();
    if(!box.element.naturalWidth)throw Error('A picture in this group could not be loaded.');
    sources.set(box,box.element);
  }
  for(const density of [2,1.5,1]){
    const canvas=createCanvas();
    canvas.width=Math.max(1,Math.ceil(plan.width*density));
    canvas.height=Math.max(1,Math.ceil(plan.height*density));
    const context=canvas.getContext('2d');
    if(!context)throw Error('Could not create the group picture.');
    context.scale(canvas.width/plan.width,canvas.height/plan.height);
    for(const box of boxes){
      context.save();
      context.translate(box.x-plan.left+box.width/2,box.y-plan.top+box.height/2);
      context.rotate((Number(box.rotation)||0)*Math.PI/180);
      const opacity=getComputedStyle(box.element).opacity;
      const alpha=Number(opacity);
      context.globalAlpha=opacity!=='' && Number.isFinite(alpha)?alpha:1;
      context.drawImage(sources.get(box),-box.width/2,-box.height/2,box.width,box.height);
      context.restore();
    }
    const src=canvas.toDataURL('image/png');
    if(src.length<=1398136)return {src,width:rounded(plan.width),height:rounded(plan.height)};
  }
  throw Error('The group picture exceeds the clipboard image limit.');
}

export function nearbyCopyAnchor(plan,page){
  const width=plan.width,height=plan.height;
  const choose=(value,length,min,max)=>value+32+length<=max ? value+32 :
    value-32>=min ? value-32 : value;
  return [plan.page,
    rounded(choose(plan.left,width,page.imageLeft,page.imageRight)),
    rounded(choose(plan.top,height,0,page.height))].join(' ');
}
