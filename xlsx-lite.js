/* Minimal .xlsx writer (no library, no CDN): inline strings, numbers, formulas with cached values,
   merged cells, column widths, row heights and a fixed set of styles matching the PMMC results workbook.
   Usage: const wb = XLSXLite.book(); wb.sheet("MAP 1", rows, {merges:["A1:H1"], cols:[8,10], heights:{1:28}}); wb.save("file.xlsx");
   A cell is a value, or {v, f, s}: v = value, f = formula (no "="), s = style name (see STYLES). */
(function(){
  // fonts: 0 normal, 1 title white bold 13, 2 meta grey bold 9, 3 head white bold 10, 4 bold, 5 green bold
  const FONTS = ['<font><sz val="11"/><name val="Calibri"/></font>',
    '<font><b/><sz val="13"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>',
    '<font><b/><sz val="9"/><color rgb="FF94A3B8"/><name val="Calibri"/></font>',
    '<font><b/><sz val="10"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>',
    '<font><b/><sz val="11"/><name val="Calibri"/></font>',
    '<font><b/><sz val="10"/><color rgb="FF16A34A"/><name val="Calibri"/></font>'];
  // fills 0/1 reserved by Excel, then: 2 title, 3 meta, 4 head, 5 gold, 6 silver, 7 bronze, 8 white, 9 alt
  const FILL_RGB = ["1E293B", "0F172A", "334155", "FEF3C7", "E2E8F0", "FFEDD5", "FFFFFF", "F8FAFC"];
  const FILLS = ['<fill><patternFill patternType="none"/></fill>', '<fill><patternFill patternType="gray125"/></fill>']
    .concat(FILL_RGB.map(c => `<fill><patternFill patternType="solid"><fgColor rgb="FF${c}"/><bgColor indexed="64"/></patternFill></fill>`));
  const ROWFILL = { gold: 5, silver: 6, bronze: 7, white: 8, alt: 9 };
  const STYLES = {}; const XF = ['<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'];
  function addXf(name, font, fill, h){ STYLES[name] = XF.length; XF.push(`<xf numFmtId="0" fontId="${font}" fillId="${fill}" borderId="0" xfId="0" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="${h || "center"}" vertical="center"/></xf>`); }
  addXf("title", 1, 2); addXf("meta", 2, 3); addXf("head", 3, 4);
  Object.entries(ROWFILL).forEach(([k, f]) => { addXf(k, 0, f); addXf(k + "-b", 4, f); addXf(k + "-yes", 5, f); addXf(k + "-l", 0, f, "left"); addXf(k + "-bl", 4, f, "left"); });
  const STYLES_XML = `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="${FONTS.length}">${FONTS.join("")}</fonts><fills count="${FILLS.length}">${FILLS.join("")}</fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="${XF.length}">${XF.join("")}</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>`;

  const x = s => String(s).replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c])).replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g, "");
  const col = n => { let s = ""; n++; while (n){ const m = (n - 1) % 26; s = String.fromCharCode(65 + m) + s; n = Math.floor((n - 1) / 26); } return s; };
  const sheetName = (n, used) => { let s = String(n).replace(/[\[\]:*?\/\\]/g, " ").slice(0, 31).trim() || "Sheet"; let k = s, i = 2; while (used.has(k.toLowerCase())) k = s.slice(0, 28) + " " + i++; used.add(k.toLowerCase()); return k; };

  function sheetXml(rows, o){
    const cols = (o.cols || []).map((w, i) => `<col min="${i + 1}" max="${i + 1}" width="${w}" customWidth="1"/>`).join("");
    const data = rows.map((row, ri) => {
      const r = ri + 1, ht = o.heights && o.heights[r] ? ` ht="${o.heights[r]}" customHeight="1"` : "";
      return `<row r="${r}"${ht}>` + row.map((c, ci) => {
        if (c == null || c === "") return "";
        const cell = typeof c === "object" ? c : { v: c }, ref = col(ci) + r, s = cell.s != null && STYLES[cell.s] != null ? ` s="${STYLES[cell.s]}"` : "";
        if (cell.f) return `<c r="${ref}"${s}><f>${x(cell.f)}</f>${cell.v != null ? `<v>${+cell.v}</v>` : ""}</c>`;
        if (typeof cell.v === "number" && isFinite(cell.v)) return `<c r="${ref}"${s}><v>${cell.v}</v></c>`;
        if (cell.v == null || cell.v === "") return s ? `<c r="${ref}"${s}/>` : "";
        return `<c r="${ref}"${s} t="inlineStr"><is><t xml:space="preserve">${x(cell.v)}</t></is></c>`;
      }).join("") + `</row>`;
    }).join("");
    const merges = (o.merges || []).length ? `<mergeCells count="${o.merges.length}">${o.merges.map(m => `<mergeCell ref="${m}"/>`).join("")}</mergeCells>` : "";
    return `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheetViews><sheetView workbookViewId="0"${o.freeze ? `><pane ySplit="${o.freeze}" topLeftCell="A${o.freeze + 1}" activePane="bottomLeft" state="frozen"/></sheetView>` : "/>"}</sheetViews>${cols ? `<cols>${cols}</cols>` : ""}<sheetData>${data}</sheetData>${merges}</worksheet>`;
  }

  // ZIP (stored, no compression) with CRC-32
  const CRC = (() => { const t = new Uint32Array(256); for (let n = 0; n < 256; n++){ let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1; t[n] = c >>> 0; } return t; })();
  const crc32 = b => { let c = 0xFFFFFFFF; for (let i = 0; i < b.length; i++) c = CRC[(c ^ b[i]) & 0xFF] ^ (c >>> 8); return (c ^ 0xFFFFFFFF) >>> 0; };
  function zip(files){
    const enc = new TextEncoder(), parts = [], central = []; let off = 0;
    const d = new Date(), dt = ((d.getFullYear() - 1980) << 9) | ((d.getMonth() + 1) << 5) | d.getDate(), tm = (d.getHours() << 11) | (d.getMinutes() << 5) | (d.getSeconds() >> 1);
    files.forEach(([name, text]) => {
      const nb = enc.encode(name), db = enc.encode(text), c = crc32(db);
      const h = new DataView(new ArrayBuffer(30));
      h.setUint32(0, 0x04034b50, true); h.setUint16(4, 20, true); h.setUint16(6, 0x0800, true); h.setUint16(8, 0, true); h.setUint16(10, tm, true); h.setUint16(12, dt, true);
      h.setUint32(14, c, true); h.setUint32(18, db.length, true); h.setUint32(22, db.length, true); h.setUint16(26, nb.length, true); h.setUint16(28, 0, true);
      parts.push(new Uint8Array(h.buffer), nb, db);
      const cd = new DataView(new ArrayBuffer(46));
      cd.setUint32(0, 0x02014b50, true); cd.setUint16(4, 20, true); cd.setUint16(6, 20, true); cd.setUint16(8, 0x0800, true); cd.setUint16(10, 0, true); cd.setUint16(12, tm, true); cd.setUint16(14, dt, true);
      cd.setUint32(16, c, true); cd.setUint32(20, db.length, true); cd.setUint32(24, db.length, true); cd.setUint16(28, nb.length, true); cd.setUint32(42, off, true);
      central.push(new Uint8Array(cd.buffer), nb);
      off += 30 + nb.length + db.length;
    });
    const cdSize = central.reduce((a, b) => a + b.length, 0), e = new DataView(new ArrayBuffer(22));
    e.setUint32(0, 0x06054b50, true); e.setUint16(8, files.length, true); e.setUint16(10, files.length, true); e.setUint32(12, cdSize, true); e.setUint32(16, off, true);
    return new Blob(parts.concat(central, [new Uint8Array(e.buffer)]), { type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" });
  }

  function book(){
    const sheets = [], used = new Set();
    return {
      sheet(name, rows, o){ sheets.push({ name: sheetName(name, used), xml: sheetXml(rows, o || {}) }); return this; },
      blob(){
        const files = [
          ["[Content_Types].xml", `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>${sheets.map((s, i) => `<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join("")}</Types>`],
          ["_rels/.rels", `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>`],
          ["xl/workbook.xml", `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>${sheets.map((s, i) => `<sheet name="${x(s.name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>`).join("")}</sheets><calcPr calcId="191029" fullCalcOnLoad="1"/></workbook>`],
          ["xl/_rels/workbook.xml.rels", `<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">${sheets.map((s, i) => `<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>`).join("")}<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>`],
          ["xl/styles.xml", STYLES_XML]
        ].concat(sheets.map((s, i) => [`xl/worksheets/sheet${i + 1}.xml`, s.xml]));
        return zip(files);
      },
      save(filename){
        const u = URL.createObjectURL(this.blob()), a = document.createElement("a");
        a.href = u; a.download = filename; document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(u), 4000);
      }
    };
  }
  // style name for a data row: rank 1-3 gold/silver/bronze, then alternating
  const rowStyle = i => i === 0 ? "gold" : i === 1 ? "silver" : i === 2 ? "bronze" : (i % 2 ? "white" : "alt");
  window.XLSXLite = { book, col, rowStyle };
})();
