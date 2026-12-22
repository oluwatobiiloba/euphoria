// Draws a player in its room on a canvas, the way EuphoriaKit's PlayerScene does on the wallpaper: the picture
// first, then every moving part over it, in the picture's own coordinates.
import { build, depth, place, box } from './players.js';

const ROOM = [-120, -60, 1040, 660];
const FONTS = { display: ['400', 'VT323'], hand: ['600', 'Caveat'], print: ['400', 'Familjen Grotesk'], bold: ['700', 'Familjen Grotesk'] };
const FULL = Math.PI * 2;

const pictures = new Map();
function load(name) {
  if (!pictures.has(name)) {
    const image = new Image();
    image.src = `pictures/${name}.avif`;
    pictures.set(name, image.decode().then(() => image, error => { pictures.delete(name); throw error; }));
  }
  return pictures.get(name);
}

// Loaded whole, because Safari won't play a video from a server that can't send it in parts.
const films = new Map();
function loadFilm(source) {
  if (!films.has(source)) films.set(source, fetch(source).then(answer => answer.ok ? answer.blob() : Promise.reject(answer.status)).then(URL.createObjectURL));
  return films.get(source);
}

export function surface(width, height) {
  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.ceil(width));
  canvas.height = Math.max(1, Math.ceil(height));
  return canvas;
}

export class Pen {
  constructor(ctx, unit) { this.ctx = ctx; this.unit = unit; }
  path([x, y, w, h], radius = 0) {
    this.ctx.beginPath();
    this.ctx.roundRect(x, y, Math.max(0, w), Math.max(0, h), Math.max(0, Math.min(radius, w / 2, h / 2)));
  }
  fill(rect, colour, radius = 0) { this.path(rect, radius); this.ctx.fillStyle = colour; this.ctx.fill(); }
  circle(x, y, r, colour) { this.ctx.beginPath(); this.ctx.arc(x, y, r, 0, FULL); this.ctx.fillStyle = colour; this.ctx.fill(); }
  clipped(rect, radius, draw) { this.ctx.save(); this.path(rect, radius); this.ctx.clip(); draw(); this.ctx.restore(); }
  gradient(rect, stops) {
    const g = this.ctx.createLinearGradient(0, rect[1], 0, rect[1] + rect[3]);
    for (const [at, colour] of stops) g.addColorStop(at, colour);
    this.fill(rect, g);
  }
  /** From the middle of `rect` to its edges. */
  glow(rect, stops, radius = 0, centre = .5) {
    const [x, y, w, h] = rect;
    this.clipped(rect, radius, () => {
      this.ctx.translate(x, y);
      this.ctx.scale(w, h);
      const g = this.ctx.createRadialGradient(.5, centre, 0, .5, centre, .5);
      for (const [at, colour] of stops) g.addColorStop(at, colour);
      this.ctx.fillStyle = g;
      this.ctx.fillRect(0, 0, 1, 1);
    });
  }
  /** Fills `rect` with a square picture. */
  image(image, [x, y, w, h], radius = 0) {
    const size = Math.max(w, h);
    this.clipped([x, y, w, h], radius, () => {
      this.ctx.imageSmoothingQuality = 'high';
      this.ctx.drawImage(image, x + (w - size) / 2, y + (h - size) / 2, size, size);
    });
  }
  /** `y` is the line the letters stand on. */
  text(text, x, y, size, face, colour, align = 'left', glowing = false) {
    const [weight, family] = FONTS[face], { ctx } = this;
    ctx.save();
    ctx.font = `${weight} ${size}px "${family}"`;
    ctx.textAlign = align;
    ctx.fillStyle = colour;
    if (glowing) { ctx.shadowColor = colour.slice(0, 7) + 'b3'; ctx.shadowBlur = 6 * this.unit; }
    ctx.fillText(text, x, y);
    ctx.restore();
  }
}

export class Scene {
  /** `crop` is the part of the room to show. Without one, the scene covers its canvas as the wallpaper covers a screen. */
  constructor(canvas, { crop = null } = {}) {
    this.canvas = canvas;
    this.ctx = canvas.getContext('2d');
    this.crop = crop;
    this.parts = [];
    this.dirty = true;
    this.isVisible = false;
    this.onshow = () => {};
    this.onresize = () => {};
    new ResizeObserver(() => this.resize()).observe(canvas);
    new IntersectionObserver(([entry]) => {
      this.isVisible = entry.isIntersecting;
      this.dirty = true;
      if (entry.isIntersecting && this.wanted) this.show(this.wanted);
      this.playFilm();
    }, { rootMargin: '300px' }).observe(canvas);
  }

