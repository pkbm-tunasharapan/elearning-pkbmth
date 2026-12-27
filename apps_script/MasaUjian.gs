// ============================================================================
// MASA UJIAN SERENTAK (v1.52.0, Ujian Tahap 1)
// Pengganti penjadwalan UTS/UAS per sesi: Admin/KS/Koordinator Kurikulum membuat satu Masa Ujian
//   (UTS / UAS / Ujian Lainnya / Tryout) dengan rentang tanggal bebas, peserta (semua / rombel tertentu /
//   siswa tertentu) dan slot harian (tanggal + jam + durasi + kode mapel). Satu slot berlaku SERENTAK untuk
//   semua rombel peserta yang punya mapel itu - tatap muka maupun full online, sama-sama di APK.
// Saat ditetapkan, tiap slot x rombel-mapel menjadi baris "Jadwal Ujian" biasa (kolom Masa & Cakupan),
//   sehingga alur siswa (kode akses, PIN, timer server, kunci pindah tab, susulan) tetap sama.
// Soal: bank soal kurikulum. UTS = sesi sebelum UTS; UAS = seluruh sesi semester; Lainnya/Tryout = cakupan
//   dipilih (UTS atau UAS). Tryout tidak masuk rapor (jenis TRYOUT) dan tanpa syarat kehadiran.
// Data: tab MASA UJIAN dan SLOT UJIAN.
// ============================================================================
var MU = {
  TAB: 'MASA UJIAN',
  HDR: ['ID', 'NAMA', 'JENIS', 'SEMESTER', 'DARI', 'SAMPAI', 'PESERTA', 'CAKUPAN', 'KKM', 'STATUS', 'DIBUAT OLEH', 'DIBUAT PADA', 'DITETAPKAN OLEH', 'DITETAPKAN PADA', 'CATATAN', 'SYARAT BAYAR', 'KATEGORI BAYAR', 'ID TAGIHAN', 'MODE', 'PISAH UNIT', 'TEMPAT', 'UNIT TEMPAT', 'SESI NONAKTIF', 'PERANGKAT', 'LOKASI', 'NILAI TERBUKA'],
  TAB_SLOT: 'SLOT UJIAN',
  HDR_SLOT: ['ID', 'MASA', 'TANGGAL', 'JAM', 'DURASI', 'KODE MAPEL', 'NAMA MAPEL', 'JUMLAH SOAL', 'MUDAH', 'SEDANG', 'SULIT', 'CATATAN', 'TOKEN', 'ROMBEL', 'MODE', 'TUTUP'],
  // v1.63.0: UPK = Ujian Pendidikan Kesetaraan (ujian kelulusan, kelas akhir: 6 / 9 / 12). Tidak masuk rapor.
  JENIS: ['UTS', 'UAS', 'UPK', 'LAIN', 'TRYOUT'],
  NAMA_JENIS: { UTS: 'UTS', UAS: 'UAS', UPK: 'Ujian Pendidikan Kesetaraan (UPK)', LAIN: 'Ujian Lainnya', TRYOUT: 'Tryout' },
  MODE: ['Online', 'Offline'],   // Offline = ujian tulis (naskah dicetak dari bank soal, nilai diinput tutor)
  // v1.114.0: perangkat ujian online: 'APK' (hanya aplikasi Android) atau 'APK+Web' (juga lewat browser)
  PERANGKAT: ['APK', 'APK+Web'],
  // v1.131.0: verifikasi lokasi (GPS) saat mulai ujian. Bawaan: kantor utama (Unit Sampiran), toleransi 30 m.
  LOKASI_BAWAAN: { aktif: false, lat: -6.767109753436235, lng: 108.51956775767269, radius: 30, nama: 'Kantor utama (Unit Sampiran)' },
  LOKASI_AKURASI_MAKS: 100,
  MAKS_SLOT: 120, MAKS_HARI: 31
};

// ---------- tabel ----------
var MU_BACA_ = false;
function muTab_(nama, hdr) {
  // v1.110.0: tab diambil bukan untuk dibaca muBaca_ (mungkin ditulis) -> memo tab itu dimatikan sampai eksekusi selesai
  if (SHEET_MEMO_ && !MU_BACA_) { delete SHEET_MEMO_[nama + '|mu']; SHEET_MEMO_['mu-tulis|' + nama] = true; }
  // Rancangan 03b: DISPENSASI BAYAR UJIAN di Supabase (lembar tiruan, IndukDua.gs)
  if (typeof in2Jenis_ === 'function' && in2Jenis_(nama) && in2Utama_(in2Jenis_(nama))) return in2Baca_(nama).sh;
  var sh = bcSheet_(nama, hdr);
  if (sh.getLastColumn() < hdr.length) sh.getRange(1, 1, 1, hdr.length).setValues([hdr]).setFontWeight('bold');   // kolom baru (v1.53.0: TOKEN)
  return sh;
}
// Token ujian per slot (diumumkan pengawas): 6 huruf/angka tanpa yang mirip (O/0, I/1).
function muTokenBaru_() {
  var a = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789', s = '';
  for (var i = 0; i < 6; i++) s += a.charAt(Math.floor(Math.random() * a.length));
  return s;
}
function muBaca_(nama, hdr) {
  // v1.110.0: sekali baca per eksekusi selama memo aktif; tiap pemanggil mendapat salinan objek
  if (!SHEET_MEMO_ || SHEET_MEMO_['mu-tulis|' + nama]) return muBacaLangsung_(nama, hdr);
  return memoTurunan_(nama + '|mu', function() { return muBacaLangsung_(nama, hdr); }).map(function(o) { var x = {}; for (var k in o) x[k] = o[k]; return x; });
}
function muBacaLangsung_(nama, hdr) {
  MU_BACA_ = true;
  try { var sh = muTab_(nama, hdr); } finally { MU_BACA_ = false; }
  var n = sh.getLastRow() - 1, out = [];
  if (n < 1) return out;
  sh.getRange(2, 1, n, hdr.length).getValues().forEach(function(r, i) {
    if (!sTeks_(r[0]).trim()) return;
    var o = { _baris: i + 2 };
    hdr.forEach(function(h, j) { o[h] = r[j] instanceof Date ? Utilities.formatDate(r[j], Session.getScriptTimeZone(), 'yyyy-MM-dd') : sTeks_(r[j]); });
    out.push(o);
  });
  return out;
}
function muObj_(r) {
  var ps = {};
  try { ps = JSON.parse(r['PESERTA'] || '{}') || {}; } catch (e) {}
  return { id: r['ID'], nama: r['NAMA'], jenis: r['JENIS'], smt: parseInt(r['SEMESTER'], 10) || 1, dari: ujTgl_(r['DARI']), sampai: ujTgl_(r['SAMPAI']),
    peserta: { mode: ps.mode || 'semua', rombel: ps.rombel || [], siswa: ps.siswa || [], unit: ps.unit || [] }, cakupan: r['CAKUPAN'] || '', kkm: parseFloat(r['KKM']) || 0,
    status: r['STATUS'] || 'Draft', dibuatOleh: r['DIBUAT OLEH'], dibuatPada: r['DIBUAT PADA'], ditetapkanOleh: r['DITETAPKAN OLEH'], ditetapkanPada: r['DITETAPKAN PADA'],
    catatan: r['CATATAN'], syaratBayar: parseFloat(r['SYARAT BAYAR']) || 0, kategoriBayar: r['KATEGORI BAYAR'] || '', idTagihan: r['ID TAGIHAN'] || '',
    mode: r['MODE'] === 'Offline' ? 'Offline' : 'Online', pisahUnit: r['PISAH UNIT'] === 'Ya',
    // v1.87.1: tempat pelaksanaan: 'Full online' (dari mana saja) atau 'Di unit' (unit tertentu; kosong = unit masing-masing)
    tempat: r['TEMPAT'] === 'Di unit' || r['TEMPAT'] === 'Full online' ? r['TEMPAT'] : '',
    unitTempat: String(r['UNIT TEMPAT'] || '').split(',').map(function(x) { return x.trim(); }).filter(String),
    sesiNonaktif: r['SESI NONAKTIF'] || '', perangkat: r['PERANGKAT'] === 'APK+Web' ? 'APK+Web' : 'APK', lokasi: muLokasiBaca_(r['LOKASI']),
    nilaiTerbuka: String(r['NILAI TERBUKA'] || '').trim(),   // v1.139.0: "waktu · oleh" = nilai semua siswa dibuka (tidak ditahan dispensasi/biaya)
    baris: r._baris };
}

