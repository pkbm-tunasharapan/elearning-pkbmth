// ============================================================================
// v1.169.0: AGENDA SURAT (register Yayasan "YSA" & Lembaga "PKBM-TH").
// - Format nomor (sama dengan berkas Agenda_Surat.xlsx):
//     NNN/KODEJENIS/REG/ROMAWI/TAHUN            bila bagian = register (Yayasan Umum / Lembaga PKBM)
//     NNN/KODEJENIS-KODEBAGIAN/REG/ROMAWI/TAHUN bila bagian lain (Sekretariat, Keuangan, ...)
//   NNN berurut per register + tahun + jenis surat (mulai 001 tiap Januari).
// - Supabase utama (srt_agenda, nomor dihitung dalam kunci -> tidak ada nomor kembar);
//   tab "AGENDA SURAT" salinan cadangan (tambah baris bila Drive masih bisa ditulis).
// - Surat Keterangan aplikasi (SuratDiterima.gs) mengambil nomornya dari register PKBM-TH, jenis SKet.
// ============================================================================
var SRT = {
  TAB: 'AGENDA SURAT',
  HDR: ['ID', 'REGISTER', 'NOMOR', 'TANGGAL', 'JENIS', 'BAGIAN', 'PERIHAL', 'TUJUAN', 'SUMBER', 'DICATAT OLEH', 'WAKTU'],
  PERAN: ['Admin', 'Superadmin', 'Kepala Sekolah'],
  REGISTER: [{ kode: 'YSA', nama: 'Yayasan' }, { kode: 'PKBM-TH', nama: 'Lembaga (PKBM)' }],
  JENIS: [['Undangan', 'UND'], ['Surat Permohonan', 'SPR'], ['Surat Keputusan', 'SK'], ['Surat Edaran', 'SE'], ['Surat Tugas', 'ST'],
    ['Surat Keterangan', 'SKet'], ['Nota Pengantar', 'NP'], ['Memo', 'MO'], ['Perjanjian / Kerja Sama', 'PJ-PKS'], ['Laporan', 'LPM'],
    ['Surat Peringatan', 'SP'], ['Surat Teguran', 'STG'], ['Surat Perintah Perjalanan Dinas', 'SPPD']],
  // bagian "umum" tiap register memakai kode register sendiri (tanpa akhiran -KODE)
  BAGIAN: [['Yayasan (Umum)', 'YSA'], ['Lembaga (PKBM)', 'PKBM-TH'], ['Sekretariat', 'SEK'], ['Keuangan', 'KEU'], ['SDM / Kepegawaian', 'HRD'],
    ['Kurikulum', 'KUR'], ['Humas', 'HUM']]
};

function srtWajib_(token) {
  var p = stafDariToken_(token);
  if (SRT.PERAN.indexOf(p.peran) < 0) throw new Error('Agenda surat hanya untuk Admin, Superadmin, dan Kepala Sekolah.');
  return p;
}
function srtRpc_(fn, isi) {
  var r = bljRpc0_(fn, isi);
  var m = (r.data && r.data.message) || '';
  if (r.kode !== 200 && /sudah tercatat/.test(m)) throw new Error(m);
  if (r.kode !== 200) throw new Error('Agenda surat belum bisa diakses (' + r.kode + '): ' + (m || 'server data tidak menjawab') + '. Coba lagi.');
  return r.data;
}
function srtKode_(daftar, nama) {
  for (var i = 0; i < daftar.length; i++) if (daftar[i][0] === nama) return daftar[i][1];
  throw new Error('Pilihan tidak dikenal: ' + nama);
}
function srtBaris_(a) {
  return { id: a.id, register: a.register, nomor: a.nomor, tanggal: a.tanggal, jenis: a.jenis, kodeJenis: a.kode_jenis, bagian: a.bagian,
    urut: a.urut, perihal: a.perihal, tujuan: a.tujuan, sumber: a.sumber, oleh: a.dibuat_oleh };
}
function srtCadangan_(a) {
  try {
    var t = absBaca_(SRT.TAB, SRT.HDR);
    var b = absBaris_(t, { 'ID': a.id, 'REGISTER': a.register, 'NOMOR': a.nomor, 'TANGGAL': a.tanggal, 'JENIS': a.jenis, 'BAGIAN': a.bagian,
      'PERIHAL': a.perihal, 'TUJUAN': a.tujuan, 'SUMBER': a.sumber, 'DICATAT OLEH': a.dibuat_oleh, 'WAKTU': absWaktu_() });
    t.sh.getRange(t.sh.getLastRow() + 1, 1, 1, b.length).setNumberFormat('@').setValues([b]);
  } catch (e) {}   // cadangan saja; Supabase tetap sumber utama
}