  resize() {
    const { clientWidth: w, clientHeight: h } = this.canvas;
    if (!w || !h) return;
    const sharp = Math.min(2, devicePixelRatio || 1);
    this.canvas.width = Math.round(w * sharp);
    this.canvas.height = Math.round(h * sharp);
    const [x, y, width, height] = this.crop ?? ROOM, aspect = w / h;
    const vw = Math.min(width, height * aspect), vh = vw / aspect;
    // Keeps a little more of the table than of the wall, as the wallpaper does.
    this.view = [x + (width - vw) / 2, y + (height - vh) * (this.crop ? .5 : .6), vw, vh];
    this.zoom = this.canvas.width / vw;
    this.scale = w / vw;
    if (this.look) this.rebuild();
    this.onresize();
  }

  /** Changes to another player, finish or light once its picture has loaded. Waits until the scene is near the screen. */
  async show(look) {
    this.wanted = look;
    if (!this.isVisible) return;
    if (!this.view) this.resize();
    if (!this.view) return;
    const width = this.zoom * 1040 > 1500 ? 2600 : 1248;
    const photo = await load(`${look.player}-${look.finish}-${look.light}-${width}`);
    if (this.wanted != look || this.photo == photo) return;
    this.fade();
    this.photo = photo;
    this.look = look;
    this.rebuild();
    this.onshow(look);
  }

