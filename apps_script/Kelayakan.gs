// ============================================================================
// ANALISA KELAYAKAN UJIAN (v1.70.0)
// Per siswa ditampilkan sekaligus: kelayakan UTS, UAS, dan UPK (UPK hanya rombel kelas akhir 6 / 9 / 12).
// - Akademik (per mapel; UTS = sesi 1 s.d. sebelum UTS, UAS = seluruh sesi semester):
//   * Ketuntasan sesi: item tiap sesi biasa yang sudah dibuka (Materi dibuka, Diskusi ditanggapi, Ujian/kuis sesi dikirim)
//     >= syarat (Aturan Nilai, bawaan 80%). Item sesi yang masih berjalan hanya dihitung bila sudah dikerjakan.
//   * Absensi: persen absensi online + 10% x persen kehadiran tatap muka (scan QR), maks. 100%, >= syarat.
// - Keuangan (semua ujian): seluruh tagihan aktif yang sudah jatuh tempo (atau tanpa jatuh tempo) lunas 100%
//   (keringanan sampai sisa 0 = lunas). UPK hanya menilai keuangan.
// - Status: Layak / Layak dengan catatan (permohonan disetujui KS) / Belum layak.
// - Permohonan (per jenis ujian): diajukan siswa lewat tombol (hanya saat Belum layak) atau dicatat petugas saat orang tua
//   menghadap (Kurikulum: pernyataan orang tua; Keuangan: janji bayar tanggal & nominal). Diteruskan otomatis ke bagian
//   terkait (akademik -> Koordinator Kurikulum, keuangan -> Bendahara, keduanya -> dua bagian), lalu didisposisi ke KS.
//   Bagian terkait dapat memanggil siswa lewat notifikasi. Admin dapat melakukan semuanya.
// - Janji bayar lewat tanggal tetapi pembayaran sejak pengajuan < nominal janji -> izin keuangan gugur (kembali Belum layak),
//   Bendahara & KS diberi tahu.
// - Gerbang mulai ujian (menggantikan syarat kehadiran & syarat bayar lama; dispensasi lama tetap dihormati).
// - Tutor (mapel yang diampu) & Koordinator Unit (siswa unitnya): hanya lihat akademik, tanpa keuangan, tanpa tindakan.
// ============================================================================
var KL = {
  TAB: 'PERMOHONAN KELAYAKAN',
  HDR: ['ID', 'WAKTU', 'ID WB', 'NAMA', 'ROMBEL', 'TAHUN', 'SEMESTER', 'UJIAN', 'JENIS', 'MAPEL KURANG', 'SISA SAAT AJU', 'ALASAN', 'SUMBER', 'DICATAT OLEH',
    'PERNYATAAN ORTU', 'JANJI TANGGAL', 'JANJI NOMINAL',
    'REK AKADEMIK', 'REK AKADEMIK CATATAN', 'REK AKADEMIK OLEH', 'REK AKADEMIK PADA',
    'REK KEUANGAN', 'REK KEUANGAN CATATAN', 'REK KEUANGAN OLEH', 'REK KEUANGAN PADA',
    'STATUS', 'KS OLEH', 'KS CATATAN', 'KS PADA', 'PANGGILAN', 'KEU GUGUR', 'CATATAN SISTEM', 'BUKA ULANG', 'NILAI DIBUKA'],
  UJIAN: ['UTS', 'UAS', 'UPK'],
  TAMBAH_TM: 0.1,
  SEMUA: ['Admin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Bendahara'],
  // v1.94.0: rekomendasi akademik (dispensasi) oleh Koordinator Unit (unit siswa), Pengampu Mapel (mapel siswa), atau Admin
  AKADEMIK: ['Admin', 'Koordinator Unit', 'Tutor'],
  KEUANGAN: ['Admin', 'Bendahara'],
  PUTUS: ['Admin', 'Kepala Sekolah'],
  AKTIF: ['Menunggu rekomendasi', 'Menunggu KS'],
  PERNYATAAN: 'Orang tua/wali menyatakan siap mendampingi dan menjaga agar ketidaktuntasan dan ketidakhadiran ini tidak terulang di masa depan.'
};
if (typeof API_FLUTTER !== 'undefined' && API_FLUTTER && API_FLUTTER.TAMBAHAN) {
  ['waSiswaKelayakan', 'waSiswaKelayakanAju'].forEach(function(f) { API_FLUTTER.TAMBAHAN[f] = true; });
}

// ---------- data (sekali baca per eksekusi) ----------
// v1.93.0: data per semester (smt 1/2 tahun ajaran berjalan); tanpa argumen = semester aktif (perilaku lama).
var KL_MEMO_ = {};
function klData_(smtPilih) {
  var kunci = smtPilih === 1 || smtPilih === 2 ? smtPilih : 'aktif';
  if (KL_MEMO_[kunci]) return KL_MEMO_[kunci];
  var per0 = nilPeriode_(), smt = kunci === 'aktif' ? per0.smt : kunci;
  if (KL_MEMO_[smt]) return (KL_MEMO_[kunci] = KL_MEMO_[smt]);
  var per = smt === per0.smt ? per0 : nilPeriode_({ tahun: per0.tahun, semester: smt === 1 ? 'Ganjil' : 'Genap' });
  var at = nilAturan_(), cfg = taBaca_(), now = Date.now();
  var d = { per: per, periodeAktif: smt === per0.smt, at: at, cfg: cfg, syarat: Number(at.syaratHadir) || 80, hari: absHariIni_(), peta: hdrPetaBm_(), siswaBm: hdrSiswaBm_(),
    item: {}, baca: {}, jawab: {}, hk: {}, sesiAkhir: {}, nmMapel: honNamaMapel_(), rb: honProgramRombel_(), sesiSt: {} };
  var aktifTa = String(cfg.label || '').trim() === String(per.tahun).trim() && per.smt >= 1 && per.smt <= cfg.jumlahSemester;
  if (aktifTa) {
    for (var n = 1; n <= cfg.sesiPerSemester; n++) {
      if (taJenis_(cfg, n) !== 'Biasa') continue;
      var info = taInfo_(cfg, per.smt, n, now);
      if (info.status !== 'mendatang') { d.sesiSt[n] = info.status; d.sesiAkhir[n] = info.selesaiMs; }
    }
    // UTS: batas tanggal tatap muka = sehari sebelum sesi UTS dimulai
    try { d.utsMulai = taInfo_(cfg, per.smt, cfg.uts, now).mulaiIso; } catch (e) {}
  }
  var ujSet = {};
  try { ujJadwalSemua_().forEach(function(j) { if (j.idUjian) ujSet[String(j.idUjian)] = true; }); } catch (e1) {}
  if (aktifTa) {
    try {
      var v = materiTanpaKonten_(), c = materiCols_();   // v1.88.5
      for (var i = 1; i < v.length; i++) {
        var r = v[i], id = sTeks_(r[c.id - 1]).trim(), jenis = sTeks_(r[c.jenis - 1]).trim();
        if (!id || sTeks_(r[c.status - 1]).trim() !== 'Aktif' || ['Materi', 'Diskusi', 'Ujian'].indexOf(jenis) < 0) continue;
        if (jenis === 'Ujian' && ujSet[id]) continue;   // UTS/UAS terjadwal bukan bagian sesi
        var p = taParse_(cfg, c.sesi ? r[c.sesi - 1] : '');
        if (!p || p.smt !== per.smt || !d.sesiSt[p.n]) continue;
        var idM = sTeks_(r[c.idMapel - 1]).trim();
        // v1.153.3: item yang diunggah tutor SETELAH sesinya berakhir (terlambat) tidak merugikan siswa:
        // hanya dihitung bila sudah dikerjakan / dibuka (sama seperti item sesi yang masih berjalan).
        var dibuat = c.dibuatPada ? r[c.dibuatPada - 1] : '', msBuat = dibuat instanceof Date ? dibuat.getTime() : (dibuat ? new Date(dibuat).getTime() : NaN);
        var telat = !isNaN(msBuat) && d.sesiAkhir[p.n] > 0 && msBuat > d.sesiAkhir[p.n];
        (d.item[idM] = d.item[idM] || []).push({ id: id, jenis: jenis, judul: sTeks_(r[c.judul - 1]).slice(0, 80), n: p.n, lewat: d.sesiSt[p.n] === 'lewat', telat: telat });
      }
    } catch (e2) {}
    try {
      var sb = SpreadsheetApp.getActiveSpreadsheet().getSheetByName(BACA.SHEET);
      if (sb && sb.getLastRow() > 1) sb.getRange(2, 1, sb.getLastRow() - 1, 4).getValues().forEach(function(x) {
        d.baca[sTeks_(x[0]).trim() + '|' + sTeks_(x[2]).trim() + '|' + normNama_(x[3])] = true;
      });
    } catch (e3) {}
    try {
      var vj = getSheetData(CONFIG.SHEETS.JAWABAN);
      if (vj.length) {
        var hd = vj[0].map(function(z) { return String(z).trim(); });
        var iR = hd.indexOf('ID Rombel'), iMt = hd.indexOf('ID Materi'), iS = hd.indexOf('Nama Siswa');
        for (var a = 1; a < vj.length; a++) d.jawab[sTeks_(vj[a][iR]).trim() + '|' + sTeks_(vj[a][iMt]).trim() + '|' + normNama_(vj[a][iS])] = true;
      }
    } catch (e4) {}
  }
  KL_MEMO_[smt] = d;
  if (d.periodeAktif) KL_MEMO_.aktif = d;
  return d;
}
function klBatas_(d, ujian) { return ujian === 'UTS' ? Math.max(0, d.cfg.uts - 1) : d.cfg.sesiPerSemester; }
function klAkhir_(d, idRombelSim) { var r = d.rb[idRombelSim]; return !!r && ujsKelasAkhir_(r.nama); }
function klHk_(d, ujian, key) {
  var k = ujian + '|' + key;
  if (d.hk[k]) return d.hk[k];
  var per = d.per;
  if (ujian === 'UTS' && d.utsMulai) {
    var batas = Utilities.formatDate(new Date(new Date(d.utsMulai + 'T00:00:00+07:00').getTime() - 86400000), absTz_(), 'yyyy-MM-dd');
    per = { tahun: d.per.tahun, semester: d.per.semester + '|UTS', smt: d.per.smt, dari: d.per.dari, sampai: batas < d.per.sampai ? batas : d.per.sampai };
  }
  return (d.hk[k] = nilHadirKelas_(per, key));
}

