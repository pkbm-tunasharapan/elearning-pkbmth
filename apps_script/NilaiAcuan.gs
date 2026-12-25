// ============================================================================
// v1.161.0: SATU NILAI ACUAN UTS / UAS / UPK per siswa per mapel (semester berjalan)
// Aturan: kejadian TERAKHIR yang sah menggantikan nilai sebelumnya. Ujian serentak -> susulan / remedial (sitting online,
// baris Hasil Ujian ditambahkan berurutan waktu, jadi baris terakhir = nilai terbaru) -> input manual tutor / unggahan
// format (tab NILAI, kolom TANGGAL). Unggahan tidak menimpa nilai yang terkunci (>= KKM, sel tidak kuning; nxlSaringKosong_).
// Nilai manual dipakai bila tanggal catatnya sama atau lebih baru dari sitting online terakhir; sebaliknya sitting online
// yang lebih baru (mis. remedial setelah unggahan) yang dipakai. Dipakai: status ujian siswa (lulus / remedial / susulan),
// Jadwal Ujian tutor, pengajuan & pengingat remedial, susulan massal, beranda & Rekap Nilai siswa, rapor / leger
// (nilRekapKelas_, nxlTercatat_), Rekap Nilai Masa, dan status ujian di Supabase.
// Kunci: idUjian|idRombel(sisi bimbel)|normNama  ->  nilai (angka 0-100).
// ============================================================================
var NA_MEMO_ = null;

// Nilai manual menang bila dicatat pada hari yang sama / setelah sitting online terakhir (tanggal yyyy-MM-dd).
function naManualMenang_(tglManual, tglOnline) { return !tglOnline || String(tglManual || '') >= String(tglOnline); }

// Hanya nilai manual yang MENANG (tidak didahului sitting online yang lebih baru).
function naPeta_() {
  if (NA_MEMO_) return NA_MEMO_;
  NA_MEMO_ = {};
  try {
    var per = nilPeriode_(), tgl = {};
    var jad = ujJadwalSemua_().filter(function(j) { return j.idUjian && j.smt === per.smt; });
    var man = jad.length ? (rnmManual_({ smt: per.smt }, jad, tgl) || {}) : {};
    if (!Object.keys(man).length) return NA_MEMO_;
    var on = {};
    ujBaca_('HASIL').forEach(function(h) {
      var k = String(h['ID Ujian']) + '|' + String(h['ID Rombel']).trim() + '|' + normNama_(h['Nama Siswa']);
      if (man[k] !== undefined) on[k] = absTgl_(h['Waktu']);
    });
    Object.keys(man).forEach(function(k) { if (naManualMenang_(tgl[k], on[k])) NA_MEMO_[k] = man[k]; });
  } catch (e) { console.warn('naPeta_: ' + e); }
  return NA_MEMO_;
}

// Nilai manual untuk satu ujian x siswa, atau null.
function naManual_(idUjian, idRombel, nama) {
  var v = naPeta_()[String(idUjian) + '|' + String(idRombel) + '|' + normNama_(nama)];
  return v === undefined ? null : v;
}

// {idUjian: nilai manual} untuk satu siswa.
function naSiswa_(idRombel, nama) {
  var akhir = '|' + String(idRombel) + '|' + normNama_(nama), out = {}, p = naPeta_();
  Object.keys(p).forEach(function(k) {
    if (k.slice(-akhir.length) === akhir) out[k.slice(0, k.length - akhir.length)] = p[k];
  });
  return out;
}

// Nilai manual >= KKM -> sudah tuntas (pengajuan remedial / rencana remedial tidak berlaku lagi).
function naTuntas_(idUjian, idRombel, nama, kkm) {
  var v = naManual_(idUjian, idRombel, nama);
  return v !== null && v >= (Number(kkm) || 0);
}

