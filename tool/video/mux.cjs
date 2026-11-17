// Minimal non-fragmented MP4 muxer for one H.264 (avcC) video track.
function box(type, ...parts) {
  const body = Buffer.concat(parts.map((p) => (Buffer.isBuffer(p) ? p : Buffer.from(p, 'latin1'))));
  const h = Buffer.alloc(8);
  h.writeUInt32BE(8 + body.length, 0);
  h.write(type, 4, 'ascii');
  return Buffer.concat([h, body]);
}
function full(type, version, flags, ...parts) {
  const vf = Buffer.alloc(4);
  vf.writeUInt32BE((((version & 0xff) << 24) | (flags & 0xffffff)) >>> 0, 0);
  return box(type, vf, ...parts);
}
const u32 = (...v) => { const b = Buffer.alloc(4 * v.length); v.forEach((x, i) => b.writeUInt32BE(x >>> 0, i * 4)); return b; };
const u16 = (...v) => { const b = Buffer.alloc(2 * v.length); v.forEach((x, i) => b.writeUInt16BE(x & 0xffff, i * 2)); return b; };
const MATRIX = u32(0x00010000, 0, 0, 0, 0x00010000, 0, 0, 0, 0x40000000);

function mux({ width, height, avcC, samples, timescale = 90000 }) {
  // samples: [{ data: Buffer, pts: microseconds, key: bool }] in decode order
  const n = samples.length;
  const ts = samples.map((s) => Math.round((s.pts / 1e6) * timescale));
  const avg = n > 1 ? Math.round((ts[n - 1] - ts[0]) / (n - 1)) : 3600;
  const deltas = ts.map((t, i) => Math.max(1, i + 1 < n ? ts[i + 1] - t : avg));
  const durTs = deltas.reduce((a, b) => a + b, 0);
  const durMs = Math.round((durTs / timescale) * 1000);
  const stts = [];
  for (const d of deltas) {
    const last = stts[stts.length - 1];
    if (last && last[1] === d) last[0]++; else stts.push([1, d]);
  }
  const keys = samples.map((s, i) => (s.key ? i + 1 : 0)).filter(Boolean);
  const mdatData = Buffer.concat(samples.map((s) => s.data));
  const ftyp = box('ftyp', 'isom', u32(0x200), 'isomiso2avc1mp41');

  const build = (chunkOffset) => {
    const avc1 = box('avc1',
      Buffer.alloc(6), u16(1),
      u16(0, 0), u32(0, 0, 0),
      u16(width, height), u32(0x00480000, 0x00480000, 0), u16(1),
      Buffer.alloc(32), u16(0x18), u16(0xffff),
      box('avcC', avcC));
    const stbl = box('stbl',
      full('stsd', 0, 0, u32(1), avc1),
      full('stts', 0, 0, u32(stts.length), ...stts.map(([c, d]) => u32(c, d))),
      full('stss', 0, 0, u32(keys.length), u32(...keys)),
      full('stsc', 0, 0, u32(1, 1, n, 1)),
      full('stsz', 0, 0, u32(0, n), u32(...samples.map((s) => s.data.length))),
      full('stco', 0, 0, u32(1, chunkOffset)));
    const minf = box('minf',
      full('vmhd', 0, 1, u16(0, 0, 0, 0)),
      box('dinf', full('dref', 0, 0, u32(1), full('url ', 0, 1))),
      stbl);
    const mdia = box('mdia',
      full('mdhd', 0, 0, u32(0, 0, timescale, durTs), u16(0x55c4, 0)),
      full('hdlr', 0, 0, u32(0), 'vide', u32(0, 0, 0), Buffer.from('LiftWatch video\u0000', 'latin1')),
      minf);
    const tkhd = full('tkhd', 0, 3, u32(0, 0, 1, 0, durMs, 0, 0), u16(0, 0, 0, 0), MATRIX, u32(width * 65536, height * 65536));
    const mvhd = full('mvhd', 0, 0, u32(0, 0, 1000, durMs, 0x00010000), u16(0x0100, 0), u32(0, 0), MATRIX, u32(0, 0, 0, 0, 0, 0), u32(2));
    return box('moov', mvhd, box('trak', tkhd, mdia));
  };
  let moov = build(0);
  moov = build(ftyp.length + moov.length + 8);
  const mdatHead = Buffer.alloc(8);
  mdatHead.writeUInt32BE(8 + mdatData.length, 0);
  mdatHead.write('mdat', 4, 'ascii');
  return { buffer: Buffer.concat([ftyp, moov, mdatHead, mdatData]), durationMs: durMs, frames: n };
}
module.exports = { mux };
