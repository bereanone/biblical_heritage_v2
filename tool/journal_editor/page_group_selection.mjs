import {groupMembers,groupObjectLabel,hasSubgroups,outerGroup,pageObjects} from './page_groups.mjs';
import {validAnchor} from './picture_pages.mjs';

const objectSelector='.journal-sheet > :is(img[data-object-pos],table[data-block-pos])[data-journal-anchor]';
const holdTime=475;
const hasMoved=(press,event)=>Math.hypot(event.clientX-press.x,event.clientY-press.y)>=5;

export function enablePageGroupSelection(editor,pages,{controls,ready,isPainting,interrupt,group,ungroup,announce=()=>{}}){
  const label=controls.querySelector('#group-pick-apply span');
  const apply=controls.querySelector('#group-pick-apply');
  const ungroupButton=controls.querySelector('#group-pick-ungroup');
  const ungroupLabel=ungroupButton.querySelector('span');
  const cancel=controls.querySelector('#group-pick-cancel');
  const undo=controls.querySelector('#group-pick-undo');
  const status=controls.querySelector('#group-pick-status');
  const focusableTables=new Map();
  let mode=null,completed=null,hold=null,tap=null,timer=null;
  const position=element=>Number(element.dataset.objectPos ?? element.dataset.blockPos);

  function hit(target){
    const element=target.closest?.(objectSelector);
    return element && pages.contains(element)?element:null;
  }
  function highlight(){
    if(!mode)return;
    for(const [element,original] of focusableTables){
      if(original===null)element.removeAttribute('tabindex');
      else element.setAttribute('tabindex',original);
    }
    focusableTables.clear();
    for(const element of pages.querySelectorAll(objectSelector)){
      const local=element.closest('.journal-sheet').dataset.page===String(mode.page);
      element.toggleAttribute('data-group-picked',mode.positions.has(position(element)));
      if(local && element.tagName==='TABLE'){
        focusableTables.set(element,element.getAttribute('tabindex'));
        element.tabIndex=0;
      }
    }
  }
  const selectedObjects=()=>pageObjects(mode.doc,mode.page).filter(({pos})=>mode.positions.has(pos));
  const selectedUnits=objects=>new Set(objects.map(({node,pos})=>outerGroup(node) ?? pos)).size;
  function update(){
    const selected=selectedObjects(),count=selected.length,units=selectedUnits(selected);
    const names=selected.slice(0,3).map(({node})=>groupObjectLabel(node)).join(', ');
    announce(count?`Selected for group: ${names}${count>3?` +${count-3} more`:''}.`:'Select objects to group.');
    const canUngroup=count>1 && units===1;
    apply.hidden=canUngroup;
    ungroupButton.hidden=!canUngroup;
    apply.disabled=units<2;
    label.textContent=count?'Save Group ('+count+')':'Save Group';
    ungroupLabel.textContent=hasSubgroups(selected)?'Ungroup Outer Layer':'Ungroup '+count+' objects';
    undo.disabled=!mode.previous.length;
    highlight();
  }
  function clearHold(){
    clearTimeout(timer);timer=null;hold=null;
  }
  function close(){
    clearHold();
    mode=null;completed=null;tap=null;controls.hidden=true;
    document.body.removeAttribute('data-picking-group');
    for(const element of pages.querySelectorAll('[data-group-picked]'))element.removeAttribute('data-group-picked');
    for(const [element,original] of focusableTables){
      if(original===null)element.removeAttribute('tabindex');
      else element.setAttribute('tabindex',original);
    }
    focusableTables.clear();
  }
  function toggle(from){
    const node=mode.doc.nodeAt(from);
    if(validAnchor(node?.attrs.anchor)?.page!==mode.page)return;
    const existing=groupMembers(mode.doc,node);
    const positions=existing.length?existing.map(({pos})=>pos):[from];
    const add=!mode.positions.has(from);
    mode.previous.push({positions,add});
    setPicked(positions,add);
    update();
  }
  function setPicked(positions,add){
    for(const pos of positions){
      if(add)mode.positions.add(pos);else mode.positions.delete(pos);
    }
  }
  function begin(from){
    const {doc}=editor.state,node=doc.nodeAt(from);
    const anchor=validAnchor(node?.attrs.anchor);
    if(!ready() || !anchor)return;
    close();interrupt();
    mode={doc,page:anchor.page,positions:new Set(),previous:[]};
    document.body.setAttribute('data-picking-group','');
    pages.focus({preventScroll:true});
    document.getSelection()?.removeAllRanges();
    status.hidden=true;
    undo.textContent='Undo';
    undo.title='Undo the last object selection';
    cancel.textContent='Cancel';
    controls.hidden=false;
    toggle(from);
  }
  function pointerDown(event){
    if(event.button!==0 || event.isPrimary===false)return;
    const object=hit(event.target);
    if(mode){
      // When selected artwork overlaps another object, the next click can
      // pick the object underneath without moving either one.
      const under=document.elementsFromPoint(event.clientX,event.clientY).map(hit)
        .find(candidate=>candidate && !mode.positions.has(position(candidate)) &&
          candidate.closest('.journal-sheet')?.dataset.page===String(mode.page));
      const picked=under ?? object;
      if(picked)tap={id:event.pointerId,from:position(picked),x:event.clientX,y:event.clientY};
      event.preventDefault();event.stopImmediatePropagation();return;
    }
    if(!object || !ready() || isPainting() || event.altKey || event.ctrlKey || event.metaKey || event.shiftKey)return;
    clearHold();
    hold={id:event.pointerId,x:event.clientX,y:event.clientY,from:position(object),doc:editor.state.doc};
    timer=setTimeout(()=>{
      if(hold?.doc===editor.state.doc)begin(hold.from);
    },holdTime);
  }
  function pointerMove(event){
    if(hold?.id===event.pointerId && hasMoved(hold,event))clearHold();
    if(tap?.id===event.pointerId && hasMoved(tap,event))tap=null;
  }
  function pointerUp(event){
    if(hold?.id===event.pointerId)clearHold();
    if(!mode)return;
    const previous=tap;
    tap=null;
    if(previous?.id===event.pointerId && !hasMoved(previous,event))toggle(previous.from);
    if(previous || (event.target instanceof Node && pages.contains(event.target))){
      event.preventDefault();event.stopImmediatePropagation();
    }
  }
  function pointerCancel(event){
    if(hold?.id===event.pointerId)clearHold();
    if(tap?.id===event.pointerId)tap=null;
  }
  function blur(event){
    if(event.target!==window)return;
    clearHold();tap=null;
  }
  function suppress(event){
    if(mode || (hold && event.type==='contextmenu')){
      event.preventDefault();event.stopImmediatePropagation();
    }
  }
  function key(event){
    if(!mode && !completed)return;
    if(event.key==='Escape'){event.preventDefault();event.stopImmediatePropagation();close();return;}
    if(!mode)return;
    const object=hit(event.target);
    if(object && (event.key==='Enter' || event.key===' ')){
      event.preventDefault();event.stopImmediatePropagation();toggle(position(object));
    }
  }
  function commit(action,undoLabel,describe){
    const objects=selectedObjects();
    const {doc}=editor.state;
    close();
    action(objects);
    pages.focus({preventScroll:true});
    if(editor.state.doc===doc)return;
    completed=editor.state.doc;
    apply.hidden=true;
    ungroupButton.hidden=true;
    status.textContent=describe(objects);
    announce(`${describe(objects)}: ${objects.slice(0,3).map(({node})=>groupObjectLabel(node)).join(', ')}.`);
    status.hidden=false;
    undo.disabled=false;
    undo.textContent=undoLabel;
    undo.removeAttribute('title');
    cancel.textContent='Done';
    controls.hidden=false;
  }
  apply.onclick=()=>{
    if(mode && !apply.hidden && !apply.disabled)commit(group,'Undo Group',objects=>objects.length+' objects grouped');
  };
  ungroupButton.onclick=()=>{
    if(mode && !ungroupButton.hidden)commit(ungroup,'Undo Ungroup',objects=>
      hasSubgroups(objects)?'Outer group removed':objects.length+' objects ungrouped');
  };
  undo.onclick=()=>{
    if(mode){
      const previous=mode.previous.pop();
      if(previous){
        setPicked(previous.positions,!previous.add);
        update();
      }
    }else if(completed===editor.state.doc){
      close();
      editor.commands.undo();
    }
    pages.focus({preventScroll:true});
  };
  cancel.onclick=()=>{close();pages.focus({preventScroll:true});};
  const clearOnChange=({transaction})=>{if((mode || completed || hold) && transaction.docChanged)close();};
  const listeners=[
    [pages,'pointerdown',pointerDown],[window,'pointermove',pointerMove],
    [window,'pointerup',pointerUp],[window,'pointercancel',pointerCancel],
    [window,'blur',blur],[pages,'contextmenu',suppress],[pages,'click',suppress],
    [document,'keydown',key],[pages,'journal-layout',highlight],
  ];
  for(const [target,type,handle] of listeners)target.addEventListener(type,handle,true);
  editor.on('transaction',clearOnChange);
  editor.on('destroy',()=>{
    close();
    for(const [target,type,handle] of listeners)target.removeEventListener(type,handle,true);
    controls.remove();
  });
  return {begin,cancel:close};
}
