import DOMPurify from 'dompurify';

export const safeMaterialLink=value=>/^(?:https?:|mailto:|studybible:|#)/i.test(value) && !/[\u0000-\u0020]/.test(value);

// Sanitize only the newly inserted material. Authored document wrappers, styles,
// cover artwork and contents are deliberately never passed through this filter.
export function cleanOriginalHtmlMaterial(html){
  const clean=DOMPurify.sanitize(html,{
    ALLOWED_TAGS:['p','div','br','strong','b','em','i','u','s','strike','del','h1','h2','h3','h4','h5','h6','blockquote','ul','ol','li','a','span','pre','code','hr','table','thead','tbody','tr','th','td','sub','sup','mark'],
    ALLOWED_ATTR:['href','style','colspan','rowspan','start'],
    ALLOW_DATA_ATTR:false,
    ALLOWED_URI_REGEXP:/^(?:https?:|mailto:|studybible:|#)/i,
  });
  const fragment=new DOMParser().parseFromString(clean,'text/html');
  const styles=['color','background-color','font-family','font-size','font-weight','font-style','text-align','text-decoration','vertical-align','margin-left','margin-right','margin-top','margin-bottom','text-indent','line-height'];
  for(const element of fragment.body.querySelectorAll('*')){
    if(element.hasAttribute('href') && !safeMaterialLink(element.getAttribute('href')))element.removeAttribute('href');
    const kept=styles.map(key=>[key,element.style.getPropertyValue(key)])
      .filter(([,value])=>value && !/url\s*\(|expression|@import|var\s*\(/i.test(value));
    element.removeAttribute('style');
    for(const [key,value] of kept)element.style.setProperty(key,value);
  }
  return fragment.body.innerHTML;
}
