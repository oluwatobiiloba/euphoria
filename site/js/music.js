// The sample music: three short pieces played by the browser itself, so there are no recordings to load or license.
// It also keeps what the players show, in the same form as the app.
import { surface, Pen } from './scene.js';

const TRACKS = [
  { title: 'Late Bus Home', artist: 'Paper Lanterns', tempo: 80, bars: 28, play: lateBus },
  { title: 'Harmattan Morning', artist: 'The Enamel Cups', tempo: 114, bars: 40, play: harmattan },
  { title: 'Rewind It with a Pencil', artist: 'Side B', tempo: 104, bars: 36, play: pencil },
];
for (const track of TRACKS) { track.step = 60 / track.tempo / 4; track.duration = track.bars * 16 * track.step; }

const hertz = note => 440 * 2 ** ((note - 69) / 12);
let audio, noise, room;
const strings = new Map();

function start() {
  if (audio) return;
  audio = new AudioContext();
  noise = audio.createBuffer(1, audio.sampleRate, audio.sampleRate);
  const data = noise.getChannelData(0);
  for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
  // Everything goes through what a small speaker lets past.
  room = audio.createGain();
  const low = new BiquadFilterNode(audio, { type: 'highpass', frequency: 75 }), high = new BiquadFilterNode(audio, { type: 'lowpass', frequency: 6500 });
  room.connect(low).connect(high).connect(new DynamicsCompressorNode(audio, { threshold: -16, ratio: 3 })).connect(new GainNode(audio, { gain: .7 })).connect(audio.destination);
}

/** The browser lets a page make sound once it is clicked. */
export function speaker() {
  start();
  audio.resume();
  return audio;
}

// Instruments. Each plays one note into `out` at a time and is gone when it has died away.

function envelope(out, at, peak, attack, length) {
  const gain = new GainNode(audio, { gain: 0 });
  gain.gain.setValueAtTime(0, at);
  gain.gain.linearRampToValueAtTime(peak, at + attack);
  gain.gain.exponentialRampToValueAtTime(.0001, at + length);
  gain.connect(out);
  return gain;
}

function tone(out, type, frequency, at, peak, attack, length, detune = 0) {
  const voice = new OscillatorNode(audio, { type, frequency, detune });
  voice.connect(envelope(out, at, peak, attack, length));
  voice.start(at);
  voice.stop(at + length);
  return voice;
}

function electricPiano(out, note, at, peak, length) {
  const f = hertz(note), voice = tone(out, 'sine', f, at, peak, .006, length);
  const bell = new OscillatorNode(audio, { frequency: f * 2 }), amount = new GainNode(audio, { gain: 0 });
  amount.gain.setValueAtTime(f * 1.1, at);
  amount.gain.exponentialRampToValueAtTime(f * .05, at + length * .6);
  bell.connect(amount).connect(voice.frequency);
  bell.start(at);
  bell.stop(at + length);
}

/** A plucked string: a burst of noise going round a loop that wears it down (Karplus and Strong's method). */
function string(out, note, at, peak) {
  if (!strings.has(note)) {
    const rate = audio.sampleRate, period = Math.round(rate / hertz(note)), buffer = audio.createBuffer(1, rate * 1.4, rate), data = buffer.getChannelData(0);
    for (let i = 0; i < period; i++) data[i] = Math.random() * 2 - 1;
    for (let pass = 0; pass < 2; pass++) for (let i = 1; i < period; i++) data[i] = (data[i] + data[i - 1]) / 2; // a softer pick
    for (let i = period + 1; i < data.length; i++) data[i] = .497 * (data[i - period] + data[i - period - 1]);
    strings.set(note, buffer);
  }
  const voice = new AudioBufferSourceNode(audio, { buffer: strings.get(note) });
  voice.connect(new GainNode(audio, { gain: peak })).connect(out);
  voice.start(at);
}

function bass(out, note, at, length, peak = .34) { tone(out, 'triangle', hertz(note), at, peak, .008, length); }

function kick(out, at, peak = .7) {
  const voice = tone(out, 'sine', 120, at, peak, .002, .24);
  voice.frequency.setValueAtTime(130, at);
  voice.frequency.exponentialRampToValueAtTime(46, at + .1);
}

function hiss(out, at, peak, length, type, frequency) {
  const voice = new AudioBufferSourceNode(audio, { buffer: noise });
  voice.connect(new BiquadFilterNode(audio, { type, frequency, Q: .8 })).connect(envelope(out, at, peak, .001, length));
  voice.start(at, Math.random() * .5, length);
}
const snare = (out, at, peak = .3) => hiss(out, at, peak, .17, 'bandpass', 1900);
const hat = (out, at, peak = .08) => hiss(out, at, peak, .05, 'highpass', 6000);
const shaker = (out, at, peak = .05) => hiss(out, at, peak, .07, 'bandpass', 5200);
const block = (out, at, peak = .11) => tone(out, 'sine', 1480, at, peak, .001, .06);

