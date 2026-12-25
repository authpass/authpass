// Logo drawings and palettes for the AuthPass logo and color experiments.
// Everything sits in a 1024 box. 64 units are one pixel in a 16 px icon.

// Closed path through [x, y, radius] points with circular corners.
function roundPoly(pts) {
  const n = pts.length;
  let d = '';
  for (let i = 0; i < n; i++) {
    const [px, py] = pts[(i + n - 1) % n];
    const [x, y, r] = pts[i];
    const [qx, qy] = pts[(i + 1) % n];
    const a = [px - x, py - y], b = [qx - x, qy - y];
    const la = Math.hypot(...a), lb = Math.hypot(...b);
    const angle = Math.acos((a[0] * b[0] + a[1] * b[1]) / (la * lb));
    const t = r / Math.tan(angle / 2);
    const s = [x + a[0] / la * t, y + a[1] / la * t];
    const e = [x + b[0] / lb * t, y + b[1] / lb * t];
    const sweep = a[0] * b[1] - a[1] * b[0] < 0 ? 1 : 0;
    d += `${i ? 'L' : 'M'}${s.map(v => +v.toFixed(1))}A${r} ${r} 0 0 ${sweep} ${e.map(v => +v.toFixed(1))}`;
  }
  return d + 'Z';
}

// Each part: [path, band index, optional [top, bottom] clip].
const LOGOS = {
  today: {
    name: 'Today',
    parts: [
      ['M116.500 0H320L430.300 220.600C441 242 463 256 487.500 256H12.800L53.700 51.400C59.700 21.500 86 0 116.500 0Z', 0],
      ['M12.800 256H864a32 32 0 0132 32v64a32 32 0 01-32 32H12.800L.250 321.300Q0 320 .250 318.700Z', 1],
      ['M12.800 384H487.500C463 384 441 397.700 430.300 419.400L320 640H116.500C86 640 59.700 618.500 53.700 588.500ZM640 384H832V505.600a6.400 6.400 0 01-6.400 6.400H774.400a6.400 6.400 0 01-6.400-6.400V454.400a6.400 6.400 0 00-6.400-6.400H710.400a6.400 6.400 0 00-6.400 6.400V569.600a6.400 6.400 0 01-6.400 6.400H646.400a6.400 6.400 0 01-6.400-6.400Z', 2],
    ],
    move: 'translate(64 192)',
  },
  tidy: {
    name: 'Tidy key',
    outline: roundPoly([[64, 512, 24], [128, 192, 56], [384, 192, 40], [512, 448, 72], [960, 448, 36], [960, 704, 20], [832, 704, 20], [832, 576, 12], [768, 576, 12], [768, 768, 20], [640, 768, 20], [640, 576, 12], [512, 576, 72], [384, 832, 40], [128, 832, 56]]),
    bands: [[0, 448], [448, 576], [576, 1024]],
  },
  // The tidy key for 24 px and below: thicker shaft, one tooth.
  small: {
    name: 'Tidy key, small cut',
    outline: roundPoly([[64, 480, 24], [128, 128, 64], [448, 128, 48], [576, 384, 48], [960, 384, 40], [960, 576, 40], [896, 576, 8], [896, 832, 24], [704, 832, 24], [704, 576, 8], [576, 576, 48], [448, 832, 48], [128, 832, 64]]),
    bands: [[0, 384], [384, 576], [576, 1024]],
  },
  compact: {
    name: 'Compact key',
    outline: roundPoly([[64, 512, 32], [144, 128, 80], [448, 128, 56], [576, 384, 80], [960, 384, 44], [960, 640, 44], [896, 640, 16], [896, 832, 32], [768, 832, 32], [768, 640, 16], [576, 640, 80], [448, 896, 56], [144, 896, 80]]),
    bands: [[0, 384], [384, 640], [640, 1024]],
  },
  bars: {
    name: 'Three bars',
    parts: [
      [roundPoly([[96, 320, 24], [144, 128, 64], [448, 128, 48], [544, 320, 24]]), 0],
      [roundPoly([[64, 384, 48], [960, 384, 48], [960, 640, 48], [896, 640, 12], [896, 832, 32], [768, 832, 32], [768, 640, 16], [64, 640, 48]]), 1],
      [roundPoly([[96, 704, 24], [544, 704, 24], [448, 896, 48], [144, 896, 64]]), 2],
    ],
  },
};

