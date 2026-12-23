// The noises the players themselves make: keys, a needle, the static between stations. A copy of the app's
// PlayerSounds.swift, which works them out from the way such things ring and rattle, so there are no recordings.
import { music, speaker } from './music.js';

const RATE = 44100, turn = 2 * Math.PI, made = new Map(), playing = new Map();
const LATCHES = ['tape', 'boom', 'radio', 'trans', 'hearth', 'gram'], TAPES = ['tape', 'boom'], STATIONS = ['radio', 'trans', 'hearth'];

function soundsOf({ kind, to }, player, wasPlaying) {
  const isSkip = kind == 'next' || kind == 'previous';
  if (kind == 'jump') return ['tone' + Math.round(to * 10)];
  if (kind == 'position') return STATIONS.includes(player) ? ['station'] : [];
  if (kind == 'seek' || kind == 'volume') return [];
  if (kind == 'play' && player == 'gram') return ['key', wasPlaying ? 'needleUp' : 'needleDown'];
  if (isSkip && TAPES.includes(player)) return ['key', 'wind'];
  if (isSkip && STATIONS.includes(player)) return ['key', 'station'];
  return [LATCHES.includes(player) ? 'key' : 'button'];
}

/** What is heard when `control` is used on `player`. As loud as the music, so that turning it down quiets both. */
export function soundOut(control, player, wasPlaying) {
  for (const name of soundsOf(control, player, wasPlaying)) {
    const audio = speaker();
    if (!made.has(name)) {
      const samples = make(name), buffer = audio.createBuffer(1, samples.length, RATE);
      buffer.copyToChannel(samples, 0);
      made.set(name, buffer);
    }
    playing.get(name)?.stop();
    const voice = new AudioBufferSourceNode(audio, { buffer: made.get(name) });
    voice.connect(new GainNode(audio, { gain: .7 * music.volume ** 1.6 })).connect(audio.destination);
    voice.start();
    playing.set(name, voice);
  }
}

// How each is made. Times are in seconds, and the last number is how loud the loudest moment is.

const RECIPES = {
  key: [.45, s => { // the finger's push, then the latch, both dull and wooden
    s.tap(0, .35, [[310, .018, .5], [780, .01, .3]], .004);
    s.tap(.045, .8, [[145, .045, .9], [420, .022, .6], [1130, .01, .35], [2650, .005, .2]], .006);
    s.tap(.062, .25, [[1900, .008, .4], [3300, .005, .3]], .003);
  }],
  button: [.28, s => {
    s.tap(0, .5, [[950, .007, .5], [2300, .004, .5], [4100, .002, .3]], .0018);
    s.tap(.055, .28, [[1250, .006, .5], [2900, .003, .4]], .0015);
  }],
  wind: [.4, s => {
    s.hiss(.08, .75, .16, 700, 4200, t => { // the reels gather speed, flutter, and stop
      const run = Math.min(1, t / .22);
      return run * (.72 + .28 * Math.sin(turn * (11 + 17 * run) * t)) * Math.min(1, (.75 - t) / .09);
    });
    s.whirr(.08, .75, .05, 180, 520);
    s.tap(.84, .4, [[210, .03, .7], [640, .012, .5]], .004);
  }],
  station: [.3, s => {
    s.hiss(.03, .9, .3, 350, 3200, t => Math.min(1, t / .05) * Math.min(1, (.9 - t) / .3) * (.7 + .3 * Math.sin(turn * 3.1 * t + 1) * Math.sin(turn * 7.7 * t)));
    s.whistle(.12, .5, .045); // the whine when a station is almost tuned in
  }],
  needleDown: [.4, s => {
    s.tap(.12, .7, [[62, .09, 1], [128, .05, .5], [900, .004, .25]], .004);
    s.crackle(.13, 2.6);
  }],
  needleUp: [.3, s => {
    s.crackle(0, .12);
    s.tap(.12, .45, [[85, .05, .8], [1300, .004, .4]], .005);
    s.tap(.5, .28, [[260, .02, .6], [1050, .007, .4]], .003); // the arm on its rest
  }],
};
for (let digit = 0; digit < 10; digit++) { // the two notes real phones send for a number
  const row = digit ? (digit - 1) / 3 | 0 : 3, column = digit ? (digit - 1) % 3 : 1;
  RECIPES['tone' + digit] = [.16, s => {
    for (const note of [[697, 770, 852, 941][row], [1209, 1336, 1477][column]]) {
      s.add(0, .16, t => Math.min(1, t / .004) * Math.min(1, (.16 - t) / .012) * .13 * Math.sin(turn * note * t));
    }
  }];
}