// ---------- komponen akademik ----------
function klTuntas_(d, bmKu, c, batas, rinci) {
  var done = 0, total = 0, kurang = [];
  if (!c) return { done: 0, total: 0, persen: null, kurang: [] };
  var nn = normNama_(c.nama);
  bmKu.forEach(function(b) {
    (d.item[b.idMapel] || []).forEach(function(it) {
      if (it.n > batas) return;
      var k = c.idRombel + '|' + it.id + '|' + nn, sudah = it.jenis === 'Materi' ? !!(d.baca[k] || d.jawab[k]) : !!d.jawab[k];
      if (!sudah && (!it.lewat || it.telat)) return;   // sesi berjalan / diunggah terlambat: hanya dihitung bila sudah dikerjakan
      total++;
      if (sudah) done++;
      else if (rinci && kurang.length < 40) kurang.push({ sesi: it.n, jenis: it.jenis, judul: it.judul });
    });
  });
  return { done: done, total: total, persen: total ? nilBulat_(done * 100 / total) : null, kurang: kurang };
}
function klOnline_(d, bmKu, c, batas) {
  var on = hdrOnline_(d.per);
  if (!on.aktif || !c || !bmKu.length) return { hadir: 0, total: 0 };
  var nn = normNama_(c.nama), set = {}, total = 0, h = 0;
  bmKu.forEach(function(b) { var x = on.hadir[b.idMapel + '|' + nn]; if (x) Object.keys(x).forEach(function(k) { if (Number(k.split('|')[1]) <= batas) set[k] = true; }); });
  Object.keys(on.wajibLewat).forEach(function(k) { if (Number(k.split('|')[1]) <= batas) total++; });
  Object.keys(set).forEach(function(k) { h++; if (!on.wajibLewat[k]) total++; });
  return { hadir: h, total: total };
}
// Rumus A: persen online + 10% x persen tatap muka, maks. 100.
function klPersenAbsen_(on, tm) {
  var po = on.total ? on.hadir * 100 / on.total : null, pt = tm.total ? tm.hadir * 100 / tm.total : null;
  if (po === null && pt === null) return { persen: null, online: po, tatapMuka: pt };
  var ps = po === null ? pt : Math.min(100, po + (pt || 0) * KL.TAMBAH_TM);
  return { persen: nilBulat_(ps), online: po === null ? null : nilBulat_(po), tatapMuka: pt === null ? null : nilBulat_(pt) };
}
function klMapel_(d, w, c, key, bmKu, ujian, rinci) {
  var batas = klBatas_(d, ujian), kode = key.split('|')[1];
  var t = klTuntas_(d, bmKu, c, batas, rinci);
  var on = klOnline_(d, bmKu, c, batas), tm = { hadir: 0, total: 0 };
  try { var g = klHk_(d, ujian, key).gabung(w.id); tm = { hadir: g.tatapMuka.hadir, total: g.tatapMuka.total }; } catch (e) {}
  var ab = klPersenAbsen_(on, tm);
  var okT = t.persen === null || t.persen >= d.syarat, okA = ab.persen === null || ab.persen >= d.syarat;
  return { kode: kode, nama: d.nmMapel[kode] || kode, tuntas: t, absen: { persen: ab.persen, online: { hadir: on.hadir, total: on.total, persen: ab.online },
    tatapMuka: { hadir: tm.hadir, total: tm.total, persen: ab.tatapMuka } }, okTuntas: okT, okAbsen: okA, ok: okT && okA };
}

// ---------- keuangan ----------
function klKeu_(d, w) {
  if (!d.tag) { d.tag = keuTagSemua_().data.filter(function(t) { return t.aktif; }); d.pb = keuBayarPeta_(); }
  var sisa = 0, rinci = [];
  d.tag.forEach(function(tag) {
    if (tag.jatuhTempo && String(tag.jatuhTempo) > d.hari) return;
    // v1.101.4: biaya Aktivasi QR ID Card bukan syarat ujian (akibatnya sendiri: QR belum bisa dipakai absen)
    if (typeof AQR !== 'undefined' && tag.kategori === AQR.KAT) return;
    var r = keuRinci_(tag, [w], d.pb)[0];
    if (!r || r.sisa <= 0) return;
    sisa += r.sisa;
    rinci.push({ nama: tag.nama, sisa: r.sisa, jatuhTempo: tag.jatuhTempo || '' });
  });
  return { sisa: sisa, ok: sisa <= 0, tagihan: rinci };
}

// ---------- permohonan ----------
function klAjuBaca_() {
  var t = absBaca_(KL.TAB, KL.HDR), out = [];
  for (var i = 1; i < t.v.length; i++) {
    var o = { baris: i + 1 };
    KL.HDR.forEach(function(h) { var x = absNilai_(t, t.v[i], h); o[h] = x instanceof Date ? Utilities.formatDate(x, absTz_(), 'yyyy-MM-dd') : sTeks_(x); });
    if (o['ID']) out.push(o);
  }
  return { t: t, data: out };
}
function klAjuUbah_(t, baris, isi) {
  Object.keys(isi).forEach(function(k) { var c = absCol_(t, k); if (c >= 0) t.sh.getRange(baris, c + 1).setValue(isi[k]); });
}
function klAjuPeriode_(d) {
  if (d.aju) return d.aju;
  var r = klAjuBaca_();
  d.ajuT = r.t;
  return (d.aju = r.data.filter(function(x) { return x['TAHUN'] === d.per.tahun && x['SEMESTER'] === d.per.semester; }));
}
function klPakaiAka_(x) { return x['JENIS'] !== 'Keuangan'; }
function klPakaiKeu_(x) { return x['JENIS'] !== 'Akademik'; }
// Izin dari permohonan yang disetujui KS (+ cek janji bayar). keuNow: hasil klKeu_ siswa itu.
function klIzin_(d, w, ujian, keuNow) {
  var out = { aka: false, keu: false, catatan: [], aktif: null, terakhir: null };
  klAjuPeriode_(d).forEach(function(x) {
    if (x['ID WB'] !== w.id || x['UJIAN'] !== ujian) return;
    out.terakhir = x;
    if (KL.AKTIF.indexOf(x['STATUS']) >= 0) out.aktif = x;
    if (x['STATUS'] !== 'Disetujui') return;
    if (klPakaiAka_(x)) { out.aka = true; out.catatan.push('Akademik: ' + (x['KS CATATAN'] || 'disetujui KS')); }
    if (klPakaiKeu_(x)) {
      var gugur = !!x['KEU GUGUR'];
      if (!gugur && x['JANJI TANGGAL'] && x['JANJI TANGGAL'] < d.hari && keuNow && keuNow.sisa > 0) {
        var dibayar = (Number(x['SISA SAAT AJU']) || 0) - keuNow.sisa;
        if (dibayar < (Number(x['JANJI NOMINAL']) || 0)) {
          gugur = true;
          try {
            klAjuUbah_(d.ajuT || klAjuBaca_().t, x.baris, { 'KEU GUGUR': absWaktu_(), 'CATATAN SISTEM': 'Janji bayar ' + honRp_(Number(x['JANJI NOMINAL']) || 0) + ' sampai ' + x['JANJI TANGGAL'] + ' tidak ditepati (dibayar ' + honRp_(Math.max(0, dibayar)) + ').' });
            x['KEU GUGUR'] = absWaktu_();
            npKirim_('kl_janji', { judul: 'Janji bayar tidak ditepati: ' + x['NAMA'], isi: ujian + ' · janji ' + honRp_(Number(x['JANJI NOMINAL']) || 0) + ' sampai ' + x['JANJI TANGGAL'] + '. Status kembali Belum layak.', aksi: 'kelayakan', ref: 'janji|' + x['ID'] });
            npKirim_('kl_putus', { judul: 'Kelayakan ' + ujian + ' kembali Belum layak', isi: 'Janji bayar sampai ' + x['JANJI TANGGAL'] + ' belum ditepati. Hubungi bagian keuangan.', aksi: 'kelayakan_saya', siswa: [w.id], ref: 'janjiS|' + x['ID'] });
          } catch (e) {}
        }
      }
      if (!gugur) { out.keu = true; out.catatan.push('Keuangan: janji bayar ' + honRp_(Number(x['JANJI NOMINAL']) || 0) + (x['JANJI TANGGAL'] ? ' sampai ' + x['JANJI TANGGAL'] : '') + (x['KS CATATAN'] ? ' · ' + x['KS CATATAN'] : '')); }
    }
  });
  return out;
}
function klAjuRingkas_(x) {
  if (!x) return null;
  return { id: x['ID'], waktu: x['WAKTU'], ujian: x['UJIAN'], jenis: x['JENIS'], status: x['STATUS'], sumber: x['SUMBER'], alasan: x['ALASAN'], mapelKurang: x['MAPEL KURANG'],
    janjiTanggal: x['JANJI TANGGAL'], janjiNominal: Number(x['JANJI NOMINAL']) || 0, pernyataan: x['PERNYATAAN ORTU'],
    rekAkademik: x['REK AKADEMIK'], rekAkademikCatatan: x['REK AKADEMIK CATATAN'], rekAkademikOleh: x['REK AKADEMIK OLEH'],
    rekKeuangan: x['REK KEUANGAN'], rekKeuanganCatatan: x['REK KEUANGAN CATATAN'], rekKeuanganOleh: x['REK KEUANGAN OLEH'],
    ksOleh: x['KS OLEH'], ksCatatan: x['KS CATATAN'], ksPada: x['KS PADA'], panggilan: x['PANGGILAN'], keuGugur: x['KEU GUGUR'], catatanSistem: x['CATATAN SISTEM'], bukaUlang: x['BUKA ULANG'] || '', nilaiDibuka: x['NILAI DIBUKA'] || '' };
}

// v1.94.0: Tutor / Koordinator Unit hanya boleh bertindak atas siswa dalam cakupannya.
function klWajibCakupan_(p, r, idWb) {
  if (r.semua) return;
  var w = keuWbSemua_().filter(function(x) { return x.id === String(idWb || ''); })[0];
  if (!w || !klCakupan_(p, r, klData_()).wb(w)) throw new Error('Siswa ini di luar cakupan Anda (unit / mapel yang Anda ampu).');
}
// ID staf penerima permohonan akademik: koordinator unit siswa + pengampu mapel yang belum memenuhi syarat.
function klPenerimaAka_(d, w, u) {
  var out = {};
  try { ubKoordWb_(w.id).forEach(function(id) { out[String(id)] = true; }); } catch (e) {}
  try {
    var idM = {};
    (u.mapel || []).filter(function(m) { return !m.ok; }).forEach(function(m) {
      (d.peta.kelas[w.idRombel + '|' + m.kode] || []).forEach(function(b) { idM[String(b.idMapel)] = true; });
    });
    bacaEnrollment_().forEach(function(e) { if (idM[String(e.idMapel)] && e.idPengguna) out[String(e.idPengguna)] = true; });
  } catch (e2) {}
  return Object.keys(out);
}

// v1.94.0: dispensasi hanya untuk PELAKSANAAN. Siswa yang ikut ujian lewat permohonan kelayakan yang disetujui
// tidak dapat melihat nilai / hasil ujian itu (status kelayakan tidak terpenuhi). Peta: idWb|UJIAN|tahun|semester.
var KL_DIS_MEMO_ = null;
function klDisPeta_() {
  if (KL_DIS_MEMO_) return KL_DIS_MEMO_;
  var o = {};
  try {
    klAjuBaca_().data.forEach(function(x) {
      if (x['STATUS'] === 'Disetujui') o[x['ID WB'] + '|' + x['UJIAN'] + '|' + x['TAHUN'] + '|' + x['SEMESTER']] = x;
    });
  } catch (e) {}
  return (KL_DIS_MEMO_ = o);
}
// j: baris jadwal ujian; w: {id}. Hasil: baris permohonan yang disetujui atau null.
function klDisJadwal_(j, w) {
  var ujian = klUjianDariJadwal_(j);
  if (!ujian || !w) return null;
  var per = nilPeriode_(), smt = Number(j.smt) || per.smt;
  var sem = smt === per.smt ? per.semester : nilPeriode_({ tahun: per.tahun, semester: smt === 1 ? 'Ganjil' : 'Genap' }).semester;
  return klDisPeta_()[w.id + '|' + ujian + '|' + per.tahun + '|' + sem] || null;
}

