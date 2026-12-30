// ============================================================================
// v1.202.0: PENGUNDURAN DIRI TUTOR
// - Tutor mengajukan sendiri (alasan wajib + tanda tangan) setelah semua tugas online-nya selesai sampai saat mengajukan:
//   jawaban diskusi dinilai, pengajuan ujian diproses, nilai unit dikonfirmasi. Diperiksa ulang di server saat dikirim.
// - Diputuskan Kepala Sekolah. Disetujui -> akun e-learning & TUTOR di Data Induk nonaktif, Tutor Online-nya dilepas dari semua
//   kelas. Jadwal tatap muka dan wali kelas tidak diubah, hanya dilaporkan supaya diganti.
// - Mantan tutor tetap bisa masuk, tetapi stafDariToken_ hanya melayani PDR.BOLEH (biodata). Fungsi lain = SESI_HABIS.
//   Mengaktifkan akunnya lagi di Kelola Pengguna mengembalikan akses penuh.
// ============================================================================
var PDR = { TAB: 'PENGUNDURAN DIRI', HDR: ['ID', 'ID PENGGUNA', 'NAMA', 'ID TUTOR', 'DIAJUKAN', 'ALASAN', 'TTD', 'STATUS', 'DIPUTUS OLEH', 'DIPUTUS PADA', 'CATATAN', 'MAPEL'],
  MIN: 30, MAKS: 1500, TTD_MAKS: 45000, BOLEH: { waStafProfil: true, waStafProfilAkun: true, waStafProfilAkunSimpan: true } };

function pdrBaca_() {
  var t = absBaca_(PDR.TAB, PDR.HDR), out = [];
  for (var i = 1; i < t.v.length; i++) {
    var n = function(h) { return sTeks_(absNilai_(t, t.v[i], h)).trim(); };
    if (n('ID')) out.push({ baris: i + 1, id: n('ID'), idPengguna: n('ID PENGGUNA'), nama: n('NAMA'), idTutor: n('ID TUTOR'), diajukan: n('DIAJUKAN'), alasan: n('ALASAN'), ttd: n('TTD'),
      status: n('STATUS'), oleh: n('DIPUTUS OLEH'), pada: n('DIPUTUS PADA'), catatan: n('CATATAN'), mapel: n('MAPEL') });
  }
  return { t: t, data: out };
}
function pdrAkhir_(idPengguna, data) {
  var a = (data || pdrBaca_().data).filter(function(x) { return x.idPengguna === String(idPengguna); });
  return a[a.length - 1] || null;
}
// Akun nonaktif karena pengunduran dirinya disetujui.
var PDR_MEMO_ = {};
function pdrMantan_(idPengguna) {
  if (idPengguna in PDR_MEMO_) return PDR_MEMO_[idPengguna];
  var x = pdrAkhir_(idPengguna);
  return (PDR_MEMO_[idPengguna] = !!x && x.status === 'Disetujui');
}
// Login Google mantan tutor: akunnya sudah tidak aktif di Data Induk, jadi dicari lewat email di tab Pengguna / profil.
function pdrMasukEmail_(email) {
  var u = bacaPengguna_().filter(function(p) {
    return p.status !== 'Aktif' && p.peran === 'Tutor' && (String(p.hp).trim().toLowerCase() === email || String((profilCari_('P|' + p.id) || {}).email || '').trim().toLowerCase() === email) && pdrMantan_(p.id);
  })[0];
  if (!u) return null;
  if (mtAktif_()) return { sukses: false, maintenance: true, pesan: mtPesan_() };
  catat_(u.peran, u.id, u.nama, 'Masuk', 'Google: mantan tutor (biodata saja)', 'OK');
  return { sukses: true, token: stafTandaBaru_(u.id), nama: u.nama, peran: u.peran, email: email };
}

