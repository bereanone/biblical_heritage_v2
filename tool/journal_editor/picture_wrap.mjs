export const wrappingStyles=[
  ['square','Square','M2 3h20M2 7h3m14 0h3M2 12h3m14 0h3M2 17h3m14 0h3M2 21h20M8 7h8v10H8z'],
  ['tight','Tight','M2 3h20M2 7h7m6 0h7M2 11h5m10 0h5M2 15h3m14 0h3M2 21h20M7 17l5-10 5 10z'],
  ['through','Through','M2 3h20M2 21h20M2 8h4m12 0h4M2 12h4m4 0h4m4 0h4M2 16h4m12 0h4M8 6h8v12H8z'],
  ['top-bottom','Top and bottom','M2 3h20M2 6h20M8 9h8v6H8zM2 18h20M2 21h20'],
  ['behind','Behind text','M7 5h9v14H7zM2 3h20M2 8h20M2 12h20M2 16h20M2 21h20'],
  ['front','In front of text','M2 3h20M2 8h3m14 0h3M2 12h3m14 0h3M2 16h3m14 0h3M2 21h20M6 6h12v12H6zM7 17l4-5 2 2 2-3 2 3'],
  ['inline','In line with text','M2 4h20M2 9h20M2 16h6m9 0h5M10 11h5v5h-5zM2 21h20'],
];
export const floatingStyle=value=>wrappingStyles.some(([key])=>key===value && key!=='inline')?value:null;