// ---------- penilaian satu siswa ----------
// keys: kelas (rombelSIM|kodeMapel) yang dinilai; o: {keu: bool, rinci: bool, siswaList, ujian: [..]}
function klWb_(d, w, c, keys, o) {
  o = o || {};
  var keu = o.keu !== false ? klKeu_(d, w) : null;
  var akhir = klAkhir_(d, w.idRombel), hasil = {};
  var ujianList = (o.ujian || KL.UJIAN).filter(function(u) { return u !== 'UPK' || (akhir && keu); });
  ujianList.forEach(function(u) {
    var izin = klIzin_(d, w, u, keu), mapel = [];
    if (u !== 'UPK') keys.forEach(function(key) {
      var bmKu = (d.peta.kelas[key] || []).filter(function(b) { return c && b.idRombel === c.idRombel; });
      mapel.push(klMapel_(d, w, c, key, bmKu, u, o.rinci));
    });
    var akaOk = mapel.every(function(m) { return m.ok; }), keuOk = !keu || keu.ok;
    var alasan = [];
    if (!akaOk) alasan.push('akademik');
    if (!keuOk) alasan.push('keuangan');
    var st = akaOk && keuOk ? 'Layak' : ((akaOk || izin.aka) && (keuOk || izin.keu) ? 'Layak dengan catatan' : 'Belum layak');
    // v1.80.0: permohonan siswa hanya 1x per jenis ujian per semester (apa pun hasilnya); Admin dapat membuka kembali (BUKA ULANG).
    var sudahAju = !!izin.terakhir && !izin.terakhir['BUKA ULANG'];
    hasil[u] = { ujian: u, status: st, akaOk: akaOk, keuOk: keuOk, izinAka: izin.aka, izinKeu: izin.keu, alasan: alasan, catatan: st === 'Layak dengan catatan' ? izin.catatan : [],
      mapel: mapel, aktif: klAjuRingkas_(izin.aktif), terakhir: klAjuRingkas_(izin.terakhir),
      bolehAju: st === 'Belum layak' && !izin.aktif && !sudahAju, sudahAju: sudahAju };
  });
  return { id: w.id, nama: w.nama, idRombel: w.idRombel, rombel: w.namaRombel || '', akhir: akhir, keu: keu, ujian: hasil };
}
// Pasangan e-learning untuk siswa-siswa satu rombel SIM.
function klCocok_(d, idR, keys, w) {
  var list = [];
  keys.forEach(function(key) { (d.peta.kelas[key] || []).forEach(function(b) { (d.siswaBm[b.idRombel] || []).forEach(function(s) { list.push(s); }); }); });
  return nilCocokBm_(w, list);
}
function klKeysRombel_(d, idR, saring) {
  return Object.keys(d.peta.aktif).filter(function(k) { return k.split('|')[0] === idR && (!saring || saring(k)); })
    .sort(function(a, b) { return String(d.nmMapel[a.split('|')[1]] || a).localeCompare(String(d.nmMapel[b.split('|')[1]] || b)); });
}

// ---------- peran & cakupan ----------
function klPeran_(p) {
  var r = String(p && p.peran || '');
  var o = { semua: KL.SEMUA.indexOf(r) >= 0, tutor: r === 'Tutor', ku: r === 'Koordinator Unit', aka: KL.AKADEMIK.indexOf(r) >= 0, keuAksi: KL.KEUANGAN.indexOf(r) >= 0,
    putus: KL.PUTUS.indexOf(r) >= 0, admin: r === 'Admin' };
  o.panggil = o.aka || o.keuAksi || o.putus;
  o.lihatKeu = o.semua;
  if (!o.semua && !o.tutor && !o.ku) throw new Error('Analisa Kelayakan Ujian untuk Admin, Kepala Sekolah, Koordinator Kurikulum, Bendahara, Tutor, dan Koordinator Unit.');
  return o;
}
// Cakupan: {wb(w) -> bool, key(k) -> bool}
function klCakupan_(p, r, d) {
  if (r.semua) return { wb: function() { return true; }, key: null };
  if (r.tutor) {
    var milik = {};
    bacaEnrollment_().forEach(function(e) { if (e.idPengguna === String(p.id)) milik[e.idMapel] = true; });
    var keys = {};
    Object.keys(d.peta.kelas).forEach(function(k) { d.peta.kelas[k].forEach(function(b) { if (milik[b.idMapel]) keys[k] = true; }); });
    var rb = {};
    Object.keys(keys).forEach(function(k) { rb[k.split('|')[0]] = true; });
    return { wb: function(w) { return !!rb[w.idRombel]; }, key: function(k) { return !!keys[k]; } };
  }
  var unit = {};
  ubUnitSaya_(p).forEach(function(u) { unit[u.id] = true; });
  var lab = ubPetaSiswa_();
  return { wb: function(w) { return !!unit[ubUnitEf_(w.id, lab)]; }, key: null };
}

// ---------- v1.93.0: pilihan ujian terpisah per semester ----------
// UTS1/UAS1 = Semester 1, UTS2/UAS2 = Semester 2 (acuan UTS = sesi 1 s.d. sebelum sesi UTS; UAS = seluruh sesi semester itu),
// UPK = kelas akhir (Semester 2, hanya keuangan).
var KL_PILIHAN = [
  { kode: 'UTS1', smt: 1, ujian: 'UTS', label: 'UTS Semester 1' },
  { kode: 'UAS1', smt: 1, ujian: 'UAS', label: 'UAS Semester 1' },
  { kode: 'UTS2', smt: 2, ujian: 'UTS', label: 'UTS Semester 2' },
  { kode: 'UAS2', smt: 2, ujian: 'UAS', label: 'UAS Semester 2' },
  { kode: 'UPK', smt: 2, ujian: 'UPK', label: 'UPK (kelas akhir)' }
];
// Bawaan: semester aktif; UTS bila sesi UTS semester itu belum berakhir, selain itu UAS.
function klPilih_(kode) {
  var x = KL_PILIHAN.filter(function(o) { return o.kode === String(kode || '').toUpperCase(); })[0];
  if (x) return x;
  var per = nilPeriode_(), cfg = taBaca_(), ujian = 'UAS';
  try { if (taInfo_(cfg, per.smt, cfg.uts, Date.now()).status !== 'lewat') ujian = 'UTS'; } catch (e) {}
  return KL_PILIHAN.filter(function(o) { return o.smt === per.smt && o.ujian === ujian; })[0] || KL_PILIHAN[0];
}
function klRentangTeks_(d, pl) {
  if (pl.ujian === 'UPK') return 'Hanya menilai keuangan (tagihan jatuh tempo lunas).';
  var b = klBatas_(d, pl.ujian), n = 0, akhir = 0, lewati = [];
  for (var i = 1; i <= b; i++) { if (i === d.cfg.uts || i === d.cfg.uas) { if (i < b) lewati.push(i); continue; } n++; akhir = i; }
  return 'Acuan ' + n + ' sesi belajar: sesi 1 s.d. ' + akhir + ' Semester ' + pl.smt + (lewati.length ? ' (sesi ' + lewati.join(', ') + ' = UTS, tidak dihitung)' : '') + '.';
}

// ---------- endpoint petugas ----------
// q: {idRombel, ujian: 'UTS1'|'UAS1'|'UTS2'|'UAS2'|'UPK'}. Hasil: daftar rombel dalam cakupan + penilaian siswa rombel terpilih
// untuk SATU jenis ujian. Tanpa q.ujian = pilihan bawaan (semester aktif).
function waStafKelayakanDaftar(token, q) {
  q = q || {};
  var pl = klPilih_(q.ujian);
  var p = stafDariToken_(token), r = klPeran_(p), d = klData_(pl.smt), cak = klCakupan_(p, r, d);
  var wbs = keuWbSemua_().filter(function(w) { return w.aktif && cak.wb(w); }), adaR = {};
  wbs.forEach(function(w) { adaR[w.idRombel] = (adaR[w.idRombel] || 0) + 1; });
  var rombel = Object.keys(adaR).filter(function(id) { return (klKeysRombel_(d, id, cak.key).length || r.lihatKeu) && (pl.ujian !== 'UPK' || klAkhir_(d, id)); })
    .map(function(id) { return { id: id, nama: d.rb[id] ? d.rb[id].nama : id, jumlah: adaR[id], akhir: klAkhir_(d, id) }; })
    .sort(function(a, b) { return a.nama.localeCompare(b.nama, 'id', { numeric: true }); });
  var idR = rombel.some(function(x) { return x.id === String(q.idRombel || ''); }) ? String(q.idRombel) : (rombel[0] ? rombel[0].id : '');
  var keys = idR ? klKeysRombel_(d, idR, cak.key) : [];
  var siswa = wbs.filter(function(w) { return w.idRombel === idR; }).sort(function(a, b) { return a.nama.localeCompare(b.nama); }).map(function(w) {
    var h = klWb_(d, w, klCocok_(d, idR, keys, w), keys, { keu: r.lihatKeu, ujian: [pl.ujian] });
    if (!r.lihatKeu || !d.periodeAktif) Object.keys(h.ujian).forEach(function(u) { h.ujian[u].aktif = null; h.ujian[u].terakhir = null; });
    return h;
  });
  return { rombel: rombel, idRombel: idR, mapel: keys.map(function(k) { var km = k.split('|')[1]; return { kode: km, nama: d.nmMapel[km] || km }; }),
    siswa: siswa, syarat: d.syarat, tambahTm: KL.TAMBAH_TM * 100, periode: d.per.tahun + ' ' + d.per.semester, uts: d.cfg.uts,
    ujian: pl.kode, ujianLabel: pl.label, rentang: klRentangTeks_(d, pl), periodeAktif: d.periodeAktif,
    pilihan: KL_PILIHAN.map(function(o) { return { kode: o.kode, label: o.label }; }),
    peran: { keu: r.lihatKeu, aka: r.aka, keuAksi: r.keuAksi, putus: r.putus, panggil: r.panggil, tutor: r.tutor || r.ku }, pernyataan: KL.PERNYATAAN };
}
// Rincian satu siswa (item sesi yang belum tuntas, absensi, tagihan, riwayat permohonan).
function waStafKelayakanSiswa(token, idWb, kodeUjian) {
  var pl = kodeUjian ? klPilih_(kodeUjian) : null;
  var p = stafDariToken_(token), r = klPeran_(p), d = klData_(pl ? pl.smt : undefined), cak = klCakupan_(p, r, d);
  var w = keuWbSemua_().filter(function(x) { return x.id === String(idWb || ''); })[0];
  if (!w || !cak.wb(w)) throw new Error('Siswa tidak ditemukan dalam cakupan Anda.');
  var keys = klKeysRombel_(d, w.idRombel, cak.key);
  var h = klWb_(d, w, klCocok_(d, w.idRombel, keys, w), keys, { keu: r.lihatKeu, rinci: true, ujian: pl ? [pl.ujian] : undefined });
  h.periodeAktif = d.periodeAktif;
  if (pl) { h.ujianLabel = pl.label; h.rentang = klRentangTeks_(d, pl); }
  if (!d.periodeAktif) Object.keys(h.ujian).forEach(function(u) { h.ujian[u].aktif = null; h.ujian[u].terakhir = null; h.ujian[u].bolehAju = false; });
  h.riwayat = r.lihatKeu && d.periodeAktif ? klAjuPeriode_(d).filter(function(x) { return x['ID WB'] === w.id; }).reverse().map(klAjuRingkas_) : [];
  h.syarat = d.syarat;
  return h;
}
// v1.93.0: Laporan siswa BELUM LAYAK untuk satu jenis ujian, seluruh rombel dalam cakupan (dicetak global / per unit di aplikasi).
// q: {ujian: 'UTS1'|'UAS1'|'UTS2'|'UAS2'|'UPK'}. Tutor & Koordinator Unit: tanpa keuangan (sesuai cakupan analisa).
function waStafKelayakanLaporan(token, q) {
  q = q || {};
  var pl = klPilih_(q.ujian);
  var p = stafDariToken_(token), r = klPeran_(p), d = klData_(pl.smt), cak = klCakupan_(p, r, d);
  if (pl.ujian === 'UPK' && !r.lihatKeu) throw new Error('UPK hanya menilai keuangan; laporan UPK untuk Admin, Kepala Sekolah, Koordinator Kurikulum, dan Bendahara.');
  var lab = ubPetaSiswa_(), pu = ubPetaUnit_(), unit = {}, perR = {}, rows = [];
  keuWbSemua_().forEach(function(w) { if (w.aktif && cak.wb(w)) (perR[w.idRombel] = perR[w.idRombel] || []).push(w); });
  Object.keys(perR).forEach(function(idR) {
    if (pl.ujian === 'UPK' && !klAkhir_(d, idR)) return;
    var keys = klKeysRombel_(d, idR, cak.key);
    if (!keys.length && !r.lihatKeu) return;
    perR[idR].forEach(function(w) {
      var idU = '';
      try { idU = ubUnitEf_(w.id, lab) || ''; } catch (eU) {}
      var u = unit[idU] || (unit[idU] = { id: idU, nama: idU ? (pu[idU] ? pu[idU].nama : idU) : 'Tanpa unit', siswa: 0, belum: 0 });
      u.siswa++;
      var h = klWb_(d, w, klCocok_(d, idR, keys, w), keys, { keu: r.lihatKeu, ujian: [pl.ujian] }), x = h.ujian[pl.ujian];
      if (!x || x.status !== 'Belum layak') return;
      u.belum++;
      var aju = d.periodeAktif && r.lihatKeu ? (x.aktif || x.terakhir) : null;
      rows.push({
        id: w.id, nisn: w.nisn || '', nama: w.nama, idRombel: idR, rombel: w.namaRombel || (d.rb[idR] ? d.rb[idR].nama : idR), unit: idU, namaUnit: u.nama,
        akademik: !x.akaOk && !x.izinAka, keuangan: !x.keuOk && !x.izinKeu,
        mapel: x.mapel.filter(function(m) { return !m.ok; }).map(function(m) {
          return { nama: m.nama, tuntas: m.tuntas.persen, done: m.tuntas.done, total: m.tuntas.total, okTuntas: m.okTuntas, absen: m.absen.persen, okAbsen: m.okAbsen };
        }),
        sisa: h.keu ? h.keu.sisa : null, tagihan: h.keu ? h.keu.tagihan.map(function(t) { return t.nama + ' ' + honRp_(t.sisa); }) : [],
        permohonan: aju ? aju.jenis + ' · ' + aju.status : ''
      });
    });
  });
  rows.sort(function(a, b) {
    return a.namaUnit.localeCompare(b.namaUnit) || a.rombel.localeCompare(b.rombel, 'id', { numeric: true }) || a.nama.localeCompare(b.nama);
  });
  var kop = {};
  try { kop = kwKop_(); } catch (eK) {}
  try { catat_(p.peran, '-', p.nama, 'Laporan belum layak ujian', pl.label + ': ' + rows.length + ' siswa', 'OK'); } catch (eC) {}
  return {
    ujian: pl.kode, ujianLabel: pl.label, rentang: klRentangTeks_(d, pl), periode: d.per.tahun + ' Semester ' + pl.smt + ' (' + d.per.semester + ')',
    syarat: d.syarat, tambahTm: KL.TAMBAH_TM * 100, keu: r.lihatKeu, siswa: rows,
    unit: Object.keys(unit).map(function(k) { return unit[k]; }).sort(function(a, b) { return a.nama.localeCompare(b.nama); }),
    pilihan: KL_PILIHAN.map(function(o) { return { kode: o.kode, label: o.label }; }), kop: kop, dibuat: absWaktu_(), oleh: p.nama
  };
}

