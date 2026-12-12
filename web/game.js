"use strict";

const $ = selector => document.querySelector(selector);
const grids = [...document.querySelectorAll(".grid")];
const stops = [...document.querySelectorAll("#stops button")];
const slider = $("#slider");
const tray = $("#tray");
const items = [
  {
    name: "高药瓶", w: 1, h: 2, height: 3,
    art: '<svg viewBox="0 0 68 130"><g stroke="#203c40" stroke-width="3.5"><path fill="#ffa44c" d="M18 20h32v11q13 4 13 17v64q0 12-12 12H17Q5 124 5 112V48q0-12 13-17Z"/><rect x="12" y="5" width="44" height="22" rx="6" fill="#ff785e"/><path d="M21 10v11m9-11v11m9-11v11m9-11v11" stroke-width="2"/><path fill="#fff9e7" d="M5 54h58v48H5z"/></g><path d="M34 64v27M21 77h26" stroke="#ed684f" stroke-width="10"/><path d="M14 47q0-6 8-9" fill="none" stroke="#ffe8b3" stroke-width="6" stroke-linecap="round"/></svg>'
  },
  {
    name: "药板", w: 2, h: 1, height: 1,
    art: '<svg viewBox="0 0 126 66"><rect x="4" y="4" width="118" height="58" rx="10" fill="#c3d5ef" stroke="#203c40" stroke-width="3.5"/>' +
      [22,49,76,103].map(x => '<g transform="translate('+ x +' 33) rotate(24)" stroke="#203c40" stroke-width="2.5"><rect x="-10" y="-19" width="20" height="38" fill="#fffbed" rx="10"/><path fill="#ff826d" d="M-10 0h20v9a10 10 0 0 1-20 0Z"/></g>').join("") + '</svg>'
  },
  {
    name: "小药盒", w: 1, h: 1, height: 1,
    art: '<svg viewBox="0 0 66 66"><g stroke="#203c40" stroke-width="3.5"><rect x="5" y="5" width="56" height="56" rx="7" fill="#ffe086"/><path d="M5 21h56v25H5z" fill="#fffbed"/><path d="M15 13h24m-12 42h23" stroke-width="2.5"/><circle cx="33" cy="34" r="8" fill="#66cdb6"/></g></svg>'
  }
];

let selected = null, drag = null, won = false, failed = false, muted = false, audio;
const editable = () => !won && slider.value === "0";
const conflicts = () => items.filter(i => i.pos && i.height > [1,3][i.pos.side]);

function say(text, warning = false) {
  $("#message").textContent = text;
  $("#message").classList.toggle("warn",warning);
}

function paint() {
  document.querySelectorAll(".piece").forEach(node => node.remove());
  items.forEach(i => {
    i.slot.classList.toggle("used",!!i.pos);
    i.slot.classList.toggle("selected",selected === i && !i.pos);
    if (!i.pos) return;
    const piece = document.createElement("button");
    piece.className = "piece" + (selected === i ? " selected" : "");
    piece.item = i;
    piece.innerHTML = i.art;
    const {side,x,y} = i.pos;
    piece.setAttribute("aria-label",i.name + "，" + (side ? "深格" : "浅格") + " 第"+(x+1)+"列第"+(y+1)+"行");
    piece.style.cssText = "left:"+x*50+"%;top:"+y*100/3+"%;width:"+i.w*50+"%;height:"+i.h*100/3+"%";
    grids[side].append(piece);
    i.piece = piece;
  });
  $("#count").textContent = "已放入 " + items.filter(i => i.pos).length + " / 3";
}

function invalid(i,{side,x,y}) {
  if (x + i.w > 2) return side ? "超出盒子边界了" : "中间要留给盒子开合";
  if (y + i.h > 3) return "超出盒子边界了";
  if (items.some(j => i !== j && j.pos && side === j.pos.side &&
    x < j.pos.x+j.w && j.pos.x < x+i.w && y < j.pos.y+j.h && j.pos.y < y+i.h))
    return "这里已经有东西了";
  return "";
}