// Tambah surat ke agenda lewat jalur server (dipakai juga oleh Surat Keterangan). ref: kunci cetak ulang (opsional).
function srtTambah_(d, oleh) {
  var reg = String(d.register || '');
  if (!SRT.REGISTER.some(function(r) { return r.kode === reg; })) throw new Error('Register surat tidak dikenal.');
  var tgl = String(d.tanggal || absHariIni_()).slice(0, 10);
  if (!/^\d{4}-\d{2}-\d{2}$/.test(tgl)) throw new Error('Tanggal surat tidak sah.');
  var bagian = String(d.bagian || (reg === 'YSA' ? 'Yayasan (Umum)' : 'Lembaga (PKBM)'));
  var kb = srtKode_(SRT.BAGIAN, bagian);
  if ((kb === 'YSA' && reg !== 'YSA') || (kb === 'PKBM-TH' && reg !== 'PKBM-TH')) throw new Error('Bagian "' + bagian + '" bukan milik register ini.');
  var a = srtRpc_('srt_agenda_tambah', { p: {
    register: reg, tanggal: tgl, jenis: String(d.jenis), kode_jenis: srtKode_(SRT.JENIS, String(d.jenis)), bagian: bagian, kode_bagian: kb,
    perihal: String(d.perihal || '').trim(), tujuan: String(d.tujuan || '').trim(), sumber: d.sumber || '', ref: d.ref || '', oleh: oleh || '',
    nomor: String(d.nomor || '').trim() } });   // nomor khusus (format sendiri) bila diisi; kosong = otomatis
  if (a && a.dibuat && Date.now() - new Date(a.dibuat).getTime() < 60000) srtCadangan_(a);
  return a;
}
// Nomor yang akan didapat surat berikutnya (pratinjau; nomor pasti baru dihitung saat disimpan).
function srtNomorBerikut_(reg, kodeJenis, tgl, kodeBagian) {
  var th = Number(tgl.slice(0, 4)), daftar = srtRpc_('srt_agenda_daftar', { p_register: reg, p_tahun: th }) || [], maks = 0;
  daftar.forEach(function(a) { if (a.kode_jenis === kodeJenis && Number(a.urut) > maks) maks = Number(a.urut); });
  var kb = kodeBagian || reg;
  return ('00' + (maks + 1)).slice(-3) + '/' + kodeJenis + (kb === reg ? '' : '-' + kb) + '/' + reg + '/' + SKD.ROMAWI[Number(tgl.slice(5, 7)) - 1] + '/' + th;
}

function waStafRegSuratDaftar(token, q) {
  srtWajib_(token);
  q = q || {};
  var reg = String(q.register || 'PKBM-TH'), th = Number(q.tahun) || Number(absHariIni_().slice(0, 4));
  var d = srtRpc_('srt_agenda_daftar', { p_register: reg, p_tahun: th }) || [];
  return { register: reg, tahun: th, daftarRegister: SRT.REGISTER, jenis: SRT.JENIS.map(function(j) { return { nama: j[0], kode: j[1] }; }),
    bagian: SRT.BAGIAN.map(function(b) { return { nama: b[0], kode: b[1] }; }), hariIni: absHariIni_(), surat: d.map(srtBaris_) };
}
function waStafRegSuratTambah(token, d) {
  var p = srtWajib_(token);
  d = d || {};
  if (!String(d.perihal || '').trim()) throw new Error('Perihal wajib diisi.');
  var a = srtTambah_({ register: d.register, tanggal: d.tanggal, jenis: d.jenis, bagian: d.bagian, perihal: d.perihal, tujuan: d.tujuan, nomor: d.nomor }, p.nama);
  catat_(p.peran, '', p.nama, 'Agenda surat: nomor baru', a.nomor + ' · ' + a.perihal, 'OK');
  return srtBaris_(a);
}
function waStafRegSuratUbah(token, d) {
  var p = srtWajib_(token);
  d = d || {};
  var a = srtRpc_('srt_agenda_ubah', { p_id: Number(d.id), p_perihal: String(d.perihal || '').trim(), p_tujuan: String(d.tujuan || '').trim() });
  if (!a) throw new Error('Surat tidak ditemukan.');
  catat_(p.peran, '', p.nama, 'Agenda surat: ubah perihal/tujuan', a.nomor, 'OK');
  return srtBaris_(a);
}
