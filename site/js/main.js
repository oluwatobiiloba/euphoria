import { PLAYERS, CONTROLS } from './players.js';
import { Scene } from './scene.js';
import { music, moment, isSettled } from './music.js';
import { soundOut } from './sounds.js';
import { lightOutside, city } from './sun.js';

const $ = id => document.getElementById(id);
const clamp = value => Math.min(1, Math.max(0, value));
const LABELS = { play: 'Play or pause', next: 'Next track', previous: 'Previous track', louder: 'Volume up', quieter: 'Volume down', seek: 'Position in track', position: 'Position in track', volume: 'Volume' };
const LIGHTS = { day: 'daytime', dusk: 'dusk', night: 'night' };
const scenes = [];
let hasPlayed = false;

// Controls

const actions = {
  play: () => music.toggle(), next: () => music.skip(1), previous: () => music.skip(-1),
  louder: () => music.setVolume(music.volume + .1), quieter: () => music.setVolume(music.volume - .1),
};

function addControl(control, player, invites) {
  const isSlider = ['seek', 'position', 'volume'].includes(control.kind), element = document.createElement(isSlider ? 'div' : 'button');
  element.className = 'control';
  element.setAttribute('aria-label', control.kind == 'jump' ? `Jump to ${Math.round(control.to * 100)}%` : LABELS[control.kind]);
  if (!isSlider) {
    element.type = 'button';
    element.addEventListener('click', () => {
      soundOut(control, player, music.isPlaying);
      control.kind == 'jump' ? music.seek(control.to) : actions[control.kind]();
    });
    if (control.kind == 'play' && invites && !hasPlayed) element.classList.add('invites');
    return element;
  }
  const isVolume = control.kind == 'volume', value = () => isVolume ? music.volume : music.position / music.now.duration;
  const set = share => isVolume ? music.setVolume(share) : music.seek(share);
  Object.entries({ role: 'slider', tabindex: 0, 'aria-valuemin': 0, 'aria-valuemax': 100 }).forEach(([name, text]) => element.setAttribute(name, text));
  element.tell = () => element.setAttribute('aria-valuenow', Math.round(value() * 100));
  element.tell();
  element.addEventListener('keydown', event => {
    const by = { ArrowRight: .05, ArrowUp: .05, ArrowLeft: -.05, ArrowDown: -.05 }[event.key];
    if (!by) return;
    event.preventDefault();
    set(clamp(value() + by));
  });
  element.addEventListener('pointerdown', event => {
    element.setPointerCapture(event.pointerId);
    const box = element.getBoundingClientRect(), x = box.x + box.width / 2, y = box.y + box.height / 2;
    const angle = e => Math.atan2(e.clientY - y, e.clientX - x) * 180 / Math.PI;
    const along = e => set(clamp((e.clientX - box.x) / box.width));
    let last = angle(event), share = value();
    if (control.kind == 'seek') along(event);
    element.onpointermove = e => {
      if (control.kind == 'seek') return along(e);
      const turned = ((angle(e) - last + 540) % 360) - 180;
      last = angle(e);
      set(share = clamp(share + turned / (isVolume ? 270 : 1080)));
    };
    element.onpointerup = element.onpointercancel = () => {
      element.onpointermove = element.onpointerup = element.onpointercancel = null;
      soundOut(control, player, music.isPlaying);
    };
  });
  return element;
}

function layOut(holder, scene) {
  const [x, y, w, h] = scene.view;
  for (const element of holder.children) {
    const { rect, radius } = element.control;
    element.hidden = rect[0] + rect[2] / 2 < x || rect[0] + rect[2] / 2 > x + w || rect[1] + rect[3] / 2 < y || rect[1] + rect[3] / 2 > y + h;
    const [left, top, width, height] = [rect[0] - x, rect[1] - y, rect[2], rect[3]].map(length => length * scene.scale + 'px');
    Object.assign(element.style, { left, top, width, height, borderRadius: radius * scene.scale + 'px' });
  }
}

function addScene(frame, { isPlayable = false, invites = false } = {}) {
  const scene = new Scene(frame.querySelector('canvas'), { crop: frame.dataset.crop?.split(',').map(Number) });
  scenes.push(scene);
  if (!isPlayable) return scene;
  const holder = document.createElement('div');
  frame.append(holder);
  scene.onshow = look => {
    if (holder.dataset.player != look.player) {
      holder.dataset.player = look.player;
      holder.replaceChildren(...CONTROLS[look.player].map(control => Object.assign(addControl(control, look.player, invites), { control })));
    }
    if (!frame.dataset.player) scene.canvas.setAttribute('aria-label', `${PLAYERS[look.player].finishes[look.finish][0]} ${PLAYERS[look.player].name}, in its room`);
    layOut(holder, scene);
  };
  scene.onresize = () => { if (scene.look) layOut(holder, scene); };
  return scene;
}

