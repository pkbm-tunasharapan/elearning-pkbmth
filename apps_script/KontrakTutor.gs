// ============================================================================
// v1.203.0: KONTRAK KERJA TUTOR PER SEMESTER (naskah: KontrakNaskah.gs)
// 1) Pengampu semester ditetapkan (RencanaPengampu.gs). 2) Kepala Sekolah menandatangani: sidik isi tiap tutor disimpan.
// 3) Admin mengirim per tutor / semua yang siap; isi dibekukan (kolom ISI) dan nomor diambil dari Agenda Surat.
// 4) Tutor diingatkan tiap hari dan aplikasinya hanya melayani KTR.BOLEH sampai disetujui atau diajukan keberatan.
// 5) Disetujui (NIK, alamat, tanda tangan, paraf) -> SK Pengangkatan & Surat Tugas bernomor otomatis.
// Perubahan mapel/rombel/unit/honor atau tambahan TTM sesudah dikirim = kirim ulang; kontrak lama berstatus "Diganti".
// ============================================================================
var KTR = { TAB: 'KONTRAK TUTOR', PROP: 'KTR_KUNCI', TTD_MAKS: 45000, VERSI: 1,
  HDR: ['ID', 'PERIODE', 'ID TUTOR', 'NAMA', 'ID PENGGUNA', 'STATUS', 'NOMOR', 'DITERBITKAN OLEH', 'DITERBITKAN PADA', 'DIBACA PADA', 'DISETUJUI PADA', 'NIK', 'ALAMAT', 'TTD', 'PARAF',
    'NOMOR SK', 'NOMOR ST', 'KEBERATAN', 'JAWABAN', 'ISI', 'SIDIK', 'TTD KS', 'PENGGANTI'],
  PIMPINAN: ['Kepala Sekolah', 'Admin', 'Superadmin'], TUNGGU: ['Terkirim', 'Dibaca'], HIDUP: ['Terkirim', 'Dibaca', 'Keberatan', 'Disetujui'],
  BOLEH: /^waStaf(Profil|ProfilAkun|ProfilAkunSimpan|DataDiri|DataDiriSimpan|Kontrak\w*|Pengunduran\w*|Keluar|RuangCek)$|^waNotif/ };

// ---------- penyimpanan ----------
function ktrBaca_() {
  var t = absBaca_(KTR.TAB, KTR.HDR), out = [];
  for (var i = 1; i < t.v.length; i++) {
    var o = { baris: i + 1 };
    KTR.HDR.forEach(function(h) { o[h] = sTeks_(absNilai_(t, t.v[i], h)).trim(); });
    if (o.ID) out.push(o);
  }
  return { t: t, data: out };
}
function ktrTambah_(t, o) { pgoTulisTeks_(t.sh, [absBaris_(t, o)]); absLupakan_(KTR.TAB); }
function ktrUbah_(t, x, isi) {
  tulisSelSekaligus_(t.sh, Object.keys(isi).map(function(h) { x[h] = isi[h]; return { r: x.baris, c: absCol_(t, h) + 1, v: isi[h] }; }));
  absLupakan_(KTR.TAB);
}
function ktrJson_(s) { try { return JSON.parse(s || '{}') || {}; } catch (e) { return {}; } }
function ktrKunciLock_(fn) {
  var lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try { return fn(); } finally { try { SpreadsheetApp.flush(); } catch (e) {} lock.releaseLock(); }
}

// ---------- kunci aplikasi ----------
var KTR_KUNCI_MEMO_ = null;
function ktrTerkunci_(p) {
  if (!p || p.peran !== 'Tutor' || globalThis.__INTIP) return false;
  if (!KTR_KUNCI_MEMO_) KTR_KUNCI_MEMO_ = ktrJson_(PropertiesService.getScriptProperties().getProperty(KTR.PROP));
  var sampai = KTR_KUNCI_MEMO_[p.id];
  return !!sampai && absHariIni_() <= sampai;
}
function ktrJaga_(p) {
  if (!ktrTerkunci_(p) || KTR.BOLEH.test(String(API_FN_SAAT_INI_ || ''))) return;
  throw new Error('Kontrak kerja Anda menunggu persetujuan. Setujui dulu di Profil > Kontrak kerja saya; perbarui aplikasi bila tombol itu belum ada. (KONTRAK_BELUM)');
}
function ktrKunciSelaras_(data) {
  var o = {};
  data.forEach(function(x) {
    if (KTR.TUNGGU.indexOf(x.STATUS) < 0) return;
    var akhir = ktrJson_(x.ISI).akhir || '';
    x['ID PENGGUNA'].split(',').forEach(function(id) { if (id) o[id] = akhir; });
  });
  PropertiesService.getScriptProperties().setProperty(KTR.PROP, JSON.stringify(o));
  KTR_KUNCI_MEMO_ = null;
  try { bljRpc_('br_menu_kotor_set', { p_jenis: ['stafProfil'] }); } catch (e) {}   // salinan profil di Supabase memuat kontrakWajib
}

