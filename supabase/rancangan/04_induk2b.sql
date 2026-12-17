-- Rancangan 02b: unit belajar, ruang belajar, pengaturan lembaga di Supabase (mesin induk2, IndukDua.gs).
-- Sakelar per tabel: private.konfig 'induk2_sumber_tabel' = daftar jenis yang sudah utama (dipisah koma),
-- berlaku hanya bila sakelar 'induk2_sumber' = 'supabase'. Tanpa baris itu: lima tabel Rancangan 02.
-- Jenis baru masuk daftar setelah bayangannya selisih 0.

create table public.unit_belajar (
  id text primary key check (btrim(id) <> ''),
  nama text not null check (btrim(nama) <> ''),
  alamat text not null default '',
  keterangan text not null default '',
  aktif boolean not null default true,
  diubah_oleh text not null default '',
  diubah_pada text not null default '',
  koordinator text not null default '',   -- ID pengguna dipisah koma (pengguna belum di Supabase)
  utama boolean not null default false
);
create unique index unit_belajar_utama on public.unit_belajar ((true)) where utama;

create table public.ruang_belajar (
  kode text primary key check (btrim(kode) <> ''),
  nama text not null check (btrim(nama) <> ''),
  unit text not null references public.unit_belajar (id) on update cascade,
  kapasitas integer check (kapasitas >= 0),
  keterangan text not null default '',
  aktif boolean not null default true
);
create index ruang_belajar_unit on public.ruang_belajar (unit);

create table public.pengaturan (
  id text primary key check (btrim(id) <> ''),
  nama_lembaga text not null default '',
  npsn text not null default '',
  alamat text not null default '',
  kepala_pkbm text not null default '',
  tahun_pelajaran text not null default '' check (tahun_pelajaran = '' or tahun_pelajaran ~ '^\d{4}/\d{4}$'),
  semester text not null default '' check (semester in ('', 'Ganjil', 'Genap')),
  logo text not null default '',          -- berkas tetap di Google Drive
  honor_per_hadir integer check (honor_per_hadir >= 0),
  kode_buka text not null default '',
  jam_buka text not null default '' check (jam_buka = '' or jam_buka ~ '^([01]\d|2[0-3]):[0-5]\d$'),
  jam_tutup text not null default '' check (jam_tutup = '' or jam_tutup ~ '^([01]\d|2[0-3]):[0-5]\d$'),
  absensi_aktif boolean not null default true,
  nama_yayasan text not null default '',
  kop_kwitansi text not null default '',
  logo_kop text not null default '',      -- ID berkas Google Drive
  no_wa text not null default ''
);
create unique index pengaturan_satu on public.pengaturan ((true));

alter table public.unit_belajar enable row level security;
alter table public.ruang_belajar enable row level security;
alter table public.pengaturan enable row level security;
revoke all on public.unit_belajar, public.ruang_belajar, public.pengaturan from anon, authenticated;

create trigger unit_belajar_jejak after insert or update or delete on public.unit_belajar for each row execute function private.induk2_jejak('id');
create trigger ruang_belajar_jejak after insert or update or delete on public.ruang_belajar for each row execute function private.induk2_jejak('kode');
create trigger pengaturan_jejak after insert or update or delete on public.pengaturan for each row execute function private.induk2_jejak('id');

create or replace function private.induk2_tabel(p text, out tabel text, out kunci text)
  language sql immutable set search_path to ''
as $$
  select x.t, x.k from (values ('program', 'program', 'kode'), ('tutor', 'tutor', 'id'), ('mapel', 'mapel', 'kode'),
    ('rombel', 'rombel', 'id'), ('enroll', 'enroll_mapel', 'id'),
    ('unit', 'unit_belajar', 'id'), ('ruang', 'ruang_belajar', 'kode'), ('pengaturan', 'pengaturan', 'id')) x(n, t, k) where x.n = p
$$;

-- Urutan induk -> anak
create function private.induk2_urut() returns text[]
  language sql immutable set search_path to ''
as $$ select array['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan'] $$;

-- Daftar jenis yang utama (kosong bila sakelar induk2_sumber mati)
create function private.induk2_utama_daftar() returns text[]
  language sql stable security definer set search_path to ''
