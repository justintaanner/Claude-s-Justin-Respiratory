// The sample library: invented artists, drawn sleeves and generated tunes.
//
// Any music source can replace it by providing the same async methods:
//   albums() artists() playlists() songs()
// Song:   { id, title, artist, album, art, duration }   duration in seconds
// Album:  { id, title, artist, art, songs }
// Artist: { name, albums }     Playlist: { name, songs }

const svg = (inner) => 'data:image/svg+xml,' + encodeURIComponent(
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 200" width="800" height="800">${inner}</svg>`);
const rect = (x, y, w, h, fill) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="${fill}" shape-rendering="crispEdges"/>`;
const circle = (x, y, r, fill, more = '') => `<circle cx="${x}" cy="${y}" r="${r}" fill="${fill}" ${more}/>`;
const path = (d, fill, more = '') => `<path d="${d}" fill="${fill}" ${more}/>`;
const times = (n, fn) => Array.from({ length: n }, (_, i) => fn(i)).join('');
const words = (text, x, y, fill, size = 17, more = '') =>
  `<text x="${x}" y="${y}" fill="${fill}" font-family="Helvetica Neue,Arial,sans-serif" font-weight="800" font-size="${size}" ${more}>${text}</text>`;

const sleeves = {
  ferry: rect(0, 0, 200, 200, '#14284f') + circle(140, 58, 26, '#ffe9b0') +
    path('M36 118h120l-16 26H54z', '#f2583e') + rect(66, 94, 62, 24, '#fff') + rect(98, 72, 14, 22, '#f2583e') +
    times(5, (i) => circle(75 + i * 11, 106, 3, '#14284f')) +
    times(4, (i) => path(`M0 ${142 + i * 15}q12.5 -10 25 0t25 0 25 0 25 0 25 0 25 0 25 0 25 0V200H0z`, ['#2f6db5', '#2559a0', '#1c4685', '#16366b'][i])) +
    words('NIGHT FERRY', 14, 28, '#ffe9b0'),
  citrus: rect(0, 0, 200, 200, '#ffd23c') + [[58, 74, 46, '#ff7a1a', '#ffb35c'], [146, 118, 42, '#e8385a', '#ff8fa0'], [66, 164, 32, '#74b830', '#c9e88a']].map(([x, y, r, a, b]) =>
    circle(x, y, r, a) + circle(x, y, r * .86, '#fff7dd') + times(8, (i) => path(`M${x} ${y - 4}L${x - r * .27} ${y - r * .74}Q${x} ${y - r * .9} ${x + r * .27} ${y - r * .74}z`, b, `transform="rotate(${i * 45} ${x} ${y})"`))).join('') +
    words('Citrus Parade', 84, 26, '#c22b48', 16),
  orbit: rect(0, 0, 200, 200, '#f3e9d6') + times(4, (i) => `<ellipse cx="100" cy="108" rx="${34 + i * 19}" ry="${14 + i * 9}" fill="none" stroke="#20346b" stroke-width="2" transform="rotate(-24 100 108)"/>`) +
    circle(100, 108, 23, '#ef5b3c') + path('M160 50l26-8-12 24-4-10z', '#20346b') + path('M22 146l24-4-14 20-2-9z', '#20346b') + words('Paper Satellites', 14, 28, '#20346b', 18),
  elevator: rect(0, 0, 200, 200, '#0f6e6a') + times(6, (r) => times(5, (c) => rect(24 + c * 32, 44 + r * 25, 22, 16, (r * 3 + c * 5) % 4 ? '#0a514f' : '#ffd98a'))) +
    rect(88, 40, 22, 160, '#083f3d') + rect(90, 94, 18, 28, '#ff8a5c') + words('Slow Elevator', 24, 28, '#ffd98a'),
  engine: rect(0, 0, 200, 200, '#f08cae') + [[76, 116, 48, '#5b1a4a'], [150, 74, 28, '#fff0d2']].map(([x, y, r, f]) =>
    times(10, (i) => `<rect x="${x - r * .13}" y="${y - r * 1.18}" width="${r * .26}" height="${r * .5}" fill="${f}" transform="rotate(${i * 36} ${x} ${y})"/>`) + circle(x, y, r, f) + circle(x, y, r * .4, '#f08cae')).join('') +
    words('small engines', 14, 28, '#5b1a4a', 20),
  leaves: rect(0, 0, 200, 200, '#dff0b8') + [[-50, '#2f7d3b'], [-20, '#57a644'], [12, '#1f5c33'], [44, '#7cc04f']].map(([a, f]) =>
    path('M100 200C60 150 66 84 100 42c34 42 40 108 0 158z', f, `transform="rotate(${a} 100 200)"`) + path('M100 200V62', 'none', `stroke="#dff0b8" stroke-width="2" transform="rotate(${a} 100 200)"`)).join('') +
    words('GREENHOUSE RADIO', 14, 27, '#1f5c33', 16),
  pixel: rect(0, 0, 200, 200, '#5a4be0') + ['0011100', '0111110', '1111111', '1111111'].map((l, y) => [...l].map((c, x) => +c ? rect(44 + x * 16, 50 + y * 16, 16, 16, y > 2 ? '#c9c4ff' : '#fff') : '').join('')).join('') +
    [[52, 126], [84, 142], [116, 126], [132, 158], [68, 166]].map(([x, y]) => rect(x, y, 8, 16, '#5ff0e0')).join('') + words('ARCADE WEATHER', 14, 28, '#fff', 17),
  road: rect(0, 0, 200, 200, '#ff9e6b') + circle(100, 104, 46, '#ffe28a') + path('M0 108l50-30 40 26 44-34 66 38v92H0z', '#a8436a') + rect(0, 122, 200, 78, '#6a2857') +
    path('M92 122h16l54 78H38z', '#2b1836') + times(3, (i) => path(`M${99 - i} ${130 + i * 24}h${2 + i * 2}l${1 + i} ${12 + i * 3}h${-4 - i * 4}z`, '#ffe28a')) + words('Long Way to Tuesday', 14, 28, '#6a2857', 17),
  disco: rect(0, 0, 200, 200, '#101820') + path('M100 0v50', 'none', 'stroke="#fff" stroke-width="2"') +
    `<clipPath id="c"><circle cx="100" cy="108" r="60"/></clipPath><g clip-path="url(#c)">` + times(9, (r) => times(9, (c) => rect(39 + c * 14, 47 + r * 14, 12.5, 12.5, ['#bff3ff', '#66c8f2', '#ff7ac0', '#2f86c9', '#e8fbff'][(r * 2 + c * 3 + r * c) % 5]))) + '</g>' +
    [[24, 60], [178, 90], [34, 168], [168, 172]].map(([x, y]) => path(`M${x} ${y - 9}l2.5 6.5 6.5 2.5-6.5 2.5-2.5 6.5-2.5-6.5-6.5-2.5 6.5-2.500z`, '#fff')).join('') + words('SNOWGLOBE DISCO', 14, 28, '#ff7ac0', 16),
  salt: rect(0, 0, 200, 200, '#fff') + times(12, (i) => path(`M0 ${56 + i * 12}C50 ${20 + i * 13} 80 ${96 + i * 8} 120 ${54 + i * 12}S170 ${40 + i * 14} 200 ${58 + i * 12}`, 'none', `stroke="${i === 5 ? '#ff4a3d' : '#111'}" stroke-width="${i === 5 ? 6 : 3}"`)) + words('salt &amp; static', 14, 28, '#111', 20),
};

// title, artist, sleeve, tempo, root note, minor?, waveform, songs
const catalogue = [
  ['Night Ferry', 'Marlow Pines', 'ferry', 84, 50, true, 'triangle', ['Last Boat Out', 'Harbour Lamps', 'Deckhand Waltz', 'Fog Signal', 'Moon on the Wake']],
  ['Citrus Parade', 'The Fruit Committee', 'citrus', 124, 55, false, 'square', ['Peel', 'Marmalade March', 'Pith and Vinegar', 'Lime Green Shoes']],
  ['Paper Satellites', 'Odette Rune', 'orbit', 96, 52, false, 'triangle', ['Folded Orbit', 'Signal from the Attic', 'Tin Foil Moon', 'Re-entry']],
  ['Slow Elevator', 'Basement Geography', 'elevator', 76, 48, true, 'sine', ['Lobby', 'Between Floors', 'Mezzanine', 'Doors Closing', 'Rooftop Access']],
  ['Small Engines', 'Velvet Toolbox', 'engine', 116, 53, true, 'sawtooth', ['Choke and Pull', 'Two-Stroke Heart', 'Idle Hands', 'Spark Gap']],
  ['Greenhouse Radio', 'Fern & Dial', 'leaves', 92, 57, false, 'sine', ['Seedlings', 'Condensation', 'Photosynth', 'Tomato Season']],
  ['Arcade Weather', 'Pixel Umbrella', 'pixel', 138, 57, true, 'square', ['Insert Raincoat', 'High Score Drizzle', 'Boss Cloud', 'Continue?', 'Save Point']],
  ['Long Way to Tuesday', 'Harriet Volt', 'road', 104, 50, false, 'sawtooth', ['Monday, Mostly', 'Gas Station Flowers', 'Mile Marker 9', 'Tuesday at Last']],
  ['Snowglobe Disco', 'Polar Avenue', 'disco', 120, 54, true, 'sawtooth', ['Shake It Once', 'Glitter Forecast', 'Mirrorball Ice', 'Thaw']],
  ['Salt & Static', 'Marlow Pines', 'salt', 88, 47, true, 'triangle', ['Dry Land', 'Receiver', 'Tidal Hum', 'Every Third Wave']],
];

const albums = catalogue.map(([title, artist, sleeve, bpm, root, minor, wave, names], a) => {
  const art = svg(sleeves[sleeve]);
  const songs = names.map((name, i) => {
    const seed = a * 101 + i * 17 + 7;
    const tempo = bpm + (seed % 9) - 4;
    const bars = 24 + (seed % 4) * 8;
    return { id: `s${a}-${i}`, title: name, artist, album: title, art, duration: bars * 4 * 60 / tempo, tune: { seed, bpm: tempo, bars, root: root + (i * 5) % 7, minor, wave } };
  });
  return { id: `a${a}`, title, artist, art, songs };
});
const songs = albums.flatMap((a) => a.songs);
const by = (key) => (a, b) => a[key].localeCompare(b[key]);
const pick = (test) => songs.filter(test);

export const sampleLibrary = {
  async albums() { return [...albums].sort(by('title')); },
  async songs() { return [...songs].sort(by('title')); },
  async artists() {
    return [...new Set(albums.map((a) => a.artist))].sort().map((name) => ({ name, albums: albums.filter((a) => a.artist === name) }));
  },
  async playlists() {
    return [
      { name: 'Late Bus Home', songs: pick((s) => s.tune.bpm < 92) },
      { name: 'Kitchen Dancing', songs: pick((s) => s.tune.bpm > 112) },
      { name: 'Sunday Slow', songs: pick((s) => !s.tune.minor && s.tune.bpm < 110) },
      { name: 'One From Each', songs: albums.map((a) => a.songs[1]) },
    ];
  },
};
