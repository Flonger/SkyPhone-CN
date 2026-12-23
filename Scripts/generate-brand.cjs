#!/usr/bin/env node
// Draw the public edition's original six-stroke sound crest and blue sky.
// Run with node Scripts/generate-brand.cjs. Only Node built-ins are required.
// No images are read. All dimensions are in pixels, geometry is in unit radii.
'use strict';
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const root = path.resolve(__dirname, '..', 'Examples');
const clip = t => Math.min(1, Math.max(0, t));
const byte = x => Math.round(255 * clip(x / 255));
const fog = d => Math.exp(-d * d);
const glow = (x, y) => Math.exp(-x * x - y * y);
function fade(t) { t = clip(t); return t * t * (3 - 2 * t); }

// [x, upper tip, lower tip]. Keep the same values in GlassGeometry.make.
// The two sides peak at different heights and slope back down in opposite arcs.
const crest = [
  [-0.600, -0.166, 0.166],
  [-0.378, -0.395, 0.315],
  [-0.145, -0.609, 0.480],
  [ 0.145, -0.450, 0.601],
  [ 0.378, -0.307, 0.366],
  [ 0.600, -0.166, 0.166],
];
const halfStroke = 0.077;
const power = 3.2;
function norm(x, y) {
  return Math.pow(Math.pow(Math.abs(x), power) + Math.pow(Math.abs(y), power), 1 / power);
}
function strokeDistance(x, y) {
  let d2 = Infinity;
  for (const [cx, top, bottom] of crest) {
    const dx = x - cx;
    const dy = Math.max(0, top + halfStroke - y, y - bottom + halfStroke);
    d2 = Math.min(d2, dx * dx + dy * dy);
  }
  return Math.sqrt(d2) - halfStroke;
}

// Directional studio light over blue enamel. The app icon bleeds all the
// way to its square edges; the system applies the platform's own corner mask.
function artwork(x, y, pixel, tile, halo) {
  const rho = norm(x, y);
  let alpha = 255;
  const offset = 1 - rho;
  if (!tile && offset < -0.5 * pixel) {
    const ring = halo ? fog((offset + 0.014) / 0.123) : 0;
    if (ring < 0.004) return [0, 0, 0, 0];
    return [91, 190, 255, 139 * ring * fade((1.18 - rho) / 0.08)];
  }
  if (!tile) alpha = (halo ? 139 : 0) + (halo ? 116 : 255) * fade(0.5 + offset / pixel);
  const aqua = glow((x + 0.79) / 1.17, (y + 0.98) / 0.94);
  const iris = glow((x - 1.04) / 0.97, (y - 0.73) / 0.83);
  const cobalt = glow((x + 0.75) / 0.91, (y - 1.12) / 0.63);
  const depth = glow((x - 0.08) / 0.85, (y - 0.26) / 0.86);
  let r = 40 + 12 * aqua + 123 * iris - 21 * cobalt - 16 * depth;
  let g = 93 + 122 * aqua - 29 * iris + 50 * cobalt - 29 * depth;
  let b = 227 + 30 * aqua + 33 * iris + 29 * cobalt - 16 * depth;

  // Curved reflections wrap over opposite shoulders, clear of the strokes.
  const upper = y + 0.79 + 0.29 * x + 0.26 * x * x;
  const lower = y - 0.76 + 0.31 * x - 0.22 * x * x;
  const silk = fog(upper / 0.18) * fade((-x + 0.4) / 1.4);
  const glaze = (1 - fade(upper / 0.025 + 0.5)) * fog((x + 0.62) / 0.85);
  const violet = fog(lower / 0.21) * fade((x + 0.28) / 1.3);
  const bounce = fade(lower / 0.035 + 0.5) * fog((x - 0.82) / 0.72);
  r += 41 * silk + 24 * glaze + 52 * violet + 26 * bounce;
  g += 23 * silk + 17 * glaze + 14 * violet + 15 * bounce;
  b += 11 * silk + 12 * violet;
  if (!tile) {
    const gleam = glow((x + 0.49) / 0.8, (y + 0.74) / 0.73)
                + glow((x - 0.73) / 0.56, (y - 0.69) / 0.77);
    const darken = 1 - 0.22 * fog((offset - 0.059) / 0.056);
    const rim = (0.37 + gleam * 0.55) * fog((offset - 0.024) / 0.022);
    const polish = (0.09 + gleam * 0.32) * fog((offset - 0.103) / 0.067);
    const shine = clip(rim + polish);
    r = r * darken * (1 - shine) + 219 * shine;
    g = g * darken * (1 - shine) + 251 * shine;
    b = b * darken * (1 - shine) + 255 * shine;
  }
  const dist = strokeDistance(x, y);
  const ink = 1 - fade(0.5 + dist / Math.max(0.001, pixel));
  const shadow = 0.23 * fog(Math.max(0, strokeDistance(x, y - 0.032)) / 0.044);
  const through = (1 - ink) * (1 - shadow);
  const bevel = fade((dist + 0.018) / 0.018) * (y + 1) / 2;
  r = through * r + ink * (255 - bevel * 21);
  g = through * g + ink * (255 - bevel * 12);
  b = through * b + ink * 255;
  return [r, g, b, alpha];
}