function make(name) {
  const [peak, recipe] = RECIPES[name], workshop = new Workshop();
  recipe(workshop);
  const samples = workshop.samples.slice(0, workshop.length), top = samples.reduce((most, sample) => Math.max(most, Math.abs(sample)), .0001);
  return samples.map(sample => sample / top * peak);
}

const dice = () => Math.random() * 2 - 1;

class Workshop {
  samples = new Float32Array(4 * RATE);
  length = 0;

  add(start, lasting, wave) {
    const first = start * RATE | 0, count = lasting * RATE | 0;
    this.length = Math.max(this.length, first + count);
    for (let i = 0; i < count; i++) this.samples[first + i] += wave(i / RATE, i);
  }

  /** Something struck once. Each tone has a pitch, how many seconds it takes to fade to a third, and a loudness. */
  tap(start, loudness, tones, noise) {
    for (const [pitch, fade, level] of tones) this.add(start, fade * 7, t => Math.min(1, t / .0004) * loudness * level * Math.exp(-t / fade) * Math.sin(turn * pitch * t));
    let burst = 0;
    this.add(start, noise * 7, t => loudness * .45 * Math.exp(-t / noise) * (burst = burst * .35 + dice() * .65));
  }

  /** Noise between two pitches. */
  hiss(start, lasting, loudness, low, high, shape) {
    const up = 1 - Math.exp(-turn * high / RATE), down = 1 - Math.exp(-turn * low / RATE);
    let first = 0, second = 0, floor = 0;
    this.add(start, lasting, t => {
      first += (dice() - first) * up;
      second += (first - second) * up;
      floor += (second - floor) * down;
      return loudness * 2.2 * shape(t) * (second - floor);
    });
  }

  /** A small motor that speeds up. */
  whirr(start, lasting, loudness, low, high) {
    let turned = 0;
    this.add(start, lasting, t => {
      turned += (low + (high - low) * Math.min(1, t / .3)) / RATE;
      return loudness * Math.min(1, t / .05) * Math.min(1, (lasting - t) / .09) * (Math.sin(turn * turned) + .5 * Math.sin(2 * turn * turned) + .3 * Math.sin(5 * turn * turned));
    });
  }

  whistle(start, lasting, loudness) {
    let turned = 0;
    this.add(start, lasting, t => {
      const swell = Math.sin(Math.PI * t / lasting);
      turned += (2100 - 1750 * swell) / RATE; // down through silence and up again
      return loudness * swell * Math.sin(turn * turned);
    });
  }

  /** A record before the music: a low rumble, and dust in the groove that comes round again with each turn. */
  crackle(start, lasting) {
    this.hiss(start, lasting, .05, 900, 6500, t => Math.min(1, t / .05) * Math.min(1, (lasting - t) / .6));
    for (let time = 0; time < lasting - .02; time += .012 + .09 * Math.abs(dice())) {
      const size = Math.abs(dice());
      this.tap(start + time, .05 + .22 * size ** 3 * Math.min(1, (lasting - time) / .8), [[1500 + 2600 * size, .0006, .8]], .0003);
    }
    for (let time = .3; time < lasting - .1; time += 60 / 33.33) this.tap(start + time, .2, [[1100, .0012, .8], [240, .004, .4]], .0006);
  }
}