function place(i,pos) {
  if (!editable()) return;
  const reason = pos ? invalid(i,pos) : "";
  if (!reason) i.pos = pos;
  selected = null;
  paint();
  if (reason) say(reason,true);
  else if (items.every(j => j.pos)) say("摆好了！滑到右边，试试能不能合上。");
  else say("把剩下的物品也放进药盒吧。");
}

function choose(i) {
  if (!editable()) return;
  selected = selected === i ? null : i;
  paint();
  say(selected ? "点格子放下"+i.name+"，以左上角为准。" : "拖动物品，或先点物品再点格子。");
}

grids.forEach((grid,side) => {
  for (let y=0;y<3;y++) for (let x=0;x<2;x++) {
    const cell = document.createElement("button");
    cell.className = "cell";
    cell.setAttribute("aria-label",(side ? "深格" : "浅格")+" 第"+(x+1)+"列第"+(y+1)+"行");
    cell.onclick = () => {
      if (!editable()) return;
      if (selected) place(selected,{side,x,y});
      else say("先选一个物品吧。");
    };
    grid.append(cell);
  }
});
items.forEach(i => {
  i.slot = document.createElement("button");
  i.slot.className = "slot";
  i.slot.item = i;
  i.slot.innerHTML = i.art + "<span>"+i.name+"<small>高 "+i.height+"</small></span>";
  i.slot.setAttribute("aria-label",i.name);
  tray.append(i.slot);
});

function hit(x,y) {
  for (const [side,grid] of grids.entries()) {
    const r = grid.getBoundingClientRect();
    if (x>=r.left && x<r.right && y>=r.top && y<r.bottom)
      return {side,x:Math.floor((x-r.left)*2/r.width),y:Math.floor((y-r.top)*3/r.height)};
  }
  return null;
}
function clearPreview() {
  document.querySelectorAll(".target,.invalid").forEach(el => el.classList.remove("target","invalid"));
}
function endDrag() {
  clearPreview();
  if (drag) drag.ghost?.remove();
  drag = null;
}

document.addEventListener("pointerdown",e => {
  const origin = e.target.closest(".slot,.piece");
  if (!origin || !editable() || e.button !== 0 || drag) return;
  origin.setPointerCapture(e.pointerId);
  drag = {origin,i:origin.item,id:e.pointerId,x:e.clientX,y:e.clientY};
});
document.addEventListener("pointermove",e => {
  if (!drag || drag.id !== e.pointerId) return;
  const {i,x,y} = drag;
  if (!drag.ghost) {
    if (Math.hypot(e.clientX-x,e.clientY-y)<6) return;
    const ghost = document.createElement("div");
    ghost.className = "ghost";
    ghost.innerHTML = i.art;
    ghost.style.width = grids[0].clientWidth * i.w/2+"px";
    ghost.style.height = grids[0].clientHeight * i.h/3+"px";
    document.body.append(ghost);
    drag.ghost = ghost;
  }
  const w = grids[0].clientWidth/2;
  drag.ghost.style.left = e.clientX+(i.w-1)*w/2+"px";
  drag.ghost.style.top = e.clientY+(i.h-1)*w/2+"px";
  clearPreview();
  const p = hit(e.clientX,e.clientY);
  if (!p) return;
  const bad = invalid(i,p);
  for (let row=p.y; row<Math.min(p.y+i.h,3); row++)
    for (let col=p.x; col<Math.min(p.x+i.w,2); col++)
      grids[p.side].children[row*2+col].classList.add(bad?"invalid":"target");
});
document.addEventListener("pointerup",e => {
  if (!drag || drag.id !== e.pointerId) return;
  const {i,ghost,origin} = drag;
  endDrag();
  if (!ghost) {
    if (origin === i.slot && i.pos) place(i,null);
    else if (selected && selected !== i && origin !== i.slot) place(selected,i.pos);
    else choose(i);
    return;
  }
  const p = hit(e.clientX,e.clientY);
  const target = document.elementFromPoint(e.clientX,e.clientY);
  if (p) place(i,p);
  else if (target && tray.contains(target)) place(i,null);
  else say(target?.closest("#hinge") ? "中间要留给盒子开合" : "超出盒子边界了",true);
});
document.addEventListener("pointercancel",endDrag);
document.addEventListener("click",e => {
  if (e.detail !== 0) return;
  const el = e.target.closest(".slot,.piece");
  if (el) choose(el.item);
});

