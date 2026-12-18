-- Rancangan 04b: akun siswa di Supabase (mesin induk2, IndukDua.gs). Lanjutan 10_ref04.sql. Diterapkan sebagai migrasi rancangan04b_siswa.
-- Empat tabel, semua kolom teks seperti di Sheet:
--   siswa (tab Siswa; kunci turunan id = huruf kecil "ID Rombel|Nama Siswa"; Kode Akses polos seperti uj_kode, keputusan 04b-A),
--   siswa_pin (PIN Siswa; hanya hash + garam), profil_akun (Profil Akun), siswa_nonaktif (Siswa Nonaktif; kunci turunan
--   "Dinonaktifkan pada|ID Rombel|Nama Siswa").
-- RLS hidup, tertutup untuk anon/authenticated; hanya lewat RPC berahasia. Urutan baris dijaga kolom urut.
create table public.siswa (
  id text primary key check (btrim(id) <> ''),
  id_rombel text not null default '',
  nama text not null default '',
  tanggal_lahir text not null default '',
  kode_akses text not null default '',
  kontak text not null default '',
  terdaftar text not null default '',
  nisn text not null default '',
  urut bigint,
  constraint siswa_kunci check (id = lower(id_rombel || '|' || nama))
);
create table public.siswa_pin (
  kunci text primary key check (btrim(kunci) <> ''),
  nama text not null default '',
  id_rombel text not null default '',
  tanggal_lahir text not null default '',
  hash text not null default '',
  garam text not null default '',
  status text not null default '',
  tenggat text not null default '',
  dibuat text not null default '',
  diubah text not null default '',
  reset_oleh text not null default '',
  reset_waktu text not null default '',
  urut bigint
);
create table public.profil_akun (
  kunci text primary key check (btrim(kunci) <> ''),
  jenis text not null default '',
  nama text not null default '',
  email text not null default '',
  hp text not null default '',
  foto text not null default '',
  diperbarui text not null default '',
  tenggat_email text not null default '',
  urut bigint
);
create table public.siswa_nonaktif (
  id text primary key check (btrim(id) <> ''),
  dinonaktifkan text not null default '',
  oleh text not null default '',
  id_rombel text not null default '',
  nama text not null default '',
  tanggal_lahir text not null default '',
  kode_akses text not null default '',
  kontak text not null default '',
  terdaftar text not null default '',
  nisn text not null default '',
  urut bigint,
  constraint siswa_nonaktif_kunci check (id = dinonaktifkan || '|' || id_rombel || '|' || nama)
);
do $$
declare t text; k text;
begin
  for t, k in select * from (values ('siswa', 'id'), ('siswa_pin', 'kunci'), ('profil_akun', 'kunci'), ('siswa_nonaktif', 'id')) x(a, b) loop
    execute format('create sequence public.%I', t || '_urut_seq');
    execute format('revoke all on sequence public.%I from anon, authenticated', t || '_urut_seq');
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create trigger %I before insert or update on public.%I for each row execute function private.keu_urut()', t || '_urut', t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function private.induk2_jejak(%L)', t || '_jejak', t, k);
  end loop;
end $$;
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
    ('sis', 'siswa', 'id'), ('spin', 'siswa_pin', 'kunci'), ('prof', 'profil_akun', 'kunci'), ('snon', 'siswa_nonaktif', 'id')) x(n, t, k)
  where x.n = p
$$;

create or replace function private.induk2_urut() returns text[]
  language sql immutable set search_path to ''
as $$ select array['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas',
  'kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis',
  'rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw', 'sis', 'spin', 'prof', 'snon'] $$;

-- Sama dengan 10_ref04.sql; tabel 04b juga diurutkan menurut kolom urut.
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
           when t.tabel like 'keu\_%' or t.tabel like 'ref\_%' or t.tabel in ('pdm', 'pend_rombel', 'mitra', 'mitra_tawar', 'siswa', 'siswa_pin', 'profil_akun', 'siswa_nonaktif') then 'x.urut, x.' || t.kunci
           else 'x.' || t.kunci end, t.tabel) into v;
    hasil := hasil || jsonb_build_object(n, v);
  end loop;
  if p_jenis is null or 'kw' = any (p_jenis) or 'slip' = any (p_jenis) then
    hasil := hasil || jsonb_build_object('_nomor', (select coalesce(jsonb_object_agg(awalan, terakhir), '{}') from public.keu_nomor));
  end if;
  return hasil;
end $$;