// ---------- isi kontrak ----------
// Semester yang dikontrak: semester berjalan bila pengampunya sudah berlaku dan belum ditutup; selain itu yang sedang disiapkan.
function ktrPeriode_() {
  var kini = nilPeriode_(), m = tsBaca_(RPG.PROP)[arsKunciPer_(kini)] || {};
  if (m.berlaku && !tsTutup_(kini)) return { per: kini, berlaku: true, siap: true };
  var t = rpgTujuan_();
  return { per: t.periode, berlaku: false, siap: !!(t.terbuka && t.meta.tetap && !t.meta.galat) };
}
// idTutor -> [{mapel, rombel, unit}] satu baris per kelas x unit
function ktrPengampu_(pr) {
  var out = {}, jumlah = utuJumlah_(), peta = pr.berlaku ? pgoPeta_() : rpgPeta_(rpgBaca_().data, pr.per, 'Rencana'), unit = ubUnit_().filter(function(u) { return u.aktif; });
  pgoPasangan_().forEach(function(k) {
    var key = k.idRombel + '|' + k.kodeMapel, o = peta[key] || {}, u0 = pr.berlaku ? (o.unit || {}) : o, js = jumlah[k.idRombel] || {};
    unit.forEach(function(u) {
      var id = u0[u.id] || (pr.berlaku && js[u.id] ? o.semua : '');
      if (id) (out[id] = out[id] || []).push({ kelas: key, mapel: k.namaMapel, rombel: k.namaRombel, unit: u.nama });
    });
  });
  return out;
}
function ktrMapel_(baris) {
  var per = {}, out = {};
  baris.forEach(function(b) { var o = per[b.kelas] = per[b.kelas] || { mapel: b.mapel, rombel: b.rombel, unit: [] }; o.unit.push(b.unit); });
  Object.keys(per).forEach(function(k) {
    var o = per[k], u = o.unit.sort().join(', '), g = o.mapel + '|' + u;
    (out[g] = out[g] || { mapel: o.mapel, rombel: [], unit: u }).rombel.push(o.rombel);
  });
  var d = Object.keys(out).map(function(k) { out[k].rombel.sort(function(a, b) { return a.localeCompare(b, 'id', { numeric: true }); }); return out[k]; });
  d.sort(function(a, b) { return a.mapel.localeCompare(b.mapel) || a.unit.localeCompare(b.unit); });
  return { mapel: d, kelas: Object.keys(per).length };
}
function ktrSesi_(per) {
  var cfg = taBaca_(), smt = per.semester === 'Genap' ? 2 : 1, jd = String(cfg.label) === String(per.tahun) ? taJadwal_(cfg) : null;
  if (!jd || !jd[smt] || !jd[smt].length) throw new Error('Kalender akademik ' + arsNamaPer_(per) + ' belum diatur.');
  return jd[smt].map(function(x) {
    return { n: x.n, a: taIsoLokal_(x.a), b: taIsoLokal_(x.b), jenis: x.n === cfg.uas ? 'UAS' : (smt === 2 && x.n === cfg.upk ? 'UPK' : (x.n === cfg.uts ? 'UTS' : '')) };
  });
}
// TTM seorang tutor di minggu sesi (selain sesi UAS): {tgl: true}, alasan sesi tanpa TTM, tempat, dan jadwalnya.
// per: semester yang belum berlaku -> tutor jadwal mengikuti daftar Pengampu semester itu (v1.206.0).
function ktrTtm_(idTutor, sesi, per) {
  var pm = (per ? rpgJadwalIkut_(per) : jadBacaPm_().data).filter(function(x) { return x.aktif && x.idTutor === idTutor; }), nu = {}, tempat = {}, jadwal = {}, tgl = {}, libur = {};
  ubUnit_().forEach(function(u) { nu[u.id] = u.nama; });
  sesi.forEach(function(s) {
    if (s.jenis === 'UAS') return;
    for (var t = s.a, i = 0; t <= s.b && i < 21; t = ujtTambahHari_(t, 1), i++) pm.forEach(function(x) {
      if (!jadBerlakuDasar_(x, t)) return;
      var l = agLiburPm_(x, t);
      if (l) { if (!libur[s.n]) libur[s.n] = String(l.nama || 'Libur'); return; }
      tgl[t] = s.n;
      (x.unit ? x.unit.split(',') : [ubUtama_()]).forEach(function(u) { u = u.trim(); if (nu[u]) tempat[nu[u]] = true; });
      var h = jadwal[x.hari] = jadwal[x.hari] || { a: x.mulai, b: x.selesai };
      if (x.mulai < h.a) h.a = x.mulai;
      if (x.selesai > h.b) h.b = x.selesai;
    });
  });
  return { ttm: Object.keys(tgl).sort().map(function(t) { return { t: t, n: tgl[t] }; }), libur: libur, tempat: Object.keys(tempat).sort(),
    jadwal: Object.keys(jadwal).map(function(h) { return h + ' ' + jadwal[h].a.replace(':', '.') + '–' + jadwal[h].b.replace(':', '.'); }) };
}
// Kewajiban per bulan: sesi dicatat pada bulan mulainya; minggu UAS = 3 tugas (UAS, koreksi, nilai rapor).
function ktrBulan_(mulai, akhir, sesi, ttm, honor) {
  var out = [], y = Number(mulai.slice(0, 4)), m = Number(mulai.slice(5, 7));
  for (var i = 0; i < 12; i++) {
    var b = y + '-' + ('0' + m).slice(-2);
    if (b > akhir.slice(0, 7)) break;
    var s = sesi.filter(function(x) { return x.a.slice(0, 7) === b; }), t = ttm.filter(function(x) { return x.t.slice(0, 7) === b; });
    var uas = s.some(function(x) { return x.jenis === 'UAS'; }), q = s.length + (uas ? 2 : 0) + t.length;
    out.push({ b: b, sesi: s.map(function(x) { return x.n; }), uas: uas, ttm: t.map(function(x) { return Number(x.t.slice(8)); }), q: q, per: ktrNilai_(honor, q) });
    if (++m > 12) { m = 1; y++; }
  }
  return out;
}
function ktrNilai_(honor, q) { return q ? Math.round(honor / q / 1000) * 1000 : 0; }
function ktrJeda_(sesi, per) {
  var ks = ((taBaca_().kaldik || {})[per.semester === 'Genap' ? 's2' : 's1'] || {}).libur || [], out = [];
  for (var i = 1; i < sesi.length; i++) {
    var a = ujtTambahHari_(sesi[i - 1].b, 1), b = ujtTambahHari_(sesi[i].a, -1);
    if (a > b) continue;
    var nm = ks.filter(function(l) { return l.dari <= b && (l.sampai || l.dari) >= a; }).map(function(l) { return l.nama; }).filter(function(x, j, l) { return x && l.indexOf(x) === j; });
    out.push({ a: a, b: b, ket: nm.join(', ') });
  }
  return out;
}
// Bahan semua tutor aktif untuk satu semester.
function ktrBahan_(pr) {
  var kepala = kwKop_().kepala, pengampu = ktrPengampu_(pr), akun = honPetaPengguna_(), at = honAturan_(), y = nilAwalTahun_(pr.per.tahun), sesi = ktrSesi_(pr.per), pt = absPetaTutor_(), jeda = ktrJeda_(sesi, pr.per), out = {};
  var mulai = sesi[0].a, akhir = pr.per.semester === 'Genap' ? (y + 1) + '-06-30' : y + '-12-31';
  Object.keys(pt).forEach(function(id) {
    if (!pt[id].aktif) return;
    var mp = ktrMapel_(pengampu[id] || []), honor = honHonorTutor_(at, id), kurang = [], u = akun[id] || [];
    if (!mp.kelas) kurang.push('belum punya mapel semester ini');
    if (!u.length) kurang.push('belum punya akun Tutor yang aktif');
    if (at.mode !== 'bulanan') kurang.push('aturan honor belum memakai honor bulanan');
    else if (!honor) kurang.push('honor bulanan belum diatur');
    var d = { versi: KTR.VERSI, kepala: kepala, per: pr.per, idTutor: id, nama: pt[id].nama, mulai: mulai, akhir: akhir, honor: honor, tanggalBayar: Number(at.tanggalBayar) || 5, mapel: mp.mapel, kelas: mp.kelas };
    if (mp.kelas) {
      var t = ktrTtm_(id, sesi, pr.berlaku ? null : pr.per);
      d.sesi = sesi; d.ttm = t.ttm; d.libur = t.libur; d.tempat = t.tempat; d.jadwal = t.jadwal; d.jeda = jeda;
      d.bulan = ktrBulan_(mulai, akhir, sesi, t.ttm, honor);
    }
    out[id] = { d: d, kurang: kurang, akun: u.map(function(x) { return x.id; }), sidik: ktrSidik_(d) };
  });
  return out;
}
// Yang mengikat kedua pihak. Tanggal sesi & TTM tidak ikut: kalender boleh berubah tanpa adendum (Pasal 7).
function ktrSidik_(d) { return sha256_(JSON.stringify([d.versi, d.per.tahun, d.per.semester, d.idTutor, d.nama, d.mulai, d.akhir, d.honor, d.mapel])).slice(0, 32); }
function ktrBeda_(x, b) { return !!b && (x.SIDIK !== b.sidik || (b.d.ttm || []).length > (ktrJson_(x.ISI).ttm || []).length); }

