import {isInlinePicture} from './inline_picture.mjs';
import { closeHistory } from '@tiptap/pm/history';
import { NodeSelection } from '@tiptap/pm/state';

// Append the same inline node to the destination. A single transaction keeps
// the two cells, their surrounding text and their Undo history consistent.
function moveImage(view, from, image, cellElement) {
  const cellPos = view.posAtDOM(cellElement, 0) - 1;
  const {state} = view;
  const cell = state.doc.nodeAt(cellPos);
  if (!['cell', 'header_cell'].includes(cell?.type.spec.tableRole)) return;
  const end = cellPos + cell.nodeSize - 1;
  if (from > cellPos && from < end) return;
  const last = cell.lastChild;
  const inline = last?.isTextblock && last.canReplaceWith(last.childCount, last.childCount, image.type, image.marks);
  const tr = closeHistory(state.tr).delete(from, from + image.nodeSize);
  const at = tr.mapping.map(inline ? end - 1 : end);
  tr.insert(at, inline ? image : state.schema.nodes.paragraph.create(null, image));
  tr.setSelection(NodeSelection.create(tr.doc, inline ? at : at + 1));
  view.dispatch(tr);
  view.dispatch(closeHistory(view.state.tr));
}

export function enableTableImageGestures(editor, showImageMenu, moveToPage) {
  const view = editor.view, root = view.dom, doc = root.ownerDocument;
  const win = doc.defaultView;
  let press = null;

  function clear() {
    if (!press) return;
    const current = press;
    press = null;
    win.clearTimeout(current.timer);
    current.target?.classList.remove('journal-image-drop-cell');
    current.ghost?.remove();
    if (root.hasPointerCapture?.(current.id)) root.releasePointerCapture(current.id);
  }

  function dropCell(x, y) {
    const cell = doc.elementFromPoint(x, y)?.closest('td, th');
    return cell && root.contains(cell) && cell !== press.origin ? cell : null;
  }

  function move(event) {
    if (!press || event.pointerId !== press.id || press.menu) return;
    if (view.state.doc !== press.doc) return clear();
    const x = event.clientX, y = event.clientY;
    if (!press.ghost && Math.hypot(x - press.x, y - press.y) < 7) return;
    win.clearTimeout(press.timer);
    if (!press.origin || press.node.attrs.anchor || (isInlinePicture(press.node) && !dropCell(x,y))) {
      const gesture = press;
      clear();
      moveToPage(event, gesture);
      return;
    }
    if (!press.ghost) {
      const ghost = doc.createElement('img');
      ghost.className = 'journal-image-drag-preview';
      ghost.src = press.node.attrs.src;
      ghost.alt = '';
      ghost.setAttribute('aria-hidden', 'true');
      doc.body.append(ghost);
      press.ghost = ghost;
    }
    event.preventDefault();
    press.ghost.style.transform = 'translate(' + (x + 10) + 'px,' + (y + 10) + 'px)';
    const target = dropCell(x, y);
    if (target !== press.target) {
      press.target?.classList.remove('journal-image-drop-cell');
      target?.classList.add('journal-image-drop-cell');
      press.target = target;
    }
  }

  function finish(event) {
    if (!press || event.pointerId !== press.id) return;
    const current = press;
    const target = current.ghost && current.doc === view.state.doc
      ? dropCell(event.clientX, event.clientY) : null;
    clear();
    if (target) moveImage(view, current.from, current.node, target);
  }

  function start(event) {
    if (press && event.pointerId !== press.id) { clear(); return; }
    if (!editor.isEditable || event.isPrimary === false || event.button !== 0 ||
        event.shiftKey || event.ctrlKey || event.metaKey || event.altKey) return;
    const picture = event.target.closest?.('img[src]');
    const origin = picture?.closest('td, th');
    if (!picture || !root.contains(picture)) return;
    const from = view.posAtDOM(picture, 0);
    const node = view.state.doc.nodeAt(from);
    if (node?.type.name !== 'journalImage') return;
    event.preventDefault();
    view.dispatch(view.state.tr.setSelection(NodeSelection.create(view.state.doc, from)));
    root.setPointerCapture?.(event.pointerId);
    const x = event.clientX, y = event.clientY;
    press = {id:event.pointerId, x, y, from, node, doc:view.state.doc, origin, picture};
    press.timer = win.setTimeout(() => {
      if (view.state.doc !== press.doc) return clear();
      press.menu = true;
      // WebKit can replace a node selection with a DOM text range during a hold.
      view.dispatch(view.state.tr.setSelection(NodeSelection.create(view.state.doc, from)));
      showImageMenu({x, y}, {from, node});
    }, 500);
  }

  function cancel(event) {
    if (press && event.pointerId === press.id) clear();
  }
  function contextMenu(event) {
    if (press) { event.preventDefault(); event.stopPropagation(); }
  }
  function escape(event) {
    if (event.key === 'Escape') clear();
  }
  root.addEventListener('pointerdown', start);
  root.addEventListener('contextmenu', contextMenu, true);
  root.addEventListener('lostpointercapture', cancel);
  win.addEventListener('pointermove', move, {passive:false});
  win.addEventListener('pointerup', finish);
  win.addEventListener('pointercancel', cancel);
  win.addEventListener('blur', clear);
  win.addEventListener('keydown', escape);
  editor.on('destroy', () => {
    clear();
    root.removeEventListener('pointerdown', start);
    root.removeEventListener('contextmenu', contextMenu, true);
    root.removeEventListener('lostpointercapture', cancel);
    win.removeEventListener('pointermove', move);
    win.removeEventListener('pointerup', finish);
    win.removeEventListener('pointercancel', cancel);
    win.removeEventListener('blur', clear);
    win.removeEventListener('keydown', escape);
  });
}