let clipCount = 0;
function logoInner(id, c) {
  const l = LOGOS[id];
  if (l.parts) {
    const body = l.parts.map(([d, k]) => `<path d="${d}" fill="${c[k]}"/>`).join('');
    return l.move ? `<g transform="${l.move}">${body}</g>` : body;
  }
  const clip = `k${++clipCount}`;
  return `<clipPath id="${clip}"><path d="${l.outline}"/></clipPath><g clip-path="url(#${clip})">`
    // Each band runs to the bottom and the next one covers it, so no seam shows.
    + l.bands.map(([t], i) => `<rect y="${t}" width="1024" height="${1024 - t}" fill="${c[i]}"/>`).join('') + '</g>';
}
const logoSvg = (id, c, size, label = '') =>
  `<svg width="${size}" height="${size}" viewBox="0 0 1024 1024" ${label ? `role="img" aria-label="${label}"` : 'aria-hidden="true"'}>${logoInner(id, c)}</svg>`;

// k: the three bands. on: text on each band. tile: app icon ground with its own bands.
const PALETTES = {
  today: {
    name: 'Today',
    light: { bg: '#FFFFFF', tint: '#EEEFFA', text: '#181A33', soft: '#565A78', line: '#DDDFEE', primary: '#626BC6', onp: '#FFFFFF', k: ['#626BC6', '#8A93EE', '#6B6F99'], on: ['#FFFFFF', '#14163A', '#FFFFFF'] },
    dark: { bg: '#121212', tint: '#1E1E24', text: '#E9EAF6', soft: '#A7ABC9', line: '#2A2D45', primary: '#626BC6', onp: '#FFFFFF', k: ['#626BC6', '#8A93EE', '#6B6F99'], on: ['#FFFFFF', '#14163A', '#FFFFFF'] },
    tile: { bg: '#FFFFFF', k: ['#626BC6', '#8A93EE', '#6B6F99'] },
  },
  indigo: {
    name: 'Indigo in order',
    light: { bg: '#FFFFFF', tint: '#EFF0FC', text: '#181A33', soft: '#565A78', line: '#DDDFEE', primary: '#4A52AE', onp: '#FFFFFF', k: ['#626BC6', '#9AA3F5', '#3B4292'], on: ['#FFFFFF', '#14163A', '#FFFFFF'] },
    dark: { bg: '#12131F', tint: '#1C1E30', text: '#E9EAF6', soft: '#A9ADCB', line: '#2D3049', primary: '#B4BBFB', onp: '#1A1E55', k: ['#7780DE', '#B4BBFB', '#545CB4'], on: ['#0C0E2A', '#14163A', '#FFFFFF'] },
    tile: { bg: '#20245C', k: ['#8790F0', '#CDD2FF', '#6871DA'] },
  },
  vivid: {
    name: 'Vivid indigo',
    light: { bg: '#FFFFFF', tint: '#EEEFFF', text: '#12123A', soft: '#54567E', line: '#DADCF7', primary: '#4144DB', onp: '#FFFFFF', k: ['#4B4FE8', '#93A0FF', '#2B2BA3'], on: ['#FFFFFF', '#10113D', '#FFFFFF'] },
    dark: { bg: '#0E0E20', tint: '#181933', text: '#ECEDFF', soft: '#A8ABD6', line: '#292B52', primary: '#A9B3FF', onp: '#15176B', k: ['#6C73FF', '#AFB9FF', '#4A4CD6'], on: ['#08092B', '#10113D', '#FFFFFF'] },
    tile: { bg: '#2A2BB4', k: ['#8D98FF', '#FFFFFF', '#7A83FF'] },
  },
  teal: {
    name: 'Indigo and teal',
    light: { bg: '#FFFFFF', tint: '#EFF1FB', text: '#171A33', soft: '#555A77', line: '#DCDFEE', primary: '#4850B0', onp: '#FFFFFF', k: ['#4C55B4', '#9AA3F5', '#0D8071'], on: ['#FFFFFF', '#14163A', '#FFFFFF'], accent: '#0D8071' },
    dark: { bg: '#11131E', tint: '#1B1E2F', text: '#E9EBF6', soft: '#A8ADCA', line: '#2C3048', primary: '#B4BBFB', onp: '#1A1E55', k: ['#737DDD', '#B4BBFB', '#3FCFB4'], on: ['#0B0D29', '#14163A', '#04251F'], accent: '#3FCFB4' },
    tile: { bg: '#2B3178', k: ['#8089E6', '#C3C9FF', '#3FCFB4'] },
  },
};

const lum = h => {
  const v = [1, 3, 5].map(i => parseInt(h.slice(i, i + 2), 16) / 255).map(x => x <= .04045 ? x / 12.92 : ((x + .055) / 1.055) ** 2.4);
  return .2126 * v[0] + .7152 * v[1] + .0722 * v[2];
};
const contrast = (a, b) => {
  const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p);
  return (x + .05) / (y + .05);
};

if (typeof module !== 'undefined') module.exports = { LOGOS, PALETTES, logoSvg, logoInner, contrast };