// Tugas online yang belum selesai saat ini. Galat baca tidak ditelan: gagal diperiksa bukan berarti tuntas.
function pdrTugas_(u, idTutor) {
  var h = honTunggakan_([u], { cekDiskusi: true, cekUjian: true, batasDiskusiHari: 0 }, { aju: ujBaca_('AJU') });
  var unit = idTutor ? nuSemua_(nilPeriode_()).data.filter(function(o) { return o.STATUS === 'Menunggu' && nuHak_(u, o, idTutor).putus; }) : [], per = {};
  unit.forEach(function(o) { var k = o['NAMA MAPEL'] + ' · ' + o['NAMA ROMBEL']; per[k] = (per[k] || 0) + 1; });
  var butir = [
    { nama: 'Jawaban diskusi belum dinilai', jumlah: h.diskusi, mapel: h.diskusiMapel },
    { nama: 'Pengajuan ujian belum diproses', jumlah: h.ujian, mapel: h.ujianMapel },
    { nama: 'Nilai dari unit belum dikonfirmasi', jumlah: unit.length, mapel: Object.keys(per).map(function(k) { return { mapel: k, jumlah: per[k] }; }) }
  ];
  return { butir: butir, sisa: butir.reduce(function(a, b) { return a + b.jumlah; }, 0) };
}
// Yang ditinggalkan tutor: kelas online, jadwal tatap muka yang masih berlaku, dan rombel yang ia walikan.
function pdrTanggungan_(idTutor) {
  var out = { online: 0, jadwal: 0, wali: [], mapel: [] }, hari = absHariIni_();
  if (!idTutor) return out;
  pgoPasangan_().forEach(function(k) {
    if (pgoSemuaTutor_(k.idRombel + '|' + k.kodeMapel).indexOf(idTutor) < 0) return;
    out.online++;
    out.mapel.push(k.namaMapel + ' ' + k.namaRombel);
  });
  jadBacaPm_().data.forEach(function(x) { if (x.aktif && x.idTutor === idTutor && (!x.sampai || x.sampai >= hari)) out.jadwal++; });
  var rb = absBaca_('ROMBEL');
  for (var i = 1; i < rb.v.length; i++) {
    if (absBenar_(absNilai_(rb, rb.v[i], 'AKTIF')) && sTeks_(absNilai_(rb, rb.v[i], 'TUTOR')).trim() === idTutor) out.wali.push(sTeks_(absNilai_(rb, rb.v[i], 'NAMA ROMBEL')).trim());
  }
  return out;
}
function pdrTampil_(x) {
  return x ? { id: x.id, nama: x.nama, diajukan: x.diajukan, alasan: x.alasan, status: x.status, oleh: x.oleh, pada: x.pada, catatan: x.catatan, mapel: x.mapel } : null;
}
// Akun asli pemanggil (bukan mode Tutor). Pengunduran diri menonaktifkan akun, jadi hanya untuk akun yang peran utamanya Tutor.
function pdrTutor_(token) {
  var p = stafDariToken_(token), u = bacaPengguna_().filter(function(x) { return x.id === p.id; })[0];
  if (!u || p.peran !== 'Tutor') throw new Error('Pengunduran diri hanya untuk tutor.');
  if (u.peran !== 'Tutor') throw new Error('Akun Anda juga dipakai untuk tugas ' + (u.peranKustom || u.peran) + '. Untuk berhenti sebagai tutor, hubungi admin.');
  var t = absTutorSaya_(p);
  return { p: p, u: u, idTutor: t ? t.id : '' };
}
function waStafPengunduranStatus(token) {
  var s = pdrTutor_(token);
  return { pengajuan: pdrTampil_(pdrAkhir_(s.p.id)), tugas: pdrTugas_(s.u, s.idTutor), minAlasan: PDR.MIN, diperiksa: absWaktu_() };
}
// d: {alasan, ttd: 'data:image/png;base64,...'}
function waStafPengunduranAjukan(token, d) {
  var s = pdrTutor_(token), alasan = String(d && d.alasan || '').replace(/[ \t]+/g, ' ').trim(), ttd = String(d && d.ttd || '');
  if (alasan.length < PDR.MIN) throw new Error('Tulis alasan pengunduran diri, minimal ' + PDR.MIN + ' huruf.');
  if (alasan.length > PDR.MAKS) throw new Error('Alasan terlalu panjang (maksimal ' + PDR.MAKS + ' huruf).');
  if (!/^data:image\/png;base64,[A-Za-z0-9+\/=]+$/.test(ttd)) throw new Error('Tanda tangan belum diisi.');
  if (ttd.length > PDR.TTD_MAKS) throw new Error('Gambar tanda tangan terlalu besar. Ulangi dengan goresan yang lebih sederhana.');
  var tg = pdrTugas_(s.u, s.idTutor);
  if (tg.sisa) throw new Error('Belum bisa diajukan. ' + tg.butir.filter(function(b) { return b.jumlah; }).map(function(b) { return b.nama + ': ' + b.jumlah; }).join('; ') + '.');
  var lock = LockService.getScriptLock(), id = 'PD-' + absId_().toUpperCase();
  lock.waitLock(20000);
  try {
    var b = pdrBaca_(), ada = pdrAkhir_(s.p.id, b.data);
    if (ada && ada.status === 'Menunggu') throw new Error('Pengunduran diri Anda sudah diajukan dan menunggu keputusan.');
    pgoTulisTeks_(b.t.sh, [absBaris_(b.t, { 'ID': id, 'ID PENGGUNA': s.p.id, 'NAMA': s.u.nama, 'ID TUTOR': s.idTutor, 'DIAJUKAN': absWaktu_(), 'ALASAN': alasan, 'TTD': ttd, 'STATUS': 'Menunggu',
      'MAPEL': pdrTanggungan_(s.idTutor).mapel.join(', ') })]);
    absLupakan_(PDR.TAB);
  } finally { lock.releaseLock(); }
  catat_('Tutor', s.p.id, s.u.nama, 'Ajukan pengunduran diri', id, 'OK');
  npKirim_('pengunduran_diajukan', { judul: 'Pengunduran diri tutor', isi: s.u.nama + ' mengajukan pengunduran diri dan menunggu keputusan Kepala Sekolah.', aksi: 'pengunduran', ref: 'pdr|' + id });
  return waStafPengunduranStatus(token);
}
function pdrUbah_(b, x, isi) {
  tulisSelSekaligus_(b.t.sh, Object.keys(isi).map(function(h) { return { r: x.baris, c: absCol_(b.t, h) + 1, v: isi[h] }; }));
  absLupakan_(PDR.TAB); PDR_MEMO_ = {};
}
function waStafPengunduranBatal(token) {
  var s = pdrTutor_(token), lock = LockService.getScriptLock();
  lock.waitLock(20000);
  try {
    var b = pdrBaca_(), x = pdrAkhir_(s.p.id, b.data);
    if (!x || x.status !== 'Menunggu') throw new Error('Tidak ada pengajuan yang menunggu keputusan.');
    pdrUbah_(b, x, { 'STATUS': 'Dibatalkan', 'DIPUTUS OLEH': s.u.nama, 'DIPUTUS PADA': absWaktu_() });
  } finally { lock.releaseLock(); }
  catat_('Tutor', s.p.id, s.u.nama, 'Batalkan pengunduran diri', x.id, 'OK');
  return waStafPengunduranStatus(token);
}