// ---------- pimpinan ----------
function ktrPimpinan_(token, ks) {
  var p = stafDariToken_(token);
  if (KTR.PIMPINAN.indexOf(p.peran) < 0) throw new Error('Kontrak tutor diatur Kepala Sekolah dan Admin.');
  if (ks && p.peran !== 'Kepala Sekolah') throw new Error('Kontrak ditandatangani oleh Kepala Sekolah.');
  if (ks === false && p.peran === 'Superadmin') throw new Error('Pengiriman kontrak dilakukan Admin atau Kepala Sekolah.');
  return p;
}
// Tanda tangan KS terakhir; tidak berlaku lagi bila Kepala Sekolahnya sudah berganti.
function ktrTtdKs_(data, kp, kepala) { return data.filter(function(x) { return x.STATUS === 'KS' && x.PERIODE === kp && ktrJson_(x.ISI)._kepala === kepala; }).pop() || null; }
function ktrAktif_(data, kp, idTutor) { return data.filter(function(x) { return x.PERIODE === kp && x['ID TUTOR'] === idTutor && KTR.HIDUP.indexOf(x.STATUS) >= 0; }).pop() || null; }
function ktrData_(p) {
  var pr = ktrPeriode_(), kp = arsKunciPer_(pr.per), out = { periode: pr.per, siap: pr.siap, ks: p.peran === 'Kepala Sekolah', kirim: p.peran !== 'Superadmin', galat: '', ttd: null, belumTtd: 0, tutor: [] };
  var data = ktrBaca_().data;
  if (!pr.siap) { out.galat = 'Pengampu ' + arsNamaPer_(pr.per) + ' belum ditetapkan. Selesaikan dulu di Jadwal > Pengampu.'; return out; }
  var bahan;
  try { bahan = ktrBahan_(pr); } catch (e) { out.siap = false; out.galat = String(e && e.message || e); return out; }
  var ks = ktrTtdKs_(data, kp, kwKop_().kepala), sidik = ks ? ktrJson_(ks.ISI) : {};
  if (ks) out.ttd = { oleh: ks['DITERBITKAN OLEH'], pada: ks['DITERBITKAN PADA'] };
  out.tutor = Object.keys(bahan).map(function(id) {
    var b = bahan[id], x = ktrAktif_(data, kp, id), ttd = sidik[id] === b.sidik, alasan = b.kurang.slice();
    if (!b.kurang.length && !ttd) { out.belumTtd++; alasan.push(ks ? 'isi berubah, perlu tanda tangan ulang Kepala Sekolah' : 'belum ditandatangani Kepala Sekolah'); }
    var o = { id: id, nama: b.d.nama, mapel: b.d.mapel, kelas: b.d.kelas, honor: b.d.honor, ttm: (b.d.ttm || []).length, alasan: alasan, siap: !alasan.length, status: x ? x.STATUS : '', beda: !!x && ktrBeda_(x, b) };
    if (x) { o.idKontrak = x.ID; o.nomor = x.NOMOR; o.dikirim = x['DITERBITKAN PADA']; o.dibaca = x['DIBACA PADA']; o.disetujui = x['DISETUJUI PADA']; o.nomorSk = x['NOMOR SK']; o.nomorSt = x['NOMOR ST'];
      o.keberatan = x.KEBERATAN; o.jawaban = x.JAWABAN; }
    return o;
  }).sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  out.sidik = ktrSidikSemua_(bahan);
  return out;
}
function ktrSidikSemua_(bahan) { return sha256_(Object.keys(bahan).sort().map(function(k) { return bahan[k].kurang.length ? '' : k + bahan[k].sidik; }).join('|')).slice(0, 32); }
function waStafKontrakData(token) { return ktrData_(ktrPimpinan_(token)); }

