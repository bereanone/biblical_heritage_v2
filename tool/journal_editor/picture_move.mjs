import {renderGroupPreview,clearGroupPreview} from './page_groups.mjs';
import {isInlinePicture} from './inline_picture.mjs';

// Floating pictures move in page coordinates. Inline pictures move between characters.
export function enablePictureMove({
  editor, canvas, sheetArea, frameBox, beginPages, leavePages, openMenu,
  selectPicture, pageSize, commit, refreshHandles, inlineMove, groupDestination
}) {
  let pending = null;
  let scrolling = 0;
  let lastTap = null;
  const clamp = (n, max) => Math.max(0, Math.min(n, max));
  const round = n => Number(n.toFixed(3));

  function location(gesture) {
    const {x, y} = gesture;
    const area = sheetArea.getBoundingClientRect();
    if (x < area.left || x > area.right || y < area.top || y > area.bottom) return null;
    for (const sheet of sheetArea.querySelectorAll('.journal-sheet')) {
      const rect = sheet.getBoundingClientRect();
      if (y < rect.top || y > rect.bottom || x < rect.left || x > rect.right) continue;
      const page = pageSize(Number(sheet.dataset.page));
      const scale = rect.width / page.width;
      const width = Math.min(gesture.width, Math.floor(page.imageRight - page.imageLeft));
      const height = width * gesture.ratio;
      const left = page.imageLeft + clamp((x - rect.left) / scale - gesture.grabX * width - page.imageLeft,
        page.imageRight - page.imageLeft - width);
      const top = clamp((y - rect.top) / scale - gesture.grabY * height, page.height - height);
      const group=groupDestination(gesture,{page:Number(sheet.dataset.page),x:left,y:top});
      if(group?.error)return null;
      return {sheet,width,height,left:group?.target.x ?? left,top:group?.target.y ?? top,group};
    }
    return null;
  }

  function paint(gesture) {
    const box = location(gesture);
    gesture.ghost.hidden=!box || Boolean(box.group);
    if(box?.group){
      gesture.preview=renderGroupPreview(box.sheet,box.group,gesture.preview);
      return;
    }
    clearGroupPreview(gesture.preview);gesture.preview=null;
    if(!box)return;
    if (gesture.ghost.parentElement !== box.sheet) box.sheet.append(gesture.ghost);
    Object.assign(gesture.ghost.style, {
      left: box.left + 'px', top: box.top + 'px',
      width: box.width + 'px', height: box.height + 'px'
    });
  }

  function autoscroll() {
    scrolling = 0;
    if (!pending?.ghost) return;
    const area = sheetArea.getBoundingClientRect(), y = pending.y;
    if (y < area.top || y > area.bottom || pending.x < area.left || pending.x > area.right) return;
    const inset = Math.min(38, area.height / 5);
    const distance = y < area.top + inset ? y - area.top - inset
      : y > area.bottom - inset ? y - area.bottom + inset : 0;
    const before = sheetArea.scrollTop;
    sheetArea.scrollTop += Math.sign(distance) * Math.ceil(Math.abs(distance) / 3);
    if (before !== sheetArea.scrollTop) {
      paint(pending);
      scrolling = requestAnimationFrame(autoscroll);
    }
  }

  function track(event) {
    if (!pending || pending.id !== event.pointerId) return;
    if (editor.state.doc !== pending.doc) { finish(event, true); return; }
    const g = pending;
    g.x = event.clientX; g.y = event.clientY;
    if (!g.ghost) {
      if (Math.hypot(g.x - g.startX, g.y - g.startY) < 6) return;
      g.ghost = document.createElement('img');
      g.ghost.className = 'picture-move-ghost';
      g.ghost.src = g.node.attrs.src;
      g.ghost.alt = ''; g.ghost.setAttribute('aria-hidden', 'true');
      g.image.style.opacity = '.18';
    }
    frameBox.hidden = true;
    paint(g);
    if (!scrolling) scrolling = requestAnimationFrame(autoscroll);
    event.preventDefault();
  }

  function finish(event, cancel = false) {
    const g = pending;
    if (!g || (event.pointerId !== undefined && g.id !== event.pointerId)) return;
    pending = null;
    cancelAnimationFrame(scrolling); scrolling = 0;
    if (sheetArea.hasPointerCapture?.(g.id)) sheetArea.releasePointerCapture(g.id);
    if (g.ghost) {
      lastTap=null;
      g.ghost.remove();clearGroupPreview(g.preview);g.image.style.opacity = g.opacity;
      if (!cancel && editor.state.doc === g.doc) {
        g.x = event.clientX; g.y = event.clientY;
        const box = location(g);
        if (box && commit(g.from, g.node, {
          width: box.width, wrap: null,
          anchor: [box.sheet.dataset.page, round(box.left), round(box.top)].join(' ')
        })) {
          refreshHandles();
          return;
        }
      }
      if (g.fromWriting) leavePages();
    } else if (!cancel && !g.fromWriting) {
      if(g.repeatTap){lastTap=null;openMenu({x:event.clientX,y:event.clientY},g);}
      else lastTap={pos:g.from,time:Date.now()};
    }
    refreshHandles();
  }

  function start(event, selection, image, startX, startY, fromWriting, repeatTap=false) {
    if (!selection || pending || event.button > 0 || event.isPrimary === false) return;
    if(isInlinePicture(selection.node)){
      const tap=fromWriting?null:(e,g)=>{
        if(repeatTap){lastTap=null;openMenu({x:e.clientX,y:e.clientY},g);}
        else lastTap={pos:g.from,time:Date.now()};
      };
      inlineMove.begin(event,{node:selection.node,from:selection.from},startX,startY,tap);
      return;
    }
    const original = editor.view.nodeDOM(selection.from);
    if (!original?.naturalWidth) return;
    const rect = image.getBoundingClientRect();
    if (!(rect.width > 0 && rect.height > 0)) return;
    const grabX = clamp((startX - rect.left) / rect.width, 1);
    const grabY = clamp((startY - rect.top) / rect.height, 1);
    if (fromWriting) {
      image = beginPages(original);
      if (!image) { leavePages(); return; }
      // Keep the grabbed part of the picture under the pointer as the sheet opens.
      const paperImage = image.getBoundingClientRect();
      sheetArea.scrollTop += paperImage.top + grabY * paperImage.height - startY;
    }
    const size = pageSize(), ratio = original.naturalHeight / original.naturalWidth;
    const width = Math.min(selection.node.attrs.width, Math.floor(size.width), Math.floor(size.height / ratio));
    pending = {
      id: event.pointerId, doc: editor.state.doc, node: selection.node, from: selection.from,
      startX, startY, x: event.clientX, y: event.clientY, grabX, grabY,
      width, ratio, image, fromWriting, repeatTap, opacity: image.style.opacity
    };
    event.preventDefault();
    sheetArea.focus({preventScroll:true});
    sheetArea.setPointerCapture?.(event.pointerId);
    if (fromWriting) track(event);
  }

  sheetArea.addEventListener('pointerdown', event => {
    let image = event.target.closest('img[data-picture-index]');
    // The text layer gets ordinary clicks. Option-click reaches a picture underneath it.
    if(!image && event.altKey) image=document.elementsFromPoint(event.clientX,event.clientY)
      .find(el=>el.matches('img[data-journal-flow="behind"][data-picture-index]') && sheetArea.contains(el));
    if (!image){lastTap=null;return;}
    if(event.button !== 0 || event.isPrimary === false)return;
    const before = image.getBoundingClientRect();
    const original=editor.view.dom.querySelectorAll('img[src]')[Number(image.dataset.pictureIndex)];
    const pos=original?editor.view.posAtDOM(original,0):null;
    const repeatTap=lastTap?.pos===pos;
    const selection = selectPicture(image);
    // Contextual tools can add a toolbar row as the picture is selected. Keep
    // the paper under the pointer before measuring which part was grabbed.
    const after = image.getBoundingClientRect();
    sheetArea.scrollTop += after.top - before.top;
    sheetArea.scrollLeft += after.left - before.left;
    start(event, selection, image, event.clientX, event.clientY, false, repeatTap);
  });
  const cancel = event => finish(event, true);
  const release = event => finish(event);
  const key = event => {
    if (event.key !== 'Escape' || !pending) return;
    event.preventDefault(); event.stopPropagation();
    cancel(event);
  };
  const nativeDrag = event => { if (event.target.closest?.('img[src]')) event.preventDefault(); };
  for (const surface of [canvas, sheetArea]) surface.addEventListener('dragstart', nativeDrag);
  window.addEventListener('pointermove', track, {passive: false});
  window.addEventListener('pointerup', release);
  window.addEventListener('pointercancel', cancel);
  window.addEventListener('blur', cancel);
  document.addEventListener('keydown', key, true);
  // A browser may release the old writing surface's capture after Pages opens.
  // Window pointerup, pointercancel and blur still track this same gesture.
  editor.on('destroy', () => {
    pending = null; cancelAnimationFrame(scrolling);
    window.removeEventListener('pointermove', track);
    window.removeEventListener('pointerup', release);
    window.removeEventListener('pointercancel', cancel);
    window.removeEventListener('blur', cancel);
    document.removeEventListener('keydown', key, true);
  });
  return {
    fromWriting: (event, gesture) => start(event, gesture, gesture.picture, gesture.x, gesture.y, true),
    active: () => Boolean(pending?.ghost),
    cancel: () => finish({}, true)
  };
}
