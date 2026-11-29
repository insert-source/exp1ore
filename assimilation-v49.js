/* Local visual corruption only. Never changes source text or game state. */
(()=>{
 const app=document.getElementById('app'), reduced=matchMedia('(prefers-reduced-motion: reduce)');
 const layer=document.createElement('div');layer.id='rt-fragments';layer.setAttribute('aria-hidden','true');document.body.append(layer);
 const pick=a=>a[Math.floor(Math.random()*a.length)], rand=(a,b)=>a+Math.random()*(b-a);
 const glyphs=Array.from('░▒▓⍰⟁⟊⌁⸸∴∷ꙮ�');
 let timer;
 function clear(){layer.replaceChildren();}
 function schedule(){clearTimeout(timer);const n=Number(document.body.dataset.assimilation)||0;timer=setTimeout(tick,[4000,4800,3500,2400,1600,1100][n]||4000);}
 function tick(){clear();const n=Number(document.body.dataset.assimilation)||0;
 if(n&&!app.hidden&&!document.hidden&&!reduced.matches&&!document.querySelector('dialog[open]')){
 const candidates=[...app.querySelectorAll('h2,.log strong,.card strong,.node,.stat,.doc-row:not(.doc-head),.notice-entry summary')].filter(el=>{const r=el.getBoundingClientRect();return r.width>20&&r.height>8&&r.top>=0&&r.bottom<=innerHeight&&r.left>=0&&r.right<=innerWidth&&el.innerText.trim()&&getComputedStyle(el).visibility==='visible';});
 const count=Math.min(candidates.length,[0,1,1,2,3,4][n]);
 for(let i=0;i<count;i++){
 const el=candidates.splice(Math.floor(Math.random()*candidates.length),1)[0],r=el.getBoundingClientRect(),s=getComputedStyle(el);
 const text=Array.from(el.innerText.trim().replace(/\s+/g,' ').slice(0,65));
 const fragment=document.createElement('span');fragment.className='rt-corrupt-fragment';
 fragment.textContent=text.map(c=>/\s/.test(c)?c:Math.random()<[0,.08,.16,.26,.38,.52][n]?pick(glyphs):c+(n>=3&&Math.random()<.22?pick(['\u0336','\u030d','\u0323','\u034f']):'')).join('');
 const w=Math.min(r.width,rand(65, n>=4?240:155));const h=Math.min(r.height,rand(12,26));
 Object.assign(fragment.style,{left:`${r.left+rand(0,Math.max(0,r.width-w))}px`,top:`${r.top+rand(0,Math.max(0,r.height-h))}px`,width:`${w}px`,height:`${h}px`,fontSize:s.fontSize,fontFamily:s.fontFamily,lineHeight:`${h}px`, '--rt-shift':`${rand(-10,10)}px`});layer.append(fragment);
 }
 setTimeout(clear, n>=4?850:600);
 }schedule();}
 new MutationObserver(()=>{clear();schedule();}).observe(document.body,{attributes:true,attributeFilter:['data-assimilation']});
 document.addEventListener('visibilitychange',()=>{clear();schedule();});window.addEventListener('resize',clear);window.addEventListener('scroll',clear,true);schedule();
})();
