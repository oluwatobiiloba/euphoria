// The eleven players: their names, walls, cut-outs' widths, finishes, controls and moving parts. The numbers are the app's own, from
// EuphoriaKit's Players.swift and Control.swift, so what works here is what works on the wallpaper.
export const PLAYERS = {
  phone: { name: 'Phone', paint: '#5b558e', width: 248, finishes: [['Pearl', '#e9e4da'], ['Plum', '#6e3a5e'], ['Lagoon', '#2e8c97'], ['Graphite', '#3a3c42']] },
  dial: { name: 'Jog Player', paint: '#4c581f', width: 426, finishes: [['Coral', '#ef5f55'], ['Cream', '#eadfc6'], ['Mint', '#9cd3bc'], ['Navy', '#25355c']] },
  tape: { name: 'Cassette', paint: '#2d5746', width: 356, finishes: [['Blue', '#2f6fd6'], ['Yellow', '#f0c02e'], ['Silver', '#c4c8cc'], ['Red', '#d23a34']] },
  radio: { name: 'Radio', paint: '#2b5276', width: 356, finishes: [['Walnut', '#8a5632'], ['Cherry', '#7a2e1e'], ['Oak', '#c79a5e'], ['Ebony', '#241e1c']] },
  boom: { name: 'Boombox', paint: '#232d4b', width: 412, finishes: [['Silver', '#c3c6ca'], ['Red', '#d9453e'], ['Black', '#1d1d20'], ['Sky', '#7dbbe0']] },
  hifi: { name: 'Hi-Fi', paint: '#4b2b1c', width: 480, finishes: [['Teak', '#a8683a'], ['Walnut', '#6b4127'], ['White Ash', '#ddd3c2'], ['Black', '#1b1a1a']] },
  hearth: { name: 'Fireside Radio', paint: '#5a2718', width: 556, finishes: [['Walnut', '#8a5632'], ['Cherry', '#7a2e1e'], ['Oak', '#c79a5e'], ['Ebony', '#241e1c']] },
  torch: { name: 'Torch Radio', paint: '#0c5548', width: 364, finishes: [['Red', '#c5202b'], ['Blue', '#1f55b5'], ['Black', '#17181b'], ['Mustard', '#e6a21a']] },
  trans: { name: 'Transistor', paint: '#0c5548', width: 382, finishes: [['Tan', '#8f5633'], ['Dark Brown', '#3a2a22'], ['Oxblood', '#a8322a'], ['Olive', '#5a6236']] },
  tele: { name: 'Parlour TV', paint: '#0c5548', width: 306, finishes: [['Charcoal', '#33353a'], ['Wood', '#8e5a36'], ['Maroon', '#8f1f24'], ['Cream', '#d9d2c2']] },
  gram: { name: 'Radiogram', paint: '#0c5548', width: 396, finishes: [['Walnut', '#74401f'], ['Mahogany', '#5a2417'], ['Blond', '#b98a52'], ['Ebony', '#2a211c']] },
};

// Parts in front of or behind a player's face scale about one point, because the pictures have a shifted lens.
export const depth = d => { const k = 14 / (14 + d); return { k, x: 520 * (1 - k), y: -150 * (1 - k) }; };
export const place = ([x, y, w, h], d = 0) => { const t = depth(d); return [x * t.k + t.x, y * t.k + t.y, w * t.k, h * t.k]; };
export const box = (x, y, r) => [x - r, y - r, 2 * r, 2 * r];

const area = (kind, x, y, w, h, r = 0, d = 0) => ({ kind, rect: place([x, y, w, h], d), radius: r * depth(d).k });
const round = (kind, x, y, r, d) => area(kind, x - r, y - r, 2 * r, 2 * r, r, d);
const seek = (x, y, w, h, d = 0) => area('seek', x, y - 10, w, h + 20, 0, d);
const keys = (y, h, r, d, ...at) => ['previous', 'play', 'next'].map((kind, i) => area(kind, at[i][0], y, at[i][1], h, r, d));

