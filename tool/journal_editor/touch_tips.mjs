// Touch screens have no hover, so a press-and-hold on a toolbar button shows
// its name. Lifting after the hold does not run the button, so holding is
// always safe for finding out what a button does.

export const holdDelay=480;

export function enableTouchTips({surfaces,toolAt,show,hide,delay=holdDelay}){
  let press=null,swallowClick=false;
  const cancel=()=>{if(press){clearTimeout(press.timer);press=null;}};
  for(const surface of surfaces){
    surface.addEventListener('pointerdown',event=>{
      if(event.pointerType!=='touch')return;
      cancel();
      const tool=toolAt(event.target);
      if(!tool)return;
      const current=press={x:event.clientX,y:event.clientY,tool,held:false,
        timer:setTimeout(()=>{current.held=true;show(tool);},delay)};
    },true);
    surface.addEventListener('pointermove',event=>{
      if(press && Math.hypot(event.clientX-press.x,event.clientY-press.y)>10)cancel();
    },true);
    surface.addEventListener('pointerup',()=>{
      if(press?.held){swallowClick=true;setTimeout(()=>{swallowClick=false;hide();},1600);}
      cancel();
    },true);
    surface.addEventListener('pointercancel',cancel,true);
    surface.addEventListener('click',event=>{
      if(!swallowClick)return;
      swallowClick=false;event.preventDefault();event.stopPropagation();
    },true);
    surface.addEventListener('contextmenu',event=>{if(toolAt(event.target))event.preventDefault();},true);
  }
}
