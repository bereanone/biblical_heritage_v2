import {padObstacle,pageLayer,tableAppearanceCss,wrapObstacles} from './picture_wrap.mjs';
import {layoutTabs} from './ruler_format.mjs';
import {noteSelector,numberContentsPages,outlineAttribute,pageBreakAttribute,pageFootnoteEntries,prepareReferences,referenceCSS,sectionAttribute} from './document_references.mjs';
import {chapterTitleParagraph,cleanPageFieldStyle,cleanPageText,stylePageField} from './page_text.mjs';
// Page coordinates use CSS pixels (96 per inch), independently of display zoom.
export const validAnchor = value => {
  if (typeof value !== 'string' || !/^[1-9]\d{0,2} (?:0|[1-9]\d{0,3})(?:\.\d{1,3})? (?:0|[1-9]\d{0,3})(?:\.\d{1,3})?$/.test(value)) return null;
  const [page,x,y] = value.split(' ').map(Number);
  return {page,x,y};
};
export const pageCSS = `
.journal-sheet{position:relative;box-sizing:border-box;background:white;color:#211e1a;font:18px/1.6 Georgia,serif;overflow:hidden;text-align:left;overflow-wrap:anywhere}
.journal-band{position:absolute;display:flow-root;box-sizing:border-box}.journal-band>*{margin:0 0 .6em}
.journal-band :is(h1,h2,h3,h4,h5,h6)[data-journal-style]{font-size:1em;font-weight:normal}
.tiptap,.journal-band{tab-size:.5in}span[data-journal-tab]{white-space:pre;tab-size:.5in}
.journal-band p,.journal-band pre{white-space:pre-wrap}.journal-band .continued{margin-top:0;text-indent:0}
.journal-sheet table{width:100%;max-width:100%;border-collapse:collapse;table-layout:fixed}.journal-sheet :is(td,th){border:1px solid #aaa;padding:7px;vertical-align:top;overflow-wrap:anywhere}
.journal-sheet td img,.journal-sheet th img{max-width:100%;vertical-align:baseline}
.journal-sheet>.journal-placed-table{position:absolute;margin:0;z-index:2}
.journal-sheet[data-journal-ordered]>.journal-placed-table:not([data-journal-table-background]){background-color:var(--paper,#fff)}
.journal-band img{max-width:100%;vertical-align:baseline}
img[data-journal-wrap="left"]{float:left;margin:0 .65em .35em 0}
img[data-journal-wrap="right"]{float:right;margin:0 0 .35em .65em}
img[data-journal-wrap][data-journal-gap="tight"]{margin-bottom:3px}
img[data-journal-wrap][data-journal-gap="roomy"]{margin-bottom:15px}
img[data-journal-wrap="left"][data-journal-gap="tight"]{margin-right:3px}
img[data-journal-wrap="right"][data-journal-gap="tight"]{margin-left:3px}
img[data-journal-wrap="left"][data-journal-gap="roomy"]{margin-right:20px}
img[data-journal-wrap="right"][data-journal-gap="roomy"]{margin-left:20px}
:is(.journal-band,.tiptap) img[data-journal-gap="roomy"]:not([data-journal-anchor],[data-journal-wrap]){margin:15px 20px}
:is(.journal-band,.tiptap) table[data-journal-gap="tight"]:not([data-journal-anchor]){margin-block:3px}
:is(.journal-band,.tiptap) table[data-journal-gap="roomy"]:not([data-journal-anchor]){margin-block:15px}
.journal-sheet{isolation:isolate}
.journal-sheet > :is(.journal-running-header,.journal-page-footer){position:absolute;display:flex;align-items:center;justify-content:center;gap:1em;font-size:12px;line-height:16px;z-index:3}
.journal-running-header{transform:translateY(-50%)}
.journal-page-footer{transform:translateY(50%)}
.journal-running-header:has(.journal-running-title){justify-content:space-between}
.journal-running-title{min-width:0;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.journal-sheet > .journal-custom-region{display:block;transform:none}
.journal-page-fields{display:flex;justify-content:center;gap:1em}
.journal-page-fields:has(.journal-running-title){justify-content:space-between}
.journal-style-field{min-width:0;line-height:1.2}
.journal-style-field[data-align]{flex:1}
.journal-page-footer > .journal-style-field{display:block}
.journal-custom-region.journal-page-footer > .journal-page-number{display:block;text-align:center}
.journal-page-text{font:12px/1.3 Georgia,serif;overflow-wrap:anywhere}
.journal-page-text p{margin:0}
.journal-sheet>.journal-band{z-index:1}
.journal-sheet>img[data-journal-anchor]{position:absolute;max-width:none;max-height:none;margin:0;float:none;z-index:2}
.journal-sheet>img[data-journal-anchor][data-journal-flow="behind"]{z-index:0}
.journal-sheet [data-journal-borders~="top"]{border-top-style:hidden}.journal-sheet [data-journal-borders~="bottom"]{border-bottom-style:hidden}
.journal-sheet [data-journal-borders~="left"]{border-left-style:hidden}.journal-sheet [data-journal-borders~="right"]{border-right-style:hidden}
${tableAppearanceCss}
@media print{.journal-sheet{break-inside:avoid;break-after:page}.journal-sheet:last-child{break-after:auto}}
 ${referenceCSS}
`;
const px = value => value+'px';
const clamp = (value,low,high) => Math.max(low,Math.min(high,value));
const rememberedChapterSizes=new WeakMap();
function largestChapterSize(formats){
  if(!formats || typeof formats!=='object')return 0;
  if(rememberedChapterSizes.has(formats))return rememberedChapterSizes.get(formats);
  let result=0;
  for(const html of Object.values(formats)){
    if(typeof html!=='string')continue;
    for(const match of html.matchAll(/font-size:\s*(\d+(?:\.\d+)?)pt/g)){
      const points=Number(match[1]);
      if(points<=36)result=Math.max(result,points);
    }
  }
  rememberedChapterSizes.set(formats,result);
  return result;
}
function fieldRows(setup){
  const height=value=>Math.ceil((cleanPageFieldStyle(value).fontSize ?? 9)*1.6);
  return {
    header:Math.max(setup.chapterHeaders?height(setup.chapterTitleStyle):0,
      setup.chapterHeaders?Math.ceil(largestChapterSize(setup.chapterTitleFormats)*1.6):0,
      ['header','both'].includes(setup.pageNumbers)?height(setup.headerNumberStyle):0),
    footer:['footer','both'].includes(setup.pageNumbers)?height(setup.footerNumberStyle):0,
  };
}
export function pageSize(setup={},number=1) {
  const margin=setup.margin ?? 48;
  const edges=Object.fromEntries(['left','right','top','bottom'].map(key=>[key,(setup.edges?.[key] ?? margin)*4/3]));
  const width=(setup.width || 612)*4/3,height=(setup.height || 792)*4/3;
  const gutter=(setup.gutter || 0)*4/3;
  const fields=fieldRows(setup);
  if(fields.header)edges.top=Math.max(24,fields.header+8,edges.top);
  if(fields.footer)edges.bottom=Math.max(24,fields.footer+8,edges.bottom);
  const binding=number>0 && gutter>0 ? (number%2?'left':'right') : null;
  if(binding)edges[binding]+=gutter;
  return {width,height,...edges,gutter,binding,
    imageLeft:binding==='left'?edges.left:0,
    imageRight:width-(binding==='right'?edges.right:0)};
}
function availableBands(page,boxes) {
  const left=page.left,right=page.width-page.right,top=page.top,bottom=page.height-page.bottom;
  const edges=[...new Set([top,bottom,...boxes.flatMap(b=>[clamp(b.top,top,bottom),clamp(b.bottom,top,bottom)])])].sort((a,b)=>a-b);
  const bands=[];
  for(let i=1;i<edges.length;i++){
    const y=edges[i-1],end=edges[i];
    const used=boxes.filter(b=>b.top<end && b.bottom>y).map(b=>[clamp(b.left,left,right),clamp(b.right,left,right)]).sort((a,b)=>a[0]-b[0]);
    let start=left, best=[left,left];
    for(const [a,b] of [...used,[right,right]]){
      if(a-start>best[1]-best[0])best=[start,a];
      start=Math.max(start,b);
    }
    if(best[1]-best[0]<36)continue;
    const previous=bands.at(-1);
    if(previous?.left===best[0] && previous.width===best[1]-best[0] && previous.top+previous.height===y)previous.height+=end-y;
    else bands.push({left:best[0],top:y,width:best[1]-best[0],height:end-y});
  }
  return bands;
}
// Break formatted prose at word boundaries, or lists and tables between items
// and complete row groups. A spanning table cell keeps its rows together.
function cuts(block){
  const result=[];
  if(block.matches('table,ol,ul')){
    const rows=block.tagName==='TABLE'?[...block.rows]:[...block.children];
    let spanning=0;
    for(const row of rows.slice(0,-1)){
      if(row.cells)spanning=Math.max(spanning,...[...row.cells].map(c=>c.rowSpan || rows.length));
      if(--spanning<=0)result.push([row.parentNode,[...row.parentNode.childNodes].indexOf(row)+1]);
    }
  } else {
    const walk=document.createTreeWalker(block,NodeFilter.SHOW_ELEMENT|NodeFilter.SHOW_TEXT);
    let nodes=[];
    // A word can cross inline style boundaries. Only an actual break ends the run.
    function words(){
      const text=nodes.map(node=>node.data).join('');
      let i=0,start=0;
      for(const word of text.matchAll(/\S+\s*|\s+/gu)){
        const end=word.index+word[0].length;
        while(end>start+nodes[i].length)start+=nodes[i++].length;
        result.push([nodes[i],end-start]);
      }
      nodes=[];
    }
    for(let n=walk.nextNode();n;n=walk.nextNode()){
      if(n.nodeType===3)nodes.push(n);
      else if(n.matches(noteSelector)){
        if(nodes.length){words();result.pop();}
        result.push([n.parentNode,[...n.parentNode.childNodes].indexOf(n)+1]);
      }else if(n.matches('img,br')){
        words();
        result.push([n.parentNode,[...n.parentNode.childNodes].indexOf(n)+1]);
      }
    }
    words();
    result.pop();
  }
  return result;
}
function part(block,point,head){
  const r=document.createRange();r.selectNodeContents(block);
  if(head)r.setEnd(...point);else r.setStart(...point);
  const fragment=block.cloneNode(false);fragment.append(r.cloneContents());
  if(head){
    // Space after a paragraph belongs to its final fragment only.
    fragment.style.marginBottom='0';
    // Keep a two-line opening cap with both lines when the paragraph continues.
    if(fragment.hasAttribute('data-journal-drop-cap') || fragment.querySelector('[data-journal-drop-cap-text="start"]')){
      fragment.style.minHeight='2lh';
    }
  }else{
    fragment.classList.add('continued');
    // Opening paragraph space belongs only to the first fragment.
    fragment.style.marginTop='0';
    if(fragment.style.textIndent) fragment.style.textIndent='0px';
    fragment.removeAttribute('data-journal-drop-cap');
    fragment.removeAttribute('data-journal-drop-cap-font');
    if(block.tagName==='OL')fragment.start=block.start+point[1];
    if(block.tagName==='TABLE' && block.querySelector('colgroup') && !fragment.querySelector('colgroup'))fragment.prepend(block.querySelector('colgroup').cloneNode(true));
  }
  return fragment;
}
const prose='p,h1,h2,h3,h4,h5,h6';
function fill(band,height,queue,full,keepTables=false,keepParagraphs=false){
  const append=block=>{band.append(block);layoutTabs(block);};
  const fits=()=>band.getBoundingClientRect().height<=height+.25;
  while(queue.length){
    const block=queue[0];append(block);
    if(fits()){queue.shift();continue;}
    // A paragraph's trailing space can cross a picture edge after its text ends.
    const after=block.style.marginBottom;
    block.style.marginBottom='0';
    const textFits=fits();
    block.style.marginBottom=after;
    if(textFits){queue.shift();break;}
    block.remove();
    if((keepTables && band.childElementCount && block.matches('table')) ||
       (keepParagraphs && block.matches(prose)))break;
    const points=cuts(block);
    let low=0,high=points.length;
    while(low<high){
      const mid=(low+high)>>1,probe=part(block,points[mid],true);
      append(probe);const ok=fits();probe.remove();
      if(ok)low=mid+1;else high=mid;
    }
    if(low){
      append(part(block,points[low-1],true));
      queue[0]=part(block,points[low-1],false);
    }else if(full && !band.childElementCount){
      // Preserve an oversized indivisible row or illustration on its own sheet.
      const one=points.length?part(block,points[0],true):block;
      append(one);
      const scale=Math.min(1,height/Math.max(1,band.getBoundingClientRect().height));
      one.style.transformOrigin='top left';one.style.transform='scale('+scale+')';
      if(points.length)queue[0]=part(block,points[0],false);else queue.shift();
    }
    break;
  }
}
// A text line can straddle the top or bottom of a picture. Find a width that
// stays clear for the whole line, then let the browser fill the available height.
function flowAroundPictures(sheet,spaces,queue,page){
  const bottom=space=>space.top+space.height;
  const fullPage=space=>space.width>=page.width-page.left-page.right-.01 && space.height>=page.height-page.top-page.bottom-.01;
  let y=page.top;
  for(let i=0;i<spaces.length && queue.length;){
    const first=spaces[i];
    y=Math.max(y,first.top);
    if(y>=bottom(first)-.01){i++;continue;}
    const band=document.createElement('div');band.className='journal-band';
    band.style.top=px(y);sheet.append(band);
    let left=first.left,right=first.left+first.width,limit=bottom(first)-y;
    const setWidth=()=>Object.assign(band.style,{left:px(left),width:px(right-left)});
    setWidth();
    if(i+1<spaces.length){
      // Measure the shortest legal fragment with its actual font, drop cap,
      // line spacing or table row height. A fixed grid would lose those settings.
      const block=queue[0],point=cuts(block)[0];
      const probe=point?part(block,point,true):block.cloneNode(true);
      band.append(probe);layoutTabs(probe);
      for(let j=i;band.getBoundingClientRect().height>bottom(spaces[j])-y+.01;){
        const next=spaces[j+1];
        if(!next || next.top>bottom(spaces[j])+.01){limit=0;break;}
        j++;
        left=Math.max(left,next.left);right=Math.min(right,next.left+next.width);
        if(right-left<36){limit=0;break;}
        setWidth();layoutTabs(probe);
        // Once the space widens, keep only the crossing line at the old width.
        const sameWidth=left===next.left && right===next.left+next.width;
        limit=sameWidth?bottom(next)-y:band.getBoundingClientRect().height;
      }
      probe.remove();
    }
    if(limit>0)fill(band,limit,queue,fullPage(first) && y===first.top);
    if(band.childElementCount){
      if(i===spaces.length-1)break;
      y+=band.getBoundingClientRect().height;
    }else{
      band.remove();i++;
    }
  }
}
// Reserve all occupied pixels across the full height of a line, then fill the
// remaining runs in reading order. A new paragraph starts on a new line.
function wrapAcrossPage(sheet,queue,page,obstacles){
  const left=page.left,right=page.width-page.right,bottom=page.height-page.bottom;
  const boxes=obstacles.map(b=>({...b,left:Math.max(left,b.left),right:Math.min(right,b.right)}))
    .filter(b=>b.right>b.left && b.bottom>page.top && b.top<bottom).sort((a,b)=>a.left-b.left);
  function lanes(y,h){
    const spans=[];let cursor=left;
    for(const b of boxes){
      if(y>=b.bottom || y+h<=b.top)continue;
      if(b.left-cursor>=36)spans.push([cursor,b.left]);
      cursor=Math.max(cursor,b.right);
    }
    if(right-cursor>=36)spans.push([cursor,right]);
    return spans;
  }
  function bandAt(y,a,b){
    const band=document.createElement('div');band.className='journal-band';
    Object.assign(band.style,{top:px(y),left:px(a),width:px(b-a)});sheet.append(band);
    return band;
  }
  function shortest(block,band){
    const cut=cuts(block)[0],probe=cut?part(block,cut,true):block.cloneNode(true);
    probe.style.marginBottom='0';band.append(probe);layoutTabs(probe);
    const h=band.getBoundingClientRect().height;probe.remove();return Math.max(h,1);
  }
  function lineHeight(block,band){
    const probe=block.cloneNode(true);
    Object.assign(probe.style,{display:'-webkit-box',webkitBoxOrient:'vertical',
      webkitLineClamp:'1',overflow:'hidden',marginBottom:'0'});
    if(probe.hasAttribute('data-journal-drop-cap') || probe.querySelector('[data-journal-drop-cap-text="start"]')){
      probe.style.minHeight='2lh';
    }
    band.append(probe);layoutTabs(probe);
    const height=band.getBoundingClientRect().height;
    probe.remove();return Math.max(height,1);
  }
  function fitWhole(block,y,free,limit=bottom){
    for(const [left,right] of [...free].sort((a,b)=>(b[1]-b[0])-(a[1]-a[0]))){
      const band=bandAt(y,left,right);
      band.append(block);layoutTabs(block);
      const height=band.getBoundingClientRect().height,width=block.getBoundingClientRect().width;
      if(y+height<=limit+.25 && lanes(y,height).some(([a,b])=>a<=left && b>=left+width-.25))return height;
      band.remove();
    }
    return 0;
  }
  rows: for(let y=page.top;queue.length && y<bottom-.25;){
    const nextEdge=boxes.reduce((end,b)=>Math.min(end,b.top>y?b.top:end,b.bottom>y?b.bottom:end),bottom);
    const free=lanes(y,.01);
    const tableHeight=queue[0].matches('table')?fitWhole(queue[0],y,free):0;
    if(tableHeight){y+=tableHeight;queue.shift();continue;}
    const keepParagraphs=boxes.some(box=>box.keepParagraphs && y<box.bottom && (y>=box.top || nextEdge===box.top));
    if(free.length===1 && free[0][0]===left && free[0][1]===right){
      const band=bandAt(y,left,right);
      fill(band,nextEdge-y,queue,y===page.top && nextEdge===bottom,nextEdge<bottom,keepParagraphs);
      if(band.childElementCount){y+=Math.max(1,band.getBoundingClientRect().height);continue;}
      band.remove();
    }
    const block=queue[0];
    if(keepParagraphs && block.matches(prose)){
      const height=fitWhole(block,y,free,nextEdge);
      if(height)queue.shift();
      y=height?y+height:Math.max(y+1,nextEdge);
      continue;
    }
    const probe=bandAt(y,left,right),text=block.matches(prose);
    let height=shortest(block,probe);probe.remove();
    for(;;){
      if(y+height>bottom+.25)break rows;
      const spans=lanes(y,height),bands=[];
      if(!text)spans.sort((a,b)=>(b[1]-b[0])-(a[1]-a[0])).splice(1);
      if(getComputedStyle(sheet).direction==='rtl')spans.reverse();
      let remaining=block,advance=0,retry=false;
      for(const [a,b] of spans){
        const band=bandAt(y,a,b),local=[remaining];
        bands.push(band);
        const limit=text?lineHeight(remaining,band):height;
        if(limit>height+.25){
          // Reserve the whole line around obstacles if a later word makes it taller.
          height=limit;retry=true;break;
        }
        fill(band,limit,local,false);
        if(!band.childElementCount){band.remove();continue;}
        advance=Math.max(advance,band.getBoundingClientRect().height);
        remaining=local[0];
        if(!remaining || band.lastElementChild?.lastChild?.nodeName==='BR')break;
      }
      if(retry){for(const band of bands)band.remove();continue;}
      if(remaining)queue[0]=remaining;else queue.shift();
      // There may be no room for even one word or table row in this strip.
      y=advance?y+advance:Math.max(y+1,nextEdge);
      break;
    }
  }
}

