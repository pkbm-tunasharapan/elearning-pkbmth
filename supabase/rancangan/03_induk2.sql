-- Rancangan 02: rombel, tutor, mapel, enroll mapel, program di Supabase.
-- Sakelar private.konfig 'induk2_sumber' = 'supabase' | (lainnya = 'sheet').
--   'sheet'   : Sheet sumber utama; Apps Script mengirim bayangan (induk2_bayangan_set) + paritas harian.
--   'supabase': Apps Script membaca induk2_semua dan menulis induk2_tulis; Sheet menjadi salinan.
-- Nama kolom = nama kunci yang dipakai Apps Script (IN2.TABEL di IndukDua.gs).

create table public.program (
  kode text primary key check (btrim(kode) <> ''),
  nama text not null default '',
  setara text not null default ''
);
create table public.tutor (
  id text primary key check (btrim(id) <> ''),
  nik text not null default '',
  nama text not null check (btrim(nama) <> ''),
  email text not null default '',
  hp text not null default '',
  aktif boolean not null default true,
  metode text not null default '',
  ewallet text not null default '',
  no_ewallet text not null default '',
  bank text not null default '',
  rekening text not null default '',
  pribadi boolean not null default true,
  atas_nama text not null default ''
);
create table public.mapel (
  kode text primary key check (btrim(kode) <> ''),
  nama text not null check (btrim(nama) <> ''),
  kelompok text not null default '',
  jenjang text not null default ''
);
create table public.rombel (
  id text primary key check (btrim(id) <> ''),
  nama text not null check (btrim(nama) <> ''),
  program text references public.program (kode) on update cascade,
  tingkat text not null default '',
  tutor text references public.tutor (id) on update cascade,
  aktif boolean not null default true
);
create table public.enroll_mapel (
  id text primary key check (btrim(id) <> ''),
  rombel text not null references public.rombel (id) on update cascade,
  mapel text not null references public.mapel (kode) on update cascade,
  tutor text references public.tutor (id) on update cascade,
  aktif boolean not null default true,
  dicatat text not null default '',
  status text not null default 'Disetujui',
  diajukan text not null default ''
);
create unique index enroll_mapel_aktif_unik on public.enroll_mapel (rombel, mapel) where aktif and status = 'Disetujui';
create index enroll_mapel_tutor on public.enroll_mapel (tutor);

create table public.induk2_riwayat (
  id bigint generated always as identity primary key,
  waktu timestamptz not null default now(),
  tabel text not null,
  kunci text not null,
  aksi text not null,
  oleh text not null default '',
  lama jsonb,
  baru jsonb
);
create index induk2_riwayat_kunci on public.induk2_riwayat (tabel, kunci, waktu desc);

create table public.induk2_paritas (
  id bigint generated always as identity primary key,
  waktu timestamptz not null default now(),
  jumlah_sheet integer not null default 0,
  jumlah_sb integer not null default 0,
  cocok integer not null default 0,
  selisih integer not null default 0,
  contoh jsonb not null default '[]'
);

alter table public.program enable row level security;
alter table public.tutor enable row level security;
alter table public.mapel enable row level security;
alter table public.rombel enable row level security;
alter table public.enroll_mapel enable row level security;
alter table public.induk2_riwayat enable row level security;
alter table public.induk2_paritas enable row level security;
revoke all on public.program, public.tutor, public.mapel, public.rombel, public.enroll_mapel, public.induk2_riwayat, public.induk2_paritas from anon, authenticated;

-- Peta nama tabel Apps Script -> tabel & kolom kunci
create function private.induk2_tabel(p text, out tabel text, out kunci text)
  language sql immutable set search_path to ''
as $$
  select x.t, x.k from (values ('program', 'program', 'kode'), ('tutor', 'tutor', 'id'), ('mapel', 'mapel', 'kode'),
    ('rombel', 'rombel', 'id'), ('enroll', 'enroll_mapel', 'id')) x(n, t, k) where x.n = p
$$;

-- Jejak perubahan (tg_argv[0] = kolom kunci; pelaku dari set_config('induk2.oleh', ...))
create function private.induk2_jejak() returns trigger
  language plpgsql security definer set search_path to ''
as $$
declare v_lama jsonb; v_baru jsonb;
begin
  if tg_op <> 'INSERT' then v_lama := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then v_baru := to_jsonb(new); end if;
  if tg_op = 'UPDATE' and v_lama = v_baru then return new; end if;
  insert into public.induk2_riwayat (tabel, kunci, aksi, oleh, lama, baru)
  values (tg_table_name, coalesce(v_baru, v_lama) ->> tg_argv[0], lower(tg_op), coalesce(current_setting('induk2.oleh', true), ''), v_lama, v_baru);
  return coalesce(new, old);