  /** Leaves what was showing on top for a moment, fading out. */
  fade() {
    if (!this.look || matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    const old = surface(this.canvas.width, this.canvas.height);
    old.getContext('2d').drawImage(this.canvas, 0, 0);
    old.className = 'fading';
    old.setAttribute('aria-hidden', 'true');
    this.canvas.after(old);
    old.addEventListener('animationend', () => old.remove());
  }

  rebuild() {
    this.video?.pause();
    this.video = null;
    this.parts = [];
    this.lamps = [];
    build(this, this.look);
    this.dirty = true;
    this.playFilm();
  }

  playFilm() {
    if (!this.video) return;
    if (this.isVisible && !matchMedia('(prefers-reduced-motion: reduce)').matches) this.video.play().catch(() => {});
    else this.video.pause();
  }

  get isRestless() { return this.dirty || !!(this.video && !this.video.paused) || this.lamps?.some(lamp => lamp.moving); }

  draw(moment, elapsed) {
    if (!this.photo || !this.view) return;
    const { ctx, zoom, view: [x, y, w, h] } = this;
    this.elapsed = elapsed;
    ctx.setTransform(zoom, 0, 0, zoom, -x * zoom, -y * zoom);
    ctx.imageSmoothingQuality = 'high';
    this.piece(ctx, [x, y, w, h]);
    for (const part of this.parts) { ctx.save(); part(moment); ctx.restore(); }
    this.dirty = false;
  }

  /** Copies part of the picture to where it is. */
  piece(ctx, [x, y, w, h]) {
    const k = this.photo.naturalWidth / 1040;
    ctx.drawImage(this.photo, (x + 120) * k, (y + 60) * k, w * k, h * k, x, y, w, h);
  }

  averageColour([x, y, w, h]) {
    const k = this.photo.naturalWidth / 1040, small = surface(8, 8), ctx = small.getContext('2d', { willReadFrequently: true }), sum = [0, 0, 0];
    ctx.drawImage(this.photo, (x + 120) * k, (y + 60) * k, w * k, h * k, 0, 0, 8, 8);
    const pixels = ctx.getImageData(0, 0, 8, 8).data;
    for (let i = 0; i < 256; i += 4) for (let c = 0; c < 3; c++) sum[c] += pixels[i + c] / 64;
    return `rgb(${sum.map(Math.round)})`;
  }

  // The kinds of part. Positions are at the part's own depth: 0 is the player's face, and further back is positive.

  at(d) { const t = depth(d); this.ctx.transform(t.k, 0, 0, t.k, t.x, t.y); }

  /** A drawing kept until `key` changes, blended as a whole with what is under it. */
  display(rect, { depth: d = 0, blend, key }, draw) {
    const unit = this.zoom * depth(d).k, kept = surface(rect[2] * unit, rect[3] * unit), ctx = kept.getContext('2d');
    let shown;
    this.parts.push(moment => {
      const now = key(moment);
      if (now !== shown) {
        shown = now;
        ctx.setTransform(1, 0, 0, 1, 0, 0);
        ctx.clearRect(0, 0, kept.width, kept.height);
        ctx.setTransform(kept.width / rect[2], 0, 0, kept.height / rect[3], -rect[0] * kept.width / rect[2], -rect[1] * kept.height / rect[3]);
        ctx.save();
        draw(new Pen(ctx, unit), moment);
        ctx.restore();
      }
      this.at(d);
      if (blend) this.ctx.globalCompositeOperation = blend;
      this.ctx.drawImage(kept, ...rect);
    });
  }

  /** Comes on while music plays. At night it never goes out completely. */
  lamp(rect, d, draw) {
    const rest = this.look.light == 'night' ? .25 : 0, lamp = { level: rest, moving: false };
    this.lamps.push(lamp);
    this.parts.push(moment => {
      const goal = moment.isPlaying ? 1 : rest;
      lamp.level += (goal - lamp.level) * Math.min(1, this.elapsed * 6);
      lamp.moving = Math.abs(goal - lamp.level) > .01;
      if (!lamp.moving) lamp.level = goal;
      if (!lamp.level) return;
      this.at(d);
      this.ctx.globalCompositeOperation = 'screen';
      this.ctx.globalAlpha = lamp.level;
      draw(new Pen(this.ctx, this.zoom));
    });
  }

  /** Swells with the beat. */
  pulse(d, draw) {
    this.parts.push(({ levels }) => {
      if (levels[1] < .004) return;
      this.at(d);
      this.ctx.globalCompositeOperation = 'screen';
      this.ctx.globalAlpha = .3 + .7 * levels[1];
      draw(new Pen(this.ctx, this.zoom));
    });
  }

  flare(strength, draw) {
    this.parts.push(({ levels }) => { this.ctx.globalAlpha = strength * levels[1]; draw(new Pen(this.ctx, this.zoom)); });
  }

  film(source, rect) {
    const video = document.createElement('video');
    Object.assign(video, { muted: true, loop: true, playsInline: true, preload: 'auto' });
    video.addEventListener('loadeddata', () => { this.dirty = true; });
    this.video = video;
    loadFilm(source).then(url => { video.src = url; this.playFilm(); }).catch(() => films.delete(source)); // without it, the fire is out
    this.parts.push(() => { if (video.readyState > 1) this.ctx.drawImage(video, ...rect); });
  }

  turned(x, y, angle, draw) {
    this.ctx.translate(x, y);
    this.ctx.rotate(angle);
    this.ctx.translate(-x, -y);
    draw(new Pen(this.ctx, this.zoom));
  }

  /** Goes three quarters of the way round over the length of the track. */
  hand(x, y, d, draw) { this.parts.push(m => { this.at(d); this.turned(x, y, (270 * m.progress - 135) * FULL / 360, draw); }); }

  /** The volume knob turns through 270°, the position knob three times round per track. */
  knob(kind, x, y, r, d, draw) {
    this.parts.push(m => { this.at(d); this.turned(x, y, (kind == 'volume' ? 270 * m.volume - 135 : 1080 * m.progress) * FULL / 360, draw); });
  }

  slider(distance, d, draw) { this.parts.push(m => { this.at(d); this.ctx.translate(distance * m.progress, 0); draw(new Pen(this.ctx, this.zoom)); }); }

  bar([x, y, w, h], colour) { this.parts.push(m => new Pen(this.ctx, this.zoom).fill([x, y, w * m.progress, h], colour, h / 2)); }

  /** A round piece of the picture, turned or scaled in place. */
  roundPiece(x, y, r, d, change) {
    const [px, py, size] = place(box(x, y, r), d), cx = px + size / 2, cy = py + size / 2;
    this.parts.push(moment => {
      this.ctx.beginPath();
      this.ctx.arc(cx, cy, size / 2, 0, FULL);
      this.ctx.clip();
      this.ctx.translate(cx, cy);
      change(moment);
      this.ctx.translate(-cx, -cy);
      this.piece(this.ctx, [px, py, size, size]);
    });
  }

  reel(x, y, r, d) { this.roundPiece(x, y, r, d, m => this.ctx.rotate(m.turn)); }
  cone(x, y, r, d) { this.roundPiece(x, y, r * .79, d, m => { const k = 1 + .022 * m.levels[1]; this.ctx.scale(k, k); }); }

  /** A row of bars that grow upwards. */
  equaliser(rect, bars, spacing, width, d, draw) {
    const unit = this.zoom * depth(d).k, full = surface(rect[2] * unit, rect[3] * unit), ctx = full.getContext('2d'), kx = full.width / rect[2], ky = full.height / rect[3];
    ctx.setTransform(kx, 0, 0, ky, -rect[0] * kx, -rect[1] * ky);
    draw(new Pen(ctx, unit));
    this.parts.push(({ levels }) => {
      this.at(d);
      this.ctx.globalCompositeOperation = 'screen';
      for (let i = 0; i < bars; i++) {
        const h = Math.max(2, rect[3] * levels[i]);
        this.ctx.drawImage(full, i * spacing * kx, (rect[3] - h) * ky, width * kx, h * ky, rect[0] + i * spacing, rect[1] + rect[3] - h, width, h);
      }
    });
  }

  needle(face, x, y, length, channel, d) {
    this.parts.push(({ levels }) => {
      const level = levels[1 + channel] * .55 + levels[5 + channel * 2] * .45, pen = new Pen(this.ctx, this.zoom);
      this.at(d);
      pen.path(face, 4);
      this.ctx.clip();
      this.turned(x, y, (88 * level - 46) * FULL / 360, pen => {
        pen.fill([x + 2, y - length + 1, 2, length], '#3a240859');
        pen.fill([x - .75, y - length, 1.5, length], '#120a06');
      });
    });
  }

  /** The artwork as a record's label, in the light of the room. */
  label(r, frame, unit, hole) {
    const disc = surface(2 * r * unit, 2 * r * unit), ctx = disc.getContext('2d'), tint = this.averageColour(frame);
    let shown;
    return moment => {
      if (shown !== moment.track) {
        shown = moment.track;
        const pen = new Pen(ctx, unit);
        ctx.setTransform(disc.width / 2 / r, 0, 0, disc.height / 2 / r, disc.width / 2, disc.height / 2);
        ctx.globalCompositeOperation = 'source-over';
        ctx.clearRect(-r, -r, 2 * r, 2 * r);
        pen.image(moment.artwork, box(0, 0, r), r);
        hole(pen);
        ctx.globalCompositeOperation = 'multiply';
        pen.circle(0, 0, r, tint);
      }
      return disc;
    };
  }

  /** A record lying flat, seen from the front. `squash` is its height over its width. */
  platter(x, y, r, squash, d) {
    const [fx, fy, w, h] = place(box(x, y, r), d);
    const label = this.label(r, [fx + w * .1, fy + h * (1 - squash * .6) / 2, w * .8, h * squash * .6], this.zoom * depth(d).k, pen => pen.circle(0, 0, r * .09, '#111111'));
    this.parts.push(m => { this.at(d); this.ctx.translate(x, y); this.ctx.scale(1, squash); this.ctx.rotate(m.turn); this.ctx.drawImage(label(m), -r, -r, 2 * r, 2 * r); });
  }

  /** A record standing in its sleeve, which hides everything left of `edge`. */
  record(x, y, r, d, edge) {
    const frame = place(box(x, y, r), d);
    const label = this.label(r, frame, this.zoom * depth(d).k, pen => { pen.circle(0, 0, 14, '#ffffffd9'); pen.circle(0, 0, 2.4, '#111111'); });
    this.parts.push(m => {
      const left = Math.max(edge, frame[0]);
      this.ctx.beginPath();
      this.ctx.rect(left, frame[1], frame[0] + frame[2] - left, frame[3]);
      this.ctx.clip();
      this.at(d);
      this.ctx.translate(x, y);
      this.ctx.rotate(m.turn);
      this.ctx.drawImage(label(m), -r, -r, 2 * r, 2 * r);
    });
  }
}