// v1.87.1: teks tempat pelaksanaan. pendek=true untuk baris agenda / keterangan TTM.
function muTeksTempat_(m, pendek, modeJadwal) {
  if (!m) return '';
  var tulis = modeJadwal ? modeJadwal === 'Kertas' : m.mode === 'Offline';
  var tempat = tulis ? 'Di unit' : m.tempat;   // ujian tulis selalu di unit
  if (tempat === 'Full online' && !tulis) return pendek ? 'full online' : 'Full online: dikerjakan lewat aplikasi dari mana saja (tidak perlu datang ke unit).';
  if (tempat !== 'Di unit') return '';
  var nama = [];
  try { var pu = ubPetaUnit_(); (m.unitTempat || []).forEach(function(id) { if (pu[id]) nama.push(pu[id].nama); }); } catch (e) {}
  var di = nama.length ? nama.map(function(n) { return /^unit\b/i.test(n) ? n : 'Unit ' + n; }).join(' / ') : 'unit belajar masing-masing';
  if (pendek) return (tulis ? 'tulis' : 'online') + ' di ' + di;
  return (tulis ? 'Ujian tulis' : 'Online lewat aplikasi') + ', dikerjakan di ' + di + ' bersama pengawas.';
}
// v1.63.0: slot berlaku untuk rombel SIM ini? (slot.rombel kosong = semua rombel peserta)
function muSlotKena_(s, idRombelSim) { return !s.rombel || !s.rombel.length || s.rombel.indexOf(String(idRombelSim)) >= 0; }
function muModeSlot_(m, s) { return (s.mode || m.mode) === 'Offline' ? 'Offline' : 'Online'; }
// v1.118.0: "HH:mm" <-> menit sejak 00:00
function muMenit_(j) { var m = /^(\d{1,2}):(\d{2})/.exec(String(j || '')); return m ? Number(m[1]) * 60 + Number(m[2]) : NaN; }
function muJamDari_(n) { return ('0' + Math.floor(n / 60)).slice(-2) + ':' + ('0' + (n % 60)).slice(-2); }
function muSlotObj_(r) {
  return { id: r['ID'], masa: r['MASA'], tanggal: ujTgl_(r['TANGGAL']), jam: ujJam_(r['JAM']), durasi: parseInt(r['DURASI'], 10) || 0, kode: r['KODE MAPEL'],
    namaMapel: r['NAMA MAPEL'], jumlah: parseInt(r['JUMLAH SOAL'], 10) || 0,
    komposisi: { mudah: parseInt(r['MUDAH'], 10) || 0, sedang: parseInt(r['SEDANG'], 10) || 0, sulit: parseInt(r['SULIT'], 10) || 0 }, token: r['TOKEN'] || '',
    rombel: String(r['ROMBEL'] || '').split(',').map(function(x) { return x.trim(); }).filter(String),   // v1.63.0: kosong = semua rombel peserta
    mode: r['MODE'] === 'Offline' || r['MODE'] === 'Online' ? r['MODE'] : '',
    tutup: ujJam_(r['TUTUP']) || '',   // v1.118.0: jendela waktu - siswa boleh mulai kapan saja sampai (tutup - durasi)
    baris: r._baris };
}
function muSemua_() { return muBaca_(MU.TAB, MU.HDR).map(muObj_); }
function muCari_(id) {
  var m = muSemua_().filter(function(x) { return x.id === String(id); })[0];
  if (!m) throw new Error('Masa ujian tidak ditemukan.');
  return m;
}
function muSlot_(idMasa) { return muBaca_(MU.TAB_SLOT, MU.HDR_SLOT).map(muSlotObj_).filter(function(s) { return s.masa === String(idMasa); }); }
function muWajib_(p) { if (!ujtKelola_(p)) throw new Error('Masa ujian dikelola Admin, Superadmin, Kepala Sekolah, atau Koordinator Kurikulum.'); }
function muJenisPool_(jenis, cakupan) { return jenis === 'UTS' || jenis === 'UAS' ? jenis : (cakupan === 'UTS' ? 'UTS' : 'UAS'); }

// ---------- kelas peserta: SIM rombel|kode mapel -> ID mapel e-Learning ----------
function muKelas_(m, peta) {
  peta = peta || nilPetaBm_();
  var rombel = null;
  if (m.peserta.mode === 'rombel') { rombel = {}; m.peserta.rombel.forEach(function(r) { rombel[String(r)] = true; }); }
  if (m.peserta.mode === 'siswa' || m.peserta.mode === 'unit') {   // v1.83.0: unit -> rombel yang punya siswa unit itu
    rombel = {};
    var ids = muPilihWb_(m);
    keuWbSemua_().forEach(function(w) { if (ids[w.id]) rombel[w.idRombel] = true; });
  }
  var out = [];
  Object.keys(peta.kelas).forEach(function(key) {
    if (!peta.aktif[key]) return;
    var idR = key.split('|')[0], kode = key.split('|')[1];
    if (rombel && !rombel[idR]) return;
    peta.kelas[key].forEach(function(b) { if (b.aktif) out.push({ key: key, idRombelSim: idR, kode: kode, idMapel: String(b.idMapel), idRombel: b.idRombel }); });
  });
  return out;
}
// v1.118.2: masa ditetapkan/dibatalkan -> id ujian berubah. Beranda siswa di Supabase (br_siswa) rombel peserta dianggap usang
// seketika (aplikasi jatuh ke Apps Script yang segar) dan siswanya dihitung ulang pada putaran beranda berikutnya.
function muBerandaBasi_(m) {
  try {
    var r = {};
    muKelas_(m).forEach(function(k) { if (k.idRombelSim) r[String(k.idRombelSim)] = 1; if (k.idRombel) r[String(k.idRombel)] = 1; });
    var ids = Object.keys(r);
    if (!ids.length) return;
    bljRpc_('br_basi_rombel', { p_rombel: ids });
    var c = CacheService.getScriptCache(), a = JSON.parse(c.get(BRS.KOTOR) || '[]');
    brsSiswaSemua_().forEach(function(s) { if (r[s.r] && a.indexOf(s.k) < 0) a.push(s.k); });
    if (a.length > 400) PropertiesService.getScriptProperties().setProperty(BRS.PROP_TGL, '');   // terlalu banyak: hitung ulang semua
    c.put(BRS.KOTOR, JSON.stringify(a.slice(-400)), 21600);
  } catch (e) { console.warn('muBerandaBasi_: ' + e); }
}
function muNamaMapel_() {
  var t = absBaca_('MAPEL'), o = {};
  for (var i = 1; i < t.v.length; i++) {
    var k = sTeks_(absNilai_(t, t.v[i], 'KODE MAPEL')).trim();
    if (k) o[k] = sTeks_(absNilai_(t, t.v[i], 'NAMA MAPEL')).trim() || k;
  }
  return o;
}