export const CONTROLS = {
  phone: [seek(324, 222, 152, 6), area('previous', 313, 281, 52, 42, 20, -.1), area('play', 371, 279, 58, 46, 20, -.1), area('next', 435, 281, 52, 42, 20, -.1),
    ...[1, 2, 3, 4, 5, 6, 7, 8, 9, 'quieter', 0, 'louder'].map((key, i) => ({ ...area(typeof key == 'number' ? 'jump' : key, 309 + i % 3 * 62, 339 + (i / 3 | 0) * 33.5, 58, 28, 10, -.045), to: key / 10 }))],
  dial: [seek(196, 388, 150, 3), round('position', 545, 292, 104, -.18), area('play', 503, 250, 84, 84, 42, -.2), area('previous', 411, 186, 46, 32, 16, -.1), area('next', 411, 360, 46, 32, 16, -.1)],
  tape: [round('volume', 532, 405, 18, -.16), ...keys(436, 44, 7, -.17, [234, 106], [347, 106], [460, 106])],
  radio: [seek(464, 178, 206, 44, .158), round('volume', 497, 364, 38, -.35), round('position', 637, 364, 38, -.35), ...keys(431, 28, 5, -.13, [466, 58], [538, 58], [610, 58])],
  boom: [seek(290, 466, 220, 6), round('volume', 90, 256, 20, -.25), round('position', 710, 256, 20, -.25), ...keys(417, 34, 5, -.14, [290, 52], [348, 104], [458, 52])],
  hifi: [seek(240, 429, 320, 6), round('volume', 514, 268, 40, -.37), ...keys(449, 30, 4, -.1, [262, 80], [360, 80], [458, 80])],
  hearth: [area('seek', 299, 199, 202, 42, 0, .08), round('volume', 298, 268, 19, -.14), round('position', 502, 268, 19, -.14), ...keys(257, 22, 4, -.09, [328, 38], [372, 56], [434, 38])],
  torch: [area('seek', 420, 267, 230, 46, 0, -.05), round('volume', 627, 418, 21, -.22), round('previous', 457, 360, 28, -.16), round('play', 535, 360, 37, -.16), round('next', 613, 360, 28, -.16)],
  trans: [round('position', 524, 280, 88, -.1), round('volume', 602, 378, 21, -.21), ...keys(405, 34, 5, -.21, [429, 58], [495, 58], [561, 58])],
  tele: [seek(218, 316, 280, 4, .28), round('position', 590, 104, 26, -.1), round('volume', 590, 182, 26, -.1), ...keys(418, 34, 5, -.16, [509, 46], [561, 46], [613, 46])],
  gram: [area('seek', 298, 229, 204, 40, 0, .1), round('volume', 316, 358, 22, -.07), round('position', 484, 358, 22, -.07), ...keys(335, 46, 4, -.05, [342, 36], [382, 36], [422, 36])],
};

const TAPE = [[0, '#2a1c15'], [.45, '#4a3327'], [.7, '#2c1d16'], [1, '#3b281f']];
const GREEN = [[0, '#d8ffe0'], [.25, '#4dff7a'], [1, '#00ff4000']];
const RED = [[0, '#ffe0d0'], [.25, '#ff3a1a'], [1, '#ff200000']];
const AMBER = [[0, '#ff9d2e8c'], [1, '#ff7a0000']];

const track = m => m.track;
const mark = (x, y, r, length, width = 2.4, light = false) => pen => {
  pen.fill([x - width / 2 - .5, y - r, width + 1, length], '#ffffff59', width / 2);
  pen.fill([x - width / 2, y - r, width, length], light ? '#f6e3c0e6' : '#140c08d9', width / 2);
};

