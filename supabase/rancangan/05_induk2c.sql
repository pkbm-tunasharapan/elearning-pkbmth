-- Rancangan 02c: akun staf (tab Pengguna) di Supabase (mesin induk2, IndukDua.gs, jenis 'pengguna').
-- Kode akses HANYA disimpan sebagai hash sha256(pepper:staf:id:KODE) (pepper di Apps Script). Teks biasa ditolak.
-- m_staf + private.staf_kred (staf_masuk, private.sesi) tetap diisi induk_set('staf') dari Apps Script, yang
-- mengirim seketika sesudah akun diubah (peran kustom dihitung di Apps Script).

create table public.pengguna (
  id text primary key check (btrim(id) <> ''),
  nama text not null check (btrim(nama) <> ''),
  peran text not null default '',
  kode_hash text not null default '' check (kode_hash = '' or kode_hash ~ '^[0-9a-f]{64}$'),
  kontak text not null default '',
  status text not null default 'Aktif' check (status in ('', 'Aktif', 'Nonaktif')),
  dibuat text not null default ''
);
-- nama akun yang tidak nonaktif tidak boleh kembar (sama dengan normNama_ di Apps Script)
create unique index pengguna_nama_aktif on public.pengguna (private.norm_nama(nama)) where status <> 'Nonaktif';

alter table public.pengguna enable row level security;
revoke all on public.pengguna from anon, authenticated;

-- Selalu ada minimal satu Admin aktif
create function private.pengguna_admin_jaga() returns trigger
  language plpgsql security definer set search_path to ''
as $$
begin
  if lower(btrim(old.peran)) = 'admin' and old.status <> 'Nonaktif'
     and not exists (select 1 from public.pengguna where lower(btrim(peran)) = 'admin' and status <> 'Nonaktif') then
    raise exception 'Tidak bisa: ini satu-satunya admin aktif. Tambahkan admin lain dulu.' using errcode = 'P0001';
  end if;
  return null;
end $$;
create trigger pengguna_admin_jaga after update or delete on public.pengguna for each row execute function private.pengguna_admin_jaga();

-- Riwayat tanpa hash kode (hanya tanda bahwa kode berubah)
create function private.pengguna_jejak() returns trigger
  language plpgsql security definer set search_path to ''
as $$
declare v_lama jsonb; v_baru jsonb;
begin
  if tg_op <> 'INSERT' then v_lama := to_jsonb(old) - 'kode_hash' || jsonb_build_object('ada_kode', old.kode_hash <> ''); end if;
  if tg_op <> 'DELETE' then v_baru := to_jsonb(new) - 'kode_hash' || jsonb_build_object('ada_kode', new.kode_hash <> ''); end if;
  if tg_op = 'UPDATE' then
    if old.kode_hash is distinct from new.kode_hash then v_baru := v_baru || '{"kode_diubah": true}';
    elsif v_lama = v_baru then return new; end if;
  end if;
  insert into public.induk2_riwayat (tabel, kunci, aksi, oleh, lama, baru)
  values (tg_table_name, coalesce(v_baru, v_lama) ->> 'id', lower(tg_op), coalesce(current_setting('induk2.oleh', true), ''), v_lama, v_baru);
  return coalesce(new, old);
end $$;
create trigger pengguna_jejak after insert or update or delete on public.pengguna for each row execute function private.pengguna_jejak();

create or replace function private.induk2_tabel(p text, out tabel text, out kunci text)
  language sql immutable set search_path to ''
as $$
  select x.t, x.k from (values ('program', 'program', 'kode'), ('tutor', 'tutor', 'id'), ('mapel', 'mapel', 'kode'),
    ('rombel', 'rombel', 'id'), ('enroll', 'enroll_mapel', 'id'),
    ('unit', 'unit_belajar', 'id'), ('ruang', 'ruang_belajar', 'kode'), ('pengaturan', 'pengaturan', 'id'),
    ('pengguna', 'pengguna', 'id')) x(n, t, k) where x.n = p
$$;

create or replace function private.induk2_urut() returns text[]
  language sql immutable set search_path to ''
as $$ select array['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna'] $$;

create or replace function private.induk2_pesan(p_state text, p_constraint text, p_pesan text) returns text
  language sql immutable set search_path to ''
as $$
  select case
    when p_state = '23503' and p_pesan like 'update or delete on table%' then 'Data masih dipakai di tabel lain; nonaktifkan saja.'
    when p_state = '23503' and p_constraint like '%program%' then 'Program tidak ditemukan.'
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
    -- urutan = urutan baris tab Pengguna (dibuat), agar salinan Sheet tidak teracak
    'pengguna', coalesce((select jsonb_agg(to_jsonb(x) order by x.dibuat, x.id) from public.pengguna x), '[]'));
end $$;