// Antrean permohonan (Admin, KS, Kurikulum, Bendahara). q: {status: 'aktif'|'semua'}
function waStafKelayakanPermohonan(token, q) {
  var p = stafDariToken_(token), r = klPeran_(p);
  q = q || {};
  var d = klData_(), saring = function() { return true; };
  if (!r.semua) {
    // v1.94.0: Tutor & Koordinator Unit: permohonan akademik siswa dalam cakupannya (untuk direkomendasikan)
    var cak = klCakupan_(p, r, d), wbPeta = {};
    keuWbSemua_().forEach(function(w) { wbPeta[w.id] = w; });
    saring = function(x) { var w = wbPeta[x['ID WB']]; return !!w && klPakaiAka_(x) && cak.wb(w); };
  }
  // v1.133.0: q.status 'dispensasi' = permohonan disetujui (nilainya ditahan / sudah dibuka)
  var cocokStatus = function(x) {
    if (q.status === 'semua') return true;
    if (q.status === 'dispensasi') return x['STATUS'] === 'Disetujui';   // v1.152.0: semua jenis dispensasi (saklar buka nilai)
    return KL.AKTIF.indexOf(x['STATUS']) >= 0;
  };
  var data = klAjuPeriode_(d).filter(function(x) { return cocokStatus(x) && saring(x); }).reverse().slice(0, 300).map(function(x) {
    var o = klAjuRingkas_(x);
    o.idWb = x['ID WB']; o.nama = x['NAMA']; o.rombel = x['ROMBEL']; o.sisaSaatAju = Number(x['SISA SAAT AJU']) || 0;
    var aktif = KL.AKTIF.indexOf(x['STATUS']) >= 0;
    o.bolehRekAka = aktif && r.aka && klPakaiAka_(x);
    o.bolehRekKeu = aktif && r.keuAksi && klPakaiKeu_(x);
    o.bolehPutus = r.putus && x['STATUS'] === 'Menunggu KS';
    o.saklarNilai = r.putus && x['STATUS'] === 'Disetujui';   // v1.152.0: ON/OFF
    o.bolehBukaNilai = o.saklarNilai && !x['NILAI DIBUKA'];
    o.bolehTutupNilai = o.saklarNilai && !!x['NILAI DIBUKA'];
    return o;
  });
  return { data: data, peran: { aka: r.aka, keuAksi: r.keuAksi, putus: r.putus, panggil: r.panggil, bukaNilai: r.putus }, pernyataan: KL.PERNYATAAN };
}
function klLengkap_(x) {
  return (!klPakaiAka_(x) || !!x['REK AKADEMIK']) && (!klPakaiKeu_(x) || !!x['REK KEUANGAN']);
}
function klTeruskanKs_(t, x) {
  if (x['STATUS'] !== 'Menunggu rekomendasi' || !klLengkap_(x)) return;
  klAjuUbah_(t, x.baris, { 'STATUS': 'Menunggu KS' });
  x['STATUS'] = 'Menunggu KS';
  npKirim_('kl_ks', { judul: 'Permohonan kelayakan ' + x['UJIAN'] + ' menunggu keputusan', isi: x['NAMA'] + ' (' + x['ROMBEL'] + ') · ' + x['JENIS'] + '.', aksi: 'kelayakan', ref: 'ks|' + x['ID'] });
}
function klAjuCari_(id) {
  var r = klAjuBaca_(), x = r.data.filter(function(v) { return v['ID'] === String(id || ''); })[0];
  if (!x) throw new Error('Permohonan tidak ditemukan.');
  return { t: r.t, x: x };
}
// d: {id, bagian: 'akademik'|'keuangan', setuju: bool, catatan}
function waStafKelayakanRekomendasi(token, q) {
  var p = stafDariToken_(token), r = klPeran_(p);
  q = q || {};
  var bagian = q.bagian === 'keuangan' ? 'keuangan' : 'akademik';
  if (bagian === 'akademik' ? !r.aka : !r.keuAksi) throw new Error(bagian === 'akademik' ? 'Rekomendasi akademik oleh Koordinator Unit, Pengampu Mapel, atau Admin.' : 'Rekomendasi keuangan oleh Bendahara.');
  var catatan = String(q.catatan || '').trim();
  if (catatan.length < 5) throw new Error('Isi catatan rekomendasi.');
  var kunci = LockService.getScriptLock();
  kunci.waitLock(20000);
  try {
    var c = klAjuCari_(q.id), x = c.x;
    klWajibCakupan_(p, r, x['ID WB']);
    if (KL.AKTIF.indexOf(x['STATUS']) < 0) throw new Error('Permohonan ini sudah ' + x['STATUS'] + '.');
    if (bagian === 'akademik' ? !klPakaiAka_(x) : !klPakaiKeu_(x)) throw new Error('Permohonan ini tidak memerlukan rekomendasi ' + bagian + '.');
    var pre = bagian === 'akademik' ? 'REK AKADEMIK' : 'REK KEUANGAN', isi = {};
    isi[pre] = q.setuju === true ? 'Direkomendasikan' : 'Tidak direkomendasikan';
    isi[pre + ' CATATAN'] = catatan.slice(0, 400); isi[pre + ' OLEH'] = p.nama; isi[pre + ' PADA'] = absWaktu_();
    klAjuUbah_(c.t, x.baris, isi);
    Object.keys(isi).forEach(function(k) { x[k] = isi[k]; });
    klTeruskanKs_(c.t, x);
    catat_(p.peran, '-', p.nama, 'Rekomendasi kelayakan ' + bagian, x['ID'] + ' ' + x['NAMA'] + ' ' + isi[pre], 'OK');
    return { sukses: true, status: x['STATUS'] };
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} kunci.releaseLock(); }
}
// KS / Admin memutuskan. q: {id, setuju, catatan}
function waStafKelayakanPutus(token, q) {
  var p = stafDariToken_(token), r = klPeran_(p);
  if (!r.putus) throw new Error('Keputusan permohonan kelayakan oleh Kepala Sekolah.');
  q = q || {};
  var catatan = String(q.catatan || '').trim();
  if (catatan.length < 5) throw new Error('Isi catatan keputusan.');
  var kunci = LockService.getScriptLock();
  kunci.waitLock(20000);
  try {
    var c = klAjuCari_(q.id), x = c.x;
    if (x['STATUS'] !== 'Menunggu KS' && !(r.admin && x['STATUS'] === 'Menunggu rekomendasi')) throw new Error('Permohonan ini berstatus ' + x['STATUS'] + '.');
    var st = q.setuju === true ? 'Disetujui' : 'Ditolak';
    klAjuUbah_(c.t, x.baris, { 'STATUS': st, 'KS OLEH': p.nama, 'KS CATATAN': catatan.slice(0, 400), 'KS PADA': absWaktu_() });
    catat_(p.peran, '-', p.nama, 'Putus kelayakan ' + x['UJIAN'], x['ID'] + ' ' + x['NAMA'] + ' ' + st, 'OK');
    npKirim_('kl_putus', { judul: 'Permohonan kelayakan ' + x['UJIAN'] + ' ' + st.toLowerCase(),
      isi: (st === 'Disetujui' ? 'Status Anda menjadi Layak dengan catatan: ' : 'Catatan: ') + catatan.slice(0, 200), aksi: 'kelayakan_saya', siswa: [x['ID WB']], ref: 'putus|' + x['ID'] });
    return { sukses: true, status: st };
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} kunci.releaseLock(); }
}
// Panggilan lewat notifikasi. q: {idWb, pesan}
function waStafKelayakanPanggil(token, q) {
  var p = stafDariToken_(token), r = klPeran_(p);
  if (!r.panggil) throw new Error('Pemanggilan oleh Koordinator Unit, Pengampu Mapel, Bendahara, Kepala Sekolah, atau Admin.');
  klWajibCakupan_(p, r, q && q.idWb);
  q = q || {};
  var pesan = String(q.pesan || '').trim();
  if (pesan.length < 10) throw new Error('Tulis isi panggilan (mis. waktu dan tempat menghadap).');
  var w = keuWbSemua_().filter(function(x) { return x.id === String(q.idWb || ''); })[0];
  if (!w) throw new Error('Siswa tidak ditemukan.');
  var bagian = r.tutor ? 'Pengampu Mapel' : (r.ku ? 'Koordinator Unit' : (r.keuAksi && !r.admin ? 'Bagian Keuangan' : (p.peran === 'Kepala Sekolah' ? 'Kepala Sekolah' : 'Admin')));
  npKirim_('kl_panggil', { judul: 'Panggilan dari ' + bagian, isi: pesan.slice(0, 450) + ' (' + p.nama + ')', aksi: 'kelayakan_saya', siswa: [w.id], ref: 'panggil|' + w.id + '|' + Date.now() });
  var d = klData_(), akt = klAjuPeriode_(d).filter(function(x) { return x['ID WB'] === w.id && KL.AKTIF.indexOf(x['STATUS']) >= 0; });
  akt.forEach(function(x) {
    var log = (x['PANGGILAN'] ? x['PANGGILAN'] + '\n' : '') + absWaktu_() + ' ' + p.nama + ': ' + pesan.slice(0, 200);
    klAjuUbah_(d.ajuT, x.baris, { 'PANGGILAN': log.slice(-1500) });
  });
  catat_(p.peran, w.idRombel, p.nama, 'Panggil siswa (kelayakan)', w.nama + ': ' + pesan.slice(0, 150), 'OK');
  return { sukses: true };
}

