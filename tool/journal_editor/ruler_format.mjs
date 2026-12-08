// A paragraph stores stop positions in CSS pixels from its text container's left edge.
export function tabStops(value) {
  if (typeof value !== 'string' || !/^[1-9]\d{0,3}(?: [1-9]\d{0,3}){0,63}$/.test(value)) return [];
  return [...new Set(value.split(' ').map(Number))].sort((a,b)=>a-b);
}

export function selectedParagraphs(editor) {
  const {doc,selection} = editor.state, blocks = [];
  doc.nodesBetween(selection.from,selection.to,(node,pos)=>{
    if (!['paragraph','heading'].includes(node.type.name)) return;
    blocks.push({node,pos});
    return false;
  });
  return blocks;
}

// Explicit tab widths are view geometry. Only the tab character and the stops
// are serialized by the editor. Measure each tab after expanding its predecessor.
export function layoutTabs(root,scale=1) {
  const tabs=root.querySelectorAll('span[data-journal-tab]');
  for (const tab of tabs) {
    const block=tab.closest('p,h1,h2,h3,h4,h5,h6');
    const stops=tabStops(block?.dataset.journalStops);
    if (!stops.length) {
      if (tab.style.width) {tab.style.removeProperty('width');tab.style.removeProperty('display');tab.style.removeProperty('overflow');}
      continue;
    }
    tab.style.display='inline-block';tab.style.overflow='hidden';tab.style.width='0px';
    const box=block.getBoundingClientRect(), indent=parseFloat(getComputedStyle(block).marginLeft)||0;
    const x=(tab.getBoundingClientRect().left-box.left)/scale+indent;
    const next=stops.find(stop=>stop>x+.5) ?? (Math.floor((x+.5)/48)+1)*48;
    tab.style.width=Math.max(0,Math.min(next-x,box.width/scale+indent-x))+'px';
  }
}