end $$;
create trigger program_jejak after insert or update or delete on public.program for each row execute function private.induk2_jejak('kode');
create trigger tutor_jejak after insert or update or delete on public.tutor for each row execute function private.induk2_jejak('id');
create trigger mapel_jejak after insert or update or delete on public.mapel for each row execute function private.induk2_jejak('kode');
create trigger rombel_jejak after insert or update or delete on public.rombel for each row execute function private.induk2_jejak('id');
create trigger enroll_mapel_jejak after insert or update or delete on public.enroll_mapel for each row execute function private.induk2_jejak('id');

create function private.induk2_utama() returns boolean
  language sql stable security definer set search_path to ''
as $$ select coalesce((select nilai from private.konfig where kunci = 'induk2_sumber'), '') = 'supabase' $$;

create function public.induk2_sumber(p_rahasia text) returns text
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return case when private.induk2_utama() then 'supabase' else 'sheet' end;
end $$;

-- Simpan satu baris (gabung dengan isi lama bila sudah ada). Kosong pada kolom relasi = null.
create function private.induk2_simpan(p_n text, p_id text, p_isi jsonb) returns void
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
  foreach v_kol in array array['program', 'tutor'] loop
    if v_rek ? v_kol and coalesce(v_rek ->> v_kol, '') = '' then v_rek := jsonb_set(v_rek, array[v_kol], 'null'); end if;
  end loop;
  select string_agg(format('%I = excluded.%I', column_name, column_name), ', ') into v_kol
    from information_schema.columns where table_schema = 'public' and table_name = t.tabel and column_name <> t.kunci;
  execute format('insert into public.%I as x select * from jsonb_populate_record(null::public.%I, $1) on conflict (%I) do update set %s'
    || ' where to_jsonb(x) is distinct from to_jsonb(excluded)', t.tabel, t.tabel, t.kunci, v_kol) using v_rek;
end $$;

create function private.induk2_pesan(p_state text, p_constraint text, p_pesan text) returns text
  language sql immutable set search_path to ''
as $$
  select case
    when p_state = '23503' and p_pesan like 'update or delete on table%' then 'Data masih dipakai di tabel lain; nonaktifkan saja.'
    when p_state = '23503' and p_constraint like '%program%' then 'Program tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%tutor%' then 'Tutor tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%rombel%' then 'Rombel tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%mapel%' then 'Mapel tidak ditemukan.'
    when p_state = '23505' and p_constraint = 'enroll_mapel_aktif_unik' then 'Mapel ini sudah aktif di rombel tersebut.'
    when p_state = '23505' then 'Kode/ID sudah dipakai.'
    when p_state = '23514' then 'Isian wajib kosong atau tidak sah (' || coalesce(p_constraint, '') || ').'
    when p_state = '23502' then 'Isian wajib kosong.'
    else p_pesan end
$$;

-- Tulis: p_item = [{tabel, aksi:'simpan'|'hapus', id, isi}] -> [{ok, tabel, id, galat?}] (tiap operasi berdiri sendiri)
create function public.induk2_tulis(p_rahasia text, p_oleh text, p_item jsonb) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare op jsonb; hasil jsonb := '[]'; t record; v_id text; v_state text; v_con text; v_msg text; v_n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext('induk2_tulis'));
  perform set_config('induk2.oleh', left(coalesce(p_oleh, ''), 100), true);
  for op in select * from jsonb_array_elements(coalesce(p_item, '[]')) loop
    v_id := nullif(btrim(coalesce(op ->> 'id', '')), '');
    begin
      select * into t from private.induk2_tabel(op ->> 'tabel');
      if t.tabel is null then raise exception 'tabel tidak dikenal' using errcode = 'P0001'; end if;
      if v_id is null then raise exception 'ID kosong' using errcode = 'P0001'; end if;
      if op ->> 'aksi' = 'simpan' then
        perform private.induk2_simpan(op ->> 'tabel', v_id, coalesce(op -> 'isi', '{}'));
      elsif op ->> 'aksi' = 'hapus' then
        execute format('delete from public.%I where %I = $1', t.tabel, t.kunci) using v_id;
        get diagnostics v_n = row_count;
      else raise exception 'aksi tidak dikenal' using errcode = 'P0001';
      end if;
      hasil := hasil || jsonb_build_array(jsonb_build_object('ok', true, 'tabel', op ->> 'tabel', 'id', v_id));
    exception when others then
      get stacked diagnostics v_state = returned_sqlstate, v_con = constraint_name, v_msg = message_text;
      hasil := hasil || jsonb_build_array(jsonb_build_object('ok', false, 'tabel', op ->> 'tabel', 'id', v_id,
        'galat', private.induk2_pesan(v_state, v_con, v_msg)));
    end;
  end loop;
  return hasil;
end $$;