function pdrPimpinan_(token) {
  var p = stafDariToken_(token);
  if (['Kepala Sekolah', 'Admin', 'Superadmin'].indexOf(p.peran) < 0) throw new Error('Hanya untuk Kepala Sekolah dan Admin.');
  return p;
}
function waStafPengunduranDaftar(token) {
  var p = pdrPimpinan_(token), akun = {};
  bacaPengguna_().forEach(function(u) { akun[u.id] = u; });
  return { putus: p.peran === 'Kepala Sekolah', data: pdrBaca_().data.reverse().map(function(x) {
    var o = pdrTampil_(x);
    if (x.status === 'Menunggu' && akun[x.idPengguna]) { o.tugas = pdrTugas_(akun[x.idPengguna], x.idTutor); o.tanggungan = pdrTanggungan_(x.idTutor); }
    return o;
  }) };
}
// d: {id, setuju: bool, catatan}
function waStafPengunduranPutus(token, d) {
  var p = stafDariToken_(token), setuju = !!(d && d.setuju === true), catatan = String(d && d.catatan || '').trim().slice(0, 500), sisa = null, x;
  if (p.peran !== 'Kepala Sekolah') throw new Error('Pengunduran diri diputuskan oleh Kepala Sekolah.');
  if (!setuju && catatan.length < 5) throw new Error('Tulis alasan penolakan.');
  var lock = LockService.getScriptLock();
  lock.waitLock(30000);
  try { in2KunciMulai_();
    var b = pdrBaca_();
    x = b.data.filter(function(o) { return o.id === String(d.id || ''); })[0];
    if (!x || x.status !== 'Menunggu') throw new Error('Pengajuan ini sudah diputuskan atau dibatalkan. Muat ulang.');
    if (setuju) {
      sisa = pdrTanggungan_(x.idTutor);
      pdrNonaktifkan_(p, x);   // status pengajuan ditulis terakhir: bila terputus, keputusan bisa diulang
    }
    pdrUbah_(b, x, { 'STATUS': setuju ? 'Disetujui' : 'Ditolak', 'DIPUTUS OLEH': p.nama, 'DIPUTUS PADA': absWaktu_(), 'CATATAN': catatan });
    SpreadsheetApp.flush();
  } catch (e) { in2KunciGagal_(); throw e; } finally { try { in2KunciSelesai_(); } finally { lock.releaseLock(); } }
  if (setuju) {
    pgoLupakan_();
    try { CacheService.getScriptCache().remove('abs_tt_' + x.idPengguna); } catch (e1) {}
    // salinan akun di Supabase ikut nonaktif sekarang, tidak menunggu pemicu
    try { if (bljKunci_()) iksKirimInduk_(PropertiesService.getScriptProperties(), 'staf', iksStaf_(), false); } catch (e2) { pmlCatatGalat_('server', 'pdrStaf', String(e2 && e2.message || e2), '', '', ''); }
  }
  catat_(p.peran, p.id, p.nama, setuju ? 'Setujui pengunduran diri' : 'Tolak pengunduran diri', x.nama + (catatan ? ': ' + catatan : ''), 'OK');
  if (x.idTutor) npKirim_('pengunduran_diputus', { judul: 'Pengunduran diri ' + (setuju ? 'disetujui' : 'ditolak'), tutor: [x.idTutor], aksi: 'pengunduran', ref: 'pdrp|' + x.id,
    isi: setuju ? 'Terima kasih atas pengabdian Anda. Akun Anda sekarang hanya dapat membuka biodata.' : 'Alasan: ' + catatan });
  return { sukses: true, tanggungan: sisa };
}
function pdrNonaktifkan_(p, x) {
  var u = bacaPengguna_().filter(function(o) { return o.id === x.idPengguna; })[0];
  if (!u) throw new Error('Akun tutor tidak ditemukan.');
  if (u.peran !== 'Tutor') throw new Error('Peran akun ini sudah berubah menjadi ' + u.peran + '. Atur lewat Kelola Pengguna.');
  if (x.idTutor) {
    pdrLepas_(p, x.idTutor);
    var t = absBaca_('TUTOR');
    for (var i = 1; i < t.v.length; i++) if (sTeks_(absNilai_(t, t.v[i], 'ID TUTOR')).trim() === x.idTutor) t.sh.getRange(i + 1, absCol_(t, 'AKTIF') + 1).setValue(false);
    absLupakan_('TUTOR');
  }
  hapusEnrollmentPengguna_(u.id);
  getSheet(PERAN.SHEET_PENGGUNA).getRange(u.baris, 6).setValue('Nonaktif');
  perfHapusCache_();
}
// Lepaskan seorang tutor dari semua penugasan online.
function pdrLepas_(p, idTutor) {
  var baris = [], keys = [], sisa = {}, peta = pgoPeta_();
  Object.keys(peta).forEach(function(k) {
    var o = peta[k], q = k.split('|');
    if (pgoSemuaTutor_(k).indexOf(idTutor) < 0) return;
    keys.push(k);
    if (o.semua === idTutor) baris.push({ idRombel: q[0], kodeMapel: q[1], unit: '', idTutor: '' }); else if (o.semua) sisa[k] = true;
    Object.keys(o.unit).forEach(function(un) { if (o.unit[un] === idTutor) baris.push({ idRombel: q[0], kodeMapel: q[1], unit: un, idTutor: '' }); else sisa[k] = true; });
  });
  if (!keys.length) return 0;
  pgoTulis_(baris, p);
  PGO_MEMO_ = {};
  pgoTulisInduk_(keys, function(k) { return !sisa[k]; });
  PGO_MEMO_ = {};
  pgoSelaraskanEnroll_(keys);
  return keys.length;
}

