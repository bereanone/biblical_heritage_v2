// Shape geometry is baked into the ordinary PNG. Independent width/height and
// transparency therefore survive HTML, Word, and PDF without private objects.
const clamp=(value,min,max)=>Math.max(min,Math.min(max,value));
export function shapeSettings(descriptor){
  const [kind,fill,stroke='#2b2a2a',border='0',angle='0',fillTransparency='0',strokeTransparency='0']=descriptor.split(' ');
  return {kind,fill,stroke,border:Number(border),angle:Number(angle),
    fillTransparency:Number(fillTransparency),strokeTransparency:Number(strokeTransparency)};
}

export function shapeDimensions(node){
  try{
    const bytes=Uint8Array.from(atob(node.attrs.src.split(',')[1].slice(0,40)),c=>c.charCodeAt(0));
    if(bytes[0]!==137 || bytes[1]!==80 || bytes[2]!==78 || bytes[3]!==71)throw Error('Not a PNG');
    const view=new DataView(bytes.buffer),width=view.getUint32(16),height=view.getUint32(20);
    if(width && height)return {width:node.attrs.width,height:node.attrs.width*height/width};
  }catch{}
  return {width:node.attrs.width,height:node.attrs.width};
}

export function shapePicture({kind,fill,stroke='#2b2a2a',border=0,angle=0,
  fillTransparency=0,strokeTransparency=0,width=480,height=width*(kind==='rectangle' || kind==='oval'?2/3:1)}){
  width=clamp(Math.round(width),1,1200);height=clamp(Math.round(height),1,1200);
  const density=Math.min(3,1200/Math.max(width,height));
  const bitmap=document.createElement('canvas');
  bitmap.width=Math.round(width*density);bitmap.height=Math.round(height*density);
  const context=bitmap.getContext('2d'),radians=angle*Math.PI/180;
  context.scale(bitmap.width/width,bitmap.height/height);
  const halfWidth=Math.max(.5,(width-border)/2-1),halfHeight=Math.max(.5,(height-border)/2-1);
  const x=Math.abs(Math.cos(radians)),y=Math.abs(Math.sin(radians));
  const ellipse=kind==='circle' || kind==='oval';
  const boundsW=ellipse?Math.hypot(x*halfWidth,y*halfHeight):x*halfWidth+y*halfHeight;
  const boundsH=ellipse?Math.hypot(y*halfWidth,x*halfHeight):y*halfWidth+x*halfHeight;
  const scale=Math.min(1,halfWidth/boundsW,halfHeight/boundsH);
  context.translate(width/2,height/2);context.rotate(radians);context.scale(scale,scale);
  context.beginPath();
  if(kind==='circle' || kind==='oval')context.ellipse(0,0,halfWidth,halfHeight,0,0,Math.PI*2);
  else if(kind==='triangle'){
    context.moveTo(0,-halfHeight);context.lineTo(halfWidth,halfHeight);
    context.lineTo(-halfWidth,halfHeight);context.closePath();
  }else context.rect(-halfWidth,-halfHeight,halfWidth*2,halfHeight*2);
  if(fill!=='none'){
    context.globalAlpha=1-clamp(fillTransparency,0,100)/100;
    context.fillStyle=fill;context.fill();
  }
  if(border){
    context.globalAlpha=1-clamp(strokeTransparency,0,100)/100;
    context.lineWidth=border;context.strokeStyle=stroke;context.lineJoin='round';context.stroke();
  }
  const alpha=fillTransparency || strokeTransparency;
  const shape=kind+' '+fill+(border || angle || alpha || stroke!=='#2b2a2a'
    ?' '+stroke+' '+border+' '+angle+(alpha?' '+fillTransparency+' '+strokeTransparency:''):'');
  return {src:bitmap.toDataURL(),shape};
}

// Keep the opposite edge fixed, including when dragging a top or left handle.
export function resizedShapeBox({width,height,left=0,top=0,side,dx,dy,
  minLeft=0,minTop=0,maxRight=1200,maxBottom=1200,maxWidth=1200,maxHeight=1200}){
  const west=side.includes('w'),east=side.includes('e'),north=side.includes('n'),south=side.includes('s');
  const limitW=Math.max(1,Math.min(maxWidth,west?left+width-minLeft:maxRight-left));
  const limitH=Math.max(1,Math.min(maxHeight,north?top+height-minTop:maxBottom-top));
  const w=west || east?Math.round(clamp(width+(west?-dx:dx),Math.min(1,limitW),limitW)):width;
  const h=north || south?Math.round(clamp(height+(north?-dy:dy),Math.min(1,limitH),limitH)):height;
  return {width:w,height:h,left:left+(west?width-w:0),top:top+(north?height-h:0)};
}
