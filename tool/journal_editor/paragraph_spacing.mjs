// Paragraph spacing is stored in points; imported CSS pixels are 3/4 point.
// Relative lengths require surrounding layout and must not be guessed as points.
export function parseParagraphSpacing(value) {
  if(value===null || value===undefined || String(value).trim()==='')return null;
  const text=String(value).trim().toLowerCase().replace(',', '.');
  const match=/^(\d+(?:\.\d+)?|\.\d+)(pt|px|in|cm|mm|pc)?$/.exec(text);
  if(!match)return null;
  const factors={pt:1,px:.75,in:72,cm:72/2.54,mm:72/25.4,pc:12};
  const points=Number(match[1])*(factors[match[2]] ?? 1);
  return Number.isFinite(points)?Number(points.toFixed(2)):null;
}
export function paragraphSpacingAttribute(property) {
  return {
    default:null,
    parseHTML:element=>parseParagraphSpacing(element.style.getPropertyValue(property)),
    renderHTML:attrs=>{
      const value=parseParagraphSpacing(attrs[property==='margin-top'?'spaceBefore':'spaceAfter']);
      return value===null?{}:{style:property+':'+value+'pt'};
    },
  };
}
const options=[['','Default'],...['0','6','12','18','24'].map(value=>[value,value+' pt']),['custom','Custom…']];
export function installParagraphSpacing({editor,element,act,choices,apply,focus}) {
  const form=element('custom-paragraph-spacing'),input=element('paragraph-points'),error=element('paragraph-spacing-error');
  let attribute='spaceBefore';
  for(const [id,attr,label] of [['before','spaceBefore','Space before paragraph'],['after','spaceAfter','Space after paragraph']]){
    act(id,()=>{
      const attrs=editor.getAttributes(editor.isActive('heading')?'heading':'paragraph');
      const value=attrs[attr];
      choices(id,options,selected=>{
        if(selected!=='custom'){form.hidden=true;apply(attr,parseParagraphSpacing(selected));return;}
        attribute=attr;
        element('paragraph-spacing-label').textContent=label+' (pt)';
        input.value=value ?? 0;error.textContent='';form.hidden=false;input.focus();input.select();
      },{checked:value===null?'':String(value),menuLabel:label});
    });
  }
  form.onsubmit=event=>{
    event.preventDefault();
    const text=input.value.trim().replace(',', '.');
    const points=Number(text);
    if(!/^(?:\d+(?:\.\d+)?|\.\d+)$/.test(text) || !Number.isFinite(points) || points>72){
      error.textContent='Enter a spacing between 0 and 72 points.';return;
    }
    form.hidden=true;apply(attribute,parseParagraphSpacing(points));
  };
  act('cancel-paragraph-spacing',()=>{form.hidden=true;focus();});
  form.addEventListener('keydown',event=>{
    if(event.key==='Escape'){event.stopPropagation();element('cancel-paragraph-spacing').click();}
  });
}
