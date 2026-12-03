const fade = {opacity:.55};
const slide = (x,y) => ({transform:`translate(${x}px,${y}px)`,opacity:.55});
const scale = value => ({transform:`scale(${value})`,opacity:.65});
const normal = {opacity:1,transform:'none'};
const effects = {
  total:[scale(.96),normal], carry:[slide(12,0),normal], reserve:[{clipPath:'inset(0 65% 0 0)'},{clipPath:'inset(0)'}],
  due:[normal,scale(1.025),normal], delta:[slide(0,-7),normal], transfer:[slide(-12,0),normal],
  compare:[slide(0,12),normal], paid:[scale(1.09),normal], release:[slide(8,-8),normal],
  undo:[slide(0,-10),normal], personal:[slide(0,6),normal], savings:[scale(.99),normal],
  split:[{clipPath:'inset(0 45% 0 45%)'},{clipPath:'inset(0)'}], emergency:[slide(9,0),normal],
  milestone:[scale(.82),scale(1.03),normal], cap:[{transform:'scaleX(.4)'},{transform:'scaleX(1)'}],
  free:[slide(0,-4),normal], preset:[slide(14,0),normal], mode:[{opacity:.75,transform:'translateX(-4px)'},normal],
  extra:[slide(-8,0),normal], quick:[slide(0,16),normal], next:[fade,normal],
  explanation:[slide(0,4),normal], repeat:[{outlineOffset:'5px'},{outlineOffset:'0'}],
  simulator:[{transform:'scaleX(.94)'},{transform:'scaleX(1)'}], progress:[{transform:'scaleY(.55)'},{transform:'scaleY(1)'}],
  pause:[{opacity:.65,transform:'translateY(3px)'},normal], closePeriod:[slide(0,10),normal],
  history:[slide(0,5),normal], reduced:[{opacity:.8},normal],
  sheet:[slide(0,8),normal], route:[{opacity:.87,transform:'translateY(3px)'},normal]
};

export function animateMoni(element, key, options = {}) {
  if (!element?.animate || !effects[key]) return;
  const reduced = document.documentElement.dataset.motion==='reduced' || matchMedia('(prefers-reduced-motion: reduce)').matches;
  if (reduced && key!=='route' && key!=='sheet') return;
  const frames = reduced ? effects.reduced : effects[key];
  const defaults = {opacity:1,transform:'none',clipPath:'inset(0)',outlineOffset:'0px'};
  const properties = [...new Set(frames.flatMap(frame=>Object.keys(frame)))];
  const complete = frames.map(frame=>Object.fromEntries(properties.map(property=>[property,frame[property]??defaults[property]])));
  element.animate(complete,
    {duration:reduced?100:options.duration??220,easing:'cubic-bezier(.2,.7,.3,1)',delay:reduced?0:options.delay??0});
}