function tableColumns(table) {
  const cells=Array.from(table.rows[0]?.cells || []);
  const widths=cells.flatMap(cell=>{
    const saved=cell.getAttribute('colwidth')?.split(',').map(Number);
    return saved?.length===cell.colSpan && saved.every(width=>Number.isInteger(width) && width>0 && width<=10000)
      ? saved : Array(cell.colSpan).fill(0);
  });
  if(!widths.length || !widths.every(Boolean))return;
  const total=widths.reduce((sum,width)=>sum+width,0);
  const group=document.createElement('colgroup');
  for(const width of widths){
    const col=document.createElement('col');
    col.style.width=100*width/total+'%';group.append(col);
  }
  table.querySelector(':scope > colgroup')?.remove();
  table.prepend(group);
  table.style.minWidth='';
  table.style.width='min('+total+'px,100%)';
}

// Measure in the same coordinate system and with the same cell styles as the
// numbered sheets. A table that grows taller than the page resumes normal flow.
function placedTables(host,source,setup) {
  const first=pageSize(setup);
  const measure=document.createElement('section');
  measure.className='journal-sheet';measure.style.width=px(first.width-first.left-first.right);
  host.append(measure);
  const placed=[];
  for(const table of source.querySelectorAll(':scope > table[data-journal-anchor]')){
    const anchor=validAnchor(table.dataset.journalAnchor);
    if(!anchor)continue;
    const page=pageSize(setup,anchor.page);
    const probe=table.cloneNode(true);
    measure.append(probe);layoutTabs(probe);
    const {width,height}=probe.getBoundingClientRect();
    probe.remove();
    if(!(height>0 && height<=page.height-page.top-page.bottom))continue;
    const left=clamp(anchor.x,page.left,page.width-page.right-width);
    const top=clamp(anchor.y,page.top,page.height-page.bottom-height);
    table.remove();
    table.classList.add('journal-placed-table');
    Object.assign(table.style,{width:px(width),left:px(left),top:px(top)});
    placed.push({table,page:anchor.page,left,top,right:left+width,bottom:top+height});
  }
  measure.remove();
  return placed;
}