// ---------- endpoint ----------
// v1.124.1: masa ujian yang sudah ditetapkan diberi keterangan waktu pada label status (tampilan saja):
// belum mulai -> "Ditetapkan · Akan datang"; berjalan -> "Sedang berlangsung 8–14 Des 2026"; lewat -> "Sudah berakhir".
// Status asli tetap di statusAsli. Aplikasi hanya membedakan Draft / bukan Draft, jadi aman untuk APK lama.
var MU_BLN = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
function muRentang_(a, b) {
  var x = String(a || '').split('-'), y = String(b || '').split('-');
  if (x.length < 3 || y.length < 3) return a + ' s.d. ' + b;
  var dx = Number(x[2]), dy = Number(y[2]), mx = MU_BLN[Number(x[1]) - 1], my = MU_BLN[Number(y[1]) - 1];
  if (a === b) return dy + ' ' + my + ' ' + y[0];
  if (x[0] === y[0] && x[1] === y[1]) return dx + '–' + dy + ' ' + my + ' ' + y[0];
  if (x[0] === y[0]) return dx + ' ' + mx + ' – ' + dy + ' ' + my + ' ' + y[0];
  return dx + ' ' + mx + ' ' + x[0] + ' – ' + dy + ' ' + my + ' ' + y[0];
}
function muFase_(m) {
  if (!m || m.status !== 'Ditetapkan') return m;
  var o = {}; Object.keys(m).forEach(function(k) { o[k] = m[k]; });
  var h = absHariIni_();
  o.statusAsli = m.status;
  if (m.dari && h < m.dari) { o.fase = 'akan'; o.status = 'Ditetapkan · Akan datang'; }
  else if (!m.sampai || h <= m.sampai) { o.fase = 'berlangsung'; o.status = 'Sedang berlangsung ' + muRentang_(m.dari, m.sampai); }
  else { o.fase = 'selesai'; o.status = 'Sudah berakhir'; }
  return o;
}
function waStafMasaDaftar(token) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var slot = {}, jad = {};
  muBaca_(MU.TAB_SLOT, MU.HDR_SLOT).forEach(function(s) { slot[s['MASA']] = (slot[s['MASA']] || 0) + 1; });
  ujJadwalSemua_().forEach(function(j) { if (j.masa) jad[j.masa] = (jad[j.masa] || 0) + 1; });
  munSemua_().forEach(function(w) { if (w.masa) jad[w.masa] = (jad[w.masa] || 0) + 1; });   // v1.83.0
  var rb = honProgramRombel_(), rombel = Object.keys(rb).map(function(k) { return { id: k, nama: rb[k].nama, program: rb[k].program }; })
    .sort(function(a, b) { return String(a.nama).localeCompare(String(b.nama)); });
  var cfg = taBaca_(), kkm = 70;
  try { kkm = nilAturan_().kkm; } catch (e) {}
  return {
    masa: muSemua_().reverse().map(function(m) { m.jumlahSlot = slot[m.id] || 0; m.jumlahJadwal = jad[m.id] || 0; return muFase_(m); }),
    rombel: rombel, wb: keuWbSemua_().filter(function(w) { return w.aktif; }).map(function(w) { return { id: w.id, nama: w.nama, rombel: w.namaRombel }; }),
    jenis: MU.JENIS.map(function(j) { return { kode: j, nama: MU.NAMA_JENIS[j] }; }), jumlahSemester: Math.min(2, cfg.jumlahSemester),
    unit: (function() { try { return ubUnit_().filter(function(u) { return u.aktif; }).map(function(u) { return { id: u.id, nama: u.nama }; }); } catch (eU) { return []; } })(),
    bawaan: { kkm: kkm, durasi: 90, jumlah: UJ.JUMLAH_BAWAAN, maksSoal: KM.MAKS_SOAL_PER_UJIAN, durasiMin: UJ.DURASI_MIN, durasiMaks: UJ.DURASI_MAKS }
  };
}
// d: {id?, nama, jenis, smt, dari, sampai, peserta:{mode, rombel[], siswa[]}, cakupan, kkm, catatan}
function waStafMasaSimpan(token, d) {
  var p = stafDariToken_(token);
  muWajib_(p);
  d = d || {};
  var jenis = String(d.jenis || '').toUpperCase();
  if (MU.JENIS.indexOf(jenis) < 0) throw new Error('Pilih jenis ujian.');
  var nama = String(d.nama || '').replace(/\s+/g, ' ').trim().slice(0, 80) || (MU.NAMA_JENIS[jenis] + ' Semester ' + d.smt);
  var smt = parseInt(d.smt, 10);
  if (!(smt >= 1 && smt <= 2)) throw new Error('Pilih Semester 1 atau 2.');
  var dari = ujTgl_(d.dari), sampai = ujTgl_(d.sampai);
  if (!dari || !sampai || dari > sampai) throw new Error('Isi rentang tanggal yang benar.');
  if (ujtTambahHari_(dari, MU.MAKS_HARI) < sampai) throw new Error('Rentang masa ujian maksimal ' + MU.MAKS_HARI + ' hari.');
  var ps = d.peserta || {}, mode = ['semua', 'rombel', 'siswa', 'unit'].indexOf(ps.mode) >= 0 ? ps.mode : 'semua';
  var peserta = { mode: mode, rombel: mode === 'rombel' ? (ps.rombel || []).map(String) : [], siswa: mode === 'siswa' ? (ps.siswa || []).map(String) : [] };
  if (mode === 'unit') peserta.unit = (ps.unit || []).map(String).filter(function(x, i, a) { return x && a.indexOf(x) === i; });   // v1.83.0
  if (mode === 'unit' && !peserta.unit.length) throw new Error('Pilih minimal satu unit.');
  if (mode === 'rombel' && !peserta.rombel.length) throw new Error('Pilih minimal satu rombel.');
  if (mode === 'siswa' && !peserta.siswa.length) throw new Error('Pilih minimal satu siswa.');
  var kkm = parseFloat(d.kkm);
  if (isNaN(kkm) || kkm < 0 || kkm > 100) throw new Error('KKM 0 sampai 100.');
  var cakupan = jenis === 'LAIN' || jenis === 'TRYOUT' || jenis === 'UPK' ? (d.cakupan === 'UTS' ? 'UTS' : 'UAS') : '';
  // v1.63.0: UPK hanya kelas akhir; "semua" berarti semua rombel kelas akhir
  if (jenis === 'UPK' && peserta.mode === 'semua') {
    peserta = { mode: 'rombel', rombel: muRombelAkhir_(), siswa: [] };
    if (!peserta.rombel.length) throw new Error('Tidak ada rombel kelas akhir (kelas 6, 9, atau 12) yang aktif.');
  }
  var modeM = d.mode === 'Offline' ? 'Offline' : 'Online';
  var tempat = modeM === 'Offline' || d.tempat === 'Di unit' ? 'Di unit' : (d.tempat === 'Full online' ? 'Full online' : '');
  var unitTempat = tempat === 'Di unit' ? (d.unitTempat || []).map(String).filter(function(x, i, a) { return x && a.indexOf(x) === i; }) : [];
  var isi = { 'NAMA': nama, 'JENIS': jenis, 'SEMESTER': smt, 'DARI': dari, 'SAMPAI': sampai, 'PESERTA': JSON.stringify(peserta), 'CAKUPAN': cakupan, 'KKM': kkm,
    'CATATAN': String(d.catatan || '').slice(0, 300), 'MODE': modeM, 'PISAH UNIT': d.pisahUnit === true ? 'Ya' : '',
    'TEMPAT': tempat, 'UNIT TEMPAT': unitTempat.join(','), 'PERANGKAT': d.perangkat === 'APK+Web' ? 'APK+Web' : 'APK' };
  var sh = muTab_(MU.TAB, MU.HDR);
  if (d.id) {
    var m = muCari_(d.id);
    if (m.status !== 'Draft') throw new Error('Masa ujian yang sudah ditetapkan tidak bisa diubah. Batalkan penetapannya dulu.');
    Object.keys(isi).forEach(function(k) { sh.getRange(m.baris, MU.HDR.indexOf(k) + 1).setValue(isi[k]); });
    try { var m2 = muCari_(m.id), b2 = sbMasaBayar_(m2); if (b2.aktif) sbTulisTagihan_(m2, b2.nominal, b2.kategori, p); } catch (eB) {}   // v1.57.0
    if (typeof pwSbKerangkaBasi_ === 'function') pwSbKerangkaBasi_(m.id);   // v1.117.0: peserta/rombel bisa berubah
    catat_(p.peran, '', p.nama, 'Ubah masa ujian', m.id + ' ' + nama, 'OK');
    return { sukses: true, id: m.id };
  }
  var id = 'MU-' + absId_().toUpperCase();
  isi['ID'] = id; isi['STATUS'] = 'Draft'; isi['DIBUAT OLEH'] = p.nama; isi['DIBUAT PADA'] = ujNow_();
  sh.appendRow(MU.HDR.map(function(h) { return isi[h] === undefined ? '' : isi[h]; }));
  if (typeof pwSbKerangkaBasi_ === 'function') pwSbKerangkaBasi_(id);   // v1.117.0: kerangka masa baru dikirim pada pemicu berikutnya
  catat_(p.peran, '', p.nama, 'Masa ujian baru', id + ' ' + nama + ' ' + dari + '–' + sampai, 'OK');
  return { sukses: true, id: id };
}
// Detail: masa, slot, kode mapel yang tersedia untuk peserta.
function waStafMasaRinci(token, id) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(id), nm = muNamaMapel_(), kelas = muKelas_(m), perKode = {};
  kelas.forEach(function(k) { (perKode[k.kode] = perKode[k.kode] || {})[k.idRombelSim] = true; });
  var rb = honProgramRombel_();
  var mapel = Object.keys(perKode).map(function(k) {
    var ids = Object.keys(perKode[k]).sort(function(a, b) { return String(rb[a] ? rb[a].nama : a).localeCompare(String(rb[b] ? rb[b].nama : b)); });
    return { kode: k, nama: nm[k] || k, rombel: ids.map(function(r) { return rb[r] ? rb[r].nama : r; }), rombelId: ids.map(function(r) { return { id: r, nama: rb[r] ? rb[r].nama : r }; }) };
  }).sort(function(a, b) { return a.nama.localeCompare(b.nama); });
  var semuaJ = muJadwalMasa_(m.id), pm = ujtPetaMapel_();   // v1.83.0: termasuk jadwal khusus unit
  // v1.63.0: jadwal offline (ujian tulis) untuk cetak naskah & kunci
  var kertas = semuaJ.filter(function(j) { return j.mode === 'Kertas'; }).map(function(j) {
    var x = pm[String(j.idMapel)] || {};
    return { idUjian: j.idUjian, slot: j.slot, tanggal: j.tanggal, jam: j.jam, namaMapel: x.namaMapel || j.idMapel, namaRombel: x.namaRombel || '' };
  }).sort(function(a, b) { return (a.tanggal + a.jam + a.namaRombel).localeCompare(b.tanggal + b.jam + b.namaRombel); });
  var slotM = muSlot_(m.id).sort(function(a, b) { return (a.tanggal + a.jam).localeCompare(b.tanggal + b.jam); }), pkM = muPetaKode_(mapel);
  return { masa: muFase_(m), slot: slotM, mapel: mapel, jumlahJadwal: semuaJ.length, kertas: kertas, rapat: muSlotRapat_(slotM, pkM.pk, pkM.nm) };   // v1.83.2
}
// Usulan slot otomatis: mapel dibagi ke hari-hari dalam rentang (Minggu dilewati). q: {jam:['07:30','09:30'], durasi, jumlah, kode:[...]}
function waStafMasaUsulan(token, id, q) {
  var p = stafDariToken_(token);
  muWajib_(p);
  q = q || {};
  var r = waStafMasaRinci(token, id), m = r.masa;
  var jam = (Array.isArray(q.jam) && q.jam.length ? q.jam : ['07:30', '09:30']).map(ujJam_).filter(String);
  if (!jam.length) throw new Error('Isi minimal satu jam mulai (JJ:MM).');
  var kode = Array.isArray(q.kode) && q.kode.length ? q.kode.map(String) : r.mapel.map(function(x) { return x.kode; });
  var nama = {};
  r.mapel.forEach(function(x) { nama[x.kode] = x.nama; });
  var dur = parseInt(q.durasi, 10) || 90, jml = parseInt(q.jumlah, 10) || UJ.JUMLAH_BAWAAN, komp = ujKomposisi_(jml, {});
  var hari = [];
  for (var t = m.dari, i = 0; t <= m.sampai && i <= MU.MAKS_HARI; t = ujtTambahHari_(t, 1), i++) {
    if (new Date(t + 'T00:00:00').getDay() !== 0) hari.push(t);
  }
  if (!hari.length) throw new Error('Tidak ada hari ujian di rentang ini.');
  var slot = [], idx = 0;
  hari.forEach(function(h) { jam.forEach(function(j) { if (idx < kode.length) { slot.push({ tanggal: h, jam: j, durasi: dur, kode: kode[idx], namaMapel: nama[kode[idx]] || kode[idx], jumlah: jml, komposisi: komp }); idx++; } }); });
  return { slot: slot, sisa: kode.slice(idx).map(function(k) { return nama[k] || k; }) };
}
// Ganti seluruh slot (hanya Draft). slot: [{tanggal, jam, durasi, kode, jumlah, mudah?, sedang?, sulit?}]
function waStafMasaSlotSimpan(token, id, slot) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(id);
  if (m.status !== 'Draft') throw new Error('Slot masa ujian yang sudah ditetapkan tidak bisa diubah. Batalkan penetapannya dulu.');
  var h = muSlotTulis_(p, m, slot);
  return { sukses: true, jumlah: h.jumlah };
}
// v1.82.1: inti simpan slot (dipakai form & impor templat). Hasil: {jumlah, ids: [ID slot sesuai urutan masukan]}
function muSlotTulis_(p, m, slot) {
  slot = Array.isArray(slot) ? slot : [];
  if (slot.length > MU.MAKS_SLOT) throw new Error('Maksimal ' + MU.MAKS_SLOT + ' slot.');
  var nm = muNamaMapel_(), baris = [], tabrak = {};
  slot.forEach(function(s, i) {
    var tgl = ujTgl_(s.tanggal), jam = ujJam_(s.jam), kode = String(s.kode || '').trim();
    var label = 'Slot ' + (i + 1);
    if (!tgl || !jam) throw new Error(label + ': tanggal dan jam wajib diisi.');
    if (tgl < m.dari || tgl > m.sampai) throw new Error(label + ': tanggal di luar masa ujian (' + m.dari + ' s.d. ' + m.sampai + ').');
    if (!kode) throw new Error(label + ': pilih mapel.');
    var rombelS = (Array.isArray(s.rombel) ? s.rombel : []).map(String).filter(function(x, k, a) { return x && a.indexOf(x) === k; });
    var bentrok = (tabrak[kode] || []).some(function(lain) { return !lain.length || !rombelS.length || lain.some(function(x) { return rombelS.indexOf(x) >= 0; }); });
    if (bentrok) throw new Error('Mapel ' + (nm[kode] || kode) + ' dijadwalkan lebih dari sekali untuk rombel yang sama.');
    (tabrak[kode] = tabrak[kode] || []).push(rombelS);
    var modeS = s.mode === 'Offline' || s.mode === 'Online' ? s.mode : '';
    var dur = parseInt(s.durasi, 10);
    if (!(dur >= UJ.DURASI_MIN && dur <= UJ.DURASI_MAKS)) throw new Error(label + ': durasi ' + UJ.DURASI_MIN + '–' + UJ.DURASI_MAKS + ' menit.');
    var jml = parseInt(s.jumlah, 10) || UJ.JUMLAH_BAWAAN;
    if (jml < 5 || jml > KM.MAKS_SOAL_PER_UJIAN) throw new Error(label + ': jumlah soal 5–' + KM.MAKS_SOAL_PER_UJIAN + '.');
    var komp = ujKomposisi_(jml, s);
    // v1.118.0: jam tutup (opsional) -> jendela waktu; harus memberi waktu mulai minimal batas masuk biasa + durasi penuh
    var tutup = String(s.tutup || '').trim() ? ujJam_(s.tutup) : '';
    if (String(s.tutup || '').trim() && !tutup) throw new Error(label + ': jam tutup tidak valid.');
    if (tutup && muMenit_(tutup) < muMenit_(jam) + dur + UJ.MASUK_MENIT)
      throw new Error(label + ': jam tutup paling cepat ' + muJamDari_(muMenit_(jam) + dur + UJ.MASUK_MENIT) + ' (jam mulai + durasi + ' + UJ.MASUK_MENIT + ' menit).');
    baris.push(['SL-' + absId_().toUpperCase(), m.id, tgl, jam, dur, kode, nm[kode] || kode, jml, komp.mudah, komp.sedang, komp.sulit, String(s.catatan || '').slice(0, 200), '', rombelS.join(','), modeS, tutup]);
  });
  // v1.104.1: tolak slot yang jamnya tumpang tindih untuk rombel yang sama (mis. dua mapel sama-sama 16:30)
  var pk = {}, nmR = {};
  try {
    muKelas_(m).forEach(function(k) { var l = pk[k.kode] = pk[k.kode] || []; if (l.indexOf(k.idRombelSim) < 0) l.push(k.idRombelSim); });
    var rb = honProgramRombel_();
    Object.keys(rb).forEach(function(r) { nmR[r] = rb[r].nama; });
  } catch (eK) {}
  var cek = baris.map(function(b) { return { tanggal: b[2], jam: b[3], durasi: b[4], kode: b[5], namaMapel: b[6], rombel: b[13] ? b[13].split(',') : [], tutup: b[15] }; });
  var bt = muSlotBentrok_(cek, pk, nmR);
  if (bt.length) throw new Error('Jadwal bentrok (rombel yang sama, jam tumpang tindih):\n' + bt.slice(0, 5).map(function(x) { return '• ' + x.pesan; }).join('\n') +
    (bt.length > 5 ? '\n…dan ' + (bt.length - 5) + ' lainnya.' : '') + '\nGeser jam salah satu slot.');
  var sh = muTab_(MU.TAB_SLOT, MU.HDR_SLOT), lama = muBaca_(MU.TAB_SLOT, MU.HDR_SLOT).filter(function(s) { return s['MASA'] === m.id; })
    .map(function(s) { return s._baris; }).sort(function(a, b) { return b - a; });
  lama.forEach(function(b) { sh.deleteRow(b); });
  if (baris.length) {
    var r0 = sh.getLastRow() + 1;
    sh.getRange(r0, 1, baris.length, MU.HDR_SLOT.length).setNumberFormat('@').setValues(baris);
  }
  if (typeof pwSbKerangkaBasi_ === 'function') pwSbKerangkaBasi_(m.id);   // v1.117.0: slot hanya berubah saat Draft -> cukup kerangka penugasan
  catat_(p.peran, '', p.nama, 'Slot masa ujian', m.id + ': ' + baris.length + ' slot', 'OK');
  return { jumlah: baris.length, ids: baris.map(function(b) { return b[0]; }) };
}
// Cek kesiapan bank soal: tiap slot x rombel-mapel peserta.
function waStafMasaKesiapan(token, id) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(id), slot = muSlot_(m.id), kelas = muKelas_(m), rb = honProgramRombel_(), jp = muJenisPool_(m.jenis, m.cakupan);
  var siswaIds = muPilihWb_(m) || {};
  var out = [], cache = {};
  slot.forEach(function(s) {
    kelas.filter(function(k) { return k.kode === s.kode && muSlotKena_(s, k.idRombelSim); }).forEach(function(k) {
      var pool = cache[k.idMapel] || (cache[k.idMapel] = ujPool_(k.idMapel, m.smt, jp));
      var wb = absWbRombel_(k.idRombelSim) || [];
      var n = m.peserta.mode === 'siswa' || m.peserta.mode === 'unit' ? wb.filter(function(w) { return siswaIds[w.id]; }).length : wb.length;
      out.push({ slot: s.id, mode: muModeSlot_(m, s), tanggal: s.tanggal, jam: s.jam, mapel: s.namaMapel, rombel: rb[k.idRombelSim] ? rb[k.idRombelSim].nama : k.idRombelSim,
        idMapel: k.idMapel, peserta: n, bank: pool.total, perlu: s.jumlah, tanpaBank: pool.tanpaBank,
        status: pool.total === 0 ? 'Kosong' : (pool.total < s.jumlah ? 'Kurang' : (pool.tanpaBank.length ? 'Sebagian' : 'Siap')) });
    });
  });
  out.sort(function(a, b) { return (a.tanggal + a.jam + a.rombel).localeCompare(b.tanggal + b.jam + b.rombel); });
  var hitung = {};
  out.forEach(function(x) { hitung[x.status] = (hitung[x.status] || 0) + 1; });
  // v1.97.1: daftar periksa lengkap (jadwal, token, pengawas, kode akses, login, PIN, kelayakan, naskah tulis)
  var cek = null;
  try { cek = muKesiapanCek_(m, hitung); } catch (e) { cek = { galat: String(e && e.message || e) }; }
  return { masa: m, kesiapan: out, ringkas: hitung, cek: cek };
}
// v1.100.2: unduh naskah / kunci ujian tulis langsung dari kesiapan bank soal (per slot x mapel rombel), juga
// sebelum masa ditetapkan. Sesudah ditetapkan memakai jadwal yang terbentuk; benih acak sama (ujtBenihNaskah_).
function waStafMasaNaskah(token, idMasa, idSlot, idMapel, kunciJawaban) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(idMasa), s = muSlot_(m.id).filter(function(x) { return x.id === String(idSlot); })[0];
  if (!s) throw new Error('Slot jadwal tidak ditemukan. Simpan slot dulu.');
  if (!muKelas_(m).some(function(k) { return k.kode === s.kode && String(k.idMapel) === String(idMapel) && muSlotKena_(s, k.idRombelSim); })) throw new Error('Mapel ini bukan peserta slot tersebut.');
  var j = null;
  if (m.status === 'Ditetapkan') j = muJadwalMasa_(m.id).filter(function(x) { return String(x.idMapel) === String(idMapel) && x.slot === s.id; })[0] || null;
  if (!j) j = { idMapel: String(idMapel), smt: m.smt, jenisPool: muJenisPool_(m.jenis, m.cakupan), komposisi: s.komposisi, durasi: s.durasi, kkm: m.kkm,
    mulaiMs: ujMs_(s.tanggal, s.jam), judulKhusus: m.jenis === 'UTS' || m.jenis === 'UAS' ? '' : m.nama, jenis: m.jenis, idUjian: '', masa: m.id, slot: s.id };
  try { catat_(p.peran, '', p.nama, kunciJawaban ? 'Unduh kunci ujian' : 'Unduh naskah ujian', m.id + ' ' + s.id + ' ' + idMapel, 'OK'); } catch (e) {}
  return ujtNaskahPdf_(j, kunciJawaban);
}
// ---------- v1.131.0: UJIAN TULIS SOAL UNIK PER SISWA ----------
// Naskah tulis per siswa: benih acak = masa|slot|mapel|KERTAS|ID WB, sehingga soal & urutan pilihan tiap siswa berbeda,
// tetapi selalu sama bila dicetak ulang (kunci tetap cocok). Dicetak dengan memindai QR kartu siswa (NISN / ID WB).
function muJadwalNaskah_(m, s, idMapel) {
  var j = null;
  if (m.status === 'Ditetapkan') j = muJadwalMasa_(m.id).filter(function(x) { return String(x.idMapel) === String(idMapel) && x.slot === s.id; })[0] || null;
  if (!j) j = { idMapel: String(idMapel), smt: m.smt, jenisPool: muJenisPool_(m.jenis, m.cakupan), komposisi: s.komposisi, durasi: s.durasi, kkm: m.kkm,
    mulaiMs: ujMs_(s.tanggal, s.jam), judulKhusus: m.jenis === 'UTS' || m.jenis === 'UAS' ? '' : m.nama, jenis: m.jenis, idUjian: '', masa: m.id, slot: s.id };
  return j;
}
// Slot ujian tulis (offline) masa ini, untuk pilihan di layar cetak.
function waStafMasaNaskahSlot(token, idMasa) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(idMasa);
  var slot = muSlot_(m.id).filter(function(s) { return muModeSlot_(m, s) === 'Offline'; })
    .sort(function(a, b) { return (a.tanggal + a.jam).localeCompare(b.tanggal + b.jam); })
    .map(function(s) { return { id: s.id, tanggal: s.tanggal, jam: s.jam, mapel: s.namaMapel || s.kode, kode: s.kode, durasi: s.durasi, jumlah: s.jumlah }; });
  return { masa: { id: m.id, nama: m.nama, jenis: m.jenis, status: m.status }, slot: slot };
}
// kode = isi QR kartu siswa (NISN / ID WB). idSlot = slot tertentu, atau '*' = semua ujian tulis siswa itu di masa ini.
function waStafMasaNaskahSiswa(token, idMasa, idSlot, kode) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(idMasa);
  if (m.status === 'Batal') throw new Error('Masa ujian ini sudah dibatalkan.');
  var wb = absCariWb_(kode);
  if (!wb) throw new Error('QR tidak dikenali sebagai kartu warga belajar.');
  var pilih = muPilihWb_(m);
  if (pilih && !pilih[wb.id]) throw new Error(wb.nama + ' bukan peserta ' + m.nama + '.');
  var sl = String(idSlot || '*'), kelas = muKelas_(m).filter(function(k) { return k.idRombelSim === wb.rombel; });
  if (!kelas.length) throw new Error('Rombel ' + wb.nama + ' bukan peserta ' + m.nama + '.');
  var slot = muSlot_(m.id).filter(function(s) { return muModeSlot_(m, s) === 'Offline' && (sl === '*' || s.id === sl) && muSlotKena_(s, wb.rombel); })
    .sort(function(a, b) { return (a.tanggal + a.jam).localeCompare(b.tanggal + b.jam); });
  var siswa = { id: wb.id, nama: wb.nama, nisn: wb.nisn || '' }, bagian = [], info = [];
  slot.forEach(function(s) {
    kelas.filter(function(k) { return k.kode === s.kode; }).forEach(function(k) {
      var b = ujtNaskahBagian_(muJadwalNaskah_(m, s, k.idMapel), false, siswa);
      bagian.push(b);
      info.push({ mapel: b.m.namaMapel, tanggal: s.tanggal, jam: s.jam, jumlahSoal: b.soal.length, kodeNaskah: b.kode });
    });
  });
  if (!bagian.length) throw new Error('Tidak ada ujian tulis untuk ' + wb.nama + (sl === '*' ? ' di masa ini.' : ' pada slot ini (mapel slot bukan milik rombelnya).'));
  var rb = (honProgramRombel_()[wb.rombel] || {}).nama || bagian[0].m.namaRombel || wb.rombel;
  try { catat_(p.peran, '', p.nama, 'Cetak naskah tulis per siswa', m.id + ' ' + sl + ' ' + wb.id + ' ' + wb.nama + ' (' + bagian.length + ' mapel)', 'OK'); } catch (e) {}
  var r = ujtNaskahJadiPdf_(bagian, 'Naskah ' + wb.nama + ' - ' + (bagian.length === 1 ? bagian[0].m.namaMapel : m.nama), bagian[0].soal.length);
  r.siswa = { id: wb.id, nama: wb.nama, nisn: wb.nisn || '', rombel: rb, status: wb.status || '' };
  r.bagian = info;
  return r;
}
// Kunci jawaban SEMUA siswa satu slot x mapel (tiap siswa beda kunci), urut nama, dengan kode naskah untuk dicocokkan.
function waStafMasaKunciSiswa(token, idMasa, idSlot, idMapel) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(idMasa), s = muSlot_(m.id).filter(function(x) { return x.id === String(idSlot); })[0];
  if (!s) throw new Error('Slot jadwal tidak ditemukan.');
  var k = muKelas_(m).filter(function(x) { return x.kode === s.kode && String(x.idMapel) === String(idMapel) && muSlotKena_(s, x.idRombelSim); })[0];
  if (!k) throw new Error('Mapel ini bukan peserta slot tersebut.');
  var pilih = muPilihWb_(m), j = muJadwalNaskah_(m, s, idMapel);
  var wbs = (absWbRombel_(k.idRombelSim) || []).filter(function(w) { return !pilih || pilih[w.id]; })
    .sort(function(a, b) { return String(a.nama).localeCompare(String(b.nama)); });
  if (!wbs.length) throw new Error('Tidak ada siswa peserta di rombel ini.');
  var e = ujtEsc_, mp = null, baris = [];
  wbs.forEach(function(w, i) {
    var b = ujtNaskahBagian_(j, true, { id: w.id, nama: w.nama, nisn: w.nisn || '' });
    mp = mp || b;
    var kk = [];
    for (var n = 0; n < b.soal.length; n += 5) kk.push('<b>' + (n + 1) + '</b>&nbsp;' + b.soal.slice(n, n + 5).map(function(q) { return q.kunci; }).join(''));
    baris.push('<tr><td>' + (i + 1) + '</td><td>' + e(w.nama) + '<br><span class="k">' + e(w.id) + '</span></td><td style="font-weight:bold;letter-spacing:1px">' + b.kode +
      '</td><td style="font-family:Courier New,monospace;font-size:9.5pt">' + kk.join(' &nbsp; ') + '</td></tr>');
  });
  var html = '<div style="text-align:center;font-weight:bold;font-size:12pt">' + e(mp.judul) + ' — KUNCI JAWABAN PER SISWA</div>' +
    '<div style="text-align:center;font-size:10.5pt;margin:3px 0 10px">' + e(mp.m.namaMapel) + ' · ' + e(mp.m.namaRombel) + ' · ' + e(ujTeksWaktu_(j.mulaiMs)) + '</div>' +
    '<table style="width:100%;border-collapse:collapse;font-size:10pt" border="1" cellpadding="4"><tr><th>No</th><th>Nama</th><th>Kode naskah</th><th>Kunci (nomor awal tiap 5 soal)</th></tr>' +
    baris.join('') + '</table><p class="k">Soal tiap siswa berbeda: cocokkan kode naskah di lembar siswa sebelum mengoreksi. ' + mp.soal.length +
    ' soal, skor per soal ' + (Math.round(10000 / Math.max(1, mp.soal.length)) / 100) + ' (total 100). KKM ' + j.kkm + '. Rahasia: hanya untuk tutor/pengawas.</p>';
  try { catat_(p.peran, '', p.nama, 'Unduh kunci per siswa', m.id + ' ' + s.id + ' ' + idMapel + ' (' + wbs.length + ' siswa)', 'OK'); } catch (e2) {}
  return ujtNaskahJadiPdf_([{ html: html }], 'Kunci per siswa ' + mp.judul + ' - ' + mp.m.namaMapel + ' ' + mp.m.namaRombel, mp.soal.length);
}
// Tetapkan: buat baris Jadwal Ujian untuk tiap slot x rombel-mapel peserta.
function waStafMasaTetapkan(token, id) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(id);
  if (m.status !== 'Draft') throw new Error('Masa ujian ini sudah ditetapkan.');
  var slot = muSlot_(m.id);
  if (!slot.length) throw new Error('Belum ada slot jadwal.');
  var cfg = taBaca_(), now = Date.now(), kelas = muKelas_(m), mapel = ujtPetaMapel_(), hasil = [], lewat = [], info = [], diganti = 0;
  var kunci = kmKunciUnik_();
  kunci.waitLock(30000);
  try {
    var adaKunci = {}, jKunci = {};
    ujJadwalSemua_().forEach(function(x) { adaKunci[x.kunci] = true; jKunci[x.kunci] = x; });
    slot.forEach(function(s) {
      var mulaiMs = ujMs_(s.tanggal, s.jam);
      var modeJ = muModeSlot_(m, s) === 'Offline' ? 'Kertas' : 'APK';
      kelas.filter(function(k) { return k.kode === s.kode && muSlotKena_(s, k.idRombelSim); }).forEach(function(k) {
        var em = mapel[k.idMapel], nm = em ? em.namaMapel + ' · ' + em.namaRombel : k.idMapel;
        try {
          if (!em) throw new Error('mapel tidak aktif');
          if (isNaN(mulaiMs) || mulaiMs < now) throw new Error('waktu mulai sudah lewat');
          var kj = m.jenis === 'UTS' || m.jenis === 'UAS' ? ujKunciJadwal_(k.idMapel, m.smt, m.jenis) : ujKunciJadwal_(k.idMapel, m.smt, m.jenis) + '|' + m.id;
          // v1.87.0: ujian sejenis dari kalender akademik (bukan milik masa) diganti masa ini; nilainya memakai hasil masa
          if (adaKunci[kj] && jKunci[kj] && !jKunci[kj].masa) {
            if (!mgBolehGanti_(jKunci[kj], now)) throw new Error('ujian ' + m.jenis + ' kalender akademik mapel ini sedang berlangsung');
            mgGantiLama_(m, jKunci[kj]);
            delete adaKunci[kj]; delete jKunci[kj];
            diganti++;
          }
          if (adaKunci[kj]) {
            // v1.83.0: masa per unit -> jadwal khusus unit pada ujian yang sama (tanpa jadwal/item ujian baru)
            if (m.peserta.mode !== 'unit' || !jKunci[kj]) throw new Error('sudah terjadwal ' + (MU.NAMA_JENIS[m.jenis] || m.jenis) + ' Semester ' + m.smt + (m.peserta.mode !== 'unit' ? ' (pakai peserta Unit untuk jadwal berbeda per unit)' : ''));
            munTambah_(p, m, s, jKunci[kj], modeJ);
            hasil.push({ nama: nm, teks: ujTeksWaktu_(mulaiMs) + ' · jadwal khusus unit' });
            return;
          }
          var ses = ujtSesiDariTanggal_(cfg, s.tanggal);
          if (!ses) throw new Error('tanggal di luar kalender akademik');
          var judul = m.jenis === 'UTS' || m.jenis === 'UAS' ? ujJudul_(m.jenis, m.smt) : (m.jenis === 'TRYOUT' ? 'Tryout ' : '') + m.nama;
          var konten = modeJ === 'Kertas' ? 'Ujian tulis (offline) ' + m.nama + ': dikerjakan di kertas, di ruang ujian, bersama pengawas. Jadwal: ' + ujTeksWaktu_(mulaiMs) + ', ' + s.durasi + ' menit.' : 'Ujian serentak ' + m.nama + '. Kerjakan semua soal dengan teliti; soal dan urutan jawaban berbeda untuk setiap siswa.\n' +
            'Masukkan kode akses dari pengawas saat mulai. Jadwal: ' + ujTeksWaktu_(mulaiMs) + ', ' + s.durasi + ' menit.' + (m.jenis === 'TRYOUT' ? '\nTryout: nilai tidak masuk rapor.' : ' Nilai minimal ' + m.kkm + '.');
          var tTempat = muTeksTempat_(m, false, modeJ);
          if (tTempat) konten += '\nTempat: ' + tTempat;
          var idU = ujBuatItemUjian_(k.idMapel, judul, konten, ses.nama, s.durasi);
          ujTambah_('JADWAL', {
            'Kunci': kj, 'ID Mapel': k.idMapel, 'Semester': m.smt, 'Jenis': m.jenis, 'ID Ujian': idU, 'Tanggal': s.tanggal, 'Jam Mulai': s.jam, 'Durasi Menit': s.durasi,
            'KKM': m.kkm, 'Jumlah Soal': s.jumlah, 'Mudah': s.komposisi.mudah, 'Sedang': s.komposisi.sedang, 'Sulit': s.komposisi.sulit, 'Dibuat Oleh': p.nama,
            'Dibuat Pada': ujNow_(), 'Catatan': 'Masa ujian ' + m.nama + ' (slot ' + s.id + ')', 'Mode': modeJ, 'Terpusat': 'Ya',
            'Judul': m.jenis === 'UTS' || m.jenis === 'UAS' ? '' : judul, 'Masa': m.id, 'Cakupan': m.cakupan, 'Slot': s.id
          });
          adaKunci[kj] = true;
          hasil.push({ nama: nm, teks: ujTeksWaktu_(mulaiMs) });
        } catch (e) { lewat.push({ nama: nm, alasan: String((e && e.message) || e) }); }
      });
    });
    if (hasil.length) {
      var sh = muTab_(MU.TAB, MU.HDR);
      sh.getRange(m.baris, MU.HDR.indexOf('STATUS') + 1).setValue('Ditetapkan');
      sh.getRange(m.baris, MU.HDR.indexOf('DITETAPKAN OLEH') + 1).setValue(p.nama);
      sh.getRange(m.baris, MU.HDR.indexOf('DITETAPKAN PADA') + 1).setValue(ujNow_());
      var shS = muTab_(MU.TAB_SLOT, MU.HDR_SLOT), kT = MU.HDR_SLOT.indexOf('TOKEN') + 1;
      slot.forEach(function(s) { if (!s.token) shS.getRange(s.baris, kT).setNumberFormat('@').setValue(muTokenBaru_()); });
      if (typeof ujsTokenKirim_ === 'function') ujsTokenKirim_();   // E3a
      if (diganti) info.push(diganti + ' ujian ' + m.jenis + ' dari kalender akademik dinonaktifkan karena sudah terpenuhi masa ini; nilai rapor memakai hasil ujian masa.');
      // v1.87.0: sesi materi yang berbenturan dengan ujian online dinonaktifkan; kehadirannya dari ikut ujian masa
      var rs = mgSesiRencana_(m, slot, kelas, cfg, now), tutup = mgSesiNonaktifkan_(m, rs.target);
      if (tutup.length) {
        var nItem = tutup.reduce(function(a, t) { return a + t.item.length; }, 0), nSesi = {};
        tutup.forEach(function(t) { nSesi['Sesi ' + t.n] = true; });
        info.push(Object.keys(nSesi).join(', ') + ' Semester ' + m.smt + ' dinonaktifkan untuk ' + tutup.length + ' kelas (' + nItem + ' materi/diskusi); kehadiran sesi itu dihitung dari ikut ujian masa.');
      }
      rs.info.forEach(function(x) { info.push(x); });
      if (m.peserta.mode !== 'siswa') info.push('Tatap muka peserta yang berbenturan dengan hari ujian otomatis ditiadakan (diganti ujian masa).');
    }
  } finally { kunci.releaseLock(); }
  if (typeof pwSbKotor_ === 'function') pwSbKotor_();   // v1.115.0: salinan pengawas di Supabase basi
  muBerandaBasi_(m);   // v1.118.2: id ujian baru -> tombol Masuk di beranda siswa harus menunjuk ujian yang baru
  catat_(p.peran, '', p.nama, 'Tetapkan masa ujian', m.id + ' ' + m.nama + ': ' + hasil.length + ' jadwal, ' + lewat.length + ' dilewati, ' + diganti + ' diganti', 'OK');
  return { ditetapkan: hasil, lewat: lewat, info: info };
}
// Batalkan penetapan (selama belum ada siswa yang mulai): hapus jadwal & nonaktifkan item ujiannya.
function waStafMasaBatal(token, id, alasan) {
  var p = stafDariToken_(token);
  muWajib_(p);
  alasan = String(alasan || '').trim();
  if (alasan.length < 5) throw new Error('Tulis alasan pembatalan (minimal 5 huruf).');
  var m = muCari_(id);
  // v1.83.0: jadwal khusus unit -> rencana batal (hapus / pindahkan jadwal dasar ke masa unit lain)
  var jad = ujJadwalSemua_().filter(function(j) { return j.masa === m.id; }), ids = {}, win = munSemua_();
  jad.forEach(function(j) { ids[String(j.idUjian)] = true; });
  win.forEach(function(w) { if (w.masa === m.id) ids[w.idUjian] = true; });
  var rc = munRencanaBatal_(m, jad, win, Object.keys(ids).length ? munAktivitas_(ids) : [], munUnitSiswa_);
  if (rc.mulai) throw new Error('Sudah ada siswa yang mengerjakan ujian di masa ini, sehingga penetapan tidak bisa dibatalkan.');
  if (jad.length || rc.hapusWin.length) {
    var kunci = kmKunciUnik_();
    kunci.waitLock(30000);
    try {
      var shJ = ujTabel_('JADWAL');
      rc.pindah.forEach(function(x) {
        ujUbah_('JADWAL', x.j.baris, { 'Tanggal': x.w.tanggal, 'Jam Mulai': x.w.jam, 'Durasi Menit': x.w.durasi, 'Mode': x.w.mode, 'Masa': x.w.masa, 'Slot': x.w.slot,
          'Catatan': 'Masa ujian (slot ' + x.w.slot + '), dipindah dari ' + m.id });
      });
      rc.hapusJadwal.map(function(j) { return j.baris; }).sort(function(a, b) { return b - a; }).forEach(function(b) { shJ.deleteRow(b); });
      var hapusId = {};
      rc.hapusJadwal.forEach(function(j) { hapusId[String(j.idUjian)] = true; });
      if (Object.keys(hapusId).length) {
        var mm = kmMateri_(), vm = mm.sheet.getDataRange().getValues();
        for (var r = 1; r < vm.length; r++) {
          if (hapusId[sTeks_(vm[r][mm.c.id - 1]).trim()]) mm.sheet.getRange(r + 1, mm.c.status).setValue('Nonaktif');
        }
      }
      var bWin = rc.hapusWin.concat(rc.pindah.map(function(x) { return x.w; })).map(function(w) { return w.baris; }).sort(function(a, b) { return b - a; });
      if (bWin.length) { var shW = muTab_(MUN.TAB, MUN.HDR); bWin.forEach(function(b) { shW.deleteRow(b); }); }
      munReset_();
    } finally { kunci.releaseLock(); }
  }
  // v1.87.0: pulihkan sesi materi yang dinonaktifkan & ujian kalender akademik yang diganti masa ini
  var kLepas = kmKunciUnik_(), pulih = 0, lepas = 0;
  kLepas.waitLock(30000);
  try { lepas = mgSesiPulihkan_(m); pulih = mgPulihkanLama_(m.id); } finally { kLepas.releaseLock(); }
  var sh = muTab_(MU.TAB, MU.HDR);
  sh.getRange(m.baris, MU.HDR.indexOf('STATUS') + 1).setValue('Draft');
  sh.getRange(m.baris, MU.HDR.indexOf('CATATAN') + 1).setValue(('Dibatalkan ' + p.nama + ' ' + ujNow_() + ': ' + alasan + (lepas ? ' (' + lepas + ' materi/diskusi diaktifkan kembali)' : '') + (pulih ? ' (' + pulih + ' ujian kalender dipulihkan)' : '')).slice(0, 300));
  if (typeof pwSbKotor_ === 'function') pwSbKotor_();   // v1.115.0: salinan pengawas di Supabase basi
  muBerandaBasi_(m);   // v1.118.2
  catat_(p.peran, '', p.nama, 'Batal masa ujian', m.id + ' ' + m.nama + ' (' + rc.hapusJadwal.length + ' jadwal, ' + rc.hapusWin.length + ' jadwal unit, ' + rc.pindah.length + ' dipindah): ' + alasan, 'OK');
  return { sukses: true, dihapus: rc.hapusJadwal.length + rc.hapusWin.length };
}

