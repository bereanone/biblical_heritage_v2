import {Editor,Extension,Node} from '@tiptap/core';
import {Plugin} from '@tiptap/pm/state';
import StarterKit from '@tiptap/starter-kit';
import TextAlign from '@tiptap/extension-text-align';
import {TextStyleKit} from '@tiptap/extension-text-style';
import DOMPurify from 'dompurify';

export function cleanPageText(source){
  if(typeof source!=='string' || source.length>8192)return '';
  const content=document.createElement('div');
  content.append(DOMPurify.sanitize(source,{
    ALLOWED_TAGS:['p','br','span','strong','b','em','i','u','s'],
    ALLOWED_ATTR:['style'],ALLOW_DATA_ATTR:false,ALLOW_ARIA_ATTR:false,RETURN_DOM_FRAGMENT:true,
  }));
  for(const node of content.querySelectorAll('[style]')){
    const {color,fontSize,fontFamily,textAlign}=node.style;
    node.removeAttribute('style');
    if(/^#[a-f\d]{3,8}$|^rgba?\([\d., %]+\)$/i.test(color))node.style.color=color;
    if(/^\d+(?:\.\d+)?pt$/.test(fontSize) && parseFloat(fontSize)>=6 && parseFloat(fontSize)<=36)node.style.fontSize=fontSize;
    if(/^[a-z\d ,'"-]{1,80}$/i.test(fontFamily))node.style.fontFamily=fontFamily;
    if(node.matches('p') && ['left','center','right'].includes(textAlign))node.style.textAlign=textAlign;
  }
  return content.textContent.trim()?content.innerHTML:'';
}

export function cleanPageFieldStyle(raw={}){
  const {fontFamily,fontSize,color,align,bold,italic,underline}=raw ?? {};
  return {
    ...(/^[a-z\d ,'"-]{1,80}$/i.test(fontFamily ?? '')?{fontFamily}:{}),
    ...(Number.isFinite(fontSize) && fontSize>=6 && fontSize<=36?{fontSize}:{}),
    ...(/^#[0-9a-f]{6}$/i.test(color ?? '')?{color}:{}),
    ...(['left','center','right'].includes(align)?{align}:{}),
    ...(bold===true?{bold}:{}),...(italic===true?{italic}:{}),...(underline===true?{underline}:{}),
  };
}

export function stylePageField(element,raw){
  const style=cleanPageFieldStyle(raw);
  element.style.fontFamily=style.fontFamily ?? '';
  element.style.fontSize=style.fontSize?style.fontSize+'pt':'';
  element.style.color=style.color ?? '';
  element.style.textAlign=style.align ?? '';
  element.style.fontWeight=style.bold?'bold':'';
  element.style.fontStyle=style.italic?'italic':'';
  element.style.textDecoration=style.underline?'underline':'';
  return style;
}

export function chapterTitleParagraph(title,formats){
  if(!Object.prototype.hasOwnProperty.call(formats ?? {},title))return null;
  const holder=document.createElement('div');
  holder.innerHTML=cleanPageText(formats[title]);
  const paragraph=holder.firstElementChild;
  return holder.childNodes.length===1 && paragraph?.matches('p') &&
    paragraph.textContent===title && !paragraph.querySelector('br')?paragraph:null;
}

function chapterDraftHtml(title,format,style){
  if(format)return format.outerHTML;
  const paragraph=document.createElement('p'),span=document.createElement('span');
  const {align,italic,bold,underline,...inline}=cleanPageFieldStyle(style);
  stylePageField(span,inline);
  if(align)paragraph.style.textAlign=align;
  let content=span;
  for(const [apply,tag] of [[bold,'strong'],[italic,'em'],[underline,'u']]){
    if(!apply)continue;
    const mark=document.createElement(tag);
    content.append(mark);content=mark;
  }
  content.textContent=title;
  paragraph.append(span);
  return paragraph.outerHTML;
}

const sizeButtons=['increase','decrease'];
export function pageTextEditor({button,icon,fonts,alignment,sizes,fontSizeIcons,colorSampler,eyedropper,save}){
  const dialog=document.createElement('dialog');
  const steps=[6,...sizes.filter(size=>size>6 && size<=36)];
  dialog.id='page-text-editor';
  dialog.setAttribute('aria-labelledby','page-text-title');
  dialog.setAttribute('aria-modal','true');
  dialog.innerHTML=`
    <form>
      <h2 id="page-text-title"></h2>
      <div class="row" id="page-text-targets" role="group" aria-label="What to format">
        ${button('page-text-custom','Custom text','Format custom text')}
        <button type="button" id="page-text-chapter" aria-label="Format chapter title"><small>Chapter title</small><span></span></button>
        <button type="button" id="page-text-number" aria-label="Format page number"><small>Page number</small><span></span></button>
      </div>
      <div class="row" role="group" aria-label="Text formatting">
        <select id="page-text-font" aria-label="Font family">${fonts.map(([value,label])=>`<option value="${value}">${value?label:'Font'}</option>`).join('')}</select>
        <select id="page-text-size" aria-label="Font size in points">
          <option value="">Size</option>${steps.map(size=>`<option value="${size}pt">${size} pt</option>`).join('')}
        </select>
        ${sizeButtons.map(direction=>button('page-text-'+direction+'-size',icon(fontSizeIcons[direction]),
          (direction==='increase'?'Increase':'Decrease')+' Font Size')).join('')}
        ${button('page-text-bold','<b>B</b>','Bold')}
        ${button('page-text-italic','<i>I</i>','Italic')}
        ${button('page-text-underline','<u>U</u>','Underline')}
        ${Object.entries(alignment).filter(([align])=>align!=='justify').map(([align,path])=>
          button('page-text-'+align,icon(path),'Align '+align)).join('')}
        <span class="color-picker-row"><label class="choice color">A<input type="color" id="page-text-color" aria-label="Text color"></label>
          ${button('page-text-sample-color',icon(eyedropper),'Pick text color from another item')}</span>
        ${button('page-text-clear','Clear Format','Clear formatting')}
      </div>
      <div id="page-text-content"></div>
      <div id="page-text-chapter-content" hidden>
        <small>Select the words you want to format.</small>
        <div id="page-text-chapter-draft"></div>
      </div>
      <div id="page-text-options">
        <label class="choice" id="page-text-chapter-option"><input type="checkbox" id="page-text-show-chapter"> Show chapter title</label>
        <label class="choice"><input type="checkbox" id="page-text-show-number"> Show page number</label>
        <div id="page-text-number-options">
          <label class="choice"><input type="checkbox" id="page-text-hide-first"> Hide number on first page</label>
          <label class="choice"><input type="checkbox" id="page-text-hide-chapter"> Hide numbers on chapter-opening pages</label>
          <small id="page-text-number-status" aria-live="polite" hidden>This page number is hidden.</small>
        </div>
        ${button('page-text-replace-title','Use custom title','Copy the chapter title into custom header text')}
      </div>
      <div id="page-text-error" role="alert"></div>
      <div class="row"><button type="submit">Save</button>${button('page-text-cancel','Cancel')}</div>
    </form>`;
  document.body.append(dialog);
  for(const control of dialog.querySelectorAll('[aria-label]')){
    if(control.matches('button,input,select'))control.title=control.getAttribute('aria-label');
  }
  const style=document.createElement('style');
  style.textContent=`
    #page-text-editor{width:min(510px,94vw);max-height:90vh;padding:16px;overflow:auto;
      background:var(--toolbar);color:var(--text);border:1px solid var(--outline);border-radius:8px;font:14px system-ui}
    #page-text-editor::backdrop{background:rgba(0,0,0,.5)}
    body[data-page-text-open]::after{content:'';position:fixed;inset:0;z-index:19;background:rgba(0,0,0,.5)}
    #page-text-editor:not([open]){display:none}
    body[data-page-text-open] #page-text-editor{position:fixed;inset:0;height:fit-content;margin:auto;z-index:20}
    #page-text-editor h2{font:600 18px system-ui;margin:0 0 12px}
    #page-text-editor button svg{display:block}
    #page-text-targets{margin-bottom:9px}
    #page-text-targets button{text-align:start}
    #page-text-targets small,#page-text-targets span{display:block}
    #page-text-targets span{max-width:230px;overflow-wrap:anywhere}
    #page-text-options{margin:10px 0}
    #page-text-options input{width:auto;min-height:0}
    #page-text-replace-title{margin-top:6px}
    #page-text-chapter-content{margin:10px 0}
    #page-text-content,#page-text-chapter-draft{margin:10px 0;background:var(--paper);border:1px solid var(--outline);border-radius:5px}
    #page-text-chapter-draft{margin-top:4px}
    #page-text-editor .tiptap{min-height:44px;padding:10px;outline:none;font:12px/1.3 Georgia,serif;overflow-wrap:anywhere}
    #page-text-content .tiptap{min-height:84px}
    #page-text-editor .tiptap p{margin:0}
    #page-text-error:not(:empty){margin-bottom:8px}
  `;
  document.head.append(style);
  const field=id=>dialog.querySelector('#page-text-'+id);
  const nativeDialog=typeof dialog.showModal==='function';
  let edit,chapterEdit,originalChapter,region,previousFocus,context,target,styles;
  const markButtons={bold:'toggleBold',italic:'toggleItalic',underline:'toggleUnderline'};
  const alignments=['left','center','right'];
  const draft=()=>target==='custom'?edit:target==='chapter'?chapterEdit:null;
  function formatDraft(){
    const active=draft();
    const chain=active.chain().focus();
    if(active===chapterEdit && active.state.selection.empty)
      chain.setTextSelection({from:1,to:active.state.doc.content.size-1});
    return chain;
  }
  function changeSize(value){
    if(draft()){
      const chain=formatDraft();
      (value?chain.setFontSize(value+'pt'):chain.unsetFontSize()).run();
    }else styles[target].fontSize=value;
    update();
  }
  function update(){
    if(!edit)return;
    const active=draft(),fieldStyle=styles[target] ?? {};
    for(const mode of ['custom','chapter','number'])field(mode).setAttribute('aria-pressed',String(target===mode));
    for(const mark of Object.keys(markButtons))
      field(mark).setAttribute('aria-pressed',String(active?active.isActive(mark):fieldStyle[mark]===true));
    const currentAlign=active
      ? alignments.find(align=>active.isActive({textAlign:align})) ?? 'left' : fieldStyle.align;
    for(const align of alignments)field(align).setAttribute('aria-pressed',String(currentAlign===align));
    const {fontFamily='',fontSize=''}=active?active.getAttributes('textStyle'):fieldStyle;
    field('font').value=fontFamily?.replace(/["']/g,'') || '';
    field('size').value=fontSize?(active?fontSize:fontSize+'pt'):'';
    const points=Number.parseFloat(fontSize) || 9;
    field('increase-size').disabled=points>=steps.at(-1);
    field('decrease-size').disabled=points<=steps[0];
    const activeColor=active?.getAttributes('textStyle').color ?? fieldStyle.color;
    field('color').value=/^#[a-f\d]{6}$/i.test(activeColor ?? '')?activeColor:'#222222';
    field('content').hidden=target!=='custom';
    field('chapter-content').hidden=target!=='chapter' || !chapterEdit;
    for(const mode of ['chapter','number'])stylePageField(field(mode).querySelector('span'),styles[mode]);
    field('chapter').hidden=!field('show-chapter').checked || region!=='header';
    field('number').hidden=!field('show-number').checked;
    field('number-options').hidden=!field('show-number').checked;
    field('number-status').hidden=!(context.first && field('hide-first').checked ||
      context.chapterStart && field('hide-chapter').checked);
    field('replace-title').hidden=target!=='chapter' || !context.title;
  }
  function createDraft(element,content,label,wording=null){
    return new Editor({
      element,
      extensions:[
        StarterKit.configure({document:false,heading:false,codeBlock:false,blockquote:false,bulletList:false,
          orderedList:false,horizontalRule:false,code:false,link:false,...(wording===null?{}:{hardBreak:false})}),
        Node.create({name:'doc',topNode:true,content:wording===null?'paragraph+':'paragraph'}),
        TextStyleKit,
        TextAlign.configure({types:['paragraph'],alignments}),
        ...(wording===null?[]:[Extension.create({
          name:'automaticChapterWording',
          addProseMirrorPlugins(){
            // The chapter heading supplies the wording. Only its formatting is editable here.
            return [new Plugin({filterTransaction:tr=>!tr.docChanged || tr.doc.textContent===wording})];
          },
        })]),
      ],
      content,
      enableInputRules:false,
      editorProps:{
        attributes:{role:'textbox','aria-label':label,'aria-multiline':String(wording===null)},
        transformPastedHTML:cleanPageText,
        handleDrop:()=>true,
      },
      onSelectionUpdate:update,onUpdate:update,
    });
  }
  function open(next,content,options){
    if(edit)return;
    region=next;
    context=options;
    styles={chapter:cleanPageFieldStyle(context.chapterStyle),number:cleanPageFieldStyle(context.numberStyle)};
    field('chapter-option').hidden=region!=='header';
    field('show-chapter').checked=region==='header' && context.showChapter;
    field('show-number').checked=context.showNumber;
    field('hide-first').checked=context.hideFirst;
    field('hide-chapter').checked=context.hideChapter;
    field('chapter').querySelector('span').textContent=context.title || 'From chapter heading';
    field('number').querySelector('span').textContent=String(context.number);
    target=context.target==='chapter' && field('show-chapter').checked?'chapter':
      context.target==='number' && field('show-number').checked?'number':'custom';
    previousFocus=document.activeElement;
    field('title').textContent=region==='header'?'Edit Header':'Edit Footer';
    field('error').textContent='';
    field('color').value='#222222';
    edit=createDraft(field('content'),cleanPageText(content) || '<p></p>',region==='header'?'Header text':'Footer text');
    chapterEdit=region==='header' && context.title
      ? createDraft(field('chapter-draft'),chapterDraftHtml(context.title,context.chapterFormat,context.chapterStyle),
        'Chapter title text',context.title):null;
    originalChapter=chapterEdit?.getHTML();
    if(nativeDialog)dialog.showModal();
    else{
      document.body.setAttribute('data-page-text-open','');
      dialog.setAttribute('open','');
    }
    update();
    if(target==='custom')edit.commands.focus('end');
    else if(target==='chapter' && chapterEdit)chapterEdit.commands.focus('all');
    else field(target).focus();
  }
  for(const [mark,command] of Object.entries(markButtons)){
    field(mark).onmousedown=event=>event.preventDefault();
    field(mark).onclick=()=>{
      if(draft())formatDraft()[command]().run();
      else styles[target][mark]=!styles[target][mark];
      update();
    };
  }
  for(const align of alignments){
    field(align).onmousedown=event=>event.preventDefault();
    field(align).onclick=()=>{
      if(draft())formatDraft().setTextAlign(align).run();
      else styles[target].align=align;
      update();
    };
  }
  field('font').onchange=event=>{
    const value=event.target.value;
    if(draft()){
      const chain=formatDraft();
      (value?chain.setFontFamily(value):chain.unsetFontFamily()).run();
    }else styles[target].fontFamily=value;
    update();
  };
  field('size').onchange=event=>changeSize(Number.parseFloat(event.target.value));
  for(const direction of sizeButtons){
    const control=field(direction+'-size');
    control.onmousedown=event=>event.preventDefault();
    control.onclick=()=>{
      const points=Number.parseFloat(draft()?.getAttributes('textStyle').fontSize ?? styles[target]?.fontSize) || 9;
      const next=direction==='increase'?steps.find(size=>size>points):steps.filter(size=>size<points).at(-1);
      if(next)changeSize(next);
    };
  }
  field('color').onchange=event=>{
    if(draft())formatDraft().setColor(event.target.value).run();
    else styles[target].color=event.target.value;
    update();
  };
  field('sample-color').onclick=()=>{
    if(!edit || !colorSampler)return;
    if(nativeDialog)dialog.close();
    else{dialog.removeAttribute('open');document.body.removeAttribute('data-page-text-open');}
    const reveal=()=>{
      if(!edit)return;
      if(nativeDialog)dialog.showModal();
      else{dialog.setAttribute('open','');document.body.setAttribute('data-page-text-open','');}
      field('color').focus();
    };
    colorSampler.arm({channel:'text',onPick:color=>{
      reveal();
      if(color==='none')return;
      field('color').value=color;
      field('color').dispatchEvent(new window.Event('change',{bubbles:true}));
    },onCancel:reveal});
  };
  field('clear').onmousedown=event=>event.preventDefault();
  field('clear').onclick=()=>{
    if(draft())formatDraft().unsetAllMarks().unsetTextAlign().run();
    else styles[target]={};
    update();
  };
  for(const mode of ['custom','chapter','number'])field(mode).onclick=()=>{
    target=mode;
    update();
    if(draft())draft().commands.focus(target==='chapter'?'all':undefined);
  };
  for(const option of ['show-chapter','show-number','hide-first','hide-chapter'])field(option).onchange=()=>{
    if(target==='chapter' && !field('show-chapter').checked ||
       target==='number' && !field('show-number').checked)target='custom';
    update();
  };
  field('replace-title').onclick=()=>{
    const block=chapterEdit?.getJSON().content[0] ?? {type:'paragraph',content:[{type:'text',text:context.title}]};
    if(edit.isEmpty)edit.commands.setContent({type:'doc',content:[block]});
    else edit.commands.insertContentAt(edit.state.doc.content.size,block);
    field('show-chapter').checked=false;
    target='custom';update();edit.commands.focus('end');
  };
  function close(){
    chapterEdit?.destroy();chapterEdit=null;
    edit.destroy();edit=null;
    if(nativeDialog)dialog.close();
    else{
      dialog.removeAttribute('open');
      document.body.removeAttribute('data-page-text-open');
      previousFocus?.focus({preventScroll:true});
    }
  }
  field('cancel').onclick=close;
  dialog.addEventListener('cancel',event=>{event.preventDefault();close();});
  // Keep the document-level shortcuts and focus out of the body.
  dialog.addEventListener('keydown',event=>{
    event.stopPropagation();
    if(event.key==='Escape'){event.preventDefault();close();}
  });
  if(!nativeDialog)document.addEventListener('focusin',event=>{
    if(edit && !dialog.contains(event.target))(draft() ?? edit).view.focus();
  });
  dialog.querySelector('form').onsubmit=event=>{
    event.preventDefault();
    const html=edit.getHTML();
    if(edit.getText().length>600 || html.length>8192){
      field('error').textContent='Keep repeating text to 600 characters or fewer.';
      return;
    }
    const chapter=chapterEdit?.getHTML();
    const chapterFormat=chapter!==originalChapter && chapter?cleanPageText(chapter):null;
    close();
    save(region,cleanPageText(html),{
      showChapter:field('show-chapter').checked,showNumber:field('show-number').checked,
      hideFirst:field('hide-first').checked,hideChapter:field('hide-chapter').checked,
      chapterStyle:cleanPageFieldStyle(styles.chapter),numberStyle:cleanPageFieldStyle(styles.number),
      chapterTitle:context.title,chapterFormat,
    });
  };
  return open;
}
