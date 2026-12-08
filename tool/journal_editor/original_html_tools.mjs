// Tools live outside the authored iframe, so its layout and saved HTML stay intact.
export function installOriginalHtmlTools({frame,getDocument,isEditing,command,report}){
  const host=frame.ownerDocument,byId=id=>host.getElementById(id);
  const doc=getDocument(),back=[],forward=[];
  const sidebar=byId('html-contents-panel'),list=byId('html-sections');
  const toggle=byId('html-contents'),filter=byId('html-section-filter');
  function updateHistory(){byId('html-back').disabled=!back.length;byId('html-forward').disabled=!forward.length;}
  function remember(){back.push(frame.contentWindow.scrollY);forward.length=0;updateHistory();}
  function goTo(node){
    if(!node)return;
    remember();node.scrollIntoView({block:'start',behavior:'instant'});
    if(isEditing()){
      const range=doc.createRange();range.selectNodeContents(node);range.collapse(true);
      const selection=frame.contentWindow.getSelection();selection.removeAllRanges();selection.addRange(range);
    }
    report();
  }
  function history(previous){
    const from=previous?back:forward,to=previous?forward:back;
    if(!from.length)return;
    to.push(frame.contentWindow.scrollY);frame.contentWindow.scrollTo(0,from.pop());updateHistory();report();
  }
  byId('html-back').onclick=()=>history(true);byId('html-forward').onclick=()=>history(false);updateHistory();
  toggle.onclick=()=>{sidebar.hidden=!sidebar.hidden;toggle.setAttribute('aria-expanded',String(!sidebar.hidden));};
  function sections(){
    const query=filter.value.trim().toLocaleLowerCase();list.replaceChildren();
    for(const heading of doc.querySelectorAll('h1,h2,h3,h4,h5,h6')){
      const label=heading.textContent.trim();if(!label || !label.toLocaleLowerCase().includes(query))continue;
      const button=host.createElement('button');button.type='button';button.textContent=label;
      button.style.paddingInlineStart=`${10+Math.max(0,Number(heading.tagName[1])-2)*12}px`;
      button.dataset.level=heading.tagName[1];button.onclick=()=>goTo(heading);list.append(button);
    }
    if(!list.children.length){const empty=host.createElement('p');empty.textContent=query?'No matching headings.':'Headings in the document will appear here.';list.append(empty);}
  }
  filter.oninput=sections;sections();
  let timer;doc.addEventListener('input',()=>{clearTimeout(timer);timer=setTimeout(sections,250);});
  const findPanel=byId('html-find-panel'),query=byId('html-find-query'),count=byId('html-find-count');
  let matches=[],matchIndex=-1;
  function showMatch(index){
    if(!matches.length){count.textContent=query.value?'No matches':'';return;}
    matchIndex=(index+matches.length)%matches.length;
    const match=matches[matchIndex],range=doc.createRange();range.setStart(match.node,match.start);range.setEnd(match.node,match.end);
    const selection=frame.contentWindow.getSelection();selection.removeAllRanges();selection.addRange(range);
    match.node.parentElement.scrollIntoView({block:'center',behavior:'instant'});count.textContent=`${matchIndex+1} / ${matches.length}`;
  }
  function find(){
    matches=[];matchIndex=-1;const pattern=query.value.toLocaleLowerCase();
    if(pattern){
      const walker=doc.createTreeWalker(doc.body,4);let node;
      while((node=walker.nextNode()) && matches.length<5000){
        if(node.parentElement.closest('style,script,noscript,[hidden]'))continue;
        const text=node.data.toLocaleLowerCase();let start=0,index;
        while((index=text.indexOf(pattern,start))>=0){matches.push({node,start:index,end:index+pattern.length});start=index+pattern.length;}
      }
    }
    showMatch(0);if(!pattern)count.textContent='';
  }
  byId('html-find').onclick=()=>{findPanel.hidden=!findPanel.hidden;if(!findPanel.hidden)query.focus();};
  byId('html-find-close').onclick=()=>{findPanel.hidden=true;};query.oninput=find;
  query.onkeydown=event=>{if(event.key==='Enter'){event.preventDefault();showMatch(matchIndex+(event.shiftKey?-1:1));}if(event.key==='Escape')findPanel.hidden=true;};
  byId('html-find-next').onclick=()=>showMatch(matchIndex+1);byId('html-find-previous').onclick=()=>showMatch(matchIndex-1);
  const size=byId('html-size'),block=byId('html-block'),font=byId('html-font');
  size.onchange=()=>{
    const points=Number(size.value);if(!Number.isFinite(points)||points<6||points>144)return;
    const existing=new Set(doc.querySelectorAll('font[size="7"]'));
    command('fontSize','7',()=>{
      for(const node of doc.querySelectorAll('font[size="7"]'))if(!existing.has(node)){node.removeAttribute('size');node.style.fontSize=`${points}pt`;}
    });
  };
  block.onchange=()=>command('formatBlock',block.value);
  byId('html-paragraph-toggle').onclick=()=>{const panel=byId('html-paragraph-tools');panel.hidden=!panel.hidden;byId('html-paragraph-toggle').setAttribute('aria-expanded',String(!panel.hidden));};
  byId('html-paragraph-tools').onpointerdown=event=>{if(event.target.closest('button'))event.preventDefault();};
  byId('html-paragraph-tools').onclick=event=>{const button=event.target.closest('[data-command]');if(button)command(button.dataset.command);};
  function selectionTools(){
    const selection=frame.contentWindow.getSelection();if(!selection?.rangeCount)return;
    const node=selection.anchorNode?.nodeType===1?selection.anchorNode:selection.anchorNode?.parentElement;if(!node)return;
    const style=frame.contentWindow.getComputedStyle(node),family=style.fontFamily.split(',')[0].replace(/["']/g,'').trim();
    if(![...font.options].some(option=>option.value===family)){const option=host.createElement('option');option.textContent=family;font.append(option);}
    if(host.activeElement!==font)font.value=family;
    if(host.activeElement!==size)size.value=String(Math.round(parseFloat(style.fontSize)*.75*10)/10);
    const paragraph=node.closest('h1,h2,h3,h4,h5,h6,p,div');block.value=/^H[1-6]$/.test(paragraph?.tagName||'')?paragraph.tagName.toLowerCase():'p';
    for(const name of ['bold','italic','underline'])byId('html-format').querySelector(`[data-command="${name}"]`).setAttribute('aria-pressed',String(doc.queryCommandState?.(name)||false));
  }
  doc.addEventListener('selectionchange',selectionTools);
  doc.addEventListener('keydown',event=>{if((event.metaKey||event.ctrlKey)&&event.key.toLowerCase()==='f'){event.preventDefault();findPanel.hidden=false;query.focus();}});
  return {navigate:goTo,refresh:sections};
}