export const tableWrappingStyles=[
  ['square','Around table',wrappingStyles[0][2]],
  ['text-left','Text on left','M2 3h20M2 7h9M2 12h9M2 17h9M2 21h20M14 7h8v10h-8z'],
  ['text-right','Text on right','M2 3h20M13 7h9M13 12h9M13 17h9M2 21h20M2 7h8v10H2z'],
  wrappingStyles[3],
  wrappingStyles[5],
  ['inline','In text flow',wrappingStyles[6][2]],
];
export const tableFlow=value=>tableWrappingStyles.some(([key])=>key===value && key!=='inline')?value:null;
export const tableBackground=value=>['solid','transparent'].includes(value)?value:null;
export const tableBackgroundAttribute='data-journal-table-background';
export const textBoxAttribute='data-journal-text-box';
export const textBoxStyleAttribute='data-journal-text-box-style';
export const textBoxStyle=value=>typeof value==='string' &&
  /^(?:none|#[0-9a-f]{6}) #[0-9a-f]{6} (?:[0-9]|1[0-6])$/.test(value)?value:null;
export function textBoxAppearance(value){
  const [fill,stroke,width]=(textBoxStyle(value) ?? 'none #28251f 0').split(' ');
  return {fill,stroke,width:Number(width),backgroundColor:fill==='none'?'transparent':fill,
    border:width==='0'?'':width+'px solid '+stroke};
}
export const shapeAttribute='data-journal-shape';
export const shapeStyle=value=>/^(?:square|circle|rectangle|oval|triangle) (?:none|#[0-9a-f]{6})(?: #[0-9a-f]{6} (?:[0-9]|1[0-6]) (?:[0-9]|[1-9]\d|[12]\d{2}|3[0-5]\d)(?: (?:100|[1-9]?\d) (?:100|[1-9]?\d))?)?$/.test(String(value))?value:null;
export const pageGroupAttribute='data-journal-group';
export const pageGroup=value=>typeof value==='string' && /^g[1-9]\d{0,8}(?: g[1-9]\d{0,8})*$/.test(value)?value:null;
export const pageLayerAttribute='data-journal-layer';
export const pageLayer=value=>/^-?[1-9]\d{0,5}$/.test(String(value))?Number(value):0;
export const defaultCellPadding=[5.25,5.25,5.25,5.25];
export const tableCellPaddingAttribute='data-journal-cell-padding';
export function tableCellPadding(value){
  if(typeof value!=='string' || !/^(?:\d{1,2}(?:\.\d{1,2})? ){3}\d{1,2}(?:\.\d{1,2})?$/.test(value))return null;
  const sides=value.split(' ').map(Number);
  return sides.every(points=>points<=72)?sides:null;
}
export const cellPaddingLengths=sides=>sides.map(points=>points+'pt').join(' ');
const paddedCells=':is(table['+tableCellPaddingAttribute+'] > :is(tbody,thead,tfoot) > tr > :is(td,th),'+
  ':is(td,th)['+tableCellPaddingAttribute+'])';
export const tableAppearanceCss=`
table[${tableBackgroundAttribute}="solid"]{background-color:var(--paper,#fff)}
table[${tableBackgroundAttribute}="transparent"]{background-color:transparent}
table[${textBoxAttribute}] > tbody > tr > td{border:0}
:is(td,th) > :is(p,h1,h2,h3,h4,h5,h6,pre){overflow-wrap:anywhere;white-space:pre-wrap;overflow-x:clip}
${paddedCells}{padding:var(--journal-cell-padding)}
${paddedCells}>:first-child{margin-top:0}
${paddedCells}>:last-child:not([style*="margin-bottom"]){margin-bottom:0}
`;

export const textGap=value=>['tight','roomy'].includes(value)?value:null;

export function padObstacle(box,gap){
  const [x,y]=gap==='tight'?[3,3]:gap==='roomy'?[20,15]:[10,7];
  return {...box,left:box.left-x,right:box.right+x,top:box.top-y,bottom:box.bottom+y};
}

// Normalized opaque runs, sampled once per decoded PNG, shared by preview and print.
export function contourRows(image){
  if(!image?.naturalWidth || !image.src.startsWith('data:image/png'))return null;
  const scale=Math.min(1,96/Math.max(image.naturalWidth,image.naturalHeight));
  const canvas=document.createElement('canvas');
  canvas.width=Math.max(1,Math.ceil(image.naturalWidth*scale));
  canvas.height=Math.max(1,Math.ceil(image.naturalHeight*scale));
  const ctx=canvas.getContext('2d',{willReadFrequently:true});
  if(!ctx)return null;
  ctx.drawImage(image,0,0,canvas.width,canvas.height);
  const {width,height,data}=ctx.getImageData(0,0,canvas.width,canvas.height);
  const rows=[];
  for(let y=0;y<height;y++){
    const runs=[];let start=null;
    for(let x=0;x<=width;x++){
      const opaque=x<width && data[(y*width+x)*4+3]>=16;
      if(opaque && start===null)start=x;
      if(!opaque && start!==null){runs.push([start/width,x/width]);start=null;}
    }
    rows.push(runs);
  }
  return rows;
}

export function wrapObstacles(style,box,page,rows){
  if(style==='front' || style==='behind')return [];
  if(style==='top-bottom')return [{...box,left:page.left,right:page.width-page.right}];
  if(style==='text-left')return [{...box,right:page.width-page.right}];
  if(style==='text-right')return [{...box,left:page.left}];
  if(!rows || (style!=='tight' && style!=='through'))return [box];
  const result=[],height=box.bottom-box.top,width=box.right-box.left;
  let previous=new Map();
  for(const [i,row] of rows.entries()){
    // Tight follows the outer silhouette. Through also frees interior openings.
    const runs=style==='tight' && row.length?[[row[0][0],row.at(-1)[1]]]:row;
    const current=new Map();
    for(const [a,b] of runs){
      const key=a+','+b;
      const rect=previous.get(key) ?? {left:box.left+a*width,right:box.left+b*width,top:box.top+i/rows.length*height};
      rect.bottom=box.top+(i+1)/rows.length*height;
      if(!previous.has(key))result.push(rect);
      current.set(key,rect);
    }
    previous=current;
  }
  return result;
}
