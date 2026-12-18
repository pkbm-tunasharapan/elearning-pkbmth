-- Rancangan 04: referral & pendaftaran di Supabase (mesin induk2, IndukDua.gs). Lanjutan 08_keu03b.sql / 09_keu03c.sql. Diterapkan sebagai migrasi rancangan04_ref (18 Des 2026).
-- Sepuluh tabel, semua kolom teks seperti di Sheet (rfBaca_/pdmBaca_/mtrBaca_ membaca teks):
--   ref_daftar (REFERRAL DAFTAR), ref_saldo, ref_tarik, ref_promotor, ref_notif (kunci turunan WAKTU MS|KUNCI), ref_kode,
--   pdm (PENDAFTARAN MANDIRI), pend_rombel (Pendaftaran Rombel), mitra (MITRA PROMOTOR: SALT + hash PIN apa adanya),
--   mitra_tawar (PENAWARAN MITRA).
-- Data pribadi (NIK, rekening, hash PIN): RLS hidup, tertutup untuk anon/authenticated; hanya lewat RPC berahasia.
-- Urutan baris dijaga kolom urut (sama dengan keu_*), sehingga salinan Sheet dan pembaca lama melihat urutan yang sama.

create table public.ref_daftar (
  id text primary key check (btrim(id) <> ''),
  waktu text not null default '',
  promotor_kunci text not null default '',
  promotor_nama text not null default '',
  promotor_peran text not null default '',
  promotor_info text not null default '',
  nama text not null default '',
  nik text not null default '',
  program text not null default '',
  hp text not null default '',
  data text not null default '',
  berkas text not null default '',
  status_berkas text not null default '',
  catatan_berkas text not null default '',
  verif_berkas_oleh text not null default '',
  verif_berkas_pada text not null default '',
  metode_bayar text not null default '',
  bukti_bayar text not null default '',
  status_bayar text not null default '',
  catatan_bayar text not null default '',
  verif_bayar_oleh text not null default '',
  verif_bayar_pada text not null default '',
  jumlah_bayar text not null default '',
  id_wb text not null default '',
  cashback text not null default '',
  order_gateway text not null default '',
  diperbarui text not null default '',
  id_transaksi text not null default '',
  id_trx_kembali text not null default '',
  sumber text not null default '',
  kode_promotor text not null default '',
  kode_status text not null default '',
  email text not null default '',
  kelas_tujuan text not null default '',
  tahap text not null default '',
  biaya_daftar text not null default '',
  biaya_pendidikan text not null default '',
  wajib_pendidikan text not null default '',
  jadwal_pendidikan text not null default '',
  catatan_promotor text not null default '',
  ttd_promotor text not null default '',
  ditinjau_pada text not null default '',
  putusan_oleh text not null default '',
  putusan_pada text not null default '',
  catatan_putusan text not null default '',
  id_tag_daftar text not null default '',
  id_tag_pendidikan text not null default '',
  konfirmasi text not null default '',
  dokumen text not null default '',
  saldo_dikredit text not null default '',
  kelas_awal text not null default '',
  alasan_kelas text not null default '',
  urut bigint
);

create table public.ref_saldo (
  id text primary key check (btrim(id) <> ''),
  waktu text not null default '',
  promotor_kunci text not null default '',
  promotor_nama text not null default '',
  jenis text not null default '',
  jumlah text not null default '',
  ref text not null default '',
  keterangan text not null default '',
  urut bigint
);

create table public.ref_tarik (
  id text primary key check (btrim(id) <> ''),
  waktu text not null default '',
  promotor_kunci text not null default '',
  promotor_nama text not null default '',
  promotor_peran text not null default '',
  jumlah text not null default '',
  rekening text not null default '',
  status text not null default '',
  diproses_oleh text not null default '',
  diproses_pada text not null default '',
  bukti text not null default '',
  catatan text not null default '',
  id_transaksi text not null default '',
  disetujui_oleh text not null default '',
  disetujui_pada text not null default '',
  urut bigint
);