// Buat permohonan (dipakai siswa & form orang tua). Hasil: baris permohonan (objek).
function klAjuBuat_(d, w, h, ujian, isi) {
  var u = h.ujian[ujian];
  if (!u) throw new Error('Ujian ' + ujian + ' tidak berlaku untuk siswa ini.');
  if (u.status !== 'Belum layak') throw new Error('Status kelayakan ' + ujian + ' sudah ' + u.status + '.');
  if (u.aktif) throw new Error('Sudah ada permohonan ' + ujian + ' yang sedang diproses.');
  var aka = !u.akaOk && !u.izinAka, keu = !u.keuOk && !u.izinKeu;
  var jenis = aka && keu ? 'Keduanya' : (aka ? 'Akademik' : 'Keuangan');
  var kurang = u.mapel.filter(function(m) { return !m.ok; }).map(function(m) { return m.nama + (m.okTuntas ? '' : ' (tuntas ' + m.tuntas.persen + '%)') + (m.okAbsen ? '' : ' (absen ' + m.absen.persen + '%)'); }).join('; ');
  var id = 'KL-' + absId_().toUpperCase();
  var baris = { 'ID': id, 'WAKTU': absWaktu_(), 'ID WB': w.id, 'NAMA': w.nama, 'ROMBEL': w.namaRombel || '', 'TAHUN': d.per.tahun, 'SEMESTER': d.per.semester,
    'UJIAN': ujian, 'JENIS': jenis, 'MAPEL KURANG': kurang.slice(0, 500), 'SISA SAAT AJU': h.keu ? h.keu.sisa : 0, 'STATUS': 'Menunggu rekomendasi' };
  Object.keys(isi).forEach(function(k) { baris[k] = isi[k]; });
  var t = absBaca_(KL.TAB, KL.HDR);
  t.sh.appendRow(absBaris_(t, baris));
  d.aju = null;
  if (jenis !== 'Keuangan') npKirim_('kl_aju_akademik', { judul: 'Permohonan kelayakan ' + ujian + ' (akademik)', isi: w.nama + ' (' + (w.namaRombel || '') + ') · ' + kurang.slice(0, 200), aksi: 'kelayakan', ref: 'aka|' + id,
    staf: klPenerimaAka_(d, w, u) });
  if (jenis !== 'Akademik') npKirim_('kl_aju_keuangan', { judul: 'Permohonan kelayakan ' + ujian + ' (keuangan)', isi: w.nama + ' (' + (w.namaRombel || '') + ') · sisa ' + honRp_(h.keu ? h.keu.sisa : 0), aksi: 'kelayakan', ref: 'keu|' + id });
  return baris;
}
function klJanji_(q, keu) {
  var tg = String(q.janjiTanggal || '').trim(), nom = Math.round(keuAngka_(q.janjiNominal));
  if (!/^\d{4}-\d{2}-\d{2}$/.test(tg) || tg < absHariIni_()) throw new Error('Isi tanggal janji bayar (hari ini atau sesudahnya).');
  if (!(nom > 0)) throw new Error('Isi nominal yang akan dibayar.');
  if (keu && nom > keu.sisa) throw new Error('Nominal janji melebihi sisa tagihan (' + honRp_(keu.sisa) + ').');
  return { tg: tg, nom: nom };
}
// Orang tua menghadap: petugas mengisi form. q: {idWb, ujian, bagian, pernyataan | janjiTanggal + janjiNominal, setuju, catatan}
function waStafKelayakanOrtu(token, q) {
  var p = stafDariToken_(token), r = klPeran_(p);
  q = q || {};
  var bagian = q.bagian === 'keuangan' ? 'keuangan' : 'akademik';
  if (bagian === 'akademik' ? !r.aka : !r.keuAksi) throw new Error(bagian === 'akademik' ? 'Form orang tua (akademik) diisi Koordinator Unit, Pengampu Mapel, atau Admin.' : 'Form orang tua (keuangan) diisi Bendahara.');
  klWajibCakupan_(p, r, q.idWb);
  var ujian = KL.UJIAN.indexOf(String(q.ujian)) >= 0 ? String(q.ujian) : '';
  if (!ujian) throw new Error('Pilih jenis ujian.');
  var catatan = String(q.catatan || '').trim();
  if (catatan.length < 5) throw new Error('Isi catatan rekomendasi.');
  var w = keuWbSemua_().filter(function(x) { return x.id === String(q.idWb || ''); })[0];
  if (!w) throw new Error('Siswa tidak ditemukan.');
  var kunci = LockService.getScriptLock();
  kunci.waitLock(25000);
  try {
    var d = klData_(), keys = klKeysRombel_(d, w.idRombel, null), h = klWb_(d, w, klCocok_(d, w.idRombel, keys, w), keys, { keu: true });
    var u = h.ujian[ujian];
    if (!u) throw new Error('Ujian ' + ujian + ' tidak berlaku untuk siswa ini.');
    var isi = {}, pre = bagian === 'akademik' ? 'REK AKADEMIK' : 'REK KEUANGAN';
    if (bagian === 'akademik') isi['PERNYATAAN ORTU'] = String(q.pernyataan || KL.PERNYATAAN).trim().slice(0, 600);
    else { var j = klJanji_(q, h.keu); isi['JANJI TANGGAL'] = j.tg; isi['JANJI NOMINAL'] = j.nom; }
    isi[pre] = q.setuju === true ? 'Direkomendasikan' : 'Tidak direkomendasikan';
    isi[pre + ' CATATAN'] = ('Orang tua menghadap. ' + catatan).slice(0, 400); isi[pre + ' OLEH'] = p.nama; isi[pre + ' PADA'] = absWaktu_();
    var x = null, t = absBaca_(KL.TAB, KL.HDR);
    if (u.aktif) {
      var c = klAjuCari_(u.aktif.id);
      x = c.x; t = c.t;
      if (bagian === 'akademik' ? !klPakaiAka_(x) : !klPakaiKeu_(x)) throw new Error('Permohonan aktif siswa ini tidak memuat urusan ' + bagian + '.');
      isi['SUMBER'] = /orang tua/i.test(x['SUMBER']) ? x['SUMBER'] : (x['SUMBER'] + ' + orang tua');
      klAjuUbah_(t, x.baris, isi);
      Object.keys(isi).forEach(function(k) { x[k] = isi[k]; });
    } else {
      isi['SUMBER'] = 'Orang tua'; isi['DICATAT OLEH'] = p.nama;
      isi['ALASAN'] = 'Orang tua/wali menghadap ' + (bagian === 'akademik' ? 'bagian kurikulum' : 'bagian keuangan') + '.';
      klAjuBuat_(d, w, h, ujian, isi);
      x = klAjuBaca_().data.filter(function(v) { return v['ID WB'] === w.id && v['UJIAN'] === ujian && KL.AKTIF.indexOf(v['STATUS']) >= 0; }).pop();
      t = absBaca_(KL.TAB, KL.HDR);
      if (x && bagian === 'keuangan' && !klPakaiKeu_(x)) throw new Error('Siswa ini tidak memiliki kekurangan keuangan untuk ' + ujian + '.');
      if (x && bagian === 'akademik' && !klPakaiAka_(x)) throw new Error('Siswa ini tidak memiliki kekurangan akademik untuk ' + ujian + '.');
    }
    if (x) klTeruskanKs_(t, x);
    catat_(p.peran, w.idRombel, p.nama, 'Form orang tua kelayakan ' + bagian, w.nama + ' ' + ujian, 'OK');
    return { sukses: true, status: x ? x['STATUS'] : '' };
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} kunci.releaseLock(); }
}

// v1.104.6: DISPENSASI LANGSUNG oleh Admin / Kepala Sekolah, tanpa menunggu siswa mengajukan (satu atau banyak siswa).
// Dicatat sebagai permohonan berstatus Disetujui (SUMBER 'Dispensasi langsung'), sehingga berlaku di semua tempat yang sama
// dengan permohonan biasa: kartu peserta tercetak & bertanda DISPENSASI, kode akses tampil, gerbang mulai ujian terbuka,
// dan nilai ujian itu tidak ditampilkan kepada siswa. Permohonan yang sedang diproses langsung disetujui.
// q: {idWb: [..] | 'id', ujian: 'UTS'|'UAS'|'UPK'|kode KL_PILIHAN, bagian: 'keduanya'|'akademik'|'keuangan', catatan}
// Keuangan lewat dispensasi langsung tanpa janji bayar (tidak gugur otomatis).
function waStafKelayakanDispensasi(token, q) {
  var p = stafDariToken_(token), r = klPeran_(p);
  if (!r.putus) throw new Error('Dispensasi langsung hanya oleh Admin atau Kepala Sekolah.');
  q = q || {};
  var kodeU = String(q.ujian || '').toUpperCase(), pl = KL.UJIAN.indexOf(kodeU) >= 0 ? null : klPilih_(kodeU);
  var ujian = pl ? pl.ujian : kodeU;
  var d = klData_(pl ? pl.smt : undefined);
  if (!d.periodeAktif) throw new Error('Dispensasi hanya untuk semester berjalan.');
  var catatan = String(q.catatan || '').trim();
  if (catatan.length < 5) throw new Error('Tulis alasan dispensasi (minimal 5 huruf).');
  var bagian = ['akademik', 'keuangan'].indexOf(String(q.bagian)) >= 0 ? String(q.bagian) : 'keduanya';
  var ids = (Array.isArray(q.idWb) ? q.idWb : [q.idWb]).map(function(x) { return String(x || '').trim(); }).filter(String);
  if (!ids.length) throw new Error('Pilih siswa.');
  if (ids.length > 300) throw new Error('Paling banyak 300 siswa sekali kirim.');
  var peta = {};
  keuWbSemua_().forEach(function(w) { peta[w.id] = w; });
  var hasil = { diberi: [], sudahLayak: [], lewati: [] }, waktu = absWaktu_(), baru = [], diberiId = [];
  var kunci = LockService.getScriptLock();
  kunci.waitLock(30000);
  try {
    d.aju = null;
    var t = absBaca_(KL.TAB, KL.HDR);
    ids.forEach(function(id) {
      var w = peta[id];
      if (!w) { hasil.lewati.push({ id: id, nama: id, alasan: 'siswa tidak ditemukan' }); return; }
      var keys = klKeysRombel_(d, w.idRombel, null);
      var h = klWb_(d, w, klCocok_(d, w.idRombel, keys, w), keys, { keu: true, ujian: [ujian] }), u = h.ujian[ujian];
      if (!u) { hasil.lewati.push({ id: id, nama: w.nama, alasan: ujian + ' tidak berlaku untuk siswa ini' }); return; }
      if (u.status !== 'Belum layak') { hasil.sudahLayak.push({ id: id, nama: w.nama, status: u.status }); return; }
      var aka = !u.akaOk && !u.izinAka && bagian !== 'keuangan', keu = !u.keuOk && !u.izinKeu && bagian !== 'akademik';
      if (!aka && !keu) { hasil.lewati.push({ id: id, nama: w.nama, alasan: 'kekurangannya bukan ' + bagian }); return; }
      var jenis = aka && keu ? 'Keduanya' : (aka ? 'Akademik' : 'Keuangan');
      var isi = { 'STATUS': 'Disetujui', 'KS OLEH': p.nama, 'KS CATATAN': ('Dispensasi langsung. ' + catatan).slice(0, 400), 'KS PADA': waktu };
      if (aka) { isi['REK AKADEMIK'] = 'Direkomendasikan'; isi['REK AKADEMIK CATATAN'] = 'Dispensasi langsung ' + p.peran + '.'; isi['REK AKADEMIK OLEH'] = p.nama; isi['REK AKADEMIK PADA'] = waktu; }
      if (keu) { isi['REK KEUANGAN'] = 'Direkomendasikan'; isi['REK KEUANGAN CATATAN'] = 'Dispensasi langsung ' + p.peran + '.'; isi['REK KEUANGAN OLEH'] = p.nama; isi['REK KEUANGAN PADA'] = waktu; }
      var akt = u.aktif ? klAjuPeriode_(d).filter(function(x) { return x['ID'] === u.aktif.id; })[0] : null;
      if (akt && (klPakaiAka_(akt) || !aka) && (klPakaiKeu_(akt) || !keu)) {
        Object.keys(isi).forEach(function(k) { if (/^REK /.test(k) && akt[k]) delete isi[k]; });   // rekomendasi yang sudah ada dipertahankan
        klAjuUbah_(t, akt.baris, isi);
      } else {
        var kurang = u.mapel.filter(function(m) { return !m.ok; }).map(function(m) { return m.nama + (m.okTuntas ? '' : ' (tuntas ' + m.tuntas.persen + '%)') + (m.okAbsen ? '' : ' (absen ' + m.absen.persen + '%)'); }).join('; ');
        var b = { 'ID': 'KL-' + absId_().toUpperCase(), 'WAKTU': waktu, 'ID WB': w.id, 'NAMA': w.nama, 'ROMBEL': w.namaRombel || '', 'TAHUN': d.per.tahun, 'SEMESTER': d.per.semester,
          'UJIAN': ujian, 'JENIS': jenis, 'MAPEL KURANG': kurang.slice(0, 500), 'SISA SAAT AJU': h.keu ? h.keu.sisa : 0,
          'ALASAN': catatan.slice(0, 600), 'SUMBER': 'Dispensasi langsung', 'DICATAT OLEH': p.nama };
        Object.keys(isi).forEach(function(k) { b[k] = isi[k]; });
        baru.push(absBaris_(t, b));
      }
      diberiId.push(w.id);
      hasil.diberi.push({ id: id, nama: w.nama, jenis: jenis });
    });
    if (baru.length) t.sh.getRange(t.sh.getLastRow() + 1, 1, baru.length, baru[0].length).setValues(baru);
    d.aju = null; KL_DIS_MEMO_ = null;
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} kunci.releaseLock(); }
  if (diberiId.length) {
    try { npKirim_('kl_putus', { judul: 'Dispensasi ' + ujian + ' diberikan', isi: 'Status Anda menjadi Layak dengan catatan. Anda boleh mengikuti ujian, tetapi nilai ujian tersebut tidak ditampilkan kepada Anda.', aksi: 'kelayakan_saya', siswa: diberiId, ref: 'dispen|' + ujian + '|' + Date.now() }); } catch (eN) {}
  }
  catat_(p.peran, '-', p.nama, 'Dispensasi langsung ' + ujian, hasil.diberi.length + ' siswa (' + bagian + '): ' + catatan.slice(0, 120), 'OK');
  hasil.ujian = ujian;
  return hasil;
}

