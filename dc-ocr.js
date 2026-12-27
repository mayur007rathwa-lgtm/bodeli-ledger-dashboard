// Reads consumer numbers from a photo, a scanned page or a PDF for "Import DC order" (DC Order tab).
// Everything runs on this device (Tesseract + pdf.js from vendor/): the photo and the consumer data are never sent anywhere.
// bdOcr.readImage(blob, opt) / bdOcr.readPdf(blob, opt) -> [{ no, alt, row, conf, img }], top to bottom, one per consumer row:
//   no = the number read ('' when it is not 11 digits), raw = digits seen, row = the other text of that row, img = picture of the number.
// opt: { known(no) -> true when the consumer is in the master, step(text) }
(function () {
  const base = new URL('vendor/', document.currentScript.src).href;
  const loadJs = (src) => new Promise((ok, bad) => { const s = document.createElement('script'); s.src = src; s.onload = ok; s.onerror = () => { s.remove(); bad(new Error('nolib')); }; document.head.append(s); });
  let wk = null, pdfLib = null;
  function worker() {
    if (!wk) wk = (async () => {
      if (!window.Tesseract) await loadJs(base + 'tesseract.min.js');
      return window.Tesseract.createWorker('eng', 1, { workerPath: base + 'worker.min.js', corePath: base + 'tesseract-core-simd-lstm.wasm.js', langPath: base, workerBlobURL: false });
    })().catch((e) => { wk = null; throw e && e.message ? e : new Error('nolib'); });
    return wk;
  }
  const pdf = () => pdfLib || (pdfLib = import(base + 'pdf.min.mjs').then((m) => { m.GlobalWorkerOptions.workerSrc = base + 'pdf.worker.min.mjs'; return m; }).catch(() => { pdfLib = null; throw new Error('nolib'); }));
  // Phones keep canvas memory until it is given back.
  const free = (c) => { if (c) c.width = c.height = 0; };
  const canvas = (w, h) => { const c = document.createElement('canvas'); c.width = Math.max(1, Math.round(w)); c.height = Math.max(1, Math.round(h)); return c; };

  function turn(src, deg) {
    if (!deg) return src;
    const side = deg % 180 !== 0, c = canvas(side ? src.height : src.width, side ? src.width : src.height), x = c.getContext('2d');
    x.translate(c.width / 2, c.height / 2); x.rotate(deg * Math.PI / 180); x.drawImage(src, -src.width / 2, -src.height / 2);
    return c;
  }

  // Grey page with an even white background (shadows out) and the table's ruled lines wiped, so digits stand alone.
  function clean(src) {
    const w = src.width, h = src.height, c = canvas(w, h), x = c.getContext('2d', { willReadFrequently: true });
    x.drawImage(src, 0, 0);
    const im = x.getImageData(0, 0, w, h), p = im.data, n = w * h, g = new Uint8Array(n);
    for (let i = 0, j = 0; i < n; i++, j += 4) g[i] = (p[j] * 77 + p[j + 1] * 150 + p[j + 2] * 29) >> 8;
    // Background = the brightest grey near each 32 px block.
    const B = 32, bw = Math.ceil(w / B), bh = Math.ceil(h / B), top = new Uint8Array(bw * bh), bg = new Float32Array(bw * bh);
    for (let y = 0; y < h; y++) for (let X = 0, r = y * w, br = ((y / B) | 0) * bw; X < w; X++) { const k = br + ((X / B) | 0); if (g[r + X] > top[k]) top[k] = g[r + X]; }
    for (let by = 0; by < bh; by++) for (let bx = 0; bx < bw; bx++) {
      let s = 0, m = 0;
      for (let dy = -1; dy <= 1; dy++) for (let dx = -1; dx <= 1; dx++) { const yy = by + dy, xx = bx + dx; if (yy >= 0 && xx >= 0 && yy < bh && xx < bw) { s += top[yy * bw + xx]; m++; } }
      bg[by * bw + bx] = Math.max(40, s / m);
    }
    for (let y = 0; y < h; y++) {
      const fy = Math.min(bh - 1, Math.max(0, y / B - 0.5)), y0 = fy | 0, y1 = Math.min(bh - 1, y0 + 1), ty = fy - y0;
      for (let X = 0, r = y * w; X < w; X++) {
        const fx = Math.min(bw - 1, Math.max(0, X / B - 0.5)), x0 = fx | 0, x1 = Math.min(bw - 1, x0 + 1), tx = fx - x0;
        const b = (bg[y0 * bw + x0] * (1 - tx) + bg[y0 * bw + x1] * tx) * (1 - ty) + (bg[y1 * bw + x0] * (1 - tx) + bg[y1 * bw + x1] * tx) * ty;
        g[r + X] = Math.min(255, g[r + X] * 245 / b);
      }
    }
    const RUN = Math.max(60, Math.round(Math.max(w, h) / 55)), dark = 165, wipe = new Uint8Array(n);
    const runs = (cnt, len, at) => { for (let a = 0; a < cnt; a++) { let s = -1; for (let b = 0; b <= len; b++) { const on = b < len && g[at(a, b)] < dark; if (on) { if (s < 0) s = b; } else if (s >= 0) { if (b - s >= RUN) for (let k = s; k < b; k++) wipe[at(a, k)] = 1; s = -1; } } } };
    runs(h, w, (a, b) => a * w + b); runs(w, h, (a, b) => b * w + a);
    for (let y = 1; y < h - 1; y++) for (let X = 1; X < w - 1; X++) { const i = y * w + X; if (wipe[i] || wipe[i - 1] || wipe[i + 1] || wipe[i - w] || wipe[i + w]) g[i] = g[i] < 255 && (wipe[i] || g[i] > 90) ? 255 : g[i]; }
    for (let i = 0, j = 0; i < n; i++, j += 4) { p[j] = p[j + 1] = p[j + 2] = g[i]; p[j + 3] = 255; }
    x.putImageData(im, 0, 0);
    return { c, g, w, h };
  }

  const FIX = { O: '0', o: '0', Q: '0', D: '0', I: '1', l: '1', i: '1', '|': '1', '!': '1', Z: '2', z: '2', S: '5', s: '5', G: '6', B: '8' };
  // Digits of a word that is meant to be a number (letters that look like digits are turned back); '' when it is not one.
  function digits(t) {
    const s = String(t).replace(/[.,:;'"`_\-\/\\\[\](){}]/g, ''), d = (s.match(/\d/g) || []).length;
    if (d < 6 || d < s.length * 0.7) return '';
    return [...s].map((ch) => (/\d/.test(ch) ? ch : FIX[ch] || '')).join('');
  }
  const median = (a) => { const s = [...a].sort((x, y) => x - y); return s.length ? s[s.length >> 1] : 0; };

  async function words(w, c, psm) {
    await w.setParameters({ tessedit_pageseg_mode: psm, tessedit_char_whitelist: '', user_defined_dpi: '300' });
    const r = await w.recognize(c, {}, { blocks: true, text: false }), out = [];
    (r.data.blocks || []).forEach((b) => b.paragraphs.forEach((p) => p.lines.forEach((l) => l.words.forEach((q) => out.push({ t: q.text, x0: q.bbox.x0, x1: q.bbox.x1, y0: q.bbox.y0, y1: q.bbox.y1, conf: q.confidence })))));
    return out;
  }
  const hits = (ws) => ws.map((q) => Object.assign({ d: digits(q.t) }, q)).filter((q) => q.d.length === 11 && q.x1 - q.x0 > (q.y1 - q.y0) * 2.5);

  let lastTurn = 0;
  async function readCanvas(src, opt) {
    const w = await worker();
    // 1. The way up: the turn that gives the most 11 digit numbers (consumers of the master count more).
    let best = null;
    const score = (hs) => hs.reduce((a, q) => a + (opt.known(q.d) ? 5 : 1), 0);
    for (const deg of [...new Set([lastTurn, 0, 90, 270, 180])]) {
      opt.step('Reading the page…');
      const t = turn(src, deg), pg = clean(t);
      if (t !== src) free(t);
      const ws = await words(w, pg.c, '11'), hs = hits(ws), s = score(hs);
      if (!best || s > best.s) { if (best) free(best.pg.c); best = { deg, pg, ws, hs, s }; } else free(pg.c);
      if (s >= 10 || hs.length >= 8) break;
    }
    if (!best.hs.length) { free(best.pg.c); return []; }
    lastTurn = best.deg;
    const { pg, ws, hs } = best, H = median(hs.map((q) => q.y1 - q.y0)), W = median(hs.map((q) => q.x1 - q.x0));
    // 2. The consumer no. column: numbers under one another. Its left edge is a straight line, also on a slightly turned photo.
    const good = hs.filter((q) => opt.known(q.d)), seed = good.length ? good : hs;
    let col = [];
    for (const a of seed) { const l = hs.filter((q) => Math.abs((q.x0 + q.x1) / 2 - (a.x0 + a.x1) / 2) < W * 0.6 + Math.abs(q.y0 - a.y0) * 0.06); if (l.length > col.length) col = l; }
    let k = 0, m = median(col.map((q) => q.x0));
    if (col.length > 2) {
      const sl = []; for (let i = 0; i < col.length; i++) for (let j = i + 1; j < col.length; j++) if (Math.abs(col[j].y0 - col[i].y0) > H * 3) sl.push((col[j].x0 - col[i].x0) / (col[j].y0 - col[i].y0));
      k = median(sl); m = median(col.map((q) => q.x0 - k * q.y0));
    }
    const pad = Math.round(H * 0.7), left = (y) => Math.round(m + k * y) - pad, wide = Math.round(W + 2 * pad);
    // 3. Rows of that column: bands with ink. Every band is read again alone, digits only.
    const ink = new Uint16Array(pg.h);
    for (let y = 0; y < pg.h; y++) { const l = Math.max(0, left(y)), r = Math.min(pg.w, l + wide); let s = 0; for (let X = l, o = y * pg.w; X < r; X++) if (pg.g[o + X] < 140) s++; ink[y] = s; }
    const bands = []; let s0 = -1;
    for (let y = 0; y <= pg.h; y++) { const on = y < pg.h && ink[y] >= 3; if (on && s0 < 0) s0 = y; if (!on && s0 >= 0) { const b = bands[bands.length - 1]; if (b && s0 - b[1] <= 2) b[1] = y; else bands.push([s0, y]); s0 = -1; } }
    const rows = bands.filter(([a, b]) => b - a >= H * 0.55 && b - a <= H * 2.2);
    await w.setParameters({ tessedit_pageseg_mode: '7', tessedit_char_whitelist: '0123456789' });
    const list = [], cut = (a, b, mid) => { const c = canvas(wide, b - a); c.getContext('2d').drawImage(pg.c, left(mid), a, wide, b - a, 0, 0, wide, b - a); const u = c.toDataURL('image/png'); free(c); return u; };
    for (let i = 0; i < rows.length; i++) {
      if (i % 5 === 0) opt.step('Reading consumer numbers ' + (i + 1) + ' / ' + rows.length + '…');
      const [a, b] = rows[i], mid = (a + b) / 2, sc = Math.min(3, Math.max(1, 44 / (b - a))), py = Math.round(H * 0.35);
      const c = canvas(wide * sc + 20, (b - a + 2 * py) * sc), x = c.getContext('2d');
      x.fillStyle = '#fff'; x.fillRect(0, 0, c.width, c.height); x.imageSmoothingQuality = 'high';
      x.drawImage(pg.c, left(mid), a - py, wide, b - a + 2 * py, 10, 0, wide * sc, (b - a + 2 * py) * sc);
      // Only the number itself: ink joined to the middle, so what is left of a slanted cell line beside it is not read as a digit.
      const L0 = left(mid), used = []; for (let X = 0; X < wide; X++) { const xx = L0 + X; let s = 0; if (xx >= 0 && xx < pg.w) for (let y = a; y < b; y++) if (pg.g[y * pg.w + xx] < 150) s++; used.push(s > 0); }
      let l = wide >> 1, r1 = l; for (let X = l, g = 0; X >= 0 && g < H * 0.4; X--) { if (used[X]) { l = X; g = 0; } else g++; } for (let X = r1, g = 0; X < wide && g < H * 0.4; X++) { if (used[X]) { r1 = X; g = 0; } else g++; }
      x.fillRect(0, 0, 10 + (l - 2) * sc, c.height); x.fillRect(10 + (r1 + 3) * sc, 0, c.width, c.height);
      const r = await w.recognize(c, {}, { text: true }), d2 = r.data.text.replace(/\D/g, '');
      const h1 = col.find((q) => q.y0 < b && q.y1 > a), d1 = h1 ? h1.d : '';
      const ok = [d2, d1].filter((v) => v.length === 11), pick = ok.find((v) => opt.known(v)) || ok[0] || '';
      if (d1 || d2.length >= 7) list.push({ no: pick, raw: pick || (d2.length >= d1.length ? d2 : d1), alt: ok.find((v) => v !== pick) || '', conf: Math.round(r.data.confidence), mid, img: c.toDataURL('image/png') });
      free(c);
    }
    // Numbers seen in step 1 that no band covered are kept too: a row is never lost silently.
    col.forEach((q) => { const mid = (q.y0 + q.y1) / 2; if (!list.some((r) => Math.abs(r.mid - mid) < H * 0.9)) { const py = Math.round(H * 0.35); list.push({ no: q.d, raw: q.d, alt: '', conf: Math.round(q.conf), mid, img: cut(q.y0 - py, q.y1 + py, mid) }); } });
    list.sort((p, q) => p.mid - q.mid);
    // 4. Other text of the row (name, address, amount), only for the check on the screen. The lean of the rows is found near the
    //    consumer no. first and then followed outwards, so on a slanted photo a row never picks up the text of the next one.
    const mids = list.map((q) => q.mid), gap = median(mids.slice(1).map((y, i) => y - mids[i])) || H * 3, yc = pg.h / 2;
    const rest = ws.filter((v) => digits(v.t).length !== 11 && v.x1 - v.x0 > H * 0.6 && v.conf > 30).map((v) => ({ t: v.t, x0: v.x0, x: (v.x0 + v.x1) / 2, y: (v.y0 + v.y1) / 2 }));
    const dx = (v) => v.x - (m + k * v.y + W / 2), near = (y) => { let j = 0; for (let i = 1; i < mids.length; i++) if (Math.abs(mids[i] - y) < Math.abs(mids[j] - y)) j = i; return j; };
    let A = 0, C = 0; // lean at height y = A + C * (y - yc) / pg.h
    const at = (v, a, c) => v.y - (a + c * (v.y - yc) / pg.h) * dx(v);
    if (mids.length > 2) for (let D = W * 2.5, st = 0.012, n = 7; ; D *= 1.7, st = gap / D / 9, n = 3) {
      const use = rest.filter((v) => Math.abs(dx(v)) < D && v.y > mids[0] - gap && v.y < mids[mids.length - 1] + gap);
      let bs = null;
      for (let i = -n; i <= n; i++) for (let j = -n; j <= n; j++) {
        const a = A + i * st, c = C + j * st; let s = (Math.abs(i) + Math.abs(j)) * 0.001 * use.length;
        for (const v of use) { const y = at(v, a, c); s += Math.min(0.5, Math.abs(mids[near(y)] - y) / gap); }
        if (!bs || s < bs.s) bs = { s, a, c };
      }
      if (use.length > 5) { A = bs.a; C = bs.c; }
      if (D > pg.w * 1.2) break;
    }
    list.forEach((q) => { q.ws = []; });
    rest.forEach((v) => { const y = at(v, A, C), j = near(y); if (Math.abs(mids[j] - y) < gap * 0.5) list[j].ws.push(v); });
    list.forEach((q) => { q.row = q.ws.sort((u, v) => u.x0 - v.x0).map((v) => v.t); delete q.ws; delete q.mid; });
    free(pg.c);
    return list;
  }

  // Long side 3400 px: small print stays clear and a phone has room for it.
  function fit(w, h) { const s = Math.min(3400 / Math.max(w, h), 2); return [w * s, h * s]; }
  async function readImage(blob, opt) {
    let bmp;
    try { bmp = await createImageBitmap(blob, { imageOrientation: 'from-image' }); }
    catch (e) { throw new Error('badimage'); }
    const [w, h] = fit(bmp.width, bmp.height), c = canvas(w, h), x = c.getContext('2d');
    x.imageSmoothingQuality = 'high'; x.drawImage(bmp, 0, 0, c.width, c.height); bmp.close();
    try { return await readCanvas(c, opt); } finally { free(c); }
  }
  async function readPdf(blob, opt) {
    const lib = await pdf();
    let doc;
    try { doc = await lib.getDocument({ data: new Uint8Array(await blob.arrayBuffer()), isEvalSupported: false }).promise; }
    catch (e) { throw new Error(e && e.name === 'PasswordException' ? 'password' : 'badpdf'); }
    const out = [];
    try {
      for (let i = 1; i <= doc.numPages; i++) {
        const pre = doc.numPages > 1 ? 'Page ' + i + ' of ' + doc.numPages + ': ' : '', page = await doc.getPage(i);
        opt.step(pre + 'opening…');
        // A PDF made on a computer has real text: taken as it is, no picture reading.
        const its = (await page.getTextContent()).items.filter((t) => t.str && t.str.trim());
        const nos = its.filter((t) => /(^|\D)\d{11}(\D|$)|\d{5}\s*\/\s*\d{5}\s*\/\s*\d/.test(t.str));
        if (nos.length) {
          const side = Math.abs(nos[0].transform[1]) > Math.abs(nos[0].transform[0]), pos = (t) => (side ? t.transform[4] : t.transform[5]), run = (t) => (side ? t.transform[5] : t.transform[4]);
          const ys = nos.map(pos), gap = median(ys.slice(1).map((y, j) => Math.abs(y - ys[j])).filter((d) => d > 2)) || 16;
          nos.forEach((t) => { const no = (t.str.match(/(?:^|\D)(\d{11})(?:\D|$)/) || [])[1] || t.str.match(/\d{5}\s*\/\s*\d{5}\s*\/\s*\d/)[0].replace(/\D/g, ''); out.push({ no, raw: no, alt: '', conf: 100, img: '', text: true, row: its.filter((q) => q !== t && Math.abs(pos(q) - pos(t)) < gap * 0.5).sort((a, b) => run(a) - run(b)).flatMap((q) => q.str.trim().split(/\s+/)) }); });
          continue;
        }
        const v1 = page.getViewport({ scale: 1 }), [w] = fit(v1.width * 4, v1.height * 4), vp = page.getViewport({ scale: w / v1.width }), c = canvas(vp.width, vp.height);
        await page.render({ canvasContext: c.getContext('2d'), viewport: vp }).promise;
        try { out.push(...await readCanvas(c, Object.assign({}, opt, { step: (t) => opt.step(pre + t) }))); } finally { free(c); }
        page.cleanup();
      }
    } finally { doc.destroy(); }
    return out;
  }
  // Gives the memory back when the import box is closed.
  async function stop() { const w = wk; wk = null; if (w) { try { (await w).terminate(); } catch (e) { /* not started */ } } }
  window.bdOcr = { readImage, readPdf, stop };
})();