// The pieces. Each is asked what happens on one sixteenth note, so it can start from anywhere.

function lateBus(out, step, at, length) {
  const beat = step % 16, bar = step / 16 | 0, late = step % 2 ? length * .24 : 0; // a lazy swing
  const [root, ...chord] = [[38, 60, 64, 65, 69], [43, 59, 64, 65, 69], [36, 59, 62, 64, 67], [45, 60, 64, 67, 71]][bar % 4];
  if (beat == 0 || beat == 10) chord.forEach((note, i) => electricPiano(out, note, at + i * .012, beat ? .05 : .085, beat ? 1 : 2.2));
  if (beat == 0 || beat == 7 || beat == 10) bass(out, beat == 7 ? root + 12 : root, at + late, length * 3.4);
  if (bar % 8 > 3) { const note = [76, 0, 74, 0, 72, 0, 0, 69][beat / 2 % 8]; if (beat % 2 == 0 && note && bar % 2) electricPiano(out, note, at, .07, .9); }
  if (bar > 1) {
    if (beat == 0 || beat == 7 || beat == 10) kick(out, at + late, .5);
    if (beat == 4 || beat == 12) snare(out, at + .012, .2);
    if (beat % 2 == 0 || beat == 15) hat(out, at + late, beat % 4 ? .035 : .055);
  }
}

function harmattan(out, step, at, length) {
  const beat = step % 16, bar = step / 16 | 0;
  const [root, a, b, c] = [[41, 65, 69, 72], [46, 65, 70, 74], [48, 64, 67, 72], [41, 65, 69, 72]][bar % 4];
  // Two guitars that fill each other's gaps, over a bell.
  const first = [c, 0, b, a, 0, b, 0, c, 0, b, a, 0, b, 0, a, 0][beat], second = [0, a + 12, 0, 0, b + 12, 0, c + 12, 0, b + 12, 0, 0, a + 12, 0, c + 12, 0, b + 12][beat];
  if (first) string(out, first, at, .42);
  if (second && bar > 3) string(out, second, at, .22);
  if (beat == 0 || beat == 6 || beat == 8 || beat == 12) bass(out, beat == 6 ? root + 7 : beat == 12 ? root + 4 : root, at, length * 2.6);
  if ([0, 3, 6, 10, 12].includes(beat) && bar > 1) block(out, at);
  shaker(out, at, beat % 4 == 2 ? .075 : .035);
  if (bar > 3) { if (beat % 8 == 0) kick(out, at, .5); if (beat == 4 || beat == 12) snare(out, at, .12); }
}

function pencil(out, step, at, length) {
  const beat = step % 16, bar = step / 16 | 0;
  const chord = [[45, 57, 60, 64], [41, 57, 60, 65], [48, 55, 60, 64], [43, 55, 59, 62]][bar % 4];
  if (beat == 0) for (const note of chord.slice(1)) for (const detune of [-7, 7]) tone(out, 'triangle', hertz(note), at, .05, .12, length * 17, detune);
  if (beat % 2 == 0) bass(out, chord[0] - (beat % 4 ? 0 : 12), at, length * 1.7, .3);
  if (bar > 1) tone(out, 'square', hertz(chord[1 + [0, 1, 2, 1][beat % 4]] + (beat % 8 > 3 ? 24 : 12)), at, .028, .004, .2);
  if (bar > 3) { if (beat % 4 == 0) kick(out, at, .55); if (beat % 8 == 4) snare(out, at, .24); if (beat % 4 == 2) hat(out, at, .07); }
}

// What is playing.

export const music = {
  track: 0, isPlaying: false, volume: .7, turn: 0, levels: new Array(16).fill(0), listeners: new Set(),
  get now() { return TRACKS[this.track]; },
  get position() { return this.isPlaying ? Math.max(0, audio.currentTime - this.began) : this.rest; },
  rest: 14, // the first song waits a little way in, so the displays have something to show

  play() {
    speaker();
    this.isPlaying = true;
    this.from(this.rest);
    this.changed();
  },
  pause() {
    this.rest = this.position;
    this.isPlaying = false;
    this.hush();
    this.changed();
  },
  toggle() { this.isPlaying ? this.pause() : this.play(); },
  skip(by) {
    const track = by < 0 && this.position > 3 ? this.track : (this.track + by + TRACKS.length) % TRACKS.length;
    this.track = track;
    this.rest = 0;
    if (this.isPlaying) this.from(0);
    this.changed();
  },
  seek(share) {
    this.rest = Math.min(.999, Math.max(0, share)) * this.now.duration;
    if (this.isPlaying) this.from(this.rest);
    this.changed();
  },
  setVolume(volume) {
    this.volume = Math.min(1, Math.max(0, volume));
    this.out?.gain.setTargetAtTime(this.volume ** 1.6, audio.currentTime, .02);
    this.changed();
  },
  changed() { for (const listener of this.listeners) listener(); },

  hush() {
    clearInterval(this.timer);
    const out = this.out;
    if (!out) return;
    this.out = null;
    out.gain.setTargetAtTime(0, audio.currentTime, .015);
    setTimeout(() => out.disconnect(), 150);
  },
  from(position) {
    this.hush();
    const out = this.out = new GainNode(audio, { gain: 0 }), { step, duration } = this.now;
    out.gain.setTargetAtTime(this.volume ** 1.6, audio.currentTime, .02);
    out.connect(room);
    this.began = audio.currentTime + .06 - position;
    let next = Math.ceil(position / step - .001);
    const schedule = () => {
      if (this.position >= duration) return this.skip(1);
      for (; next * step < duration && this.began + next * step < audio.currentTime + .25; next++) this.now.play(out, next, this.began + next * step, step);
    };
    schedule();
    this.timer = setInterval(schedule, 60);
  },
};