// v1.133.0: Admin / Kepala Sekolah membuka nilai ujian siswa yang ikut ujian dengan dispensasi.
// v1.152.0: saklar ON/OFF, untuk siswa tertentu atau semua siswa dispensasi.
//   ON  (NILAI DIBUKA = waktu · oleh · alasan): semua nilai ujian itu tampil walaupun kelayakan dari semua aspek
//       (akademik maupun keuangan) belum terpenuhi. Status kelayakan / dispensasi tidak dihapus.
//   OFF (NILAI DIBUKA kosong): kelayakan kembali menjadi penentu nilai tampil atau tidak.
// q: {id: [ID permohonan] | 'id', semua: true (semua dispensasi disetujui semester ini), ujian: 'UTS'|'UAS' (opsional, untuk semua),
//     buka: true|false (bawaan true), catatan}
function waStafKelayakanBukaNilai(token, q) {
  var p = stafDariToken_(token), r = klPeran_(p);
  if (!r.putus) throw new Error('Membuka / menutup nilai hanya oleh Admin atau Kepala Sekolah.');
  q = q || {};
  var buka = q.buka !== false;
  var catatan = String(q.catatan || '').replace(/\s+/g, ' ').trim();
  if (buka && catatan.length < 5) throw new Error('Tulis alasan membuka nilai (minimal 5 huruf).');
  var semua = q.semua === true, ujianQ = KL.UJIAN.indexOf(String(q.ujian || '')) >= 0 ? String(q.ujian) : '';
  var ids = semua ? [] : (Array.isArray(q.id) ? q.id : [q.id]).map(function(x) { return String(x || '').trim(); }).filter(String);
  if (!semua && !ids.length) throw new Error('Pilih siswa.');
  if (ids.length > 300) throw new Error('Paling banyak 300 siswa sekali kirim.');
  var hasil = { dibuka: [], ditutup: [], lewati: [], buka: buka }, waktu = absWaktu_(), ubah = [];
  var kunci = LockService.getScriptLock();
  kunci.waitLock(30000);
  try {
    var b = klAjuBaca_(), t = b.t, peta = {};
    b.data.forEach(function(x) { peta[x['ID']] = x; });
    if (semua) {
      var per = nilPeriode_();
      b.data.forEach(function(x) {
        if (x['TAHUN'] === per.tahun && x['SEMESTER'] === per.semester && x['STATUS'] === 'Disetujui' && (!ujianQ || x['UJIAN'] === ujianQ) &&
          !!x['NILAI DIBUKA'] !== buka) ids.push(x['ID']);
      });
    }
    if (absCol_(t, 'NILAI DIBUKA') < 0) {
      var n = t.v[0].length;
      t.sh.getRange(1, n + 1).setValue('NILAI DIBUKA').setFontWeight('bold');
      t.h['NILAI DIBUKA'] = n; t.v[0].push('NILAI DIBUKA');
    }
    var isi = buka ? waktu + ' · ' + p.nama + ' · ' + catatan.slice(0, 300) : '';
    ids.forEach(function(id) {
      var x = peta[id];
      if (!x) { hasil.lewati.push({ id: id, nama: id, alasan: 'permohonan tidak ditemukan' }); return; }
      if (x['STATUS'] !== 'Disetujui') { hasil.lewati.push({ id: id, nama: x['NAMA'], alasan: 'status ' + (x['STATUS'] || '-') }); return; }
      if (!!x['NILAI DIBUKA'] === buka) { hasil.lewati.push({ id: id, nama: x['NAMA'], alasan: buka ? 'nilai sudah dibuka' : 'nilai sudah tertutup' }); return; }
      klAjuUbah_(t, x.baris, { 'NILAI DIBUKA': isi });
      ubah.push(x);
      (buka ? hasil.dibuka : hasil.ditutup).push({ id: id, nama: x['NAMA'], ujian: x['UJIAN'], jenis: x['JENIS'] });
    });
    KL_DIS_MEMO_ = null;
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} kunci.releaseLock(); }
  if (ubah.length) {
    try { klBukaNilaiSegarkan_(ubah); } catch (eS) { console.warn('klBukaNilaiSegarkan_: ' + eS); }
    try { if (typeof perfGantiVersi_ === 'function') perfGantiVersi_(); } catch (eP) {}
    if (buka) {
      try {
        npKirim_('kl_putus', { judul: 'Nilai ujian dapat dilihat', isi: 'Nilai ujian yang Anda ikuti dengan dispensasi sudah dibuka. Status kelayakan Anda tetap tercatat.',
          aksi: 'rekap_nilai', siswa: ubah.map(function(x) { return x['ID WB']; }), ref: 'nilai|' + Date.now() });
      } catch (eN) {}
    }
    catat_(p.peran, '-', p.nama, buka ? 'Buka nilai dispensasi' : 'Tutup nilai dispensasi',
      (semua ? '[semua' + (ujianQ ? ' ' + ujianQ : '') + '] ' : '') + ubah.map(function(x) { return x['NAMA'] + ' ' + x['UJIAN']; }).join(', ').slice(0, 400) + (catatan ? ' · ' + catatan.slice(0, 120) : ''), 'OK');
  }
  return hasil;
}
// v1.153.3: tombol "Hitung ulang nilai tertahan" (Admin / Kepala Sekolah). Untuk kasus seperti materi tutor yang
// terlambat diunggah atau nilai diskusi yang diunggah belakangan: kelayakan akademik setiap siswa dispensasi semester ini
// dihitung ulang dari data terkini, lalu simpanan status ujian & beranda siswa di Supabase ditandai basi agar nilai
// yang kini memenuhi syarat langsung tampil. Tidak mengubah data permohonan / dispensasi / saklar buka nilai.
// q: {ujian: 'UTS'|'UAS' (opsional)}
function waStafKelayakanHitungUlang(token, q) {
  var p = stafDariToken_(token), r = klPeran_(p);
  if (!r.putus) throw new Error('Hitung ulang hanya oleh Admin atau Kepala Sekolah.');
  q = q || {};
  var ujianQ = String(q.ujian || '');
  var d = klData_(), wbPeta = {}, hasil = { terpenuhi: [], kurang: [], dibuka: 0, total: 0 }, segar = [];
  keuWbSemua_().forEach(function(w) { wbPeta[w.id] = w; });
  KL_AKA_LIVE_ = {};
  klAjuPeriode_(d).forEach(function(x) {
    if (x['STATUS'] !== 'Disetujui' || (x['UJIAN'] !== 'UTS' && x['UJIAN'] !== 'UAS') || (ujianQ && x['UJIAN'] !== ujianQ)) return;
    hasil.total++;
    segar.push(x);
    if (x['NILAI DIBUKA']) { hasil.dibuka++; return; }   // saklar ON: sudah tampil apa pun kelayakannya
    if (!klPakaiAka_(x)) return;   // dispensasi keuangan saja: mengikuti pelunasan
    var lv = klAkaLive_(wbPeta[x['ID WB']], x['UJIAN']), o = { nama: x['NAMA'], rombel: x['ROMBEL'], ujian: x['UJIAN'] };
    if (lv && lv.ok) hasil.terpenuhi.push(o);
    else { o.kurang = lv ? lv.kurang : (x['MAPEL KURANG'] || 'tidak dapat dihitung'); hasil.kurang.push(o); }
  });
  if (segar.length) { try { klBukaNilaiSegarkan_(segar); } catch (eS) { console.warn('klBukaNilaiSegarkan_: ' + eS); } }
  try { CacheService.getScriptCache().remove('blj_status'); bljKotor_(); } catch (eC) {}
  try { if (typeof perfGantiVersi_ === 'function') perfGantiVersi_(); } catch (eP) {}
  catat_(p.peran, '-', p.nama, 'Hitung ulang nilai tertahan', hasil.total + ' dispensasi; akademik kini terpenuhi ' + hasil.terpenuhi.length +
    (hasil.terpenuhi.length ? ': ' + hasil.terpenuhi.map(function(x) { return x.nama + ' ' + x.ujian; }).join(', ').slice(0, 300) : ''), 'OK');
  return hasil;
}
// v1.153.4: "Tugas tambahan selesai" (khusus Admin). Kekurangan AKADEMIK diambil langsung dari kriteria Analisa Kelayakan
// siswa untuk satu ujian (semester berjalan): pada setiap mapel yang belum memenuhi syarat,
//   - ketuntasan kurang -> materi yang belum dibuka dicatat dibaca & diskusi yang belum ditanggapi dicatat tuntas (TANPA nilai),
//   - absensi kurang    -> sesi wajib absensi yang terlewat dicatat Hadir,
// dengan tanda penyelesaian admin + "Tugas tambahan" + alasan (sama seperti menu Penyelesaian oleh Admin; tercatat di tab audit).
// Kuis/ujian sesi tidak diisi otomatis (dilaporkan sebagai sisa). q: {idWb, ujian: 'UTS'|'UAS', catatan, pratinjau: true|false}
function klTtAdmin_(token) {
  var p = stafDariToken_(token);
  if (['Admin', 'Superadmin'].indexOf(p.peran) < 0) throw new Error('Tugas tambahan selesai hanya dapat dicatat oleh Admin.');
  return p;
}
function klTtUjian_(q) {
  var ujian = String((q && q.ujian) || '').toUpperCase().replace(/[12]$/, '');
  if (ujian !== 'UTS' && ujian !== 'UAS') throw new Error('Pilih UTS atau UAS.');
  return ujian;
}
// Rencana pengisian satu siswa dari kriteria analisa kelayakan: hanya mapel yang belum memenuhi syarat, sesi <= batas ujian.
function klTtRencana_(d, w, ujian) {
  var keys = klKeysRombel_(d, w.idRombel), c = keys.length ? klCocok_(d, w.idRombel, keys, w) : null;
  if (!c) return null;
  var u = klWb_(d, w, c, keys, { keu: false, ujian: [ujian] }).ujian[ujian];
  if (!u) return null;
  var batas = klBatas_(d, ujian), nn = normNama_(c.nama), on = hdrOnline_(d.per);
  var rencana = [], tot = { absensi: 0, materi: 0, diskusi: 0, kuis: 0 };
  u.mapel.forEach(function(m) {
    if (m.ok) return;
    var key = keys.filter(function(k) { return k.split('|')[1] === m.kode; })[0];
    var bmKu = (d.peta.kelas[key] || []).filter(function(b) { return b.idRombel === c.idRombel; });
    if (!bmKu.length) return;
    var r = { kode: m.kode, nama: m.nama, idMapel: String(bmKu[0].idMapel), absensi: [], materi: [], diskusi: [], kuis: 0 };
    if (!m.okTuntas) bmKu.forEach(function(b) {
      (d.item[b.idMapel] || []).forEach(function(it) {
        if (it.n > batas || !it.lewat || it.telat) return;
        var k = c.idRombel + '|' + it.id + '|' + nn;
        if (it.jenis === 'Materi') { if (!d.baca[k] && !d.jawab[k]) r.materi.push({ idMapel: String(b.idMapel), id: it.id, judul: it.judul, n: it.n }); }
        else if (!d.jawab[k]) { if (it.jenis === 'Diskusi') r.diskusi.push({ idMapel: String(b.idMapel), id: it.id, judul: it.judul, n: it.n }); else r.kuis++; }
      });
    });
    if (!m.okAbsen && on.aktif) {
      var hadir = {};
      bmKu.forEach(function(b) { var x = on.hadir[b.idMapel + '|' + nn]; if (x) Object.keys(x).forEach(function(k) { hadir[k] = true; }); });
      Object.keys(on.wajibLewat).forEach(function(k) {
        var n = Number(k.split('|')[1]);
        if (n <= batas && !hadir[k]) r.absensi.push({ n: n });
      });
      r.absensi.sort(function(a, b) { return a.n - b.n; });
    }
    tot.absensi += r.absensi.length; tot.materi += r.materi.length; tot.diskusi += r.diskusi.length; tot.kuis += r.kuis;
    rencana.push(r);
  });
  var ringkas = rencana.map(function(r) {
    return { mapel: r.nama, absensi: r.absensi.length, materi: r.materi.length, diskusi: r.diskusi.length, kuis: r.kuis,
      sesiAbsensi: r.absensi.map(function(x) { return x.n; }).join(', ') };
  });
  return { w: w, c: c, u: u, rencana: rencana, ringkas: ringkas, tot: tot, isi: tot.absensi + tot.materi + tot.diskusi };
}
// Tulis rencana banyak siswa sekaligus (satu kunci, satu batch per tab) + segarkan cache/Supabase siswa terkait.
function klTtTulis_(d, p, ujian, catatan, rs) {
  var alasan = ('Tugas tambahan ' + ujian + ': ' + catatan).slice(0, 150), cat = paCatatan_(alasan), waktu = absWaktu_(), cfg = d.cfg, info = {};
  var sesi = function(n) { return info[n] || (info[n] = taInfo_(cfg, d.per.smt, n, Date.now())); };
  var bAbs = [], bBaca = [], bJwb = [], audit = [];
  var kunci = LockService.getScriptLock();
  kunci.waitLock(30000);
  try {
    var shJ = getSheet(CONFIG.SHEETS.JAWABAN), hdJ = shJ.getRange(1, 1, 1, shJ.getLastColumn()).getValues()[0].map(function(z) { return String(z).trim(); });
    rs.forEach(function(x0) {
      var c = x0.c, w = x0.w, nmR = d.rb[w.idRombel] ? d.rb[w.idRombel].nama : (w.namaRombel || '');
      x0.rencana.forEach(function(r) {
        r.absensi.forEach(function(x) { bAbs.push([c.idRombel, r.idMapel, r.nama, d.per.smt, x.n, c.nama, AB.HADIR, taWaktuTeks_(sesi(x.n).mulaiMs), cat]); });
        r.materi.forEach(function(x) { var st = taWaktuTeks_(sesi(x.n).mulaiMs); bBaca.push([c.idRombel, x.idMapel, x.id, c.nama, st, st, 1, cat]); });
        r.diskusi.forEach(function(x) {
          var row = hdJ.map(function() { return ''; }), isi = { 'ID Rombel': c.idRombel, 'ID Mapel': x.idMapel, 'Nama Mapel': r.nama, 'ID Materi': x.id,
            'Judul Materi': x.judul, 'Jenis': 'Diskusi', 'Nama Siswa': c.nama, 'Jawaban': PA.TANDA + ' ' + alasan, 'Nilai': '', 'Waktu Kirim': new Date(sesi(x.n).mulaiMs) };
          Object.keys(isi).forEach(function(k) { var i = hdJ.indexOf(k); if (i >= 0) row[i] = isi[k]; });
          bJwb.push(row);
        });
        [['absensi', 'Absensi'], ['materi', 'Baca materi'], ['diskusi', 'Diskusi']].forEach(function(j) {
          if (!r[j[0]].length) return;
          audit.push(['PA-' + absId_().toUpperCase(), waktu, p.nama, c.idRombel, nmR, c.nama, r.idMapel, r.nama, j[1], r[j[0]].length,
            'Sesi ' + r[j[0]].map(function(x) { return x.n; }).join(', '), alasan]);
        });
      });
    });
    if (bAbs.length) { var sa = abSheet_(), r0 = sa.getLastRow() + 1; sa.getRange(r0, 8, bAbs.length, 1).setNumberFormat('@'); sa.getRange(r0, 1, bAbs.length, AB.HEADERS.length).setValues(bAbs); }
    if (bBaca.length) {
      var sb = bacaSheet_();
      if (String(sb.getRange(1, 8).getValue()).trim() !== 'Catatan') sb.getRange(1, 8).setValue('Catatan').setFontWeight('bold');
      var r1 = sb.getLastRow() + 1;
      sb.getRange(r1, 1, bBaca.length, 6).setNumberFormat('@');
      sb.getRange(r1, 1, bBaca.length, 8).setValues(bBaca);
    }
    if (bJwb.length) shJ.getRange(shJ.getLastRow() + 1, 1, bJwb.length, hdJ.length).setValues(bJwb);
    if (audit.length) { var sx = absTab_(PA.TAB, PA.HDR); sx.getRange(sx.getLastRow() + 1, 1, audit.length, PA.HDR.length).setValues(audit); }
    try { SpreadsheetApp.flush(); } catch (eF) {}
  } finally { kunci.releaseLock(); }
  var idW = {};
  rs.forEach(function(x0) {
    idW[x0.w.id] = true;
    try { riwayatLupakan_(x0.c.nama); } catch (e1) {}
    try { brdLupakanSiswa_(x0.c.idRombel, x0.c.nama); } catch (e2) {}
  });
  if (bBaca.length || bJwb.length) { try { kcpTanda_('jwb'); } catch (e3) {} }
  try {
    var dis = klAjuPeriode_(d).filter(function(x) { return idW[x['ID WB']] && x['STATUS'] === 'Disetujui'; });
    if (dis.length) klBukaNilaiSegarkan_(dis);
  } catch (eS) {}
  try { CacheService.getScriptCache().remove('blj_status'); bljKotor_(); } catch (eC) {}
  try { if (typeof perfGantiVersi_ === 'function') perfGantiVersi_(); } catch (eP) {}
}
function klTtJumlah_(rs) {
  var t = { absensi: 0, materi: 0, diskusi: 0, kuis: 0 };
  rs.forEach(function(x) { Object.keys(t).forEach(function(k) { t[k] += x.tot[k]; }); });
  return t;
}
// v1.153.4: Admin mencatat "tugas tambahan selesai" satu siswa. q: {idWb, ujian: 'UTS'|'UAS', catatan, pratinjau: true|false}
// Kuis/ujian sesi tidak diisi otomatis (dilaporkan sebagai sisa).
function waStafKelayakanTugasTambahan(token, q) {
  var p = klTtAdmin_(token);
  q = q || {};
  var ujian = klTtUjian_(q);
  var catatan = String(q.catatan || '').replace(/\s+/g, ' ').trim();
  if (!q.pratinjau && catatan.length < 5) throw new Error('Tulis keterangan tugas tambahan (minimal 5 huruf).');
  var d = klData_();
  if (!d.periodeAktif) throw new Error('Hanya untuk semester berjalan.');
  var w = keuWbSemua_().filter(function(x) { return x.id === String(q.idWb || ''); })[0];
  if (!w) throw new Error('Siswa tidak ditemukan.');
  var rc = klTtRencana_(d, w, ujian);
  if (!rc) throw new Error('Siswa belum terhubung dengan rombel e-learning.');
  if (q.pratinjau) return { pratinjau: true, akaOk: rc.u.akaOk, mapel: rc.ringkas, total: rc.tot };
  if (!rc.isi) throw new Error(rc.u.akaOk ? 'Kriteria akademik ' + ujian + ' siswa ini sudah terpenuhi.' : 'Tidak ada absensi / materi / diskusi yang dapat dilengkapi' + (rc.tot.kuis ? ' (sisa ' + rc.tot.kuis + ' kuis sesi harus dikerjakan siswa).' : '.'));
  klTtTulis_(d, p, ujian, catatan, [rc]);
  catat_(p.peran, w.idRombel, p.nama, 'Tugas tambahan selesai (kelayakan)', w.nama + ' ' + ujian + ': absensi ' + rc.tot.absensi + ', materi ' + rc.tot.materi + ', diskusi ' + rc.tot.diskusi + ' · ' + catatan.slice(0, 120), 'OK');
  return { sukses: true, mapel: rc.ringkas, total: rc.tot };
}
// v1.153.5: versi massal - semua siswa yang kriteria akademiknya belum terpenuhi (seluruh rombel, atau satu rombel).
// Pratinjau q: {ujian, idRombel?, pratinjau: true} -> {siswa: [{id, nama, rombel, absensi, materi, diskusi, kuis, mapel}], hanyaKuis: [...], total}
// Catat q: {ujian, idWbs: [...] (maks KL_TT_MAKS per panggilan), catatan} -> {sukses, siswa, total, lewati}
var KL_TT_MAKS = 40;
function waStafKelayakanTugasTambahanMassal(token, q) {
  var p = klTtAdmin_(token);
  q = q || {};
  var ujian = klTtUjian_(q);
  var catatan = String(q.catatan || '').replace(/\s+/g, ' ').trim();
  if (!q.pratinjau && catatan.length < 5) throw new Error('Tulis keterangan tugas tambahan (minimal 5 huruf).');
  var d = klData_();
  if (!d.periodeAktif) throw new Error('Hanya untuk semester berjalan.');
  var pilih = null;
  if (!q.pratinjau) {
    pilih = {};
    (Array.isArray(q.idWbs) ? q.idWbs : []).forEach(function(id) { if (id) pilih[String(id)] = true; });
    var n = Object.keys(pilih).length;
    if (!n) throw new Error('Pilih minimal satu siswa.');
    if (n > KL_TT_MAKS) throw new Error('Maksimal ' + KL_TT_MAKS + ' siswa per pencatatan.');
  }
  var idR = String(q.idRombel || '');
  var rs = [], hanyaKuis = [];
  keuWbSemua_().forEach(function(w) {
    if (!w.aktif) return;
    if (pilih ? !pilih[w.id] : (idR && w.idRombel !== idR)) return;
    var rc = klTtRencana_(d, w, ujian);
    if (!rc || rc.u.akaOk) return;
    if (rc.isi) rs.push(rc);
    else if (rc.tot.kuis) hanyaKuis.push({ id: w.id, nama: w.nama, rombel: d.rb[w.idRombel] ? d.rb[w.idRombel].nama : (w.namaRombel || ''), kuis: rc.tot.kuis });
  });
  var ringkas = rs.map(function(rc) {
    return { id: rc.w.id, nama: rc.w.nama, rombel: d.rb[rc.w.idRombel] ? d.rb[rc.w.idRombel].nama : (rc.w.namaRombel || ''),
      absensi: rc.tot.absensi, materi: rc.tot.materi, diskusi: rc.tot.diskusi, kuis: rc.tot.kuis,
      mapel: rc.ringkas.map(function(m) { return m.mapel; }).join(', ') };
  }).sort(function(a, b) { return a.rombel.localeCompare(b.rombel, 'id', { numeric: true }) || a.nama.localeCompare(b.nama); });
  if (q.pratinjau) return { pratinjau: true, ujian: ujian, siswa: ringkas, hanyaKuis: hanyaKuis, total: klTtJumlah_(rs), maks: KL_TT_MAKS };
  if (!rs.length) throw new Error('Tidak ada siswa terpilih yang masih bisa dilengkapi (kriteria sudah terpenuhi atau hanya tersisa kuis sesi).');
  klTtTulis_(d, p, ujian, catatan, rs);
  var tot = klTtJumlah_(rs);
  catat_(p.peran, '', p.nama, 'Tugas tambahan selesai massal (kelayakan)', ujian + ' · ' + rs.length + ' siswa: absensi ' + tot.absensi + ', materi ' + tot.materi + ', diskusi ' + tot.diskusi + ' · ' + catatan.slice(0, 120), 'OK');
  return { sukses: true, siswa: ringkas, total: tot, lewati: Object.keys(pilih).length - rs.length };
}
// Status ujian & beranda siswa di Supabase yang memuat nilai ** dihitung ulang (aplikasi jatuh ke Apps Script yang segar).
function klBukaNilaiSegarkan_(daftar) {
  var bm = nilSiswaBm_(), rombelMapel = {}, ingin = {}, kunci = [], rombel = {};
  mapelAktifSemua_().forEach(function(m) { rombelMapel[String(m.idMapel)] = String(m.idRombel); });
  daftar.forEach(function(x) {
    var nn = normNama_(x['NAMA']);
    Object.keys(bm).forEach(function(idR) {
      (bm[idR] || []).forEach(function(s) { if (normNama_(s.nama) === nn) (ingin[idR] = ingin[idR] || {})[x['UJIAN']] = s.nama; });
    });
  });
  ujJadwalSemua_().forEach(function(j) {
    var idR = rombelMapel[String(j.idMapel)], u = idR && ingin[idR] ? klUjianDariJadwal_(j) : '';
    if (!u || !ingin[idR][u]) return;
    kunci.push([j.idUjian, idR, ingin[idR][u]]);
    rombel[idR] = 1;
  });
  if (kunci.length) ujsBasiBanyak_(kunci);
  var ids = Object.keys(rombel);
  if (ids.length) bljRpc_('br_basi_rombel', { p_rombel: ids });
}