music.listeners.add(() => {
  for (const scene of scenes) scene.dirty = true;
  for (const slider of document.querySelectorAll('.control[role=slider]')) slider.tell();
  if (music.isPlaying && !hasPlayed) {
    hasPlayed = true;
    document.querySelectorAll('.invites').forEach(key => key.classList.remove('invites'));
  }
});

// The first scene, and its choices

const hero = addScene($('hero-scene'), { isPlayable: true, invites: true });
const finishes = Object.fromEntries(Object.keys(PLAYERS).map(player => [player, { boom: 1, tele: 1 }[player] ?? 0]));
let player = 'boom', chosenLight = 'auto', outside = lightOutside();

function showHero() {
  const light = chosenLight == 'auto' ? outside : chosenLight, wall = PLAYERS[player].paint;
  const paint = { day: wall, dusk: `color-mix(in oklab, ${wall}, #7a2a10 24%)`, night: `color-mix(in oklab, ${wall}, #120805 48%)` }[light];
  document.querySelector('.hero').style.setProperty('--paint', paint);
  hero.show({ player, finish: finishes[player], light });
}

function showFinishes() {
  const { name, finishes: all } = PLAYERS[player], list = $('finishes'), output = document.createElement('output');
  output.textContent = `${all[finishes[player]][0]} ${name}`;
  list.replaceChildren(list.firstElementChild, ...all.map(([finish, colour], index) => {
    const label = document.createElement('label');
    label.innerHTML = `<input type="radio" name="finish" aria-label="${finish}" ${index == finishes[player] ? 'checked' : ''}><i style="--finish:${colour}"></i>`;
    label.title = finish;
    label.firstChild.addEventListener('change', () => { finishes[player] = index; output.textContent = `${finish} ${name}`; showHero(); });
    return label;
  }), output);
}

for (const [id, { name, width }] of Object.entries(PLAYERS)) {
  const label = document.createElement('label');
  label.innerHTML = `<input type="radio" name="player" ${id == player ? 'checked' : ''}><img src="pictures/${id}-cutout.avif" alt="" width="${width}" height="300"><span>${name}</span>`;
  label.firstChild.addEventListener('change', () => { player = id; showFinishes(); showHero(); });
  $('players').append(label);
}
$('lights').addEventListener('change', event => { chosenLight = event.target.value; showHero(); });
showFinishes();
showHero();

// The other scenes

const childhood = addScene($('childhood-scene'), { isPlayable: true });
const others = [...document.querySelectorAll('.scene[data-player]')].map(frame => [addScene(frame, { isPlayable: !frame.closest('.day') }), frame.dataset]);

function showOthers() {
  const [player, finish] = document.querySelector('[name=childhood]:checked').value.split('-');
  childhood.show({ player, finish, light: outside });
  for (const [scene, { player, finish, light }] of others) scene.show({ player, finish, light: light ?? 'day' });
}
$('childhood').addEventListener('change', showOthers);

function tellTime() {
  const now = new Date();
  $('date').textContent = now.toLocaleDateString('en', { weekday: 'long', month: 'long', day: 'numeric' });
  $('time').textContent = now.toLocaleTimeString('en', { hour: 'numeric', minute: '2-digit' }).replace(/ ?[AP]M/, '');
  $('outside').textContent = `Right now it’s ${LIGHTS[outside]}${city ? ` in ${city}` : ' where you are'}.`;
  document.querySelectorAll('.day figure').forEach(figure => figure.classList.toggle('now', figure.dataset.light == outside));
}
tellTime();
showOthers();
setInterval(() => {
  const light = lightOutside();
  if (light != outside) { outside = light; showHero(); showOthers(); }
  tellTime();
}, 10000);

// Thirty pictures a second while something moves, and none while nothing does

let last = 0;
function frame(now) {
  requestAnimationFrame(frame);
  if (now - last < 32) return;
  const elapsed = Math.min(.1, (now - last) / 1000), wasSettled = isSettled(), current = moment(elapsed);
  last = now;
  for (const scene of scenes) if (scene.isVisible && (!wasSettled || scene.isRestless)) scene.draw(current, elapsed);
}
document.fonts.load('20px VT323').then(() => Promise.all(['600 20px Caveat', '400 20px "Familjen Grotesk"', '700 20px "Familjen Grotesk"'].map(font => document.fonts.load(font)))).finally(() => requestAnimationFrame(frame));
