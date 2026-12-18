-- Rancangan 02d: Peran (peran kustom), Izin Peran, Tugas Tambahan di Supabase (mesin induk2, IndukDua.gs).
-- Kunci TURUNAN (tidak ada kolom ID di Sheet): dihitung Apps Script dan dijaga check di sini.
--   peran: lower(nama) · izin_peran: lower(peran)|lower(fitur) · tugas_tambahan: id_pengguna|tugas

create function private.peran_bawaan() returns text[]
  language sql immutable set search_path to ''
as $$ select array['Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Tutor', 'Front Office', 'Bendahara', 'Koordinator Unit', 'Dinas Pendidikan'] $$;

create function private.peran_bawaan_kecil() returns text[]
  language sql immutable set search_path to ''
as $$ select array(select lower(x) from unnest(private.peran_bawaan()) x) $$;

create table public.peran (
  id text primary key,
  nama text not null check (btrim(nama) <> ''),
  dasar text not null check (dasar = any (private.peran_bawaan())),
  deskripsi text not null default '',
  status text not null default 'Aktif' check (status in ('', 'Aktif', 'Nonaktif')),
  diubah_oleh text not null default '',
  diubah_pada text not null default '',
  cakupan text not null default '' check (cakupan in ('', 'semua')),
  constraint peran_kunci check (id = lower(nama)),
  constraint peran_bukan_bawaan check (lower(nama) <> all (private.peran_bawaan_kecil()))
);

create table public.izin_peran (
  id text primary key,
  peran text not null check (btrim(peran) <> '' and lower(peran) <> 'admin'),
  fitur text not null check (btrim(fitur) <> ''),
  tingkat text not null check (tingkat in ('tidak', 'lihat', 'ubah')),
  diubah_oleh text not null default '',
  diubah_pada text not null default '',
  constraint izin_peran_kunci check (id = lower(peran) || '|' || lower(fitur))
);

create table public.tugas_tambahan (
  id text primary key,
  id_pengguna text not null references public.pengguna (id) on update cascade,
  nama text not null default '',
  tugas text not null check (tugas in ('Tutor')),
  aktif boolean not null default true,
  diubah_oleh text not null default '',
  diubah_pada text not null default '',
  constraint tugas_tambahan_kunci check (id = id_pengguna || '|' || tugas)
);
create index tugas_tambahan_pengguna on public.tugas_tambahan (id_pengguna);

alter table public.peran enable row level security;
alter table public.izin_peran enable row level security;
alter table public.tugas_tambahan enable row level security;
revoke all on public.peran, public.izin_peran, public.tugas_tambahan from anon, authenticated;

create trigger peran_jejak after insert or update or delete on public.peran for each row execute function private.induk2_jejak('id');
create trigger izin_peran_jejak after insert or update or delete on public.izin_peran for each row execute function private.induk2_jejak('id');
create trigger tugas_tambahan_jejak after insert or update or delete on public.tugas_tambahan for each row execute function private.induk2_jejak('id');

create or replace function private.induk2_tabel(p text, out tabel text, out kunci text)
  language sql immutable set search_path to ''
as $$
  select x.t, x.k from (values ('program', 'program', 'kode'), ('tutor', 'tutor', 'id'), ('mapel', 'mapel', 'kode'),
    ('rombel', 'rombel', 'id'), ('enroll', 'enroll_mapel', 'id'),
    ('unit', 'unit_belajar', 'id'), ('ruang', 'ruang_belajar', 'kode'), ('pengaturan', 'pengaturan', 'id'),
    ('pengguna', 'pengguna', 'id'), ('peran', 'peran', 'id'), ('izin', 'izin_peran', 'id'), ('tugas', 'tugas_tambahan', 'id')) x(n, t, k) where x.n = p
$$;

create or replace function private.induk2_urut() returns text[]
  language sql immutable set search_path to ''
as $$ select array['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas'] $$;

create or replace function private.induk2_pesan(p_state text, p_constraint text, p_pesan text) returns text
  language sql immutable set search_path to ''
