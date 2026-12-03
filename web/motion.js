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

export function motionAllowed() {
  return document.documentElement.dataset.motion !== 'reduced' && !matchMedia('(prefers-reduced-motion: reduce)').matches;
}

export function rollAmount(element, amount, format, duration = 480) {
  if (!element || !motionAllowed()) return;
  const text = element.textContent;
  element.setAttribute('aria-label',text);
  let first;
  const frame = time => {
    if (!element.isConnected) return;
    if (first===undefined) first=time;
    const fraction = Math.min(1,(time-first)/duration);
    element.textContent = fraction===1 ? text : format(Math.round(amount*(1-(1-fraction)**3)));
    if (fraction<1) requestAnimationFrame(frame);
  };
  requestAnimationFrame(frame);
}

export function revealLedger(container) {
  if (!container || !motionAllowed()) return;
  container.querySelectorAll('.allocation-row,.goal-secondary,.guide-card').forEach((row,index)=>{
    const delay=Math.min(index,7)*48;
    animateMoni(row,'route',{duration:300,delay});
    if (row.classList.contains('is-short') && row.animate) {
      row.animate([{boxShadow:'0 4px 16px #d89e4520'},{boxShadow:'0 1px 16px #d89e4560'},
        {boxShadow:'0 4px 16px #d89e4520'}],{duration:850,delay:delay+100,easing:'ease-in-out'});
    }
  });
  container.querySelectorAll('.goal-track > span').forEach(bar=>{
    bar.animate([{transform:'scaleX(0)'},{transform:'scaleX(1)'}],{duration:530,easing:'cubic-bezier(.16,1,.3,1)'});
  });
}

export function celebrate(element) {
  if (!element || !motionAllowed() || !element.animate) return;
  const colors=['#168574','#58bb9d','#e6ad49','#6d60af','#589ac4'];
  for (let index=0;index<18;index++) {
    const particle=document.createElement('span');
    const angle=index/18*Math.PI*2;
    const x=Math.cos(angle)*(38+index%4*17);
    const y=Math.sin(angle)*(27+index%4*13);
    particle.className='guide-particle';
    particle.setAttribute('aria-hidden','true');
    particle.style.background=colors[index%colors.length];
    element.append(particle);
    const animation=particle.animate([
      {transform:'translate(0,0) rotate(0deg)',opacity:0},
      {transform:`translate(${x}px,${y}px) rotate(${index*27}deg)`,opacity:.95,offset:.55},
      {transform:`translate(${x}px,${y+36}px) rotate(${index*38}deg)`,opacity:0}
    ],{duration:720+(index%4)*50,easing:'ease-out'});
    animation.onfinish=()=>particle.remove();
    animation.oncancel=()=>particle.remove();
  }
}
