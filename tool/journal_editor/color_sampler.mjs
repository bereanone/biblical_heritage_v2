import {shapeSettings} from './shape_picture.mjs';
import {textBoxAppearance} from './picture_wrap.mjs';
import {eyedropperCursor} from './eyedropper_cursor.mjs';

export const eyedropperPath='M3 21l5-1 10-10M14 5l5-3 3 3-3 5-5-5zM12 7l5 5M3 21l2-5 3 3z';

const hexByte=value=>Math.max(0,Math.min(255,Number(value))).toString(16).padStart(2,'0');

export function colorHex(value){
  if(typeof value!=='string')return null;
  const color=value.trim().toLowerCase();
  if(/^#[0-9a-f]{6}$/.test(color))return color;
  if(/^#[0-9a-f]{3}$/.test(color))return '#'+[...color.slice(1)].map(digit=>digit+digit).join('');
  const rgb=color.match(/^rgba?\(\s*(\d+)\s*[, ]\s*(\d+)\s*[, ]\s*(\d+)(?:\s*[,/]\s*([\d.]+))?\s*\)$/);
  if(!rgb || (rgb[4]!==undefined && Number(rgb[4])===0))return null;
  return '#'+rgb.slice(1,4).map(hexByte).join('');
}

function imagePixel(image,point){
  if(!point || !image.complete || !image.naturalWidth || !image.naturalHeight)return null;
  const box=image.getBoundingClientRect();
  if(!box.width || !box.height)return null;
  const x=Math.floor((point.x-box.left)*image.naturalWidth/box.width);
  const y=Math.floor((point.y-box.top)*image.naturalHeight/box.height);
  if(x<0 || y<0 || x>=image.naturalWidth || y>=image.naturalHeight)return null;
  try{
    const canvas=image.ownerDocument.createElement('canvas');canvas.width=canvas.height=1;
    const context=canvas.getContext('2d',{willReadFrequently:true});
    context.drawImage(image,x,y,1,1,0,0,1,1);
    const [red,green,blue,alpha]=context.getImageData(0,0,1,1).data;
    return alpha ? '#'+[red,green,blue].map(hexByte).join('') : null;
  }catch{return null;}
}

// Shapes and boxes carry exact saved colors. Read those before raster pixels so
// anti-aliased edges and transparent PNGs cannot subtly change the copied color.
export function sampleDocumentColor(target,channel,point){
  if(target?.nodeType!==1)return null;
  const shape=target.closest('img[data-journal-shape]');
  if(shape){
    const {fill,stroke,border}=shapeSettings(shape.dataset.journalShape);
    if(channel==='stroke' && border)return colorHex(stroke);
    if(fill==='none')return channel==='fill' ? 'none' : border ? colorHex(stroke) : null;
    return colorHex(fill);
  }
  const box=target.closest('table[data-journal-text-box]');
  if(box && (channel==='fill' || channel==='stroke' || target===box || !target.textContent.trim())){
    const {fill,stroke,width}=textBoxAppearance(box.dataset.journalTextBoxStyle);
    if(channel==='stroke' && width)return colorHex(stroke);
    if(fill==='none')return channel==='fill' ? 'none' : width ? colorHex(stroke) : null;
    return colorHex(fill);
  }
  const image=target.closest('img');
  if(image)return imagePixel(image,point);
  const item=target.closest('mark,span,a,p,h1,h2,h3,h4,h5,h6,td,th,div');
  if(!item)return null;
  const style=item.ownerDocument.defaultView.getComputedStyle(item);
  if(channel==='highlight'){
    const highlighted=target.closest('mark,[data-color]');
    if(highlighted)return colorHex(item.ownerDocument.defaultView.getComputedStyle(highlighted).backgroundColor);
  }
  if(channel==='stroke' && style.borderTopStyle!=='none' && parseFloat(style.borderTopWidth)>0){
    return colorHex(style.borderTopColor);
  }
  if(!item.textContent.trim()){
    const background=colorHex(style.backgroundColor);
    if(background)return background;
  }
  return colorHex(style.color);
}

export function createColorSampler({surfaces,notice,hostWindow=window,hostDocument=document}){
  let active=null,pendingClick=null,armedSurfaces=[];
  const message='Click another item to copy its color. Press Escape to cancel.';
  const cursorStyle=hostDocument.createElement('style');
  cursorStyle.dataset.journalRuntime='color-cursor';
  cursorStyle.textContent=`.journal-color-sample-surface,.journal-color-sample-surface *{cursor:${eyedropperCursor}!important}`;
  function clear(){
    active=null;
    hostDocument.body.removeAttribute('data-color-sampling');
    for(const surface of armedSurfaces)surface.classList.remove('journal-color-sample-surface');
    armedSurfaces=[];
    cursorStyle.remove();
    if(notice.textContent===message || notice.textContent.startsWith('No color found'))notice.textContent='';
  }
  function cancel(){
    if(!active)return;
    const callback=active.onCancel;
    clear();callback?.();
  }
  function arm({channel,onPick,onCancel}){
    cancel();
    active={channel,onPick,onCancel};
    hostDocument.head.append(cursorStyle);
    hostDocument.body.setAttribute('data-color-sampling',channel);
    armedSurfaces=surfaces().filter(Boolean);
    for(const surface of armedSurfaces)surface.classList.add('journal-color-sample-surface');
    notice.textContent=message;
  }
  function block(event){event.preventDefault();event.stopImmediatePropagation();}
  hostWindow.addEventListener('pointerdown',event=>{
    if(!active || event.button!==0 || event.isPrimary===false)return;
    if(!surfaces().some(surface=>surface?.contains(event.target)))return;
    block(event);
    const picked={target:event.target,id:event.pointerId};pendingClick=picked;
    setTimeout(()=>{if(pendingClick===picked)pendingClick=null;},1200);
    const color=sampleDocumentColor(event.target,active.channel,{x:event.clientX,y:event.clientY});
    if(!color){notice.textContent='No color found there. Click a colored item, or press Escape.';return;}
    const callback=active.onPick;
    clear();callback(color);
  },true);
  hostWindow.addEventListener('pointerup',event=>{if(pendingClick?.id===event.pointerId)block(event);},true);
  hostWindow.addEventListener('click',event=>{
    if(!pendingClick)return;
    if(event.target===pendingClick.target || pendingClick.target.contains?.(event.target))block(event);
    pendingClick=null;
  },true);
  hostWindow.addEventListener('keydown',event=>{
    if(!active || event.key!=='Escape')return;
    block(event);cancel();
  },true);
  hostWindow.addEventListener('blur',cancel);
  return {arm,cancel,get active(){return Boolean(active);}};
}