// ---------- gerbang siswa: peserta "siswa tertentu" ----------
function muGerbang_(j, idRombel, nama) {
  if (!j || !j.masa) return '';
  var m = null;
  try { m = muCari_(j.masa); } catch (e) { return ''; }
  if (m.peserta.mode !== 'siswa' && m.peserta.mode !== 'unit') return '';
  var w = null;
  try { w = ksWb_({ nama: nama, idRombel: idRombel }); } catch (e2) {}
  if (w && m.peserta.mode === 'siswa' && m.peserta.siswa.indexOf(w.id) >= 0) return '';
  if (w && m.peserta.mode === 'unit' && (m.peserta.unit || []).indexOf(ubUnitEf_(w.id, ubPetaSiswa_())) >= 0) return '';   // v1.83.0
  return 'Anda tidak terdaftar sebagai peserta ' + m.nama + '.';
}

// v1.114.0: ujian jadwal j boleh dikerjakan lewat web (browser)? Hanya ujian Masa Ujian online dengan perangkat 'APK+Web'.
// ---------- v1.131.0: verifikasi lokasi (GPS) ----------
function muLokasiBaca_(v) {
  var b = MU.LOKASI_BAWAAN, o = {};
  try { o = JSON.parse(String(v || '') || '{}') || {}; } catch (e) { o = {}; }
  var lat = Number(o.lat), lng = Number(o.lng), rad = Number(o.radius);
  return { aktif: o.aktif === true, lat: isFinite(lat) && o.lat !== undefined && o.lat !== '' ? lat : b.lat, lng: isFinite(lng) && o.lng !== undefined && o.lng !== '' ? lng : b.lng,
    radius: rad >= 5 && rad <= 1000 ? rad : b.radius, nama: String(o.nama || b.nama).slice(0, 80) };
}
var MU_LOK_MEMO_ = {};
// Lokasi wajib untuk jadwal j (null = tidak wajib). Hanya ujian Masa Ujian online.
function muLokasi_(j) {
  if (!j || !j.masa || j.mode === 'Kertas') return null;
  var k = String(j.masa);
  if (!MU_LOK_MEMO_.hasOwnProperty(k)) { try { var l = muCari_(k).lokasi; MU_LOK_MEMO_[k] = l.aktif ? l : null; } catch (e) { MU_LOK_MEMO_[k] = null; } }
  return MU_LOK_MEMO_[k];
}
function muJarak_(a1, o1, a2, o2) {
  var R = 6371000, rad = Math.PI / 180, da = (a2 - a1) * rad, dn = (o2 - o1) * rad;
  var h = Math.sin(da / 2) * Math.sin(da / 2) + Math.cos(a1 * rad) * Math.cos(a2 * rad) * Math.sin(dn / 2) * Math.sin(dn / 2);
  return 2 * R * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h));
}
// lok dari aplikasi: {lat, lng, akurasi, palsu}. Hasil: {pesan, jarak, palsu}; pesan '' = lolos.
function muCekLokasi_(target, lok) {
  if (!target) return { pesan: '' };
  if (!lok || typeof lok !== 'object' || !isFinite(Number(lok.lat)) || !isFinite(Number(lok.lng)) || lok.lat === null || lok.lng === null)
    return { pesan: 'Ujian ini mewajibkan cek lokasi. Tekan tombol "Cek lokasi" sebelum mulai (perbarui aplikasi bila tombolnya belum ada).' };
  if (lok.palsu === true) return { pesan: 'Terdeteksi lokasi palsu (fake GPS / aplikasi mock location). Matikan aplikasi tersebut dan opsi "lokasi tiruan" di Opsi Pengembang. Kejadian ini dicatat.', palsu: true };
  var ak = Number(lok.akurasi) || 0;
  if (ak > MU.LOKASI_AKURASI_MAKS) return { pesan: 'Sinyal GPS terlalu lemah (akurasi ' + Math.round(ak) + ' m). Pindah ke dekat jendela / area terbuka lalu cek lokasi lagi.' };
  var jr = muJarak_(Number(lok.lat), Number(lok.lng), target.lat, target.lng);
  if (jr > target.radius) return { pesan: 'Anda berada ' + Math.round(jr) + ' m dari ' + target.nama + '. Ujian hanya dapat dimulai dalam radius ' + target.radius + ' m.', jarak: jr };
  return { pesan: '', jarak: jr };
}
// Simpan pengaturan lokasi masa ujian (kapan saja). d: {aktif, lat, lng, radius, nama}
function waStafMasaLokasiSimpan(token, id, d) {
  var p = stafDariToken_(token);
  muWajib_(p);
  d = d || {};
  var m = muCari_(id), lat = Number(d.lat), lng = Number(d.lng), rad = Number(d.radius);
  if (m.status === 'Batal') throw new Error('Masa ujian ini sudah dibatalkan.');
  if (!(lat >= -90 && lat <= 90) || !(lng >= -180 && lng <= 180) || (lat === 0 && lng === 0)) throw new Error('Titik koordinat tidak valid.');
  if (!(rad >= 5 && rad <= 1000)) throw new Error('Toleransi jarak 5 sampai 1000 meter.');
  var l = { aktif: d.aktif === true, lat: lat, lng: lng, radius: Math.round(rad), nama: String(d.nama || MU.LOKASI_BAWAAN.nama).replace(/\s+/g, ' ').trim().slice(0, 80) || MU.LOKASI_BAWAAN.nama };
  muTab_(MU.TAB, MU.HDR).getRange(m.baris, MU.HDR.indexOf('LOKASI') + 1).setValue(JSON.stringify(l));
  MU_LOK_MEMO_ = {};
  var n = 0;
  ujJadwalSemua_().forEach(function(j) { if (j.masa === m.id) { try { ujsBasi_(j.idUjian, null, null, true); n++; } catch (e) {} } });
  catat_(p.peran, '', p.nama, 'Ubah verifikasi lokasi masa ujian', m.id + ' ' + m.nama + ' -> ' + (l.aktif ? 'wajib, ' + l.lat + ',' + l.lng + ' r' + l.radius + 'm' : 'tidak wajib'), 'OK');
  return { sukses: true, lokasi: l, jadwal: n,
    pesan: l.aktif ? 'Cek lokasi wajib saat mulai ujian (radius ' + l.radius + ' m dari ' + l.nama + ').' : 'Cek lokasi tidak diwajibkan.' };
}