// Setelah nilai manual disimpan: status ujian (uj_status Supabase) rombel itu dihitung ulang.
function naBasiRombel_(idRombel) {
  try {
    NA_MEMO_ = null;
    var peta = nilPetaBm_(), ujian = {}, per = nilPeriode_();
    Object.keys(peta.kelas).forEach(function(key) {
      if (key.split('|')[0] !== String(idRombel)) return;
      (peta.kelas[key] || []).forEach(function(b) { ujian[String(b.idMapel)] = String(b.idRombel); });
    });
    var daftar = [];
    ujJadwalSemua_().forEach(function(j) { if (j.idUjian && j.smt === per.smt && ujian[String(j.idMapel)]) daftar.push([j.idUjian, ujian[String(j.idMapel)], null]); });
    if (daftar.length && typeof ujsBasiBanyak_ === 'function') ujsBasiBanyak_(daftar);
    if (typeof brsKotor_ === 'function') absWbRombel_(idRombel).forEach(function(w) { brsKotor_(idRombel, w.nama); });   // v1.166.0: beranda siswa dihitung ulang
    var bmR = {};
    Object.keys(ujian).forEach(function(k) { bmR[ujian[k]] = 1; });
    if (Object.keys(bmR).length) naTutupAksesTuntas_(Object.keys(bmR));   // v1.166.0: akses yang tidak diperlukan lagi dicabut
    if (Object.keys(bmR).length) naSelesaikanAju_({ idRombelBm: Object.keys(bmR) });   // v1.188.0: pengajuan remedial yang sudah tuntas selesai
  } catch (e) { console.warn('naBasiRombel_: ' + e); }
}

// Pengajuan remedial yang siswanya sudah tuntas lewat nilai acuan (tidak perlu diputuskan lagi).
function naAjuTuntas_(a, jpeta) {
  if (!a || a['Jenis'] !== 'Remedial') return false;
  try {
    var j = (jpeta || ujJadwalPeta_())[String(a['ID Ujian'])];
    var kkm = j && j.kkm !== undefined ? j.kkm : (Number(nilAturan_().kkm) || 0);
    return naTuntas_(a['ID Ujian'], a['ID Rombel'], a['Nama Siswa'], kkm);
  } catch (e) { return false; }
}

// v1.166.0: siswa sudah tuntas menurut nilai acuan (sitting terakhir / nilai tercatat >= KKM) -> akses susulan / remedial
// dan rencana remedial yang masih terbuka tidak ditampilkan lagi di beranda & pengingat siswa.
function naSudahTuntas_(idUjian, idRombel, nama, kkm) {
  try {
    if (kkm === undefined || kkm === null || kkm === '') { var j = ujJadwalPeta_()[String(idUjian)]; kkm = j && j.kkm !== undefined ? j.kkm : nilAturan_().kkm; }
    var h = ujHasilSiswa_(idUjian, idRombel, nama);
    return !!(h.ada && h.terbaik && h.terbaik.persen >= (Number(kkm) || 0));
  } catch (e) { return false; }
}

// v1.166.0: akses susulan / remedial yang masih 'Terbuka' dicabut otomatis bila siswa sudah tuntas menurut nilai acuan
// (mis. akses dibuka lalu nilainya diinput / diunggah >= KKM). Dipanggil setelah nilai manual disimpan (rombel itu) dan
// dari pemicu belajar paling sering sekali per jam (semua rombel). idRombelBm: batasi ke rombel TH.E-Course tertentu (opsional).
function naTutupAksesTuntas_(idRombelBm) {
  var memoLama = UJS_MEMO_, n = 0;
  try {
    UJS_MEMO_ = memoLama || {};   // HASIL / AKSES cukup dibaca sekali
    var jp = ujJadwalPeta_(), cabut = [], kena = [];
    ujBaca_('AKSES').forEach(function(a) {
      if (a['Status'] !== 'Terbuka') return;
      if (idRombelBm && idRombelBm.indexOf(String(a['ID Rombel']).trim()) < 0) return;
      var j = jp[String(a['ID Ujian'])];
      if (!j) return;
      if (naSudahTuntas_(a['ID Ujian'], a['ID Rombel'], a['Nama Siswa'], j.kkm)) { cabut.push(a._baris); kena.push([a['ID Ujian'], a['ID Rombel'], a['Nama Siswa']]); }
    });
    if (cabut.length) {
      n = amuStatusAkses_(cabut, 'Dicabut') || cabut.length;
      try { ujsBasiBanyak_(kena); } catch (eB) {}
      kena.forEach(function(x) { try { brsKotor_(x[1], x[2]); } catch (eK) {} });
      try { catat_('Sistem', '-', 'Sistem', 'Cabut akses susulan/remedial (sudah tuntas)', cabut.length + ' akses: ' + kena.map(function(x) { return x[2]; }).slice(0, 20).join(', '), 'OK'); } catch (eC) {}
    }
  } catch (e) { console.warn('naTutupAksesTuntas_: ' + e); }
  finally { UJS_MEMO_ = memoLama; }
  return n;
}

