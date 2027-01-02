// ============================================================================
// v1.213.0: DATA DIRI TUTOR (NIK & ALAMAT), WAJIB
// Tersimpan di Data Induk (tab TUTOR, kolom NIK dan ALAMAT). Selama belum lengkap, aplikasi tutor hanya menampilkan isiannya
// (waStafProfil.dataDiriWajib). Server tidak memblokir fungsi lain, supaya aplikasi versi lama tetap bisa dipakai mengajar.
// Isinya mengisi formulir kontrak; NIK & alamat yang dipakai saat menyetujui kontrak ditulis balik ke sini.
// ============================================================================
function dtdBersih_(d) {
  var nik = String(d && d.nik || '').replace(/\D/g, ''), alamat = String(d && d.alamat || '').replace(/\s+/g, ' ').trim().slice(0, 300);
  return { nik: nik, alamat: alamat };
}
function dtdLengkap_(o) { return o.nik.length === 16 && o.alamat.length >= 10; }
// Baris tutor di Data Induk: {ada, nik, alamat, i, t}; kolom: kolom ALAMAT sudah ada.
function dtdBaca_(idTutor) {
  var t = absBaca_('TUTOR'), out = { ada: false, nik: '', alamat: '', i: -1, t: t, kolom: absCol_(t, 'ALAMAT') >= 0 };
  for (var i = 1; idTutor && i < t.v.length; i++) {
    if (sTeks_(absNilai_(t, t.v[i], 'ID TUTOR')).trim() !== idTutor) continue;
    var b = dtdBersih_({ nik: sTeks_(absNilai_(t, t.v[i], 'NIK')), alamat: sTeks_(absNilai_(t, t.v[i], 'ALAMAT')) });
    out.ada = true; out.i = i; out.nik = b.nik; out.alamat = b.alamat;
    break;
  }
  return out;
}
function dtdKurang_(p) {
  if (!p || p.peran !== 'Tutor' || p.mantan || globalThis.__INTIP) return false;
  try {
    var s = absTutorSaya_(p), x = dtdBaca_(s && s.id);
    return x.kolom && !dtdLengkap_(x);
  } catch (e) { return false; }   // gangguan baca tidak boleh mengunci aplikasi tutor
}
function dtdTulis_(idTutor, d, oleh) {
  absLupakan_('TUTOR');
  var x = dtdBaca_(idTutor), t = x.t;
  if (!x.ada) throw new Error('Data tutor Anda belum ada di Data Induk. Hubungi admin.');
  if (!x.kolom) throw new Error('Data belum bisa disimpan. Coba lagi beberapa menit lagi.');
  for (var i = 1; i < t.v.length; i++) {
    if (i !== x.i && sTeks_(absNilai_(t, t.v[i], 'NIK')).replace(/\D/g, '') === d.nik) throw new Error('NIK ini sudah tercatat untuk tutor lain. Periksa lagi atau hubungi admin.');
  }
  if (x.nik === d.nik && x.alamat === d.alamat) return false;
  in2Oleh_(oleh);
  var row = t.v[x.i].slice();
  row[absCol_(t, 'NIK')] = d.nik; row[absCol_(t, 'ALAMAT')] = d.alamat;
  t.sh.getRange(x.i + 1, 1, 1, row.length).setValues([row]);
  absLupakan_('TUTOR');
  return true;
}
function dtdTutor_(token) {
  var p = stafDariToken_(token);
  if (p.peran !== 'Tutor') throw new Error('Data diri ini hanya untuk tutor.');
  return p;
}
function waStafDataDiri(token) {
  var p = dtdTutor_(token), s = absTutorSaya_(p), x = dtdBaca_(s && s.id);
  return { nama: p.nama, nik: x.nik, alamat: x.alamat, wajib: dtdKurang_(p) };
}
function waStafDataDiriSimpan(token, d) {
  var p = dtdTutor_(token), b = dtdBersih_(d);
  if (b.nik.length !== 16 || /^(\d)\1+$/.test(b.nik)) throw new Error('NIK harus 16 angka sesuai KTP.');
  if (b.alamat.length < 10) throw new Error('Tulis alamat lengkap.');
  var s = absTutorSaya_(p), id = (s && s.id) || itPastikanTutor_(p), lock = LockService.getScriptLock(), ubah;
  lock.waitLock(20000);
  try { ubah = dtdTulis_(id, b, p.nama); } finally { lock.releaseLock(); }
  if (ubah) catat_('Tutor', p.id, p.nama, 'Ubah data diri', 'NIK dan alamat', 'OK');
  return { nama: p.nama, nik: b.nik, alamat: b.alamat, wajib: false };
}