create table public.ref_promotor (
  kunci text primary key check (btrim(kunci) <> ''),
  nama text not null default '',
  peran text not null default '',
  metode text not null default '',
  bank text not null default '',
  nomor text not null default '',
  atas_nama text not null default '',
  hp text not null default '',
  diperbarui text not null default '',
  urut bigint
);

create table public.ref_notif (
  id text primary key check (btrim(id) <> ''),
  waktu_ms text not null default '',
  kunci text not null default '',
  judul text not null default '',
  pesan text not null default '',
  urut bigint,
  constraint ref_notif_kunci check (id = waktu_ms || '|' || kunci)
);

create table public.ref_kode (
  kode text primary key check (btrim(kode) <> ''),
  promotor_kunci text not null default '',
  nama text not null default '',
  peran text not null default '',
  dibuat text not null default '',
  urut bigint
);

create table public.pdm (
  id text primary key check (btrim(id) <> ''),
  waktu text not null default '',
  nama text not null default '',
  tanggal_lahir text not null default '',
  email text not null default '',
  id_rombel text not null default '',
  nama_rombel text not null default '',
  nisn text not null default '',
  status text not null default '',
  diputus_oleh text not null default '',
  diputus_pada text not null default '',
  catatan text not null default '',
  id_wb text not null default '',
  urut bigint
);

create table public.pend_rombel (
  id_rombel text primary key check (btrim(id_rombel) <> ''),
  nama_rombel text not null default '',
  status text not null default '',
  diperbarui text not null default '',
  urut bigint
);

create table public.mitra (
  id text primary key check (btrim(id) <> ''),
  waktu text not null default '',
  nama text not null default '',
  hp text not null default '',
  email text not null default '',
  nik text not null default '',
  alamat text not null default '',
  pekerjaan text not null default '',
  info text not null default '',
  ktp text not null default '',
  foto text not null default '',
  ttd text not null default '',
  bank text not null default '',
  nomor text not null default '',
  atas_nama text not null default '',
  status text not null default '',
  salt text not null default '',
  pin text not null default '',
  catatan text not null default '',
  diproses_oleh text not null default '',
  diproses_pada text not null default '',
  terakhir_masuk text not null default '',
  jenis text not null default '',
  sandi_awal text not null default '',
  id_penawaran text not null default '',
  urut bigint
);

create table public.mitra_tawar (
  id text primary key check (btrim(id) <> ''),
  nomor text not null default '',
  waktu text not null default '',
  jenis_lembaga text not null default '',
  nama_lembaga text not null default '',
  legalitas text not null default '',
  alamat text not null default '',
  pimpinan text not null default '',
  jabatan text not null default '',
  email text not null default '',
  hp text not null default '',
  masa text not null default '',
  catatan text not null default '',
  skema text not null default '',
  status text not null default '',
  berkas text not null default '',
  dibuat_oleh text not null default '',
  peran text not null default '',
  keterangan text not null default '',
  mou_sah text not null default '',
  tanggal_sah text not null default '',
  cara_setuju text not null default '',
  urut bigint
);

do $$
declare t text; k text;
begin
  for t, k in select * from (values ('ref_daftar', 'id'), ('ref_saldo', 'id'), ('ref_tarik', 'id'), ('ref_promotor', 'kunci'), ('ref_notif', 'id'),
      ('ref_kode', 'kode'), ('pdm', 'id'), ('pend_rombel', 'id_rombel'), ('mitra', 'id'), ('mitra_tawar', 'id')) x(a, b) loop
    execute format('create sequence public.%I', t || '_urut_seq');
    execute format('revoke all on sequence public.%I from anon, authenticated', t || '_urut_seq');
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create trigger %I before insert or update on public.%I for each row execute function private.keu_urut()', t || '_urut', t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function private.induk2_jejak(%L)', t || '_jejak', t, k);
  end loop;