// ---------- surat ----------
function pdrTgl_(w) { return kluTgl_(String(w).slice(0, 10)).replace(/^[^,]+,\s*/, ''); }
function pdrSuratHtml_(x, kop) {
  var e = kluE_, lembaga = kop.nama || 'PKBM', putus = x.status === 'Disetujui' || x.status === 'Ditolak';
  var li = function(a) { return '<table style="border-collapse:collapse;margin:4px 0">' + a.map(function(s, i) { return '<tr><td style="width:7mm;vertical-align:top;padding:1px 0">' + (i + 1) + '.</td><td style="text-align:justify;padding:1px 0">' + s + '</td></tr>'; }).join('') + '</table>'; };
  var ks = kop.kepala ? '<b><u>@@KS@@</u></b>' : '<b><u>..............................</u></b>';
  return '<table style="width:100%;border-collapse:collapse"><tr><td>Perihal: <b>Permohonan Pengunduran Diri</b></td><td class="r">' + e((kop.kota ? kop.kota + ', ' : '') + pdrTgl_(x.diajukan)) + '</td></tr></table>' +
    '<p>Yth. Kepala ' + e(lembaga) + '<br>di tempat</p><p>Dengan hormat,</p><p class="p">Saya yang bertanda tangan di bawah ini:</p>' +
    '<table class="id" style="margin-left:7mm"><tr><td style="width:34mm">Nama</td><td>: <b>' + e(x.nama) + '</b></td></tr><tr><td>Jabatan</td><td>: Tutor ' + e(lembaga) + '</td></tr>' +
    (x.mapel ? '<tr><td>Mata pelajaran</td><td>: ' + e(x.mapel) + '</td></tr>' : '') + '</table>' +
    '<p class="p">dengan ini mengajukan pengunduran diri sebagai tutor ' + e(lembaga) + ', terhitung sejak tanggal permohonan ini disetujui, dengan alasan:</p>' +
    '<div class="p" style="border-left:2px solid #555;padding:2px 0 2px 4mm;margin:6px 0 8px 7mm">' + e(x.alasan).replace(/\r?\n/g, '<br>') + '</div>' +
    '<p class="p">Bersama permohonan ini saya menyatakan bahwa:</p>' + li([
      'seluruh tugas online saya telah selesai sampai permohonan ini diajukan pada ' + e(pdrTgl_(x.diajukan)) + ' pukul ' + e(String(x.diajukan).slice(11, 16).replace(':', '.')) + ' WIB, sesuai pemeriksaan aplikasi TH.E-Course;',
      'saya bersedia menyerahkan nilai, perangkat pembelajaran, dan barang milik lembaga yang masih saya pegang;',
      'saya tetap menjaga kerahasiaan data peserta didik dan lembaga setelah tidak lagi bertugas;',
      'honor atas tugas yang telah saya laksanakan diselesaikan sesuai kontrak kerja;',
      'saya memahami bahwa setelah permohonan ini disetujui, akun saya dinonaktifkan dan hanya dapat membuka biodata saya.']) +
    '<p class="p">Saya mengucapkan terima kasih atas kesempatan dan kerja sama selama bertugas, serta memohon maaf atas segala kekurangan.</p>' +
    '<table class="tt"><tr><td>' + (putus ? '<b>' + e(x.status) + '</b> pada ' + e(pdrTgl_(x.pada)) : 'Menunggu keputusan') + '<br>Kepala ' + e(lembaga) + ',<br><br><br><br><br>' + ks + '</td><td>Hormat saya,<br>Tutor<br>' +
    '<img src="' + (/^data:image\/png;base64,[A-Za-z0-9+\/=]+$/.test(x.ttd) ? x.ttd : '') + '" style="height:20mm;max-width:60mm"><br><b><u>' + e(x.nama) + '</u></b></td></tr></table>' +
    (x.catatan ? '<p class="p" style="margin-top:12px"><b>Catatan Kepala ' + e(lembaga) + ':</b> ' + e(x.catatan) + '</p>' : '');
}
function waStafPengunduranSurat(token, id) {
  var p = stafDariToken_(token), x = pdrBaca_().data.filter(function(o) { return o.id === String(id || ''); })[0];
  if (!x || (x.idPengguna !== p.id && ['Kepala Sekolah', 'Admin', 'Superadmin'].indexOf(p.peran) < 0)) throw new Error('Surat tidak ditemukan.');
  var kop = kwKop_();   // HTML: watermark rapor ditempel aplikasi, PDF & cap KS lewat waStafHtmlPdf
  // nama KS diisi sesudah kluDok_: gambar cap & ttd tidak boleh ikut dalam HTML yang dikirim ke perangkat
  var h = kluDok_({ kop: kop }, ['<div style="font-size:11pt;line-height:1.45">' + pdrSuratHtml_(x, kop) + '</div>']), ks = '<b><u>' + kluE_(kop.kepala) + '</u></b>';
  return { html: h.split('<b><u>@@KS@@</u></b>').join(x.status === 'Disetujui' ? ttdKsNama_(ks) : ks) };
}
