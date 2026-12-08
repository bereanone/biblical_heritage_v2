import {closeHistory} from '@tiptap/pm/history';
import {TextSelection} from '@tiptap/pm/state';

const layoutKeys=['textAlign','indent','firstIndent','rightIndent','tabStops',
  'lineSpacing','spaceBefore','spaceAfter','level','outlineRole'];
const formatMarks=new Set(['bold','regularWeight','italic','underline','strike',
  'textStyle','highlight','subscript','superscript']);
const paragraph=node=>node && ['paragraph','heading'].includes(node.type.name);
const capFonts=new Set(['Explora','Almendra Display']);
const level=value=>Number.isInteger(value) && value>=1 && value<=6?value:0;

function dropCapDefinition(node){
  let definition=null,capText='';
  node.descendants(child=>{
    if(!child.isText)return;
    const cap=child.marks.find(mark=>mark.type.name==='dropCapText' && mark.attrs.layout==='start');
    if(!cap)return;
    capText+=child.text;
    if(!definition){
      const size=child.marks.find(mark=>mark.type.name==='textStyle')?.attrs.fontSize;
      definition={font:capFonts.has(cap.attrs.font)?cap.attrs.font:null,
        fontSize:typeof size==='string' && /^\d+(?:\.\d+)?pt$/.test(size)?size:null};
    }
  });
  if(definition)return {...definition,scope:Array.from(capText).length>1?'word':'character'};
  return node.attrs.dropCap?{font:capFonts.has(node.attrs.dropCapFont)?node.attrs.dropCapFont:null,
    fontSize:null,scope:'character'}:null;
}

function paragraphBodyMarks(node,current){
  let hasCap=false;
  node.descendants(child=>{
    if(child.isText && child.marks.some(mark=>mark.type.name==='dropCapText'))hasCap=true;
  });
  if(!hasCap)return current;
  let body=null;
  node.descendants(child=>{
    if(body || !child.isText || !child.text.trim() ||
        child.marks.some(mark=>mark.type.name==='dropCapText'))return;
    body=child.marks;
  });
  return body||current.filter(mark=>mark.type.name!=='dropCapText');
}

function firstTextRange(node,pos,scope){
  let from=null,to=null,stopped=false;
  node.descendants((child,offset)=>{
    if(stopped)return;
    if(!child.isText){if(from!==null)stopped=true;return;}
    const index=from===null?child.text.search(/\S/u):0;
    if(index<0)return;
    if(from===null)from=pos+1+offset+index;
    if(scope!=='word'){
      const text=child.text.slice(index);
      const character=typeof Intl.Segmenter==='function'
        ? new Intl.Segmenter(undefined,{granularity:'grapheme'}).segment(text)[Symbol.iterator]().next().value?.segment
        : Array.from(text)[0];
      to=from+(character?.length||0);stopped=true;return;
    }
    const space=child.text.slice(index).search(/\s/u);
    to=pos+1+offset+(space<0?child.text.length:index+space);
    if(space>=0)stopped=true;
  });
  return from!==null && to>from?{from,to}:null;
}

export function styleName(value){
  if(typeof value!=='string')return '';
  const name=value.trim().replace(/\s+/g,' ');
  return name.length<=40 && !/[\x00-\x1f\x7f]/.test(name)?name:'';
}

export function readSavedStyles(value){
  if(!Array.isArray(value))return [];
  const names=new Set(),styles=[];
  for(const item of value){
    const name=styleName(item?.name),key=name.toLocaleLowerCase();
    if(!name || names.has(key) || !['paragraph','heading'].includes(item?.kind) ||
        !item.attrs || typeof item.attrs!=='object' || Array.isArray(item.attrs) ||
        !Array.isArray(item.marks))continue;
    const attrs=Object.fromEntries(layoutKeys.filter(k=>Object.hasOwn(item.attrs,k))
      .map(k=>[k,item.attrs[k]]));
    const marks=item.marks.filter(mark=>formatMarks.has(mark?.type) &&
      (!mark.attrs || typeof mark.attrs==='object' && !Array.isArray(mark.attrs)))
      .slice(0,12).map(mark=>({type:mark.type,attrs:mark.attrs||{}}));
    const tocLevel=level(item.tocLevel) || (item.tocLevel===undefined && item.kind==='heading'?level(attrs.level):0);
    const cap=item.dropCap;
    const dropCap=cap && typeof cap==='object' && !Array.isArray(cap)
      ? {font:capFonts.has(cap.font)?cap.font:null,
        fontSize:typeof cap.fontSize==='string' && /^\d+(?:\.\d+)?pt$/.test(cap.fontSize)?cap.fontSize:null,
        scope:cap.scope==='word'?'word':'character'}
      : null;
    styles.push({name,kind:item.kind,attrs,marks,tocLevel,dropCap});
    names.add(key);
    if(styles.length===24)break;
  }
  return styles;
}

