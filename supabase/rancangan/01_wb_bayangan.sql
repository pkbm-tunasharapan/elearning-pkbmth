-- Rancangan 01 Tahap 1 (bayangan): Data Induk warga belajar di Supabase.
-- Spreadsheet MASIH sumber utama. Apps Script menyalin isi WARGA BELAJAR + BIODATA WB ke tabel ini
-- (wb_bayangan_set), lalu tiap hari membandingkan hasil baca Supabase dengan Sheet (wb_semua + wb_paritas_catat).
-- Aplikasi belum membaca / menulis tabel ini. Aturan (unik NIK/NISN, format) sudah berlaku: baris yang
-- melanggar tidak masuk dan dilaporkan.

create table public.wb (
  id text primary key check (id ~ '^WB-[A-Za-z0-9]{4,32}$'),
  nisn text not null default '' check (nisn = '' or nisn ~ '^\d{10}$'),
  nik text not null default '' check (nik = '' or nik ~ '^\d{16}$'),
  nama text not null check (btrim(nama) <> ''),
  kunci_nama text generated always as (regexp_replace(lower(nama), '[^a-z]', '', 'g')) stored,
  jk text not null default '' check (jk in ('', 'L', 'P')),
  tempat_lahir text not null default '',
  tgl_lahir date,
  id_rombel text not null default '',
  no_hp text not null default '',
  email text not null default '',
  status text not null default 'Aktif' check (status in ('Aktif', 'Calon', 'Nonaktif', 'Lulus', 'Keluar')),
  keterangan text not null default '',
  versi integer not null default 1,
  dibuat timestamptz not null default now(),
  diubah timestamptz not null default now(),
  diubah_oleh text not null default ''
);
create unique index wb_nik_unik on public.wb (nik) where nik <> '';
create unique index wb_nisn_unik on public.wb (nisn) where nisn <> '';
create index wb_nama_tgl on public.wb (kunci_nama, tgl_lahir);
create index wb_rombel on public.wb (id_rombel);

create table public.wb_biodata (
  id_wb text primary key references public.wb (id) on update cascade on delete cascade,
  nama text not null default '', agama text not null default '', alamat text not null default '',
  rt text not null default '', rw text not null default '', dusun text not null default '',
  kelurahan text not null default '', kecamatan text not null default '', kode_pos text not null default '',
  hp text not null default '', anak_ke text not null default '', sekolah_asal text not null default '',
  nama_ayah text not null default '', pekerjaan_ayah text not null default '',
  nama_ibu text not null default '', pekerjaan_ibu text not null default '',
  nama_wali text not null default '', pekerjaan_wali text not null default '',
  diperbarui text not null default '',
  diubah timestamptz not null default now()
);

create table public.wb_riwayat (
  id bigint generated always as identity primary key,
  waktu timestamptz not null default now(),
  id_wb text not null,
  tabel text not null,
  aksi text not null,
  oleh text not null default '',
  lama jsonb,
  baru jsonb
);
create index wb_riwayat_wb on public.wb_riwayat (id_wb, waktu desc);

create table public.wb_paritas (
  id bigint generated always as identity primary key,
  waktu timestamptz not null default now(),
  jumlah_sheet integer not null default 0,
  jumlah_sb integer not null default 0,
  cocok integer not null default 0,
  selisih integer not null default 0,
  contoh jsonb not null default '[]',
  galat jsonb not null default '[]'
);

alter table public.wb enable row level security;
alter table public.wb_biodata enable row level security;
alter table public.wb_riwayat enable row level security;
alter table public.wb_paritas enable row level security;
revoke all on public.wb, public.wb_biodata, public.wb_riwayat, public.wb_paritas from anon, authenticated;

-- Jejak perubahan (siapa: set_config('wb.oleh', ...) di dalam RPC)
create function private.wb_jejak() returns trigger
  language plpgsql security definer set search_path to ''
as $$
declare v_id text; v_lama jsonb; v_baru jsonb;
begin
  if tg_op = 'DELETE' then v_lama := to_jsonb(old); v_id := coalesce(v_lama ->> 'id', v_lama ->> 'id_wb');
  elsif tg_op = 'INSERT' then v_baru := to_jsonb(new); v_id := coalesce(v_baru ->> 'id', v_baru ->> 'id_wb');
  else
    v_lama := to_jsonb(old) - 'diubah' - 'versi'; v_baru := to_jsonb(new) - 'diubah' - 'versi';
    if v_lama = v_baru then return new; end if;
    v_id := coalesce(v_baru ->> 'id', v_baru ->> 'id_wb');
  end if;
  insert into public.wb_riwayat (id_wb, tabel, aksi, oleh, lama, baru)
  values (v_id, tg_table_name, lower(tg_op), coalesce(nullif(current_setting('wb.oleh', true), ''), current_user), v_lama, v_baru);
  return coalesce(new, old);