function pageTextLayout(host,setup){
  const {width,height,top,bottom,left,right}=pageSize(setup);
  const probe=document.createElement('section');
  probe.className='journal-sheet';
  probe.style.width=px(width-left-right);
  const measure=region=>{
    const html=cleanPageText(setup[region+'Html']);
    if(!html)return null;
    const content=document.createElement('div');
    content.className='journal-page-text';
    content.innerHTML=html;
    probe.append(content);
    const measured=content.getBoundingClientRect().height;
    const limit=Math.max(16,Math.min(144,(height-top-bottom)/3));
    const scale=Math.min(1,limit/Math.max(1,measured));
    if(scale<1)content.style.zoom=String(scale);
    content.remove();
    return {content,height:Math.ceil(measured*scale)};
  };
  host.append(probe);
  const header=measure('header'),footer=measure('footer');
  probe.remove();
  return {header,footer};
}

// Both preview and print call this with a connected, unscaled measurement host.
export function paginate(host,source,setup,ratios,contourFor=()=>null){
  const hasFootnotes=Boolean(source.querySelector('sup[data-journal-note="footnote"]'));
  prepareReferences(source);
  const pins=new Map();
  for(const img of source.querySelectorAll('img[data-journal-anchor]')){
    const anchor=validAnchor(img.dataset.journalAnchor);
    if(!anchor)continue;
    const group=pins.get(anchor.page) || [];group.push({img,...anchor});pins.set(anchor.page,group);
    const parent=img.parentElement;img.remove();
    if(parent?.matches('p') && !parent.textContent.trim() && !parent.children.length)parent.remove();
  }
  // Blank paragraphs need a line box for their caret. Measure it before
  // allocating text around pictures so the preview and print agree.
  for(const block of source.querySelectorAll('p:empty,h1:empty,h2:empty,h3:empty,h4:empty,h5:empty,h6:empty,pre:empty')){
    const placeholder=document.createElement('br');
    placeholder.dataset.pagePlaceholder='';
    block.append(placeholder);
  }
  for(const table of source.querySelectorAll('table'))tableColumns(table);
  host.replaceChildren();
  const decorations=pageTextLayout(host,setup);
  const rows=fieldRows(setup);
  const tables=placedTables(host,source,setup);
  const queue=[...source.children];
  const lastObjectPage=Math.max(0,...pins.keys(),...tables.map(table=>table.page));
  let minimumPages=Math.max(1,lastObjectPage);
  let carried=[],chapterTitle='';
  for(let n=1;queue.length || carried.length || n<=minimumPages;n++){
    const page=pageSize(setup,n);
    if(decorations.header)page.top=Math.max(page.top,decorations.header.height+rows.header+16);
    if(decorations.footer)page.bottom=Math.max(page.bottom,decorations.footer.height+rows.footer+16);
    const sheet=document.createElement('section');sheet.className='journal-sheet';sheet.dataset.page=n;sheet.setAttribute('aria-label','Page '+n);
    Object.assign(sheet.style,{width:px(page.width),height:px(page.height)});
    host.append(sheet);
    const boxes=[];let wrapBothSides=false;
    for(const {img,x,y} of pins.get(n) || []){
      const savedWidth=Number(img.getAttribute('width')) || 320;
      const savedHeight=Number(img.getAttribute('height'));
      const ratio=savedHeight>0?savedHeight/savedWidth:ratios.get(img.getAttribute('src')) || 1;
      const w=Math.min(Number(img.getAttribute('width')) || 320,page.imageRight-page.imageLeft,page.height/ratio);
      const h=w*ratio,left=clamp(x,page.imageLeft,page.imageRight-w),top=clamp(y,0,page.height-h);
      const rotation=Number(img.dataset.journalRotation)||0;
      Object.assign(img.style,{width:px(w),height:px(h),left:px(left),top:px(top),
        transform:rotation?'rotate('+rotation+'deg)':'',transformOrigin:'center'});
      sheet.append(img);
      const flow=img.dataset.journalFlow;
      if(['square','tight','through'].includes(flow))wrapBothSides=true;
      const contour=flow==='tight' || flow==='through'?contourFor(img.getAttribute('src')):null;
      boxes.push(...wrapObstacles(flow,{left,top,right:left+w,bottom:top+h},page,contour)
        .map(box=>padObstacle(box,img.dataset.journalGap)));
    }
    for(const placed of tables){
      if(placed.page!==n)continue;
      sheet.append(placed.table);layoutTabs(placed.table);
      const {left,top,right,bottom,table}=placed;
      const box={left,top,right,bottom,keepParagraphs:table.dataset.journalKeepParagraphs==='true'};
      boxes.push(...wrapObstacles(table.dataset.journalFlow,box,page)
        .map(obstacle=>padObstacle(obstacle,table.dataset.journalGap)));
      if(table.dataset.journalFlow!=='front')wrapBothSides=true;
    }
    const positioned=[...sheet.children];
    if(positioned.some(element=>pageLayer(element.dataset.journalLayer))){
      sheet.dataset.journalOrdered='';
      positioned.sort((a,b)=>pageLayer(a.dataset.journalLayer)-pageLayer(b.dataset.journalLayer));
      sheet.append(...positioned);
    }
    const flow=area=>{
      if(wrapBothSides)wrapAcrossPage(sheet,queue,area,boxes);
      else flowAroundPictures(sheet,availableBands(area,boxes),queue,area);
    };
    const boundary=queue.findIndex((block,index)=>block.hasAttribute(pageBreakAttribute) ||
      (index>0 && block.hasAttribute(sectionAttribute) && !block.classList.contains('continued')) ||
      (block.hasAttribute('data-journal-notes-index') && (index>0 || n<=lastObjectPage || carried.length)));
    const later=boundary<0?[]:queue.splice(boundary);
    if(hasFootnotes)carried=flowWithFootnotes(sheet,queue,page,flow,carried);
    else flow(page);
    if(!queue.length && later[0]?.hasAttribute(pageBreakAttribute)){
      later.shift();
      minimumPages=Math.max(minimumPages,n+1);
    }
    queue.push(...later);
    chapterTitle=renderPageHeaderAndFooter(sheet,page,setup,n,chapterTitle,decorations,rows);
  }
  numberContentsPages(host);
}

