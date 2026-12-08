// Draws a text box (a page table) into a copied group picture. WebKit lets a
// canvas take an SVG foreignObject image without tainting it, so the text,
// borders and fills keep the look they have on the page.

const ns='http://www.w3.org/1999/xhtml';
// Selection chrome and page placement belong to the editor, not the copy.
const resetRoot={position:'static',left:'0',top:'0',right:'auto',bottom:'auto',margin:'0',
  transform:'none',outline:'none','box-shadow':'none',cursor:'auto'};

function inlineStyles(source,clone){
  if(source.nodeType!==1)return;
  const computed=getComputedStyle(source);
  let text='';
  for(let i=0;i<computed.length;i++){
    const name=computed[i];
    text+=name+':'+computed.getPropertyValue(name)+';';
  }
  clone.setAttribute('style',text);
  clone.removeAttribute('class');clone.removeAttribute('contenteditable');
  const sources=source.childNodes,clones=clone.childNodes;
  for(let i=0;i<sources.length;i++)inlineStyles(sources[i],clones[i]);
}

export function textBoxMarkup(element,width,height){
  const clone=element.cloneNode(true);
  inlineStyles(element,clone);
  for(const [name,value] of Object.entries(resetRoot))clone.style.setProperty(name,value);
  clone.style.setProperty('width',width+'px');
  clone.style.setProperty('height',height+'px');
  clone.setAttribute('xmlns',ns);
  return new XMLSerializer().serializeToString(clone);
}

export async function textBoxImage(element,width,height,{density=2,createImage=()=>new Image()}={}){
  const markup=textBoxMarkup(element,width,height);
  const svg='<svg xmlns="http://www.w3.org/2000/svg" width="'+Math.ceil(width*density)+
    '" height="'+Math.ceil(height*density)+'" viewBox="0 0 '+width+' '+height+'">'+
    '<foreignObject x="0" y="0" width="'+width+'" height="'+height+'">'+markup+'</foreignObject></svg>';
  const image=createImage();
  image.src='data:image/svg+xml;charset=utf-8,'+encodeURIComponent(svg);
  await image.decode();
  if(!image.naturalWidth)throw Error('A text box in this group could not be drawn.');
  return image;
}