// v1.80.0: Admin membuka kembali tombol permohonan siswa (permohonan hanya 1x). q: {idWb, ujian}
function waStafKelayakanBukaUlang(token, q) {
  var p = stafDariToken_(token);
  if (p.peran !== 'Admin') throw new Error('Membuka kembali permohonan kelayakan hanya oleh Admin.');
  q = q || {};
  var ujian = KL.UJIAN.indexOf(String(q.ujian)) >= 0 ? String(q.ujian) : '';
  if (!ujian) throw new Error('Pilih jenis ujian.');
  var kunci = LockService.getScriptLock();
  kunci.waitLock(25000);
  try {
    var d = klData_();
    var x = klAjuPeriode_(d).filter(function(v) { return v['ID WB'] === String(q.idWb || '') && v['UJIAN'] === ujian; }).pop();
    if (!x) throw new Error('Siswa ini belum pernah mengajukan permohonan ' + ujian + ' semester ini.');
    if (KL.AKTIF.indexOf(x['STATUS']) >= 0) throw new Error('Permohonan ' + ujian + ' siswa ini masih diproses.');
    if (x['BUKA ULANG']) throw new Error('Permohonan ' + ujian + ' siswa ini sudah dibuka kembali.');
    var t = d.ajuT || klAjuBaca_().t;
    if (absCol_(t, 'BUKA ULANG') < 0) {
      var n = t.v[0].length;
      t.sh.getRange(1, n + 1).setValue('BUKA ULANG').setFontWeight('bold');
      t.h['BUKA ULANG'] = n; t.v[0].push('BUKA ULANG');
    }
    klAjuUbah_(t, x.baris, { 'BUKA ULANG': absWaktu_() + ' · ' + p.nama });
    try { npKirim_('kl_putus', { judul: 'Permohonan kelayakan ' + ujian + ' dapat diajukan kembali', isi: 'Admin membuka kembali tombol permohonan. Permohonan tetap hanya bisa diajukan 1 kali.', aksi: 'kelayakan_saya', siswa: [x['ID WB']], ref: 'buka|' + x['ID'] }); } catch (eN) {}
    catat_(p.peran, x['ROMBEL'], p.nama, 'Buka ulang permohonan kelayakan', x['NAMA'] + ' ' + ujian + ' (' + x['ID'] + ')', 'OK');
    return { sukses: true };
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} kunci.releaseLock(); }
}