function clickSound() {
  if (muted) return;
  try {
    audio ||= new (window.AudioContext || window.webkitAudioContext)();
    audio.resume();
    for (const delay of [0,.065]) {
      const t = audio.currentTime+delay, note = audio.createOscillator(), gain = audio.createGain();
      note.frequency.value = delay ? 860 : 1240;
      gain.gain.setValueAtTime(.12,t);
      gain.gain.exponentialRampToValueAtTime(.001,t+.055);
      note.connect(gain).connect(audio.destination);
      note.start(t);
      note.stop(t+.06);
    }
  } catch { /* Visual feedback also works without audio. */ }
}

function preview(value) {
  const level = value/100;
  $("#lid").style.setProperty("--close",level);
  $("#lid").style.setProperty("--opacity",won ? 1 : .4);
  slider.style.setProperty("--level",value+"%");
  stops.forEach(stop => stop.classList.toggle("active",Number(stop.dataset.value) === value));
  document.querySelectorAll(".conflict,.guide").forEach(n => n.classList.remove("conflict","guide"));
  if (value >= 45 && !won) conflicts().forEach(i => i.piece.classList.add("conflict"));
}

function settle(value) {
  if (won) return;
  endDrag();
  selected = null;
  paint();
  let level = Math.round(value/50)*50;
  if (!level) say("拖动物品，或先点物品再点格子。");
  else if (level === 50) say(conflicts().length ? "半合预览 · 高药瓶可能会顶盖。" : "半合预览 · 展开可调整，合拢看结果。");
  else {
    const missing = items.filter(i => !i.pos);
    if (missing.length) {
      say("还没放入"+missing.map(i=>i.name).join("、")+"，展开后继续。",true);
      level = 50;
    } else if (conflicts().length) {
      failed = true;
      level = 85;
      say("高药瓶顶住了，这里太浅。展开后调整吧。",true);
    } else {
      won = true;
      say("三件物品都收好了！");
      clickSound();
    }
  }
  $("#hint").hidden = !failed || won;
  $("#win").hidden = !won;
  slider.disabled = won;
  stops.forEach(s => s.disabled = won);
  slider.value = level;
  preview(level);
}
function reset() {
  won = failed = false;
  items.forEach(i => i.pos = null);
  settle(0);
}
$("#reset").onclick = $("#again").onclick = reset;
$("#hint").onclick = () => {
  grids[1].parentElement.classList.add("guide");
  say("右侧深格有 3 档净空，试试看？");
};
$("#sound").onclick = () => {
  muted = !muted;
  $("#waves").setAttribute("d",muted ? "M16 9l6 6m0-6l-6 6" : "M16 8q4 4 0 8M19 5q7 7 0 14");
  $("#sound").setAttribute("aria-label",muted ? "开启声音" : "静音");
};
slider.oninput = () => preview(Number(slider.value));
slider.onchange = () => settle(Number(slider.value));
slider.onkeydown = e => {
  if (!["ArrowRight","ArrowUp","ArrowLeft","ArrowDown"].includes(e.key)) return;
  e.preventDefault();
  const v = Number(slider.value);
  settle(["ArrowRight","ArrowUp"].includes(e.key) ? (v < 50 ? 50 : 100) : (v > 50 ? 50 : 0));
};
stops.forEach(stop => stop.onclick = () => settle(Number(stop.dataset.value)));
reset();