function appendPageField(parent,text,className,style,formatted=null){
  const label=document.createElement('span');
  label.className=className;label.textContent=text;
  const format=formatted?{align:formatted.style.textAlign}:stylePageField(label,style);
  if(formatted){
    label.replaceChildren(...formatted.childNodes);
    label.style.textAlign=format.align;
  }
  if(formatted || Object.keys(format).length)label.classList.add('journal-style-field');
  if(format.align)label.dataset.align=format.align;
  parent.append(label);
}

function renderPageHeaderAndFooter(sheet,page,setup,number,previousTitle,decorations,rows){
  const headings=[...sheet.querySelectorAll('.journal-band :is(h1,['+sectionAttribute+'],['+outlineAttribute+'="chapter"]):not(.continued)')]
    .filter(heading=>!heading.closest('table') && heading.textContent.trim() &&
      heading.getAttribute(outlineAttribute)!=='subchapter');
  const firstBlock=[...sheet.querySelectorAll('.journal-band > *')].find(block=>block.textContent.trim() || block.querySelector('img'));
  const chapterStart=headings.some(heading=>heading.hasAttribute(sectionAttribute) &&
    heading.getAttribute(outlineAttribute)!=='section') ||
    Boolean(firstBlock?.matches(':is(h1:not(['+outlineAttribute+']),['+outlineAttribute+'="chapter"]):not(.continued)'));
  const numberHidden=(number===1 && setup.hideFirstNumber) || (chapterStart && setup.hideChapterNumbers);
  const headerNumber=!numberHidden && ['header','both'].includes(setup.pageNumbers);
  const footerNumber=!numberHidden && ['footer','both'].includes(setup.pageNumbers);
  const headingTitle=heading=>heading?.textContent.replace(/\s+/gu,' ').trim() ?? previousTitle;
  const title=setup.chapterHeaders?headingTitle(headings[0]):'';
  sheet.dataset.chapterTitle=headingTitle(headings[0]);
  sheet.dataset.chapterStart=String(chapterStart);
  const horizontal={left:px(page.left),right:px(page.right)};
  if(title || headerNumber || decorations.header){
    const header=document.createElement('header');
    header.className='journal-running-header';
    Object.assign(header.style,horizontal,{top:px(page.top/2)});
    let fields=header;
    if(decorations.header){
      header.classList.add('journal-custom-region');
      header.style.top=px(Math.max(8,(page.top-decorations.header.height-(title || headerNumber?rows.header:0))/2));
      header.append(decorations.header.content.cloneNode(true));
      fields=document.createElement('div');fields.className='journal-page-fields';header.append(fields);
    }
    if(title){
      appendPageField(fields,title,'journal-running-title',setup.chapterTitleStyle,
        chapterTitleParagraph(title,setup.chapterTitleFormats));
    }
    if(headerNumber){
      appendPageField(fields,String(number),'journal-page-number',setup.headerNumberStyle);
    }
    sheet.append(header);
  }
  if(footerNumber || decorations.footer){
    const footer=document.createElement('footer');
    footer.className='journal-page-footer';
    Object.assign(footer.style,horizontal,{bottom:px(page.bottom/2)});
    if(decorations.footer){
      footer.classList.add('journal-custom-region');
      footer.style.bottom=px(Math.max(8,(page.bottom-decorations.footer.height-(footerNumber?rows.footer:0))/2));
      footer.append(decorations.footer.content.cloneNode(true));
      if(footerNumber){
        appendPageField(footer,String(number),'journal-page-number',setup.footerNumberStyle);
      }
    }else{
      appendPageField(footer,String(number),'journal-page-number',setup.footerNumberStyle);
    }
    sheet.append(footer);
  }
  return headingTitle(headings.at(-1));
}

function flowWithFootnotes(sheet,queue,page,flow,carried){
  const original=queue.slice();
  const maxHeight=Math.max(1,Math.floor((page.height-page.top-page.bottom)*.42));
  let reserved=0;
  for(;;){
    flow({...page,bottom:page.bottom+reserved});
    const entries=[...carried.map(entry=>entry.cloneNode(true)),...pageFootnoteEntries(sheet)];
    if(!entries.length)return [];
    const footer=document.createElement('aside');
    footer.className='journal-footnotes';footer.setAttribute('aria-label','Footnotes');
    Object.assign(footer.style,{left:px(page.left),right:px(page.right),bottom:px(page.bottom)});
    sheet.append(footer);
    fill(footer,maxHeight,entries,true);
    const needed=Math.min(maxHeight,Math.ceil(footer.getBoundingClientRect().height));
    if(needed<=reserved)return entries;
    // Keep space already reserved on this page if a reference moves to the
    // following page. Returning it could pull that same reference back.
    reserved=needed;
    footer.remove();
    for(const band of sheet.querySelectorAll(':scope > .journal-band'))band.remove();
    queue.splice(0,queue.length,...original);
  }
}