// What the players show.

/** The app's stand-in for the sound itself: a steady beat with some life in it. */
function beat(time) {
  const thump = Math.exp(-(time * 1.9 % 1) * 3.2);
  return music.levels.map((_, i) => Math.min(1, .2 + .5 * thump * (1 - i / 22) + .3 * Math.abs(Math.sin(time * (2.1 + i * .77) + i * 1.9) * Math.sin(time * 1.3 + i))));
}

const clock = seconds => `${Math.max(0, seconds) / 60 | 0}:${String((Math.max(0, seconds) | 0) % 60).padStart(2, '0')}`;

/** Text that is too long for its display rests for a moment, then moves past. */
function marquee(text, letters, step) {
  if (text.length <= letters) return text;
  const loop = text + '   ·   ', start = Math.max(0, step % (loop.length + 8) - 8);
  return Array.from({ length: letters }, (_, i) => loop[(start + i) % loop.length]).join('');
}

/** The app draws one of 16 sleeves for music without artwork. The same track always gets the same one. */
function sleeve(name) {
  let hash = 0;
  for (let i = 0; i < name.length; i++) hash = (hash * 31 + name.charCodeAt(i)) % 9973;
  const [a, b, c] = [['#f25c3b', '#ffd23f', '#2a1b4a'], ['#1f8a8a', '#ffe7b8', '#e2476b'], ['#2f4bc7', '#ff9f6b', '#f6efe4'], ['#e9b12b', '#22304f', '#e5482f']][hash % 4];
  const canvas = surface(600, 600), ctx = canvas.getContext('2d'), pen = new Pen(ctx, 6);
  ctx.scale(6, 6);
  pen.fill([0, 0, 100, 100], a);
  [() => {
    pen.circle(50, 58, 30, b);
    for (const y of [66, 74, 82, 90]) pen.fill([0, y - 2, 100, 4], a);
    ctx.fillStyle = c;
    ctx.fill(new Path2D('M0 100L30 62L52 100Z'));
  }, () => { pen.circle(50, 100, 50, b); pen.circle(50, 0, 50, c); pen.circle(50, 50, 11, '#ffffff'); },
  () => { for (let i = 0; i < 5; i++) pen.circle(50, 100, 90 - i * 17, [a, b, c][(i + 1) % 3]); },
  () => { pen.fill([0, 0, 50, 50], c); pen.fill([50, 50, 50, 50], c); pen.circle(75, 25, 20, b); pen.circle(25, 75, 20, b); }][hash >> 2 & 3]();
  return canvas;
}
for (const track of TRACKS) {
  track.artwork = sleeve(track.title + track.artist);
  // Out of focus: shrunk, then doubled a few times over, each of which smooths it.
  track.soft = [100, 50, 100, 200, 400].reduce((from, size) => {
    const to = surface(size, size), ctx = to.getContext('2d');
    ctx.imageSmoothingQuality = 'high';
    ctx.drawImage(from, 0, 0, size, size);
    return to;
  }, track.artwork);
}

/** Everything that decides how a scene looks at one instant. `elapsed` is the time since the last one. */
export function moment(elapsed) {
  const { now, isPlaying, volume, levels } = music, position = Math.min(now.duration, music.position), step = isPlaying ? performance.now() / 320 | 0 : 0;
  const goals = isPlaying ? beat(position) : levels.map(() => 0);
  for (let i = 0; i < 16; i++) levels[i] += (goals[i] - levels[i]) * (goals[i] > levels[i] ? .6 : .16);
  if (isPlaying) music.turn += elapsed / 2.4 * Math.PI * 2;
  return {
    isPlaying, volume, levels, turn: music.turn, track: now.title, artwork: now.artwork, soft: now.soft, progress: position / now.duration,
    elapsed: clock(position), remaining: '-' + clock(now.duration - position),
    title: letters => marquee(now.title, letters, step), artist: letters => marquee(now.artist, letters, step),
  };
}
export const isSettled = () => !music.isPlaying && music.levels.every(level => level < .004);
