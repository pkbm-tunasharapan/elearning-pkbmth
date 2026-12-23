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
  PERAN_KODE: ['Admin'],   // v1.170.0: yang boleh mengatur kode jenis & bagian
  REGISTER: [{ kode: 'YSA', nama: 'Yayasan' }, { kode: 'PKBM-TH', nama: 'Lembaga (PKBM)' }],
  JENIS: [['Undangan', 'UND'], ['Surat Permohonan', 'SPR'], ['Surat Keputusan', 'SK'], ['Surat Edaran', 'SE'], ['Surat Tugas', 'ST'],
    ['Surat Keterangan', 'SKet'], ['Nota Pengantar', 'NP'], ['Memo', 'MO'], ['Perjanjian / Kerja Sama', 'PJ-PKS'], ['Laporan', 'LPM'],
    ['Surat Peringatan', 'SP'], ['Surat Teguran', 'STG'], ['Surat Perintah Perjalanan Dinas', 'SPPD'], ['Berita Acara', 'BA'], ['Transkrip Nilai', 'TN']],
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
  if (r.kode === 400 && m && !/tidak diizinkan/.test(m)) throw new Error(m);   // pesan validasi dari server data
  if (r.kode !== 200) throw new Error('Agenda surat belum bisa diakses (' + r.kode + '): ' + (m || 'server data tidak menjawab') + '. Coba lagi.');
  return r.data;
}
// v1.170.0: kode jenis & bagian diatur Admin (Supabase srt_kode); SRT.JENIS/BAGIAN = cadangan bila server data tak menjawab.
function srtKodeSemua_() {
  var c = CacheService.getScriptCache(), ada = c.get('srt_kode');
  if (ada) try { return JSON.parse(ada); } catch (e0) {}
  var d;
  try { d = srtRpc_('srt_kode_daftar', {}) || []; } catch (e) {
    d = [];
    SRT.JENIS.forEach(function(j, i) { d.push({ kelompok: 'jenis', nama: j[0], kode: j[1], aktif: true, urut: i + 1 }); });
    SRT.BAGIAN.forEach(function(b, i) { d.push({ kelompok: 'bagian', nama: b[0], kode: b[1], aktif: true, urut: i + 1 }); });
    return d;
  }
  try { c.put('srt_kode', JSON.stringify(d), 600); } catch (e1) {}
  return d;
}
function srtKode_(kelompok, nama) {
  var d = srtKodeSemua_();
  for (var i = 0; i < d.length; i++) if (d[i].kelompok === kelompok && d[i].nama === nama) {
    if (!d[i].aktif) throw new Error('"' + nama + '" sudah dinonaktifkan Admin.');
    return d[i].kode;
  }
  throw new Error('Pilihan tidak dikenal: ' + nama);
}
function srtBaris_(a) {
  return { id: a.id, register: a.register, nomor: a.nomor, tanggal: a.tanggal, jenis: a.jenis, kodeJenis: a.kode_jenis, bagian: a.bagian,
    urut: a.urut, perihal: a.perihal, tujuan: a.tujuan, sumber: a.sumber, oleh: a.dibuat_oleh,
    batal: a.batal === true, batalOleh: a.batal_oleh || '', batalPada: a.batal_pada || '', batalAlasan: a.batal_alasan || '' };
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
  var kb = srtKode_('bagian', bagian);
  if ((kb === 'YSA' && reg !== 'YSA') || (kb === 'PKBM-TH' && reg !== 'PKBM-TH')) throw new Error('Bagian "' + bagian + '" bukan milik register ini.');
  var a = srtRpc_('srt_agenda_tambah', { p: {
    register: reg, tanggal: tgl, jenis: String(d.jenis), kode_jenis: srtKode_('jenis', String(d.jenis)), bagian: bagian, kode_bagian: kb,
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
  var p = srtWajib_(token);
  q = q || {};
  var reg = String(q.register || 'PKBM-TH'), th = Number(q.tahun) || Number(absHariIni_().slice(0, 4));
  var d = srtRpc_('srt_agenda_daftar', { p_register: reg, p_tahun: th }) || [];
  var kd = srtKodeSemua_(), pil = function(k) { return kd.filter(function(x) { return x.kelompok === k; }); };
  return { register: reg, tahun: th, daftarRegister: SRT.REGISTER, jenis: pil('jenis'), bagian: pil('bagian'), hariIni: absHariIni_(), surat: d.map(srtBaris_),
    bolehAturKode: SRT.PERAN_KODE.indexOf(p.peran) >= 0 };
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

// v1.173.0: Admin membatalkan nomor (mis. tanggal cetak pertama salah). Nomor tetap tercatat (urutan tidak bolong, tidak dipakai ulang);
// dokumen yang memakai nomor itu mendapat nomor baru saat dicetak lagi. d: {id, alasan}
function waStafRegSuratBatal(token, d) {
  var p = srtWajib_(token);
  if (SRT.PERAN_KODE.indexOf(p.peran) < 0) throw new Error('Pembatalan nomor hanya untuk Admin.');
  d = d || {};
  var a = srtRpc_('srt_agenda_batal', { p_id: Number(d.id), p_alasan: String(d.alasan || '').trim(), p_oleh: p.nama });
  catat_(p.peran, '', p.nama, 'Agenda surat: batalkan nomor', a.nomor + ' · ' + String(d.alasan || '').slice(0, 200), 'OK');
  return srtBaris_(a);
}

// v1.170.0: Admin menambah / mengubah / menonaktifkan kode jenis & bagian.
// d: {kelompok:'jenis'|'bagian', namaLama?:'' (kosong = baru), nama, kode, aktif}
function waStafRegSuratKodeSimpan(token, d) {
  var p = srtWajib_(token);
  if (SRT.PERAN_KODE.indexOf(p.peran) < 0) throw new Error('Kode jenis & bagian surat hanya bisa diatur Admin.');
  d = d || {};
  var r;
  try {
    r = srtRpc_('srt_kode_simpan', { p: { kelompok: String(d.kelompok || ''), nama_lama: String(d.namaLama || ''), nama: String(d.nama || ''),
      kode: String(d.kode || ''), aktif: d.aktif !== false, oleh: p.nama } });
  } finally { try { CacheService.getScriptCache().remove('srt_kode'); } catch (e) {} }
  catat_(p.peran, '', p.nama, 'Agenda surat: atur kode ' + d.kelompok, (d.namaLama ? d.namaLama + ' -> ' : '') + r.nama + ' (' + r.kode + ')' + (r.aktif ? '' : ' nonaktif'), 'OK');
  return r;
}

// v1.171.0: nomor dokumen cetak diambil langsung dari halaman dokumennya (tanpa pindah ke Agenda Surat).
// Rujukan (ref) unik per dokumen: cetak ulang = nomor yang sama. d.cek = hanya lihat; d.nomor = nomor khusus (format sendiri, tetap dicatat).
SRT.DOKUMEN = { ba: { jenis: 'Berita Acara', awalan: 'ba|' }, skl: { jenis: 'Surat Keterangan', awalan: 'skl|' }, trs: { jenis: 'Transkrip Nilai', awalan: 'trs|' } };
// v1.172.0: banyak dokumen sekaligus (SKL / transkrip satu rombel): d.daftar = [{ref, perihal, tujuan, nomor}] -> {nomor: {ref: nomor}}.
function waStafRegSuratDokumenBanyak(token, d) {
  stafDariToken_(token);
  d = d || {};
  var daftar = Array.isArray(d.daftar) ? d.daftar.slice(0, 200) : [], out = {};
  daftar.forEach(function(x) {
    out[String(x.ref)] = waStafRegSuratDokumen(token, { dokumen: d.dokumen, tanggal: d.tanggal, ref: x.ref, perihal: x.perihal, tujuan: x.tujuan, nomor: x.nomor || '' }).nomor;
  });
  return { nomor: out };
}
function waStafRegSuratDokumen(token, d) {
  var p = stafDariToken_(token);
  d = d || {};
  var dok = SRT.DOKUMEN[String(d.dokumen || '')], ref = String(d.ref || '').trim();
  if (!dok || ref.indexOf(dok.awalan) !== 0 || ref.length > 200) throw new Error('Dokumen tidak dikenal.');
  var ada = srtRpc_('srt_agenda_ref', { p_ref: ref });
  if (ada && ada.nomor) return { nomor: ada.nomor, baru: false };
  if (d.cek) return { nomor: '', baru: false };
  var a = srtTambah_({ register: 'PKBM-TH', jenis: dok.jenis, bagian: 'Lembaga (PKBM)', tanggal: d.tanggal, nomor: d.nomor || '',
    sumber: d.nomor ? 'khusus' : 'aplikasi', ref: ref, perihal: String(d.perihal || '').slice(0, 300), tujuan: String(d.tujuan || '').slice(0, 200) }, p.nama);
  return { nomor: a.nomor, baru: true };
}