// v1.188.0: pengajuan remedial (v1.188.1: juga susulan) yang masih 'Menunggu Tutor' diselesaikan otomatis bila nilai acuan
// siswa sudah >= KKM. Susulan tanpa nilai, atau nilainya di bawah KKM, tetap diputuskan tutor.
// Dipanggil tombol "Cek nilai terbaru" (Kotak Ujian), setelah nilai rombel disimpan, dan sekali per jam oleh pemicu.
// opsi: {boleh: {idMapel: true} (tanpa ini semua mapel), idRombelBm: [..], oleh: nama}. Hasil: {diperiksa, selesai: [..], sisa: [..]}.
var NA_AJU_SELESAI = 'Selesai';
function naSelesaikanAju_(opsi) {
  opsi = opsi || {};
  var memoLama = UJS_MEMO_, out = { diperiksa: 0, selesai: [], sisa: [] }, jp = ujJadwalPeta_(), tutup = [];
  try {
    UJS_MEMO_ = {};   // HASIL cukup dibaca sekali, tetapi selalu data terbaru
    ujBaca_('AJU').forEach(function(a) {
      if (['Remedial', 'Susulan'].indexOf(a['Jenis']) < 0 || a['Status'] !== 'Menunggu Tutor') return;
      if (opsi.boleh && opsi.boleh[a['ID Mapel']] !== true) return;
      if (opsi.idRombelBm && opsi.idRombelBm.indexOf(String(a['ID Rombel']).trim()) < 0) return;
      var j = jp[String(a['ID Ujian'])];
      if (!j || !(Number(j.kkm) > 0)) return;   // KKM tidak diketahui: tetap diputuskan tutor
      out.diperiksa++;
      var h = ujHasilSiswa_(a['ID Ujian'], a['ID Rombel'], a['Nama Siswa']), n = h.ada && h.terbaik ? h.terbaik.persen : null;
      var x = { id: a['ID'], jenis: a['Jenis'], nama: a['Nama Siswa'], idMapel: a['ID Mapel'], jenisUjian: a['Jenis Ujian'], nilai: n, kkm: Number(j.kkm) };
      if (n !== null && n >= x.kkm) { out.selesai.push(x); tutup.push(a); } else out.sisa.push(x);
    });
  } finally { UJS_MEMO_ = memoLama; }
  var kini = ujNow_();
  tutup.forEach(function(a, i) {
    var x = out.selesai[i], cat = 'Nilai terbaru ' + x.nilai + ' sudah memenuhi KKM ' + x.kkm + '; ' + x.jenis.toLowerCase() + ' tidak diperlukan.';
    ujUbah_('AJU', a._baris, { 'Status': NA_AJU_SELESAI, 'Tutor': opsi.oleh || 'Sistem', 'Waktu Tutor': kini, 'Catatan Tutor': cat });
    try {
      var w = sbWbSiswa_(a['ID Rombel'], a['Nama Siswa']), m = ujtPetaMapel_()[String(a['ID Mapel'])] || {};
      if (w) npKirim_('remedial_diputus', { judul: 'Pengajuan ' + x.jenis.toLowerCase() + ' selesai', isi: (m.namaMapel || 'Ujian') + ': ' + cat, aksi: 'rekap_nilai', siswa: [w.id], ref: 'remp|' + a['ID'] });
    } catch (eN) {}
  });
  if (tutup.length) {
    try { catat_('Sistem', '-', opsi.oleh || 'Sistem', 'Selesaikan pengajuan remedial/susulan (nilai sudah memenuhi KKM)', tutup.length + ' pengajuan: ' + tutup.map(function(a) { return a['Nama Siswa']; }).slice(0, 20).join(', '), 'OK'); } catch (eC) {}
  }
  return out;
}

// Tombol "Cek nilai terbaru" di Kotak Ujian. Tutor: mapel yang diampu; Admin / Kepala Sekolah / Superadmin: semua mapel.
// Tidak menunggu 2 hari karena bukan keputusan: hanya menutup pengajuan yang syaratnya memang sudah terpenuhi.
function waStafAjuCekNilai(token) {
  var p = stafDariToken_(token), semua = ['Admin', 'Kepala Sekolah', 'Superadmin'].indexOf(p.peran) >= 0;
  if (p.peran !== 'Tutor' && !semua) throw new Error('Hanya tutor pengampu, Admin, atau Kepala Sekolah yang dapat memeriksa pengajuan remedial dan susulan.');
  var kunci = kmKunciUnik_();
  kunci.waitLock(20000);
  try {
    NA_MEMO_ = null;
    var r = naSelesaikanAju_({ boleh: semua ? null : ujMapelTutor_(p), oleh: p.nama });
    return { sukses: true, diperiksa: r.diperiksa, selesai: r.selesai, sisa: r.sisa };
  } finally { kunci.releaseLock(); }
}