function ktrGambar_(s, nama) {
  s = String(s || '');
  if (!/^data:image\/png;base64,[A-Za-z0-9+\/=]+$/.test(s)) throw new Error(nama + ' belum diisi.');
  if (s.length > KTR.TTD_MAKS) throw new Error('Gambar ' + nama.toLowerCase() + ' terlalu besar. Ulangi dengan goresan yang lebih sederhana.');
  return s;
}
// Kepala Sekolah menandatangani semua kontrak yang siap (berlaku juga untuk SK & Surat Tugasnya). d: {sidik, paraf}
function waStafKontrakTtdSimpan(token, d) {
  var p = ktrPimpinan_(token, true), pr = ktrPeriode_(), paraf = ktrGambar_(d && d.paraf, 'Paraf');
  if (!pr.siap) throw new Error('Pengampu semester ini belum ditetapkan.');
  var bahan = ktrBahan_(pr), isi = {}, n = 0;
  if (String(d.sidik || '') !== ktrSidikSemua_(bahan)) throw new Error('Isi kontrak baru saja berubah. Muat ulang lalu periksa lagi.');
  Object.keys(bahan).forEach(function(id) { if (!bahan[id].kurang.length) { isi[id] = bahan[id].sidik; n++; } });
  if (!n) throw new Error('Belum ada kontrak yang siap ditandatangani.');
  isi._kepala = kwKop_().kepala;
  ktrKunciLock_(function() {
    ktrTambah_(ktrBaca_().t, { 'ID': 'KS-' + absId_().toUpperCase(), 'PERIODE': arsKunciPer_(pr.per), 'NAMA': p.nama, 'STATUS': 'KS', 'DITERBITKAN OLEH': p.nama, 'DITERBITKAN PADA': absWaktu_(), 'PARAF': paraf, 'ISI': JSON.stringify(isi) });
  });
  catat_(p.peran, p.id, p.nama, 'Tanda tangani kontrak tutor', arsNamaPer_(pr.per) + ': ' + n + ' tutor', 'OK');
  return ktrData_(p);
}
// Kirim ke tutor terpilih; yang sudah terkirim dan isinya sama hanya diingatkan lagi. d: {tutor: [id]}
function waStafKontrakKirim(token, d) {
  var p = ktrPimpinan_(token, false), pr = ktrPeriode_(), ids = d && Array.isArray(d.tutor) ? d.tutor.map(String) : [], kp = arsKunciPer_(pr.per);
  if (!ids.length) throw new Error('Pilih tutor yang akan dikirimi kontrak.');
  if (!pr.siap) throw new Error('Pengampu semester ini belum ditetapkan.');
  var bahan = ktrBahan_(pr), kabar = [], baru = 0, ingat = 0, lewat = [];
  ktrKunciLock_(function() {
    var b = ktrBaca_(), ks = ktrTtdKs_(b.data, kp, kwKop_().kepala), sidik = ks ? ktrJson_(ks.ISI) : {};
    try {
      ids.forEach(function(id) {
        var o = bahan[id], x = ktrAktif_(b.data, kp, id);
        if (!o || o.kurang.length || sidik[id] !== o.sidik) { lewat.push(o ? o.d.nama : id); return; }
        if (x && !ktrBeda_(x, o)) {
          if (KTR.TUNGGU.indexOf(x.STATUS) >= 0) { ingat++; kabar.push([id, x, 'Pengingat: kontrak kerja menunggu Anda', Date.now()]); } else lewat.push(o.d.nama);
          return;
        }
        var kid = 'KTR-' + absId_().toUpperCase();
        if (x) o.d.ganti = { nomor: x.NOMOR, tanggal: x['DITERBITKAN PADA'].slice(0, 10), disetujui: x.STATUS === 'Disetujui' };
        var no = srtTambah_({ register: 'PKBM-TH', jenis: 'Perjanjian / Kerja Sama', bagian: 'Lembaga (PKBM)', perihal: 'Kontrak Kerja Tutor ' + arsNamaPer_(pr.per), tujuan: o.d.nama, sumber: 'kontrak', ref: 'ktr|' + kid }, p.nama);
        var isi = JSON.stringify(o.d);
        if (isi.length > 48000) throw new Error('Isi kontrak ' + o.d.nama + ' terlalu panjang.');
        ktrTambah_(b.t, { 'ID': kid, 'PERIODE': kp, 'ID TUTOR': id, 'NAMA': o.d.nama, 'ID PENGGUNA': o.akun.join(','), 'STATUS': 'Terkirim', 'NOMOR': no.nomor, 'DITERBITKAN OLEH': p.nama, 'DITERBITKAN PADA': absWaktu_(),
          'ISI': isi, 'SIDIK': o.sidik, 'TTD KS': ks.ID });
        if (x) ktrUbah_(b.t, x, { 'STATUS': 'Diganti', 'PENGGANTI': kid });   // sesudah yang baru tersimpan
        baru++;
        kabar.push([id, { ID: kid }, 'Kontrak kerja ' + arsNamaPer_(pr.per), 0]);
      });
    } finally { ktrKunciSelaras_(ktrBaca_().data); }
  });
  kabar.forEach(function(k) {
    npKirim_('kontrak_tutor', { judul: k[2], isi: 'Baca lalu setujui kontrak kerja Anda. Menu lain terbuka lagi setelah kontrak disetujui.', tutor: [k[0]], aksi: 'kontrak_saya', ref: 'ktr|' + k[1].ID + '|' + k[3] });
  });
  catat_(p.peran, p.id, p.nama, 'Kirim kontrak tutor', arsNamaPer_(pr.per) + ': ' + baru + ' baru, ' + ingat + ' diingatkan', 'OK');
  var out = ktrData_(p);
  out.hasil = { baru: baru, ingat: ingat, lewat: lewat };
  return out;
}
// Jawab keberatan: kontraknya kembali menunggu persetujuan. d: {id, jawaban}
function waStafKontrakJawabSimpan(token, d) {
  var p = ktrPimpinan_(token, false), jw = String(d && d.jawaban || '').trim().slice(0, 1000), x;
  if (jw.length < 5) throw new Error('Tulis jawaban untuk tutor.');
  ktrKunciLock_(function() {
    var b = ktrBaca_();
    x = b.data.filter(function(o) { return o.ID === String(d.id || '') && o.STATUS === 'Keberatan'; })[0];
    if (!x) throw new Error('Keberatan ini sudah dijawab. Muat ulang.');
    ktrUbah_(b.t, x, { 'STATUS': 'Terkirim', 'JAWABAN': jw });
    ktrKunciSelaras_(b.data);
  });
  npKirim_('kontrak_tutor', { judul: 'Keberatan kontrak dijawab', isi: jw, tutor: [x['ID TUTOR']], aksi: 'kontrak_saya', ref: 'ktrj|' + x.ID + '|' + Date.now() });
  catat_(p.peran, p.id, p.nama, 'Jawab keberatan kontrak', x.NAMA, 'OK');
  return ktrData_(p);
}
// Tarik kontrak yang belum disetujui (kunci aplikasi tutor ikut lepas).
function waStafKontrakBatal(token, id) {
  var p = ktrPimpinan_(token, false), x;
  ktrKunciLock_(function() {
    var b = ktrBaca_();
    x = b.data.filter(function(o) { return o.ID === String(id || ''); })[0];
    if (!x || KTR.TUNGGU.concat('Keberatan').indexOf(x.STATUS) < 0) throw new Error('Hanya kontrak yang belum disetujui yang bisa ditarik.');
    ktrUbah_(b.t, x, { 'STATUS': 'Ditarik' });
    ktrKunciSelaras_(b.data);
  });
  catat_(p.peran, p.id, p.nama, 'Tarik kontrak tutor', x.NAMA + ' ' + x.NOMOR, 'OK');
  return ktrData_(p);
}