as $$
  select case
    when p_state = '23503' and p_pesan like 'update or delete on table%' then 'Data masih dipakai di tabel lain; nonaktifkan saja.'
    when p_state = '23503' and p_constraint like '%program%' then 'Program tidak ditemukan.'
    when p_state = '23503' and p_constraint like 'tugas_tambahan%' then 'Pengguna tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%tutor%' then 'Tutor tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%rombel%' then 'Rombel tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%mapel%' then 'Mapel tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%unit%' then 'Unit belajar tidak ditemukan.'
    when p_state = '23505' and p_constraint = 'enroll_mapel_aktif_unik' then 'Mapel ini sudah aktif di rombel tersebut.'
    when p_state = '23505' and p_constraint = 'unit_belajar_utama' then 'Hanya boleh satu unit utama.'
    when p_state = '23505' and p_constraint = 'pengaturan_satu' then 'Pengaturan lembaga hanya satu baris.'
    when p_state = '23505' and p_constraint = 'pengguna_nama_aktif' then 'Sudah ada pengguna aktif dengan nama yang sama. Beri pembeda (mis. tambah inisial).'
    when p_state = '23505' then 'Kode/ID sudah dipakai.'
    when p_state = '23514' and p_constraint like '%semester%' then 'Semester harus Ganjil atau Genap.'
    when p_state = '23514' and p_constraint like '%tahun_pelajaran%' then 'Tahun pelajaran harus seperti 2026/2027.'
    when p_state = '23514' and p_constraint like '%jam_%' then 'Jam harus seperti 09:00.'
    when p_state = '23514' and p_constraint like '%kode_hash%' then 'Kode akses hanya boleh disimpan sebagai hash.'
    when p_state = '23514' and p_constraint like 'pengguna_status%' then 'Status harus Aktif atau Nonaktif.'
    when p_state = '23514' and p_constraint = 'peran_bukan_bawaan' then 'Nama itu sudah dipakai peran bawaan.'
    when p_state = '23514' and p_constraint like 'peran_dasar%' then 'Pilih peran dasar.'
    when p_state = '23514' and p_constraint like 'izin_peran_peran%' then 'Peran Admin selalu penuh dan tidak dapat diubah.'
    when p_state = '23514' and p_constraint like 'izin_peran_tingkat%' then 'Tingkat izin harus tidak, lihat, atau ubah.'
    when p_state = '23514' and p_constraint like '%_kunci' then 'Kunci data tidak sesuai isinya (' || p_constraint || ').'
    when p_state = '23514' then 'Isian wajib kosong atau tidak sah (' || coalesce(p_constraint, '') || ').'
    when p_state = '23502' then 'Isian wajib kosong.'
    when p_state = '22P02' then 'Isian angka tidak sah.'
    else p_pesan end
$$;

create or replace function public.induk2_semua(p_rahasia text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object(
    'sumber', case when private.induk2_utama() then 'supabase' else 'sheet' end,
    'utama', to_jsonb(private.induk2_utama_daftar()),
    'program', coalesce((select jsonb_agg(to_jsonb(x) order by x.kode) from public.program x), '[]'),
    'tutor', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.tutor x), '[]'),
    'mapel', coalesce((select jsonb_agg(to_jsonb(x) order by x.kode) from public.mapel x), '[]'),
    'rombel', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.rombel x), '[]'),
    'enroll', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.enroll_mapel x), '[]'),
    'unit', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.unit_belajar x), '[]'),
    'ruang', coalesce((select jsonb_agg(to_jsonb(x) order by x.kode) from public.ruang_belajar x), '[]'),
    'pengaturan', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.pengaturan x), '[]'),
    'pengguna', coalesce((select jsonb_agg(to_jsonb(x) order by x.dibuat, x.id) from public.pengguna x), '[]'),
    'peran', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.peran x), '[]'),
    'izin', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.izin_peran x), '[]'),
    'tugas', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.tugas_tambahan x), '[]'));
end $$;

-- Kiriman UTUH: semua operasi berhasil atau tidak ada yang tersimpan (Simpan/Hapus Peran & Izin).
-- induk2_tulis menangani tiap operasi sendiri-sendiri; di sini satu galat membatalkan seluruh transaksi.
create function public.induk2_tulis_utuh(p_rahasia text, p_oleh text, p_item jsonb) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare hasil jsonb; v_galat text;
begin
  hasil := public.induk2_tulis(p_rahasia, p_oleh, p_item);
  select string_agg(coalesce(e ->> 'tabel', '') || ' ' || coalesce(e ->> 'id', '') || ': ' || coalesce(e ->> 'galat', 'gagal'), ' · ')
    into v_galat from jsonb_array_elements(hasil) e where not coalesce((e ->> 'ok')::boolean, false);
  if v_galat is not null then
    raise exception 'Tidak ada yang disimpan: %', v_galat using errcode = 'P0001';
  end if;
  return hasil;
end $$;
revoke all on function public.induk2_tulis_utuh(text, text, jsonb) from public;
grant execute on function public.induk2_tulis_utuh(text, text, jsonb) to anon, authenticated;