// ---------- siswa ----------
function klSiswa_(token) {
  var s = siswaDariSesi_(token), w = ksWb_(s), d = klData_();
  var keys = klKeysRombel_(d, w.idRombel, null);
  return { s: s, w: w, d: d, keys: keys, c: { idRombel: s.idRombel, nama: s.nama } };
}
function waSiswaKelayakan(token) {
  var k = klSiswa_(token), h = klWb_(k.d, k.w, k.c, k.keys, { keu: true, rinci: true });
  h.syarat = k.d.syarat; h.tambahTm = KL.TAMBAH_TM * 100; h.periode = k.d.per.tahun + ' ' + k.d.per.semester;
  h.riwayat = klAjuPeriode_(k.d).filter(function(x) { return x['ID WB'] === k.w.id; }).reverse().map(klAjuRingkas_);
  return h;
}
// q: {ujian, alasan, janjiTanggal?, janjiNominal?}
function waSiswaKelayakanAju(token, q) {
  q = q || {};
  var kunci = LockService.getScriptLock();
  kunci.waitLock(25000);
  try {
    var k = klSiswa_(token), h = klWb_(k.d, k.w, k.c, k.keys, { keu: true });
    var ujian = String(q.ujian || ''), u = h.ujian[ujian];
    if (!u) throw new Error('Pilih jenis ujian.');
    if (u.sudahAju && !u.aktif) throw new Error('Permohonan kelayakan ' + ujian + ' hanya bisa diajukan 1 kali dan sudah Anda ajukan. Hubungi admin bila perlu mengajukan kembali.');
    var alasan = String(q.alasan || '').trim();
    if (alasan.length < 10) throw new Error('Tuliskan alasan permohonan (minimal 10 huruf).');
    var isi = { 'ALASAN': alasan.slice(0, 600), 'SUMBER': 'Siswa', 'DICATAT OLEH': k.w.nama };
    if (!u.keuOk && !u.izinKeu) { var j = klJanji_(q, h.keu); isi['JANJI TANGGAL'] = j.tg; isi['JANJI NOMINAL'] = j.nom; }
    var b = klAjuBuat_(k.d, k.w, h, ujian, isi);
    try { catat_('Siswa', k.s.idRombel, k.w.nama, 'Ajukan kelayakan ' + ujian, b['ID'] + ' ' + b['JENIS'], 'OK'); } catch (e) {}
    return { sukses: true, id: b['ID'], jenis: b['JENIS'], pesan: 'Permohonan terkirim untuk direkomendasikan ' + (b['JENIS'] === 'Keduanya' ? 'koordinator unit / pengampu mapel dan bagian keuangan' : (b['JENIS'] === 'Akademik' ? 'koordinator unit / pengampu mapel' : 'bagian keuangan')) +
      ', lalu diputuskan Kepala Sekolah. Bila disetujui, Anda boleh mengikuti ujian, tetapi nilai ujian tersebut tidak ditampilkan kepada Anda.' };
  } finally { try { SpreadsheetApp.flush(); } catch (eF) {} kunci.releaseLock(); }
}

// ---------- gerbang mulai ujian (menggantikan nilGerbangUjian_ & sbGerbang_) ----------
function klUjianDariJadwal_(j) {
  if (!j || j.jenis === 'TRYOUT') return '';
  if (j.jenis === 'UTS' || j.jenis === 'UAS' || j.jenis === 'UPK') return j.jenis;
  var m = sbMasaDariJadwal_(j);
  return m && m.cakupan === 'UTS' ? 'UTS' : 'UAS';
}
function klGerbang_(j, idRombelBm, namaBm) {
  var ujian = klUjianDariJadwal_(j);
  if (!ujian) return '';
  var d = klData_();
  if (!d.at.blokir) return '';
  var key = '';
  Object.keys(d.peta.kelas).forEach(function(kk) { d.peta.kelas[kk].forEach(function(b) { if (b.idMapel === String(j.idMapel)) key = kk; }); });
  var w = sbWbSiswa_(idRombelBm, namaBm);
  if (!w) return '';
  var ck = 'klg|' + w.id + '|' + ujian + '|' + key, cache = CacheService.getScriptCache();
  try { if (cache.get(ck)) return ''; } catch (e0) {}
  var h = klWb_(d, w, { idRombel: idRombelBm, nama: namaBm }, key && ujian !== 'UPK' ? [key] : [], { keu: true, ujian: [ujian === 'UPK' ? 'UPK' : ujian] });
  var u = h.ujian[ujian];
  if (!u) return '';   // mis. UPK untuk rombel bukan kelas akhir
  var akaOk = u.akaOk || u.izinAka, keuOk = u.keuOk || u.izinKeu;
  if (!akaOk && key) { try { if (nilDisCari_(nilDisBaca_(d.per), w.id, key.split('|')[0], key.split('|')[1], j.jenis)) akaOk = true; } catch (e1) {} }
  if (!keuOk) { try { var m = sbMasaDariJadwal_(j); if (m && sbDisSemua_()[m.id + '|' + w.id]) keuOk = true; } catch (e2) {} }
  if (akaOk && keuOk) { try { cache.put(ck, '1', 300); } catch (e3) {} return ''; }
  var mp = u.mapel[0], bagian = [];
  if (!akaOk && mp) bagian.push((mp.okTuntas ? '' : 'ketuntasan sesi ' + mp.tuntas.persen + '%') + (!mp.okTuntas && !mp.okAbsen ? ', ' : '') + (mp.okAbsen ? '' : 'absensi ' + mp.absen.persen + '%') + ' (minimal ' + d.syarat + '%)');
  if (!keuOk) bagian.push('tagihan belum lunas (sisa ' + honRp_(h.keu ? h.keu.sisa : 0) + ')');
  return 'Anda belum layak mengikuti ' + ujian + ' ini: ' + bagian.join('; ') + '. Buka menu Kelayakan Ujian untuk melihat rinciannya dan mengajukan permohonan.';
}

// v1.153.3: kelayakan AKADEMIK terkini satu siswa untuk satu ujian (semester berjalan) -> {ok, kurang}; null = tidak dapat dihitung.
// Dipakai sbTertahan_: nilai dispensasi akademik mengikuti status kelayakan terkini, bukan catatan saat dispensasi diberikan.
var KL_AKA_LIVE_ = {};
function klAkaLive_(w, ujian) {
  if (!w || (ujian !== 'UTS' && ujian !== 'UAS')) return null;
  var k = w.id + '|' + ujian;
  if (KL_AKA_LIVE_[k] !== undefined) return KL_AKA_LIVE_[k];
  var out = null;
  try {
    var d = klData_();
    var keys = klKeysRombel_(d, w.idRombel), c = keys.length ? klCocok_(d, w.idRombel, keys, w) : null;
    if (c) {
      var u = klWb_(d, w, c, keys, { keu: false, ujian: [ujian] }).ujian[ujian];
      if (u) out = { ok: !!u.akaOk, kurang: u.mapel.filter(function(m) { return !m.ok; }).map(function(m) {
        return m.nama + (m.okTuntas ? '' : ' (tuntas ' + m.tuntas.persen + '%)') + (m.okAbsen ? '' : ' (absen ' + m.absen.persen + '%)'); }).join('; ') };
    }
  } catch (e) { out = null; }
  return (KL_AKA_LIVE_[k] = out);
}