// ---------- tutor ----------
function ktrTutor_(token) {
  var p = stafDariToken_(token), t = p.peran === 'Tutor' ? absTutorSaya_(p) : null;
  if (!t) throw new Error('Kontrak kerja hanya untuk tutor.');
  return { p: p, id: t.id };
}
function ktrMilik_(data, idTutor) { return data.filter(function(x) { return x['ID TUTOR'] === idTutor && KTR.HIDUP.indexOf(x.STATUS) >= 0; }); }
function waStafKontrakSaya(token) {
  var s = ktrTutor_(token), dd = dtdBaca_(s.id), nik = dd.nik, l = ktrMilik_(ktrBaca_().data, s.id).reverse();
  var alamat = dd.alamat || (l.filter(function(x) { return x.ALAMAT; })[0] || {}).ALAMAT || '';
  return { wajib: ktrTerkunci_(s.p), nik: nik, alamat: alamat, data: l.map(function(x) {
    var d = ktrJson_(x.ISI);
    return { id: x.ID, periode: d.per, status: x.STATUS, nomor: x.NOMOR, dikirim: x['DITERBITKAN PADA'], dibaca: x['DIBACA PADA'], disetujui: x['DISETUJUI PADA'], nomorSk: x['NOMOR SK'], nomorSt: x['NOMOR ST'],
      keberatan: x.KEBERATAN, jawaban: x.JAWABAN, mulai: d.mulai, akhir: d.akhir, honor: d.honor, mapel: d.mapel, sesi: (d.sesi || []).length, ttm: (d.ttm || []).length, ganti: d.ganti || null };
  }) };
}
// d: {id, setuju: true, nik, alamat, ttd, paraf}
function waStafKontrakSetujui(token, d) {
  var s = ktrTutor_(token), x, nik = String(d && d.nik || '').replace(/\D/g, ''), alamat = String(d && d.alamat || '').replace(/\s+/g, ' ').trim().slice(0, 300);
  if (!d || d.setuju !== true) throw new Error('Centang dulu pernyataan persetujuan.');
  if (nik.length !== 16) throw new Error('NIK harus 16 angka.');
  if (alamat.length < 10) throw new Error('Tulis alamat lengkap.');
  var ttd = ktrGambar_(d.ttd, 'Tanda tangan'), paraf = ktrGambar_(d.paraf, 'Paraf'), baru = false;
  ktrKunciLock_(function() {
    var b = ktrBaca_();
    x = ktrMilik_(b.data, s.id).filter(function(o) { return o.ID === String(d.id || ''); })[0];
    if (!x) throw new Error('Kontrak ini sudah diganti atau ditarik. Muat ulang.');
    if (x.STATUS === 'Disetujui') return;
    if (KTR.TUNGGU.indexOf(x.STATUS) < 0) throw new Error('Keberatan Anda belum dijawab. Tunggu jawaban atau hubungi admin.');
    if (!x['DIBACA PADA']) throw new Error('Buka dan baca dulu kontraknya.');
    var per = arsNamaPer_(ktrJson_(x.ISI).per), no = function(jenis, perihal, ref) {   // ref sama = nomor sama bila diulang
      return srtTambah_({ register: 'PKBM-TH', jenis: jenis, bagian: 'Lembaga (PKBM)', perihal: perihal + ' ' + per, tujuan: x.NAMA, sumber: 'kontrak', ref: ref + '|' + x.ID }, 'Kontrak ' + x.NOMOR).nomor;
    };
    ktrUbah_(b.t, x, { 'NOMOR SK': no('Surat Keputusan', 'Pengangkatan Tutor', 'ktrsk'), 'NOMOR ST': no('Surat Tugas', 'Surat Tugas Tutor', 'ktrst'),
      'NIK': nik, 'ALAMAT': alamat, 'TTD': ttd, 'PARAF': paraf, 'DISETUJUI PADA': absWaktu_(), 'STATUS': 'Disetujui' });
    ktrKunciSelaras_(b.data);
    baru = true;
    try { dtdTulis_(s.id, { nik: nik, alamat: alamat }, s.p.nama); } catch (eD) { pmlCatatGalat_('server', 'dtdTulis_', String(eD && eD.message || eD), '', '', s.p.id); }   // v1.213.0
  });
  if (!baru) return waStafKontrakSaya(token);
  catat_('Tutor', s.p.id, s.p.nama, 'Setujui kontrak kerja', x.NOMOR, 'OK');
  npKirim_('kontrak_admin', { judul: 'Kontrak tutor disetujui', isi: x.NAMA + ' menyetujui kontrak kerja. SK dan Surat Tugas sudah terbit.', aksi: 'kontrak_tutor', ref: 'ktrs|' + x.ID });
  return waStafKontrakSaya(token);
}
function waStafKontrakKeberatanAjukan(token, d) {
  var s = ktrTutor_(token), al = String(d && d.alasan || '').trim().slice(0, 1000), x;
  if (al.length < 15) throw new Error('Tulis keberatan Anda dengan jelas (minimal 15 huruf).');
  ktrKunciLock_(function() {
    var b = ktrBaca_();
    x = ktrMilik_(b.data, s.id).filter(function(o) { return o.ID === String(d.id || '') && KTR.TUNGGU.indexOf(o.STATUS) >= 0; })[0];
    if (!x) throw new Error('Kontrak ini tidak sedang menunggu persetujuan. Muat ulang.');
    ktrUbah_(b.t, x, { 'STATUS': 'Keberatan', 'KEBERATAN': al, 'JAWABAN': '' });
    ktrKunciSelaras_(b.data);
  });
  catat_('Tutor', s.p.id, s.p.nama, 'Keberatan kontrak kerja', x.NOMOR, 'OK');
  npKirim_('kontrak_admin', { judul: 'Keberatan atas kontrak tutor', isi: x.NAMA + ': ' + al, aksi: 'kontrak_tutor', ref: 'ktrk|' + x.ID + '|' + Date.now() });
  return waStafKontrakSaya(token);
}