// Atmospheric vertical launch background. Keep a quiet, darker area under
// the white system title placed below the emblem by Launch.storyboard.
function sky(x, y) {
  const dawn = glow((x + 0.94) / 1.45, (y + 1.12) / 0.89);
  const dusk = glow((x - 1.3) / 1.38, (y - 0.88) / 0.65);
  const horizon = y + 0.68 + 0.23 * x + 0.13 * x * x;
  const air = fog(horizon / 0.105) * fade((0.45 - x) / 1.2);
  const pool = glow(x / 0.91, (y + 0.128) / 0.39);
  const edge = y - 0.79 + 0.18 * x - 0.09 * x * x;
  const ray = fog(edge / 0.107) * fade((x + 0.25) / 1.15);
  const ice = glow((x + 0.89) / 1.45, (y - 1.55) / 0.51);
  return [26 + 49 * dawn + 55 * dusk + 16 * air + 8 * pool + 14 * ray,
          56 + 143 * dawn + 8 * dusk + 10 * air + 69 * pool + 26 * ice,
          144 + 114 * dawn + 71 * dusk + 5 * air + 79 * pool + 21 * ray + 71 * ice];
}

// A monochrome, template-rendered emblem. The compact mask fills its small
// centre, while standalone use shows six negative-space apertures.
function symbol() {
  const f = n => (n * 50 + 50).toFixed(3);
  let d = '';
  for (let i = 0; i < 128; ++i) {
    const x = Math.cos(i * Math.PI / 64), y = Math.sin(i * Math.PI / 64);
    const radius = 1 / norm(x, y);
    d += (i === 0 ? 'M' : 'L') + f(x * radius) + ' ' + f(y * radius);
  }
  d += 'Z';
  for (const [x, top, bottom] of crest) {
    const a = f(x * 0.68 - 0.052), b = f(x * 0.68 + 0.052);
    const c = f(top * 0.68 + 0.052), e = f(bottom * 0.68 - 0.052);
    d += 'M' + a + ' ' + c + 'A2.6 2.6 0 0 1 ' + b + ' ' + c +
         'V' + e + 'A2.6 2.6 0 0 1 ' + a + ' ' + e + 'Z';
  }
  return '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="100" viewBox="0 0 100 100">\n' +
         '  <path fill="#000" fill-rule="evenodd" d="' + d + '"/>\n</svg>\n';
}

// PNG with 8-bit sRGB samples and a horizontal Sub filter.
function word(x) { const data = Buffer.alloc(4); data.writeUInt32BE(x >>> 0); return data; }
function chunk(name, bytes) {
  const data = Buffer.concat([Buffer.from(name), bytes]);
  let crc = -1;
  for (const octet of data) {
    crc ^= octet;
    for (let n = 0; n < 8; ++n) crc = (crc >>> 1) ^ ((crc & 1) ? 0xedb88320 : 0);
  }
  return Buffer.concat([word(bytes.length), data, word(~crc)]);
}
function output(file, bytes) {
  const dest = path.join(root, file);
  fs.mkdirSync(path.dirname(dest), {recursive:true});
  fs.writeFileSync(dest, bytes);
  console.log(file);
}
function png(file, width, height, channels, radius, draw) {
  const header = Buffer.concat([word(width), word(height), Buffer.from([8, channels === 3 ? 2 : 6, 0, 0, 0])]);
  const pixels = Buffer.alloc((width * channels + 1) * height);
  let p = 0;
  for (let j = 0; j < height; ++j) {
    const prev = [0,0,0,0];
    pixels[p++] = 1;
    const y = (2 * (j + 0.5) / height - 1) / radius;
    for (let i = 0; i < width; ++i) {
      const rgb = draw((2 * (i + 0.5) / width - 1) / radius, y, 2 / (width * radius));
      for (let k = 0; k < channels; ++k) {
        const val = byte(rgb[k]);
        pixels[p++] = (val - prev[k]) & 255;
        prev[k] = val;
      }
    }
  }
  output(file, Buffer.concat([
    Buffer.from('89504e470d0a1a0a', 'hex'), chunk('IHDR', header),
    chunk('sRGB', Buffer.from([0])), chunk('IDAT', zlib.deflateSync(pixels,{level:9})),
    chunk('IEND', Buffer.alloc(0)),
  ]));
}
const assets = 'CellUseDemo/App.xcassets/';
const brand = 'SharedBrand/Brand.xcassets/';
png(assets + 'AppIcon.appiconset/Skydive.png',1024,1024,3,1,(x,y,p) => artwork(x,y,p,true,false));
png(assets + 'LaunchSky.imageset/sky.png',1290,2796,3,1,sky);
png(assets + 'LaunchBloom.imageset/bloom.png',900,900,4,0.84,(x,y,p) => artwork(x,y,p,false,true));
png('CellUseDemo/SkydiveHero.png',600,600,4,0.818,(x,y,p) => artwork(x,y,p,false,false));
png(brand + 'SkydiveIcon.imageset/Icon.png',144,144,4,0.854,(x,y,p) => artwork(x,y,p,false,false));
output(brand + 'SkydiveMark.imageset/SkydiveMark.svg', symbol());