/** Adds a player's moving parts to a scene. */
export function build(s, { player, finish, light }) {
  const isNight = light == 'night';

  const calendar = () => { // the artwork on the parlour's calendar, a little out of focus
    const r = [738.5, -13.5, 207, 165];
    s.display(r, { depth: 3.16, blend: 'multiply', key: track }, (p, m) => p.image(m.soft, r));
  };

  const cassette = (x, y, w, d) => {
    const h = w * .63, left = x + w * .3, right = x + w * .7, middle = y + h * .55;
    s.display([x + w * .05, y + h * .07, w * .9, h * .32], { depth: d, blend: 'multiply', key: track }, (p, m) => {
      for (const line of [.19, .32]) p.fill([x + w * .24, y + h * line - .4, w * .66, .8], '#6b86a8b3');
      p.image(m.artwork, [x + w * .075, y + h * .105, h * .235, h * .235], 1);
    });
    s.display([x + w * .24, y + h * .07, w * .68, h * .32], { depth: d, key: m => m.title(21) + m.artist(26) }, (p, m) => {
      p.text(m.title(21), x + w * .25, y + h * .175, w * .075, 'hand', '#1d2350');
      p.text(m.artist(26), x + w * .25, y + h * .305, w * .06, 'hand', '#1d2350');
    });
    const window = [x + w * .17, middle - h * .15, w * .66, h * .3];
    s.display(window, { depth: d + .1, blend: 'multiply', key: m => Math.round(m.progress * 200) }, (p, m) => p.clipped(window, h * .15, () => {
      p.glow(box(left, middle, w * (.2 - .11 * m.progress)), TAPE, Infinity);
      p.glow(box(right, middle, w * (.09 + .11 * m.progress)), TAPE, Infinity);
    }));
    s.reel(left, middle, w * .0561, d + .03);
    s.reel(right, middle, w * .0561, d + .03);
  };

  ({
    phone() {
      const screen = [311, 57, 178, 202];
      const pixels = p => {
        for (let x = 311; x < 489; x += 1.5) p.fill([x, 57, .2, 202], '#00000059');
        for (let y = 57; y < 259; y += 1.5) p.fill([311, y, 178, .2], '#00000059');
      };
      s.display(screen, { blend: 'screen', key: track }, (p, m) => p.clipped(screen, 5, () => {
        p.gradient(screen, [[0, '#123d5c'], [1, '#0a1f38']]);
        p.fill([311, 57, 178, 17], '#1f6d94');
        p.text('Music', 318, 70, 15, 'display', '#e8fbff');
        for (let i = 0; i < 3; i++) p.fill([462 + i * 5, 65 - i * 3, 3, 4 + i * 3], '#e8fbff');
        p.image(m.artwork, [352, 81, 96, 96], 1);
        p.fill([324, 222, 152, 6], '#2b5d7a', 3);
        pixels(p);
      }));
      s.display([316, 180, 168, 70], { key: m => m.title(19) + m.artist(24) + m.elapsed }, (p, m) => {
        p.text(m.title(19), 400, 197, 20, 'display', '#ffffff', 'center');
        p.text(m.artist(24), 400, 213, 16, 'display', '#8fd3e8', 'center');
        p.fill([324, 222, 152 * m.progress, 6], '#ffb35c', 3);
        p.text(m.elapsed, 324, 245, 16, 'display', '#cfeaf5');
        p.text(m.remaining, 476, 245, 16, 'display', '#cfeaf5', 'right');
        p.ctx.globalCompositeOperation = 'source-atop'; // only over the letters
        pixels(p);
      });
    },
    dial() {
      const screen = [179, 187, 212, 212];
      s.display(screen, { blend: 'screen', key: track }, (p, m) => p.clipped(screen, 27, () => {
        p.image(m.artwork, screen);
        p.gradient([179, 290, 212, 109], [[0, '#00000000'], [1, '#000000d9']]);
        p.fill([196, 388, 150, 3], '#777777', 1.5);
      }));
      s.display([194, 340, 194, 44], { key: m => m.title(18) + m.artist(26) }, (p, m) => {
        p.text(m.title(18), 196, 360, 21, 'bold', '#ffffff');
        p.text(m.artist(26), 196, 379, 15, 'print', '#e9e2da');
      });
      s.bar([196, 388, 150, 3], '#ffffff');
      s.knob('position', 545, 292, 84, -.18, p => p.glow(box(545, 216, 6.5), [[0, '#0b0908'], [.7, '#3b3734'], [1, '#f4efe8']], 6.5, .35));
    },
    tape() {
      cassette(268, 128, 264, .1);
      s.knob('volume', 532, 405, 18, -.16, mark(532, 405, 13, 8, 2));
      s.lamp(box(248, 404, 17), -.02, p => p.glow(box(248, 404, 17), RED));
    },
    radio() {
      const poster = place([152, 2, 216, 216], 2.6), dial = [446, 164, 242, 148]; // the poster is on the wall, out of focus
      s.display([poster[0], poster[1], poster[2], 89 - poster[1]], { blend: 'multiply', key: track }, (p, m) => p.image(m.soft, poster));
      s.lamp(dial, .158, p => p.glow(dial, AMBER, 12));
      s.display([460, 232, 214, 50], { depth: .158, key: m => m.title(21) + m.artist(27) }, (p, m) => {
        p.text(m.title(21), 567, 252, 21, 'bold', '#3a1406', 'center');
        p.text(m.artist(27), 567, 274, 16, 'print', '#5e2a10', 'center');
      });
      s.slider(206, .1, p => { p.fill([466, 170, 3, 136], '#3a200859', 1); p.fill([463, 168, 2.6, 138], '#d4211c', 1.3); p.fill([463.4, 168, .8, 138], '#ff8a7a', .4); });
      s.knob('volume', 497, 364, 38, -.35, mark(497, 364, 24, 11));
      s.knob('position', 637, 364, 38, -.35, mark(637, 364, 24, 11));
      s.lamp(box(567, 350, 26), -.02, p => p.glow(box(567, 350, 26), GREEN));
    },
    boom() {
      s.display([76, 156, 266, 62], { depth: -.02, key: m => m.title(24) + m.artist(30) }, (p, m) => {
        p.text(m.title(24), 84, 183, 29, 'display', '#ff6a8e', 'left', true);
        p.text(m.artist(30), 84, 209, 22, 'display', '#ffd9e2', 'left', true);
      });
      s.display([346, 156, 84, 34], { depth: -.02, key: m => m.elapsed }, (p, m) => p.text(m.elapsed, 424, 183, 29, 'display', '#ff6a8e', 'right', true));
      s.equaliser([444, 162, 275, 52], 14, 20, 15, -.02, p => {
        for (let i = 0; i < 14; i++) p.gradient([444 + i * 20, 162, 15, 52], [[0, '#ff4a3a'], [.35, '#ffd23f'], [1, '#3fe07a']]);
        for (let i = 0; i < 9; i++) p.fill([440, 162 + i * 6, 286, 1.8], '#000000');
      });
      s.cone(172, 360, 100, .02);
      s.cone(628, 360, 100, .02);
      cassette(306, 262, 188, .08);
      s.knob('volume', 90, 256, 20, -.25, mark(90, 256, 14, 8, 2));
      s.knob('position', 710, 256, 20, -.25, mark(710, 256, 14, 8, 2));
      s.bar([290, 466, 220, 5], '#ff3f6e');
    },
    hifi() {
      for (const x of [114, 686]) { s.cone(x, 140, 28, -.01); s.cone(x, 246, 50, -.01); s.cone(x, 396, 64, -.01); }
      s.record(458, 131, 29.3, .69, place([440, 131, 0, 0], .6)[0]);
      const sleeve = [263, 43, 176, 176];
      s.display(sleeve, { depth: .6, blend: 'multiply', key: track }, (p, m) => p.image(m.artwork, sleeve));
      [236, 346].forEach((x, channel) => {
        const face = [x, 238, 102, 68];
        s.lamp(face, -.014, p => p.glow(face, AMBER, 4));
        s.needle(face, x + 51, 318, 65, channel, -.014);
      });
      s.knob('volume', 514, 268, 40, -.37, mark(514, 268, 28, 13));
      s.display([240, 340, 220, 54], { depth: -.02, key: m => m.title(20) + m.artist(24) }, (p, m) => {
        p.text(m.title(20), 248, 365, 27, 'display', '#6ff5e4', 'left', true);
        p.text(m.artist(24), 248, 387, 21, 'display', '#3fb8ac', 'left', true);
      });
      s.display([500, 371, 58, 22], { depth: -.02, key: m => m.elapsed }, (p, m) => p.text(m.elapsed, 552, 387, 21, 'display', '#3fb8ac', 'right', true));
      s.equaliser([472, 346, 78, 24], 9, 9, 6, -.02, p => p.fill([472, 346, 78, 24], '#6ff5e4'));
      s.bar([240, 429, 320, 5], '#d4312c');
    },
    hearth() {
      const glow = [180, 384, 440, 216], picture = [77, 151, 142, 142], dial = [299, 199, 202, 42];
      // Cloudflare and browsers keep a film for a week. Raise the number when the films change.
      s.film(`film/fire-${light}.mp4?2`, [120, 372, 560, 228]);
      s.flare(.22, p => p.glow(glow, [[0, '#ffa040e6'], [.4, '#ff7a1a66'], [1, '#ff5a0000']], Infinity));
      s.display(picture, { depth: 1.135, blend: 'multiply', key: track }, (p, m) => p.image(m.artwork, picture));
      s.lamp(dial, .08, p => p.clipped(dial, 0, () => p.glow([269, 179, 262, 82], AMBER)));
      s.display([306, 214, 188, 27], { depth: .075, key: m => m.title(25) + m.artist(32) }, (p, m) => {
        p.text(m.title(25), 400, 228, 12.5, 'bold', '#3a1406', 'center');
        p.text(m.artist(32), 400, 238.5, 9.5, 'print', '#5e2a10', 'center');
      });
      s.slider(180, .06, p => { p.fill([311, 201, 1.8, 39], '#3a200859', .9); p.fill([309.5, 200, 1.8, 40], '#d4211c', .9); });
      s.knob('volume', 298, 268, 12, -.17, mark(298, 268, 9.5, 6, 1.8));
      s.knob('position', 502, 268, 12, -.17, mark(502, 268, 9.5, 6, 1.8));
    },
    torch() {
      calendar();
      const ring = ['#39c6ff', '#ff4fa3', '#4dff9a', '#ff5a2a'][finish];
      s.pulse(-.09, p => p.glow(box(258, 308, 118), [[0, ring + '00'], [.7, ring + '0d'], [.79, ring + '80'], [.808, '#fffffff2'], [.83, ring + '99'], [1, ring + '00']], 118));
      s.cone(258, 308, 34, -.24);
      s.display([424, 203, 222, 58], { depth: -.11, key: m => m.title(17) + m.artist(16) + m.elapsed }, (p, m) => {
        p.text(m.title(17), 432, 229, 28, 'display', '#ff5140', 'left', true);
        p.text(m.artist(16), 432, 252, 20, 'display', '#ff8d7a', 'left', true);
        p.text(m.elapsed, 640, 252, 20, 'display', '#ff5140', 'right', true);
      });
      s.slider(207, -.08, p => { p.fill([432.5, 271, 3, 40], '#2a140859', 1); p.fill([430.2, 270, 3, 40], '#e0261c', 1.5); });
      s.knob('volume', 627, 418, 18, -.22, mark(627, 418, 15, 8, 2.4));
      s.lamp(box(577, 418, 34), -.07, p => p.glow(box(577, 418, 34), [[0, '#ffffff'], [.36, '#f4fbff'], [.5, '#cfeaff73'], [1, '#bfe2ff00']], 34));
    },
    trans() {
      calendar();
      s.display([180, 391, 206, 54], { key: m => m.title(24) + m.artist(28) }, (p, m) => {
        p.text(m.title(24), 188, 415, 24, 'hand', '#1d2350');
        p.text(m.artist(28), 188, 436, 18, 'hand', '#1d2350d9');
      });
      s.hand(524, 280, -.12, p => { p.fill([523.8, 203, 3, 44], '#2a14084d', 1.5); p.fill([522.5, 202, 3, 44], '#d4211c', 1.5); });
      s.knob('position', 524, 280, 26, -.32, mark(524, 280, 23, 11, 2.4, isNight));
      s.knob('volume', 602, 378, 17, -.21, mark(602, 378, 14, 8, 2.2, isNight));
      s.lamp(box(442, 378, 20), -.09, p => p.glow(box(442, 378, 20), RED));
    },
    tele() {
      const screen = [199, 98, 318, 242];
      s.display(screen, { depth: .3, blend: 'screen', key: track }, (p, m) => p.clipped(screen, 30, () => {
        p.image(m.artwork, screen);
        p.fill([199, 262, 318, 66], '#07070cb8');
        p.fill([218, 316, 280, 4], '#5a5a64', 2);
        for (let y = 98; y < 340; y += 2) p.fill([199, y, 318, .8], '#00000033'); // scan lines
        p.glow([139, 48, 438, 342], [[0, '#00000000'], [.6, '#00000000'], [1, '#00000099']], Infinity);
      }));
      s.display([214, 262, 212, 50], { depth: .28, key: m => m.title(21) + m.artist(28) }, (p, m) => {
        p.text(m.title(21), 218, 286, 20, 'bold', '#ffffff');
        p.text(m.artist(28), 218, 305, 14, 'print', '#ffd45a');
      });
      s.equaliser([432, 272, 66, 34], 8, 8.5, 6, .28, p => p.gradient([432, 272, 66, 34], [[0, '#ff5a3a'], [.5, '#ffd23f'], [1, '#4be38a']]));
      s.bar(place([218, 316, 280, 4], .3), '#ffd45a');
      s.display([352, 416, 144, 38], { depth: -.12, key: m => m.elapsed }, (p, m) => {
        p.text(m.elapsed, 362, 445, 33, 'display', '#4be3ff', 'left', true);
        p.text('VCD', 488, 443, 19, 'display', '#4be3ffcc', 'right', true);
      });
      s.knob('position', 590, 104, 24, -.1, mark(590, 104, 19, 10, 2.4, isNight));
      s.knob('volume', 590, 182, 24, -.1, mark(590, 182, 19, 10, 2.4, isNight));
    },
    gram() {
      const sleeve = [128.5, 9, 193, 193], dial = [298, 229, 204, 74];
      s.display(sleeve, { depth: 1.77, blend: 'multiply', key: track }, (p, m) => p.image(m.artwork, sleeve));
      s.platter(520, 188, 34, .224, 1.1);
      s.lamp(dial, .105, p => p.clipped(dial, 0, () => p.glow([268, 209, 264, 114], AMBER)));
      s.display([302, 265, 170, 36], { depth: .1, key: m => m.title(20) + m.artist(26) }, (p, m) => {
        p.text(m.title(20), 390, 281, 16, 'bold', '#3a1406', 'center');
        p.text(m.artist(26), 390, 296, 12, 'print', '#5e2a10', 'center');
      });
      s.pulse(.1, p => p.glow(box(486.7, 283, 10), [[0, '#d8ffe0'], [.4, '#4dff8a'], [1, '#0c8a3a']], 10)); // its magic eye
      s.slider(190, .08, p => { p.fill([305, 231, 2.4, 32], '#3a200859', 1); p.fill([303, 230, 2.4, 33], '#d4211c', 1.2); });
      s.knob('volume', 316, 358, 20, -.07, mark(316, 358, 16, 9));
      s.knob('position', 484, 358, 20, -.07, mark(484, 358, 16, 9));
    },
  })[player]();
}