// ---------- PDF ----------
// q: {id, jenis: 'kontrak'|'sk'|'st'} atau {idTutor} = pratinjau pimpinan sebelum dikirim
function waStafKontrakPdf(token, q) {
  var p = stafDariToken_(token), pim = KTR.PIMPINAN.indexOf(p.peran) >= 0, jenis = String(q && q.jenis || 'kontrak'), b = ktrBaca_(), x = null, d, ks = null;
  if (q && q.idTutor) {
    if (!pim) throw new Error('Kontrak tidak ditemukan.');
    var pr = ktrPeriode_(), o = pr.siap ? ktrBahan_(pr)[String(q.idTutor)] : null;
    if (!o || !o.d.kelas) throw new Error('Kontrak tutor ini belum bisa disusun.');
    d = o.d; jenis = 'kontrak';
    ks = ktrTtdKs_(b.data, arsKunciPer_(pr.per), d.kepala);
    if (ks && ktrJson_(ks.ISI)[d.idTutor] !== o.sidik) ks = null;
    x = {};
  } else {
    x = b.data.filter(function(r) { return r.ID === String(q && q.id || '') && r.STATUS !== 'KS'; })[0];
    if (!x || (!pim && ktrTutor_(token).id !== x['ID TUTOR'])) throw new Error('Kontrak tidak ditemukan.');
    if (jenis !== 'kontrak' && !x['NOMOR SK']) throw new Error('SK dan Surat Tugas terbit setelah kontrak disetujui.');
    d = ktrJson_(x.ISI);
    ks = b.data.filter(function(r) { return r.ID === x['TTD KS']; })[0] || null;
    if (!pim && !x['DIBACA PADA']) ktrKunciLock_(function() {
      var b2 = ktrBaca_(), y = b2.data.filter(function(r) { return r.ID === x.ID; })[0];
      if (y && KTR.TUNGGU.indexOf(y.STATUS) >= 0) ktrUbah_(b2.t, y, { 'STATUS': 'Dibaca', 'DIBACA PADA': absWaktu_() });
    });
  }
  var html = jenis === 'kontrak' ? ktnKontrak_(d, x, !!ks) : jenis === 'sk' ? ktnSk_(d, x) : ktnSt_(d, x);
  var r = kluPdf_(html, { kontrak: 'Kontrak_Tutor_', sk: 'SK_Tutor_', st: 'Surat_Tugas_' }[jenis] + kluNamaBerkas_(d.nama + ' ' + d.per.semester + ' ' + d.per.tahun.replace('/', '-')) + '.pdf');
  if (jenis === 'kontrak') r.kaki = { teks: 'Kontrak Kerja Tutor - ' + arsNamaPer_(d.per), paraf1: ks ? ks.PARAF : '', paraf2: x.PARAF || '' };
  return r;
}

// ---------- pengingat harian (pemicuNotifHarian) ----------
function ktrIngat_() {
  var data = ktrBaca_().data, hari = absHariIni_(), pt = null, n = 0;
  data.forEach(function(x) {
    if (KTR.TUNGGU.indexOf(x.STATUS) < 0 || (ktrJson_(x.ISI).akhir || '') < hari || x['DITERBITKAN PADA'].slice(0, 10) === hari) return;
    pt = pt || absPetaTutor_();
    if (!pt[x['ID TUTOR']] || !pt[x['ID TUTOR']].aktif) return;
    npKirim_('kontrak_tutor', { judul: 'Kontrak kerja belum disetujui', isi: 'Baca lalu setujui kontrak kerja Anda, atau ajukan keberatan bila ada yang tidak sesuai.', tutor: [x['ID TUTOR']], aksi: 'kontrak_saya', ref: 'ktri|' + x.ID + '|' + hari });
    n++;
  });
  return n;
}
