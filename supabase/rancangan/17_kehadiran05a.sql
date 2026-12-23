-- Rancangan 05a: SESI BELAJAR, PRESENSI WB, PRESENSI KS, KODE DARURAT lewat mesin induk2. Migrasi rancangan05a_kehadiran.
create table public.khd_sesi (id text primary key check (btrim(id) <> ''), urut bigint, tanggal text not null default '', rombel text not null default '', mapel text not null default '', tutor text not null default '', kegiatan text not null default '', jenis_asesmen text not null default '', materi text not null default '', tahun_pelajaran text not null default '', semester text not null default '', dicatat_oleh text not null default '', dicatat_pada text not null default '', jadwal text not null default '', status text not null default '', jam_hadir text not null default '', keterangan text not null default '', lampiran text not null default '', unit text not null default '');
select private.ujm_siapkan('khd_sesi');
create table public.khd_presensi (id text primary key check (btrim(id) <> ''), urut bigint, jadwal text not null default '', warga_belajar text not null default '', status text not null default '', keterangan text not null default '', jam text not null default '', dicatat_oleh text not null default '', lampiran text not null default '');
select private.ujm_siapkan('khd_presensi');
create table public.khd_ks (id text primary key check (btrim(id) <> ''), urut bigint, tanggal text not null default '', jenis text not null default '', jam text not null default '', pengguna text not null default '', nama text not null default '', lat text not null default '', lng text not null default '', akurasi text not null default '', jarak text not null default '', foto text not null default '', cek_ai text not null default '', tgl_mulai text not null default '', tgl_selesai text not null default '', tujuan text not null default '', keterangan text not null default '', status text not null default '', diputus_oleh text not null default '', diputus_pada text not null default '', catatan text not null default '', dicatat_pada text not null default '');
select private.ujm_siapkan('khd_ks');
create table public.khd_kode (id text primary key check (btrim(id) <> ''), urut bigint, kode text not null default '', tutor text not null default '', nama_tutor text not null default '', tanggal text not null default '', berlaku_sampai text not null default '', dibuat_oleh text not null default '', dibuat_pada text not null default '', dipakai_oleh text not null default '', dipakai_pada text not null default '', sesi text not null default '');
select private.ujm_siapkan('khd_kode');
create index khd_presensi_jadwal on public.khd_presensi (jadwal);
create index khd_sesi_tanggal on public.khd_sesi (tanggal);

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
    ('mtr', 'mitra', 'id'), ('pmw', 'mitra_tawar', 'id'),
    ('sis', 'siswa', 'id'), ('spin', 'siswa_pin', 'kunci'), ('prof', 'profil_akun', 'kunci'), ('snon', 'siswa_nonaktif', 'id'),
    ('nil', 'nilai', 'id'), ('nu', 'nilai_unit', 'id'), ('ndis', 'nilai_dispensasi', 'id'), ('rr', 'nilai_remedial', 'id'), ('knk', 'nilai_kenaikan', 'id'),
    ('ujj', 'ujd_jadwal', 'id'), ('uja', 'ujd_aju', 'id'), ('ujp', 'ujd_perm', 'id'), ('ujk', 'ujd_akses', 'id'), ('ujh', 'ujd_hasil', 'id'),
    ('muj', 'ujm_masa', 'id'), ('slu', 'ujm_slot', 'id'), ('jun', 'ujm_unit', 'id'), ('pwu', 'ujm_pengawas', 'id'), ('twu', 'ujm_tambah', 'id'),
    ('plu', 'ujm_langgar', 'id'), ('bau', 'ujm_ba', 'id'), ('pcu', 'ujm_percobaan', 'id'), ('slj', 'ujm_soal', 'id'),
    ('sbl', 'khd_sesi', 'id'), ('pwb', 'khd_presensi', 'id'), ('pks', 'khd_ks', 'id'), ('kdd', 'khd_kode', 'id')) x(n, t, k)
  where x.n = p
$$;

create or replace function private.induk2_urut() returns text[]
  language sql immutable set search_path to ''
as $$ select array['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas',
  'kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis',
  'rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw', 'sis', 'spin', 'prof', 'snon', 'nil', 'nu', 'ndis', 'rr', 'knk',
  'ujj', 'uja', 'ujp', 'ujk', 'ujh', 'muj', 'slu', 'jun', 'pwu', 'twu', 'plu', 'bau', 'pcu', 'slj', 'sbl', 'pwb', 'pks', 'kdd'] $$;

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
           when t.tabel like 'keu\_%' or t.tabel like 'ref\_%' or t.tabel in ('pdm', 'pend_rombel', 'mitra', 'mitra_tawar', 'siswa', 'siswa_pin', 'profil_akun', 'siswa_nonaktif')
             or t.tabel like 'nilai%' or t.tabel like 'ujd\_%' or t.tabel like 'ujm\_%' or t.tabel like 'khd\_%' then 'x.urut, x.' || t.kunci
           else 'x.' || t.kunci end, t.tabel) into v;
    hasil := hasil || jsonb_build_object(n, v);
  end loop;
  if p_jenis is null or 'kw' = any (p_jenis) or 'slip' = any (p_jenis) then
    hasil := hasil || jsonb_build_object('_nomor', (select coalesce(jsonb_object_agg(awalan, terakhir), '{}') from public.keu_nomor));
  end if;
  return hasil;
end $$;

create or replace function public.induk2_impor(p_rahasia text, p_n text, p_baris jsonb, p_reset boolean default false) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare t record; v_n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_n not in ('nil', 'nu', 'ndis', 'rr', 'knk', 'ujj', 'uja', 'ujp', 'ujk', 'ujh', 'muj', 'slu', 'jun', 'pwu', 'twu', 'plu', 'bau', 'pcu', 'slj', 'sbl', 'pwb', 'pks', 'kdd') then raise exception 'jenis tidak boleh diimpor: %', p_n using errcode = 'P0001'; end if;
  if private.induk2_utama(p_n) then raise exception 'jenis % sudah utama', p_n using errcode = 'P0001'; end if;
  select * into t from private.induk2_tabel(p_n);
  perform pg_advisory_xact_lock(hashtext('induk2_impor_' || p_n));
  perform set_config('induk2.tanpa_jejak', '1', true);
  if p_reset then execute format('delete from public.%I where true', t.tabel); execute format('alter sequence public.%I restart', t.tabel || '_urut_seq'); end if;
  execute format('insert into public.%I select * from jsonb_populate_recordset(null::public.%I, $1) on conflict (id) do nothing', t.tabel, t.tabel)
    using (select coalesce(jsonb_agg(e || jsonb_build_object('urut', null)), '[]') from jsonb_array_elements(coalesce(p_baris, '[]')) e);
  get diagnostics v_n = row_count;
  return jsonb_build_object('masuk', v_n);
end $$;