end $$;
create trigger wb_jejak after insert or update or delete on public.wb for each row execute function private.wb_jejak();
create trigger wb_biodata_jejak after insert or update or delete on public.wb_biodata for each row execute function private.wb_jejak();

-- Salinan Sheet -> Supabase (bayangan). p_wb: [{id, nisn, nik, nama, jk, tempat, tgl, rombel, hp, email, status, ket}]
-- p_bio: [{id, nama, agama, ...}] (kunci sama dengan kolom wb_biodata, id = id_wb).
-- Baris yang tidak ada di kiriman dihapus (gabung/hapus di Sheet). Baris yang melanggar aturan dilewati -> galat.
create function public.wb_bayangan_set(p_rahasia text, p_wb jsonb, p_bio jsonb) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare e jsonb; galat jsonb := '[]'; n_wb int := 0; n_bio int := 0; ids text[]; bids text[]; ada int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if jsonb_typeof(p_wb) <> 'array' or jsonb_typeof(p_bio) <> 'array' then raise exception 'p_wb / p_bio harus array'; end if;
  perform pg_advisory_xact_lock(hashtext('wb_tulis'));
  perform set_config('wb.oleh', 'Sheet (bayangan)', true);
  select array_agg(x ->> 'id') into ids from jsonb_array_elements(p_wb) x where coalesce(x ->> 'id', '') <> '';
  select count(*) into ada from public.wb;
  -- pengaman: kiriman kosong / terpotong tidak boleh menghapus banyak data
  if ada > 10 and coalesce(array_length(ids, 1), 0) < ada / 2 then
    raise exception 'kiriman hanya % baris, Supabase % baris: ditolak', coalesce(array_length(ids, 1), 0), ada;
  end if;
  delete from public.wb where id <> all (coalesce(ids, '{}'));
  for e in select * from jsonb_array_elements(p_wb) loop
    begin
      insert into public.wb as w (id, nisn, nik, nama, jk, tempat_lahir, tgl_lahir, id_rombel, no_hp, email, status, keterangan, diubah_oleh)
      values (e ->> 'id', coalesce(e ->> 'nisn', ''), coalesce(e ->> 'nik', ''), btrim(coalesce(e ->> 'nama', '')), coalesce(e ->> 'jk', ''),
        coalesce(e ->> 'tempat', ''), nullif(e ->> 'tgl', '')::date, coalesce(e ->> 'rombel', ''), coalesce(e ->> 'hp', ''),
        coalesce(e ->> 'email', ''), coalesce(nullif(e ->> 'status', ''), 'Aktif'), coalesce(e ->> 'ket', ''), 'Sheet (bayangan)')
      on conflict (id) do update set nisn = excluded.nisn, nik = excluded.nik, nama = excluded.nama, jk = excluded.jk,
        tempat_lahir = excluded.tempat_lahir, tgl_lahir = excluded.tgl_lahir, id_rombel = excluded.id_rombel, no_hp = excluded.no_hp,
        email = excluded.email, status = excluded.status, keterangan = excluded.keterangan,
        versi = w.versi + 1, diubah = now(), diubah_oleh = excluded.diubah_oleh
      where (w.nisn, w.nik, w.nama, w.jk, w.tempat_lahir, w.tgl_lahir, w.id_rombel, w.no_hp, w.email, w.status, w.keterangan)
        is distinct from (excluded.nisn, excluded.nik, excluded.nama, excluded.jk, excluded.tempat_lahir, excluded.tgl_lahir,
          excluded.id_rombel, excluded.no_hp, excluded.email, excluded.status, excluded.keterangan);
      n_wb := n_wb + 1;
    exception when others then
      galat := galat || jsonb_build_object('tabel', 'wb', 'id', e ->> 'id', 'nama', e ->> 'nama', 'galat', sqlerrm);
    end;
  end loop;
  select array_agg(x ->> 'id') into bids from jsonb_array_elements(p_bio) x where coalesce(x ->> 'id', '') <> '';
  delete from public.wb_biodata where id_wb <> all (coalesce(bids, '{}'));
  for e in select * from jsonb_array_elements(p_bio) loop
    begin
      insert into public.wb_biodata as b (id_wb, nama, agama, alamat, rt, rw, dusun, kelurahan, kecamatan, kode_pos, hp, anak_ke, sekolah_asal,
        nama_ayah, pekerjaan_ayah, nama_ibu, pekerjaan_ibu, nama_wali, pekerjaan_wali, diperbarui)
      select e ->> 'id', coalesce(r.nama, ''), coalesce(r.agama, ''), coalesce(r.alamat, ''), coalesce(r.rt, ''), coalesce(r.rw, ''),
        coalesce(r.dusun, ''), coalesce(r.kelurahan, ''), coalesce(r.kecamatan, ''), coalesce(r.kode_pos, ''), coalesce(r.hp, ''),
        coalesce(r.anak_ke, ''), coalesce(r.sekolah_asal, ''), coalesce(r.nama_ayah, ''), coalesce(r.pekerjaan_ayah, ''),
        coalesce(r.nama_ibu, ''), coalesce(r.pekerjaan_ibu, ''), coalesce(r.nama_wali, ''), coalesce(r.pekerjaan_wali, ''), coalesce(r.diperbarui, '')
      from jsonb_to_record(e) as r (nama text, agama text, alamat text, rt text, rw text, dusun text, kelurahan text, kecamatan text, kode_pos text,
        hp text, anak_ke text, sekolah_asal text, nama_ayah text, pekerjaan_ayah text, nama_ibu text, pekerjaan_ibu text, nama_wali text,
        pekerjaan_wali text, diperbarui text)
      on conflict (id_wb) do update set nama = excluded.nama, agama = excluded.agama, alamat = excluded.alamat, rt = excluded.rt, rw = excluded.rw,
        dusun = excluded.dusun, kelurahan = excluded.kelurahan, kecamatan = excluded.kecamatan, kode_pos = excluded.kode_pos, hp = excluded.hp,
        anak_ke = excluded.anak_ke, sekolah_asal = excluded.sekolah_asal, nama_ayah = excluded.nama_ayah, pekerjaan_ayah = excluded.pekerjaan_ayah,
        nama_ibu = excluded.nama_ibu, pekerjaan_ibu = excluded.pekerjaan_ibu, nama_wali = excluded.nama_wali, pekerjaan_wali = excluded.pekerjaan_wali,
        diperbarui = excluded.diperbarui, diubah = now()
      where (to_jsonb(b) - 'diubah') is distinct from (to_jsonb(excluded) - 'diubah');
      n_bio := n_bio + 1;
    exception when others then
      galat := galat || jsonb_build_object('tabel', 'wb_biodata', 'id', e ->> 'id', 'nama', e ->> 'nama', 'galat', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('wb', n_wb, 'bio', n_bio, 'galat', galat,
    'jumlah', (select count(*) from public.wb), 'jumlahBio', (select count(*) from public.wb_biodata));
end $$;

-- Seluruh Data Induk dalam bentuk yang sama dengan kiriman bayangan (untuk uji kesamaan; Tahap 2: pembaca Apps Script).
create function public.wb_semua(p_rahasia text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object(
    'wb', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'nisn', nisn, 'nik', nik, 'nama', nama, 'jk', jk, 'tempat', tempat_lahir,
      'tgl', coalesce(to_char(tgl_lahir, 'YYYY-MM-DD'), ''), 'rombel', id_rombel, 'hp', no_hp, 'email', email, 'status', status, 'ket', keterangan,
      'versi', versi) order by id) from public.wb), '[]'),
    'bio', coalesce((select jsonb_agg((to_jsonb(b) - 'id_wb' - 'diubah') || jsonb_build_object('id', b.id_wb) order by b.id_wb) from public.wb_biodata b), '[]'));
end $$;

create function public.wb_paritas_catat(p_rahasia text, p_isi jsonb) returns bigint
  language plpgsql security definer set search_path to ''
as $$
declare v bigint;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.wb_paritas (jumlah_sheet, jumlah_sb, cocok, selisih, contoh, galat)
  values (coalesce((p_isi ->> 'jumlahSheet')::int, 0), coalesce((p_isi ->> 'jumlahSb')::int, 0), coalesce((p_isi ->> 'cocok')::int, 0),
    coalesce((p_isi ->> 'selisih')::int, 0), coalesce(p_isi -> 'contoh', '[]'), coalesce(p_isi -> 'galat', '[]'))
  returning id into v;
  delete from public.wb_paritas where waktu < now() - interval '90 days';
  return v;
end $$;

revoke execute on function public.wb_bayangan_set(text, jsonb, jsonb), public.wb_semua(text), public.wb_paritas_catat(text, jsonb) from public;
grant execute on function public.wb_bayangan_set(text, jsonb, jsonb), public.wb_semua(text), public.wb_paritas_catat(text, jsonb) to anon, authenticated;
revoke execute on function private.wb_jejak() from public;