var MU_WEB_MEMO_ = {};   // per eksekusi (hitungan massal status ujian memanggil ini untuk tiap siswa)
function muBolehWeb_(j) {
  if (!j || !j.masa || j.mode === 'Kertas') return false;
  var k = String(j.masa);
  if (!MU_WEB_MEMO_.hasOwnProperty(k)) { try { MU_WEB_MEMO_[k] = muCari_(k).perangkat === 'APK+Web'; } catch (e) { MU_WEB_MEMO_[k] = false; } }
  return MU_WEB_MEMO_[k];
}
// Ubah perangkat ujian kapan saja (juga setelah ditetapkan). perangkat: 'APK' | 'APK+Web'
function waStafMasaPerangkatSimpan(token, id, perangkat) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(id), nilai = perangkat === 'APK+Web' ? 'APK+Web' : 'APK';
  if (m.status === 'Batal') throw new Error('Masa ujian ini sudah dibatalkan.');
  muTab_(MU.TAB, MU.HDR).getRange(m.baris, MU.HDR.indexOf('PERANGKAT') + 1).setValue(nilai);
  MU_WEB_MEMO_ = {};
  // status ujian siswa di Supabase memuat izin web -> semua ujian masa ini dihitung ulang
  var n = 0;
  ujJadwalSemua_().forEach(function(j) { if (j.masa === m.id) { try { ujsBasi_(j.idUjian, null, null, true); n++; } catch (e) {} } });
  catat_(p.peran, '', p.nama, 'Ubah perangkat masa ujian', m.id + ' ' + m.nama + ' -> ' + nilai, 'OK');
  return { sukses: true, perangkat: nilai, jadwal: n,
    pesan: nilai === 'APK+Web' ? 'Ujian ' + m.nama + ' kini bisa dikerjakan lewat aplikasi Android atau browser (web).' : 'Ujian ' + m.nama + ' kini hanya lewat aplikasi Android.' };
}