end $$;

-- K2 (keu_tampil) memakai data REFERRAL DAFTAR -> ubahan menandai tampilan basi (lihat 09_keu03c.sql).
create trigger keu_tandai after insert or update or delete on public.ref_daftar for each row execute function private.keu_tandai('kotor');

create or replace function private.induk2_tabel(p text, out tabel text, out kunci text)
  language sql immutable set search_path to ''
as $$
  select x.t, x.k from (values ('program', 'program', 'kode'), ('tutor', 'tutor', 'id'), ('mapel', 'mapel', 'kode'),
    ('rombel', 'rombel', 'id'), ('enroll', 'enroll_mapel', 'id'),
    ('unit', 'unit_belajar', 'id'), ('ruang', 'ruang_belajar', 'kode'), ('pengaturan', 'pengaturan', 'id'),
    ('pengguna', 'pengguna', 'id'), ('peran', 'peran', 'id'), ('izin', 'izin_peran', 'id'), ('tugas', 'tugas_tambahan', 'id'),
    ('kat', 'keu_kat', 'kode'), ('tag', 'keu_tag', 'id'), ('ker', 'keu_ker', 'id'), ('tf', 'keu_tf', 'id'), ('trx', 'keu_trx', 'id'),
    ('hon', 'keu_hon', 'id'), ('hbyr', 'keu_hon_bayar', 'id'), ('slip', 'keu_slip', 'nomor'), ('kw', 'keu_kw', 'nomor'),
    ('va', 'keu_va', 'id'), ('gw', 'keu_gw', 'invoice'), ('aqr', 'keu_aqr', 'id_wb'), ('bs', 'keu_bs', 'id'), ('dis', 'keu_dis', 'id'),
    ('rfd', 'ref_daftar', 'id'), ('rfs', 'ref_saldo', 'id'), ('rft', 'ref_tarik', 'id'), ('rfp', 'ref_promotor', 'kunci'),
    ('rfn', 'ref_notif', 'id'), ('rfk', 'ref_kode', 'kode'), ('pdm', 'pdm', 'id'), ('prb', 'pend_rombel', 'id_rombel'),
    ('mtr', 'mitra', 'id'), ('pmw', 'mitra_tawar', 'id')) x(n, t, k)
  where x.n = p
$$;

create or replace function private.induk2_urut() returns text[]
  language sql immutable set search_path to ''
as $$ select array['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas',
  'kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis',
  'rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw'] $$;

-- Sama dengan 08_keu03b.sql; tabel 04 juga diurutkan menurut kolom urut.
create or replace function public.induk2_semua(p_rahasia text, p_jenis text[] default null) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare hasil jsonb; n text; t record; v jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  hasil := jsonb_build_object('sumber', case when private.induk2_utama() then 'supabase' else 'sheet' end,
    'utama', to_jsonb(private.induk2_utama_daftar()));
  foreach n in array private.induk2_urut() loop
    if p_jenis is not null and not (n = any (p_jenis)) then continue; end if;
    select * into t from private.induk2_tabel(n);
    execute format('select coalesce(jsonb_agg(to_jsonb(x) order by %s), ''[]'') from public.%I x',
      case when n = 'pengguna' then 'x.dibuat, x.id'
           when t.tabel like 'keu\_%' or t.tabel like 'ref\_%' or t.tabel in ('pdm', 'pend_rombel', 'mitra', 'mitra_tawar') then 'x.urut, x.' || t.kunci
           else 'x.' || t.kunci end, t.tabel) into v;
    hasil := hasil || jsonb_build_object(n, v);
  end loop;
  if p_jenis is null or 'kw' = any (p_jenis) or 'slip' = any (p_jenis) then
    hasil := hasil || jsonb_build_object('_nomor', (select coalesce(jsonb_object_agg(awalan, terakhir), '{}') from public.keu_nomor));
  end if;
  return hasil;
end $$;