-- Semua isi (untuk tabel maya Apps Script, salinan Sheet, dan paritas)
create function public.induk2_semua(p_rahasia text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object(
    'sumber', case when private.induk2_utama() then 'supabase' else 'sheet' end,
    'program', coalesce((select jsonb_agg(to_jsonb(x) order by x.kode) from public.program x), '[]'),
    'tutor', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.tutor x), '[]'),
    'mapel', coalesce((select jsonb_agg(to_jsonb(x) order by x.kode) from public.mapel x), '[]'),
    'rombel', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.rombel x), '[]'),
    'enroll', coalesce((select jsonb_agg(to_jsonb(x) order by x.id) from public.enroll_mapel x), '[]'));
end $$;

-- Bayangan (selama Sheet utama): isi Sheet menggantikan isi Supabase. Baris yang melanggar aturan dilewati + dilaporkan.
-- Pengaman: tabel yang isinya kurang dari separuh isi Supabase tidak diproses (kiriman tidak lengkap).
create function public.induk2_bayangan_set(p_rahasia text, p_data jsonb) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare n text; t record; r jsonb; v_id text; galat jsonb := '[]'; jumlah jsonb := '{}'; v_ada int; v_kirim int;
  v_state text; v_con text; v_msg text; dilewati text[] := '{}';
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if private.induk2_utama() then return jsonb_build_object('utama', true); end if;
  perform pg_advisory_xact_lock(hashtext('induk2_tulis'));
  perform set_config('induk2.oleh', 'Bayangan Sheet', true);
  foreach n in array array['program', 'tutor', 'mapel', 'rombel', 'enroll'] loop
    select * into t from private.induk2_tabel(n);
    execute format('select count(*) from public.%I', t.tabel) into v_ada;
    v_kirim := jsonb_array_length(coalesce(p_data -> n, '[]'));
    if v_ada >= 10 and v_kirim < v_ada / 2 then dilewati := dilewati || n; continue; end if;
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
  -- yang tidak ada lagi di Sheet: hapus (anak dulu)
  foreach n in array array['enroll', 'rombel', 'mapel', 'tutor', 'program'] loop
    if n = any (dilewati) then continue; end if;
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

create function public.induk2_paritas_catat(p_rahasia text, p_isi jsonb) returns bigint
  language plpgsql security definer set search_path to ''
as $$
declare v bigint;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.induk2_paritas (jumlah_sheet, jumlah_sb, cocok, selisih, contoh)
  values (coalesce((p_isi ->> 'jumlahSheet')::int, 0), coalesce((p_isi ->> 'jumlahSb')::int, 0), coalesce((p_isi ->> 'cocok')::int, 0),
    coalesce((p_isi ->> 'selisih')::int, 0), coalesce(p_isi -> 'contoh', '[]'))
  returning id into v;
  delete from public.induk2_paritas where waktu < now() - interval '90 days';
  return v;
end $$;

revoke all on function public.induk2_sumber(text), public.induk2_tulis(text, text, jsonb), public.induk2_semua(text),
  public.induk2_bayangan_set(text, jsonb), public.induk2_paritas_catat(text, jsonb) from public;
grant execute on function public.induk2_sumber(text), public.induk2_tulis(text, text, jsonb), public.induk2_semua(text),
  public.induk2_bayangan_set(text, jsonb), public.induk2_paritas_catat(text, jsonb) to anon, authenticated;

-- Saat sakelar hidup: simpan/nonaktif Data Induk untuk tabel ini lewat Apps Script (jalur yang menulis ke Supabase)
do $$
declare d text;
begin
  select pg_get_functiondef('public.ind_staf_simpan(text,text,jsonb)'::regprocedure) into d;
  if position('if p_tabel = ''wb'' and private.wb_utama() then return lama; end if;' in d) = 0 then raise exception 'pola ind_staf_simpan tidak ditemukan'; end if;
  d := replace(d, 'if p_tabel = ''wb'' and private.wb_utama() then return lama; end if;',
    'if p_tabel = ''wb'' and private.wb_utama() then return lama; end if;
  if p_tabel in (''rombel'', ''tutor'', ''mapel'', ''enroll'') and private.induk2_utama() then return lama; end if;');
  execute d;
  select pg_get_functiondef('public.ind_staf_nonaktif(text,text,text)'::regprocedure) into d;
  if position('if p_tabel = ''wb'' and private.wb_utama() then return lama; end if;' in d) = 0 then raise exception 'pola ind_staf_nonaktif tidak ditemukan'; end if;
  d := replace(d, 'if p_tabel = ''wb'' and private.wb_utama() then return lama; end if;',
    'if p_tabel = ''wb'' and private.wb_utama() then return lama; end if;
  if p_tabel in (''rombel'', ''tutor'', ''mapel'', ''enroll'') and private.induk2_utama() then return lama; end if;');
  execute d;
end $$;