// ============================================================================
// v1.56.0: SYARAT KEHADIRAN PESERTA MASA UJIAN
// Kehadiran gabungan (absensi TH.E-Course + tatap muka) per mapel pada semester berjalan >= syarat (Aturan Nilai, bawaan 80%)
// -> otomatis boleh ujian. Kurang dari syarat -> perlu persetujuan Kepala Sekolah (dispensasi). Tryout tanpa syarat kehadiran.
// ============================================================================
function muJenisDis_(jenis) { return jenis === 'UTS' || jenis === 'UAS' ? jenis : '*'; }
// Daftar peserta di bawah syarat untuk masa ini: [{idWb, nama, idRombelSim, rombel, kode, mapel, persen, hadir, total, dispensasi}]
function muKurangHadir_(m) {
  var at = nilAturan_(), out = [];
  if (m.jenis === 'TRYOUT' || !at.blokir) return { at: at, daftar: out };
  var per = nilPeriode_(), dis = nilDisBaca_(per), rb = honProgramRombel_(), nm = muNamaMapel_();
  var kode = {};
  muSlot_(m.id).forEach(function(s) {
    if (!s.rombel.length || kode[s.kode] === true) { kode[s.kode] = true; return; }
    var a = kode[s.kode] || (kode[s.kode] = {});
    s.rombel.forEach(function(r) { a[r] = true; });
  });
  var pilih = muPilihWb_(m);   // v1.83.0: siswa tertentu / unit
  var sudah = {};
  muKelas_(m).forEach(function(k) {
    if (!kode[k.kode] || (kode[k.kode] !== true && !kode[k.kode][k.idRombelSim]) || sudah[k.key]) return;
    sudah[k.key] = true;
    var hk = nilHadirKelas_(per, k.key);
    (absWbRombel_(k.idRombelSim) || []).forEach(function(w) {
      if (pilih && !pilih[w.id]) return;
      var g = hk.gabung(w.id);
      if (!g.total || g.persen >= at.syaratHadir) return;
      var d = nilDisCari_(dis, w.id, k.idRombelSim, k.kode, m.jenis);
      out.push({ idWb: w.id, nama: w.nama, idRombelSim: k.idRombelSim, rombel: rb[k.idRombelSim] ? rb[k.idRombelSim].nama : k.idRombelSim, kode: k.kode,
        mapel: nm[k.kode] || k.kode, persen: g.persen, hadir: g.hadir, total: g.total, dispensasi: d ? { oleh: d.oleh, pada: d.pada, alasan: d.alasan } : null });
    });
  });
  out.sort(function(a, b) { return (a.rombel + a.nama + a.mapel).localeCompare(b.rombel + b.nama + b.mapel); });
  return { at: at, daftar: out };
}
function waStafMasaHadir(token, idMasa) {
  var p = stafDariToken_(token);
  var m = muCari_(idMasa);
  if (!ujtKelola_(p) && !nilPeran_(p).dispensasi) throw new Error('Peran Anda tidak dapat melihat syarat kehadiran peserta.');
  var r = muKurangHadir_(m), minta = {};
  try {
    pwBaca_(PW.TAB_LG, PW.HDR_LG).forEach(function(x) {
      if (x['JENIS'] === 'Permintaan dispensasi kehadiran' && x['ID UJIAN'] === m.id) minta[x['ID ROMBEL'] + '|' + x['NAMA SISWA']] = x['OLEH'] + ' ' + x['WAKTU'];
    });
  } catch (e) {}
  r.daftar.forEach(function(x) { x.diajukan = minta[x.idRombelSim + '|' + x.idWb + '|' + x.kode] || ''; });
  return { masa: m, syarat: r.at.syaratHadir, blokir: r.at.blokir, tryout: m.jenis === 'TRYOUT', daftar: r.daftar, bisaSetuju: !!nilPeran_(p).dispensasi, bisaBukaMapel: !!(absPeran_(p).admin || absPeran_(p).ks),
    jenisDis: muJenisDis_(m.jenis),
    // v1.57.0: syarat pembayaran
    bayar: sbMasaBayar_(m), bayarDaftar: sbDaftarMasa_(m), bisaAturBayar: SB.PENGATUR.indexOf(p.peran) >= 0,
    nilaiTerbuka: m.nilaiTerbuka, bisaBukaNilai: SB.BUKA_NILAI.indexOf(p.peran) >= 0,   // v1.139.0
    kategori: keuKategori_().filter(function(k) { return k.jenis === 'Pemasukan'; }).map(function(k) { return { kode: k.kode, nama: k.nama }; }), kategoriBawaan: sbKategoriBawaan_() };
}
// Ajukan persetujuan KS untuk beberapa siswa: item [{idWb, idRombelSim, kode}], alasan wajib.
function waStafMasaHadirAjukan(token, idMasa, item, alasan) {
  var p = stafDariToken_(token);
  muWajib_(p);
  var m = muCari_(idMasa), a = pwAlasan_(alasan), kurang = {}, n = 0;
  muKurangHadir_(m).daftar.forEach(function(x) { kurang[x.idRombelSim + '|' + x.idWb + '|' + x.kode] = x; });
  var nama = [];
  (Array.isArray(item) ? item : []).forEach(function(i) {
    var x = kurang[String(i.idRombelSim) + '|' + String(i.idWb) + '|' + String(i.kode)];
    if (!x || x.dispensasi) return;
    pwCatat_(m.id, x.idRombelSim + '|' + x.idWb + '|' + x.kode, x.nama, 'Permintaan dispensasi kehadiran', x.mapel + ' ' + x.persen + '%: ' + a, p.nama);
    nama.push(x.nama + ' (' + x.mapel + ' ' + x.persen + '%)');
    n++;
  });
  if (!n) throw new Error('Tidak ada siswa yang perlu diajukan.');
  npKirim_('ujian_dispensasi_minta', { judul: 'Persetujuan ikut ujian (kehadiran kurang)', isi: p.nama + ' mengajukan ' + n + ' siswa untuk ' + m.nama + ': ' + nama.slice(0, 5).join(', ') +
    (nama.length > 5 ? ', dan ' + (nama.length - 5) + ' lainnya' : '') + '. Alasan: ' + a, aksi: 'masa_ujian', ref: 'dis|' + m.id + '|' + Date.now() });
  return { sukses: true, jumlah: n };
}
// Kepala Sekolah menyetujui beberapa siswa sekaligus (dispensasi per mapel untuk jenis ujian masa ini).
function waStafMasaHadirSetujui(token, idMasa, item, alasan) {
  var p = stafDariToken_(token);
  if (!nilPeran_(p).dispensasi) throw new Error('Persetujuan ikut ujian dengan kehadiran kurang diberikan Kepala Sekolah.');
  var m = muCari_(idMasa), a = pwAlasan_(alasan), kurang = {}, pilih = [];
  muKurangHadir_(m).daftar.forEach(function(x) { kurang[x.idRombelSim + '|' + x.idWb + '|' + x.kode] = x; });
  (Array.isArray(item) ? item : []).forEach(function(i) {
    var x = kurang[String(i.idRombelSim) + '|' + String(i.idWb) + '|' + String(i.kode)];
    if (x && !x.dispensasi) pilih.push(x);
  });
  var n = muDisTulis_(p, m, pilih, a);
  if (!n) throw new Error('Tidak ada siswa yang perlu disetujui.');
  catat_(p.peran, '-', p.nama, 'Setujui ikut ujian (kehadiran kurang)', m.nama + ': ' + n + ' siswa - ' + a, 'OK');
  return { sukses: true, jumlah: n };
}
// Tulis baris DISPENSASI UJIAN untuk daftar siswa (hasil muKurangHadir_). Mengembalikan jumlah baris.
function muDisTulis_(p, m, daftar, a) {
  if (!daftar.length) return 0;
  var per = nilPeriode_(), t = absBaca_(NIL.TAB_DIS, NIL.HDR_DIS), jenis = muJenisDis_(m.jenis);
  var baris = daftar.map(function(x) {
    return absBaris_(t, {
      'ID': absId_(), 'WARGA BELAJAR': x.idWb, 'NAMA WB': x.nama, 'ROMBEL': x.idRombelSim, 'MAPEL': x.kode, 'JENIS': jenis,
      'TAHUN PELAJARAN': per.tahun, 'SEMESTER': per.semester, 'ALASAN': ('Masa ujian ' + m.nama + ' (kehadiran ' + x.persen + '%): ' + a).slice(0, 300), 'AKTIF': true,
      'DIBERI OLEH': p.nama, 'DIBERI PADA': absWaktu_()
    });
  });
  t.sh.getRange(t.sh.getLastRow() + 1, 1, baris.length, baris[0].length).setValues(baris);
  return baris.length;
}
// v1.131.0: Admin / Kepala Sekolah membuka akses SEMUA siswa satu mapel sekaligus (kasus materi & bank soal mapel
// diunggah terlambat sehingga seluruh kelas jatuh di bawah syarat). kode kosong / '*' = semua mapel di daftar.
function waStafMasaHadirBukaMapel(token, idMasa, kode, alasan) {
  var p = stafDariToken_(token), q = absPeran_(p);
  if (!q.admin && !q.ks) throw new Error('Buka akses massal hanya untuk Admin atau Kepala Sekolah.');
  var m = muCari_(idMasa), a = pwAlasan_(alasan), k = String(kode || '').trim();
  if (m.status === 'Batal') throw new Error('Masa ujian ini sudah dibatalkan.');
  var pilih = muKurangHadir_(m).daftar.filter(function(x) { return !x.dispensasi && (!k || k === '*' || x.kode === k); });
  var n = muDisTulis_(p, m, pilih, a);
  if (!n) throw new Error('Tidak ada siswa yang perlu dibuka aksesnya.');
  var mp = pilih[0].mapel;
  catat_(p.peran, '-', p.nama, 'Buka akses ujian massal per mapel', m.nama + ' - ' + (k && k !== '*' ? mp : 'semua mapel') + ': ' + n + ' siswa - ' + a, 'OK');
  try { npKirim_('ujian_dispensasi_minta', { judul: 'Akses ujian dibuka massal', isi: p.nama + ' membuka akses ' + n + ' siswa ' + (k && k !== '*' ? mp : 'semua mapel') + ' pada ' + m.nama + '. Alasan: ' + a, aksi: 'masa_ujian', ref: 'disM|' + m.id + '|' + Date.now() }); } catch (e) {}
  return { sukses: true, jumlah: n, pesan: n + ' siswa ' + (k && k !== '*' ? mp : '') + ' kini boleh ikut ' + m.nama + '.' };
}