as $$
  select case when not private.induk2_utama() then '{}'::text[]
    else array(select btrim(x) from unnest(string_to_array(coalesce((select nilai from private.konfig where kunci = 'induk2_sumber_tabel'),
      'program,tutor,mapel,rombel,enroll'), ',')) x where btrim(x) <> '') end
$$;
create function private.induk2_utama(p text) returns boolean
  language sql stable security definer set search_path to ''
as $$ select coalesce(p, '') = any (private.induk2_utama_daftar()) $$;

insert into private.konfig (kunci, nilai) values ('induk2_sumber_tabel', 'program,tutor,mapel,rombel,enroll') on conflict (kunci) do nothing;

-- Mode untuk Apps Script: {sumber, utama: [jenis]}
create function public.induk2_mode(p_rahasia text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object('sumber', case when private.induk2_utama() then 'supabase' else 'sheet' end,
    'utama', to_jsonb(private.induk2_utama_daftar()));
end $$;

-- Simpan: kosong pada kolom yang boleh null (relasi opsional, angka) = null; unit utama baru melepas utama lama.
create or replace function private.induk2_simpan(p_n text, p_id text, p_isi jsonb) returns void
  language plpgsql security definer set search_path to ''
as $$
declare t record; v_lama jsonb; v_rek jsonb; v_kol text; v_bawaan jsonb;
begin
  select * into t from private.induk2_tabel(p_n);
  if t.tabel is null then raise exception 'tabel tidak dikenal: %', p_n using errcode = 'P0001'; end if;
  execute format('select to_jsonb(x) from public.%I x where %I = $1', t.tabel, t.kunci) into v_lama using p_id;
  if v_lama is null then   -- baris baru: kolom yang tidak dikirim memakai nilai bawaan kolom
    select coalesce(jsonb_object_agg(column_name, case when data_type = 'boolean' then to_jsonb(coalesce(column_default, 'true')::boolean)
        else to_jsonb(coalesce(substring(column_default from '^''(.*)''::text$'), '')) end), '{}')
      into v_bawaan
      from information_schema.columns where table_schema = 'public' and table_name = t.tabel and is_nullable = 'NO';
  end if;
  v_rek := coalesce(v_lama, v_bawaan, '{}') || coalesce(p_isi, '{}') || jsonb_build_object(t.kunci, p_id);
  for v_kol in select column_name from information_schema.columns where table_schema = 'public' and table_name = t.tabel and is_nullable = 'YES' loop
    if v_rek ? v_kol and coalesce(v_rek ->> v_kol, '') = '' then v_rek := jsonb_set(v_rek, array[v_kol], 'null'); end if;
  end loop;
  if p_n = 'unit' and coalesce((v_rek ->> 'utama')::boolean, false) then
    update public.unit_belajar set utama = false where utama and id <> p_id;
  end if;
  select string_agg(format('%I = excluded.%I', column_name, column_name), ', ') into v_kol
    from information_schema.columns where table_schema = 'public' and table_name = t.tabel and column_name <> t.kunci;
  execute format('insert into public.%I as x select * from jsonb_populate_record(null::public.%I, $1) on conflict (%I) do update set %s'
    || ' where to_jsonb(x) is distinct from to_jsonb(excluded)', t.tabel, t.tabel, t.kunci, v_kol) using v_rek;
end $$;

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
    when p_state = '23505' then 'Kode/ID sudah dipakai.'
    when p_state = '23514' and p_constraint like '%semester%' then 'Semester harus Ganjil atau Genap.'
    when p_state = '23514' and p_constraint like '%tahun_pelajaran%' then 'Tahun pelajaran harus seperti 2026/2027.'
    when p_state = '23514' and p_constraint like '%jam_%' then 'Jam harus seperti 09:00.'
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
    'pengaturan', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.pengaturan x), '[]'));
end $$;