export function captureSavedStyle(editor,name){
  name=styleName(name);
  const {$from}=editor.state.selection,node=$from.parent;
  if(!name || !paragraph(node))return null;
  const marks=paragraphBodyMarks(node,$from.marks());
  return {name,kind:node.type.name,
    attrs:Object.fromEntries(layoutKeys.filter(key=>Object.hasOwn(node.attrs,key))
      .map(key=>[key,node.attrs[key]])),
    marks:marks.filter(mark=>formatMarks.has(mark.type.name)).map(mark=>mark.toJSON()),
    tocLevel:node.type.name==='heading'?level(node.attrs.level):0,
    dropCap:dropCapDefinition(node)};
}

export function currentSavedStyle(editor){
  const node=editor.state.selection.$from.parent;
  return paragraph(node)?styleName(node.attrs.savedStyle):'';
}

export function applySavedStyle(editor,style,{allLinked=false,linkedName=style?.name,includeSelection=true}={}){
  const name=styleName(style?.name),tocLevel=level(style?.tocLevel);
  const type=editor.schema.nodes[tocLevel?'heading':style?.kind];
  if(!name || !paragraph({type}) || !type)return 0;
  const {doc,selection}=editor.state,positions=new Set();
  if(allLinked)doc.descendants((node,pos)=>{
    if(paragraph(node) && node.attrs.savedStyle===linkedName)positions.add(pos);
  });
  if(includeSelection && selection instanceof TextSelection){
    if(selection.empty){
      if(paragraph(selection.$from.parent))positions.add(selection.$from.before());
    }else doc.nodesBetween(selection.from,selection.to,(node,pos)=>{
      if(paragraph(node))positions.add(pos);
    });
  }
  const targets=[...positions].sort((a,b)=>a-b).filter(pos=>{
    const $at=doc.resolve(pos);
    return paragraph(doc.nodeAt(pos)) &&
      $at.parent.canReplaceWith($at.index(),$at.index()+1,type);
  });
  if(!targets.length)return 0;
  const tr=closeHistory(editor.state.tr),attrs={...style.attrs,savedStyle:name,
    ...(tocLevel?{level:tocLevel}:{}),dropCap:false,dropCapFont:null};
  const marks=style.marks.map(mark=>editor.schema.marks[mark.type]?.create(mark.attrs))
    .filter(Boolean);
  for(const pos of targets){
    const node=tr.doc.nodeAt(pos);
    if(!paragraph(node))continue;
    tr.setNodeMarkup(pos,type,attrs);
    const from=pos+1,to=from+node.content.size;
    for(const mark of Object.values(editor.schema.marks)){
      if(formatMarks.has(mark.name))tr.removeMark(from,to,mark);
    }
    tr.removeMark(from,to,editor.schema.marks.dropCapText);
    for(const mark of marks)tr.addMark(from,to,mark);
    const range=style.dropCap?firstTextRange(node,pos,style.dropCap.scope):null;
    if(range){
      const font=capFonts.has(style.dropCap.font)?style.dropCap.font:null;
      tr.addMark(range.from,range.to,editor.schema.marks.dropCapText.create({layout:'start',font}));
      if(style.dropCap.fontSize){
        const base=style.marks.find(mark=>mark.type==='textStyle')?.attrs||{};
        tr.addMark(range.from,range.to,editor.schema.marks.textStyle.create({...base,fontSize:style.dropCap.fontSize}));
      }
    }
  }
  if(!tr.docChanged)return 0;
  editor.view.dispatch(tr);
  editor.view.dispatch(closeHistory(editor.state.tr));
  return targets.length;
}