// v1.131.0: aplikasi siswa melaporkan lokasi palsu (fake GPS / mock location) yang terdeteksi saat "Cek lokasi".
// Dicatat ke log pengawas (sekali per 10 menit per siswa per ujian agar tidak membanjiri log).
function waUjianLokasiPalsu(idUjian, idRombel, nama, info) {
  sjgPeriksa_('waUjianLokasiPalsu', nama, idRombel);
  idUjian = String(idUjian || '').trim(); idRombel = String(idRombel || '').trim(); nama = String(nama || '').trim();
  if (!idUjian || !idRombel || !nama) return { sukses: false };
  var j = ujJadwalDariUjian_(idUjian);
  if (!j || !muLokasi_(j)) return { sukses: false };
  var c = CacheService.getScriptCache(), k = 'lokpalsu|' + idUjian + '|' + idRombel + '|' + normNama_(nama);
  if (c.get(k)) return { sukses: true };
  c.put(k, '1', 600);
  pwCatat_(idUjian, idRombel, nama, 'Lokasi palsu', 'Fake GPS / mock location terdeteksi saat cek lokasi' + (info ? ' (' + String(info).slice(0, 60) + ')' : ''), 'Sistem');
  try { catat_('Siswa', idRombel, nama, 'Cek lokasi ujian', 'ujian ' + idUjian + ' - lokasi palsu', 'GAGAL'); } catch (e) {}
  return { sukses: true };
}