-- Bayangan: hanya jenis yang ADA di kiriman dan BELUM utama. Jenis yang tidak dikirim tidak disentuh.
create or replace function public.induk2_bayangan_set(p_rahasia text, p_data jsonb) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare n text; t record; r jsonb; v_id text; galat jsonb := '[]'; jumlah jsonb := '{}'; v_ada int; v_kirim int;
  v_state text; v_con text; v_msg text; dilewati text[] := '{}'; proses text[] := '{}'; v_utama int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext('induk2_tulis'));
  perform set_config('induk2.oleh', 'Bayangan Sheet', true);
  foreach n in array private.induk2_urut() loop
    if not (coalesce(p_data, '{}') ? n) then continue; end if;
    if private.induk2_utama(n) then v_utama := v_utama + 1; continue; end if;
    select * into t from private.induk2_tabel(n);
    execute format('select count(*) from public.%I', t.tabel) into v_ada;
    v_kirim := jsonb_array_length(coalesce(p_data -> n, '[]'));
    if v_ada >= 10 and v_kirim < v_ada / 2 then dilewati := dilewati || n; continue; end if;
    proses := proses || n;
    for r in select * from jsonb_array_elements(coalesce(p_data -> n, '[]')) loop
      v_id := nullif(btrim(coalesce(r ->> t.kunci, '')), '');
      begin
        if v_id is null then raise exception 'ID kosong' using errcode = 'P0001'; end if;
        perform private.induk2_simpan(n, v_id, r);
      exception when others then
        get stacked diagnostics v_state = returned_sqlstate, v_con = constraint_name, v_msg = message_text;
        galat := galat || jsonb_build_array(jsonb_build_object('tabel', n, 'id', v_id, 'nama', r ->> 'nama', 'galat', private.induk2_pesan(v_state, v_con, v_msg)));
      end;
    end loop;
    jumlah := jumlah || jsonb_build_object(n, v_kirim);
  end loop;
  if v_utama > 0 and cardinality(proses) = 0 and cardinality(dilewati) = 0 then return jsonb_build_object('utama', true); end if;
  -- yang tidak ada lagi di Sheet: hapus (anak dulu)
  foreach n in array array(select x from unnest(private.induk2_urut()) with ordinality u(x, i) order by i desc) loop
    if not (n = any (proses)) then continue; end if;
    select * into t from private.induk2_tabel(n);
    for v_id in execute format('select %I from public.%I x where not exists (select 1 from jsonb_array_elements($1) e where e ->> %L = x.%I)',
        t.kunci, t.tabel, t.kunci, t.kunci) using coalesce(p_data -> n, '[]') loop
      begin
        execute format('delete from public.%I where %I = $1', t.tabel, t.kunci) using v_id;
      exception when others then
        get stacked diagnostics v_state = returned_sqlstate, v_con = constraint_name, v_msg = message_text;
        galat := galat || jsonb_build_array(jsonb_build_object('tabel', n, 'id', v_id, 'galat', 'tidak bisa dihapus: ' || private.induk2_pesan(v_state, v_con, v_msg)));
      end;
    end loop;
  end loop;
  return jsonb_build_object('jumlah', jumlah, 'galat', galat, 'dilewati', to_jsonb(dilewati));
end $$;

revoke all on function public.induk2_mode(text) from public;
grant execute on function public.induk2_mode(text) to anon, authenticated;

-- Simpan/nonaktif Data Induk (jalur ind_staf_*) dialihkan ke Apps Script untuk setiap jenis yang utama.
do $$
declare d text; pola constant text := 'if p_tabel in (''rombel'', ''tutor'', ''mapel'', ''enroll'') and private.induk2_utama() then return lama; end if;';
begin
  select pg_get_functiondef('public.ind_staf_simpan(text,text,jsonb)'::regprocedure) into d;
  if position(pola in d) = 0 then raise exception 'pola ind_staf_simpan tidak ditemukan'; end if;
  execute replace(d, pola, 'if private.induk2_utama(p_tabel) then return lama; end if;');
  select pg_get_functiondef('public.ind_staf_nonaktif(text,text,text)'::regprocedure) into d;
  if position(pola in d) = 0 then raise exception 'pola ind_staf_nonaktif tidak ditemukan'; end if;
  execute replace(d, pola, 'if private.induk2_utama(p_tabel) then return lama; end if;');
end $$;
