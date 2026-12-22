-- v1.171.0: LOG AKTIVITAS & LOG GALAT pindah ke Supabase (sumber utama; tab lama = arsip baca saja).
-- Apps Script mengumpulkan log satu permintaan lalu mengirim sekali (lg_tulis). Disimpan: aktivitas 400 hari, galat 90 hari.
create table if not exists public.lg_aktivitas (
  id bigserial primary key,
  waktu timestamp not null,          -- waktu lokal WIB seperti di tab lama
  peran text not null default '',
  kelas text not null default '',
  nama text not null default '',
  nama_norm text generated always as (btrim(regexp_replace(lower(nama), '\s+', ' ', 'g'))) stored,
  aksi text not null default '',
  detail text not null default '',
  hasil text not null default 'OK',
  impor boolean not null default false
);
create index if not exists lg_aktivitas_waktu_ix on public.lg_aktivitas (waktu desc);
create index if not exists lg_aktivitas_nama_ix on public.lg_aktivitas (nama_norm, waktu desc);

create table if not exists public.lg_galat (
  id bigserial primary key,
  waktu timestamp not null,
  sumber text not null default '',
  fungsi text not null default '',
  pesan text not null default '',
  detail text not null default '',
  versi text not null default '',
  pengguna text not null default '',
  impor boolean not null default false
);
create index if not exists lg_galat_waktu_ix on public.lg_galat (waktu desc);

alter table public.lg_aktivitas enable row level security;
alter table public.lg_galat enable row level security;
revoke all on public.lg_aktivitas, public.lg_galat from anon, authenticated;
revoke all on sequence public.lg_aktivitas_id_seq, public.lg_galat_id_seq from anon, authenticated;

create or replace function private.lg_waktu(t text) returns timestamp language plpgsql immutable set search_path to '' as $$
begin
  return coalesce(nullif(btrim(t), '')::timestamp, (now() at time zone 'Asia/Jakarta'));
exception when others then return (now() at time zone 'Asia/Jakarta');
end $$;

-- p: {a: [[waktu, peran, kelas, nama, aksi, detail, hasil]], g: [[waktu, sumber, fungsi, pesan, detail, versi, pengguna]], impor: bool}
create or replace function public.lg_tulis(p_rahasia text, p jsonb) returns int
  language plpgsql security definer set search_path to ''
as $$
declare n int := 0; m int := 0; imp boolean := coalesce((p->>'impor')::boolean, false);
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.lg_aktivitas (waktu, peran, kelas, nama, aksi, detail, hasil, impor)
  select private.lg_waktu(x->>0), left(coalesce(x->>1, ''), 40), left(coalesce(x->>2, ''), 80), left(coalesce(x->>3, ''), 120),
    left(coalesce(x->>4, ''), 120), left(coalesce(x->>5, ''), 1000), case when x->>6 = 'GAGAL' then 'GAGAL' else 'OK' end, imp
  from jsonb_array_elements(coalesce(p->'a', '[]')) x;
  get diagnostics n = row_count;
  insert into public.lg_galat (waktu, sumber, fungsi, pesan, detail, versi, pengguna, impor)
  select private.lg_waktu(x->>0), left(coalesce(x->>1, ''), 40), left(coalesce(x->>2, ''), 120), left(coalesce(x->>3, ''), 1000),
    left(coalesce(x->>4, ''), 3000), left(coalesce(x->>5, ''), 40), left(coalesce(x->>6, ''), 120), imp
  from jsonb_array_elements(coalesce(p->'g', '[]')) x;
  get diagnostics m = row_count;
  if not imp and random() < 0.01 then   -- rapikan sesekali
    delete from public.lg_aktivitas where waktu < (now() at time zone 'Asia/Jakarta') - interval '400 days';
    delete from public.lg_galat where waktu < (now() at time zone 'Asia/Jakarta') - interval '90 days';
  end if;
  return n + m;
end $$;

-- Impor ulang dari tab lama: hapus hasil impor sebelumnya (dipanggil sebelum impor dimulai).
create or replace function public.lg_impor_reset(p_rahasia text) returns int
  language plpgsql security definer set search_path to ''
as $$
declare n int; m int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  delete from public.lg_aktivitas where impor; get diagnostics n = row_count;
  delete from public.lg_galat where impor; get diagnostics m = row_count;
  return n + m;
end $$;

-- Cari aktivitas. p: {nama_norm?, peran?, dari? 'YYYY-MM-DD', sampai?, teks?, batas? (maks 20000)}
-- Hasil: larik [waktu, peran, kelas, nama, aksi, detail, hasil], terbaru dulu.
create or replace function public.lg_aktivitas_cari(p_rahasia text, p jsonb) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare bt int := least(greatest(coalesce((p->>'batas')::int, 200), 1), 20000);
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_array(to_char(a.waktu, 'YYYY-MM-DD HH24:MI:SS'), a.peran, a.kelas, a.nama, a.aksi, a.detail, a.hasil) order by a.waktu desc, a.id desc)
    from (select * from public.lg_aktivitas x
          where (coalesce(p->>'nama_norm', '') = '' or x.nama_norm = p->>'nama_norm')
            and (coalesce(p->>'peran', '') = '' or x.peran = p->>'peran')
            and (coalesce(p->>'dari', '') = '' or x.waktu >= (p->>'dari')::date)
            and (coalesce(p->>'sampai', '') = '' or x.waktu < (p->>'sampai')::date + 1)
            and (coalesce(p->>'teks', '') = '' or x.nama ilike '%' || (p->>'teks') || '%' or x.detail ilike '%' || (p->>'teks') || '%')
          order by x.waktu desc, x.id desc limit bt) a), '[]'::jsonb);
end $$;

-- Daftar orang di log (20.000 catatan terakhir): {kunci, nama, jumlah, terakhir, peran: {peran: jumlah}}
create or replace function public.lg_aktivitas_orang(p_rahasia text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((
    with t as (select * from public.lg_aktivitas where nama_norm <> '' order by waktu desc limit 20000),
      pr as (select nama_norm, jsonb_object_agg(peran, n) h from (select nama_norm, peran, count(*) n from t where peran <> '' group by 1, 2) q group by 1),
      o as (select nama_norm, (array_agg(nama order by waktu desc))[1] nama, count(*) jumlah, to_char(max(waktu), 'YYYY-MM-DD HH24:MI:SS') terakhir from t group by 1)
    select jsonb_agg(jsonb_build_object('kunci', 'N|' || o.nama_norm, 'nama', o.nama, 'jumlah', o.jumlah, 'terakhir', o.terakhir, 'peranHit', coalesce(pr.h, '{}'::jsonb)) order by o.nama)
    from o left join pr using (nama_norm)), '[]'::jsonb);
end $$;

-- Ganti label peran untuk nama tertentu (mis. "Calon siswa" -> "Siswa").
create or replace function public.lg_aktivitas_peran_ubah(p_rahasia text, p_nama_norm text[], p_dari text, p_ke text) returns int
  language plpgsql security definer set search_path to ''
as $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.lg_aktivitas set peran = p_ke where peran = p_dari and nama_norm = any (p_nama_norm);
  get diagnostics n = row_count;
  return n;
end $$;

-- Galat. p: {batas?, dari?, sampai?} -> {baris: [[waktu, sumber, fungsi, pesan, detail, versi, pengguna]], total}
create or replace function public.lg_galat_baca(p_rahasia text, p jsonb) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare bt int := least(greatest(coalesce((p->>'batas')::int, 200), 1), 20000);
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object('total', (select count(*) from public.lg_galat),
    'baris', coalesce((select jsonb_agg(jsonb_build_array(to_char(g.waktu, 'YYYY-MM-DD HH24:MI:SS'), g.sumber, g.fungsi, g.pesan, g.detail, g.versi, g.pengguna) order by g.waktu desc, g.id desc)
      from (select * from public.lg_galat x
            where (coalesce(p->>'dari', '') = '' or x.waktu >= (p->>'dari')::date)
              and (coalesce(p->>'sampai', '') = '' or x.waktu < (p->>'sampai')::date + 1)
            order by x.waktu desc, x.id desc limit bt) g), '[]'::jsonb));
end $$;

create or replace function public.lg_galat_hapus(p_rahasia text) returns int
  language plpgsql security definer set search_path to ''
as $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  delete from public.lg_galat; get diagnostics n = row_count;
  return n;
end $$;

revoke all on function public.lg_tulis(text, jsonb), public.lg_impor_reset(text), public.lg_aktivitas_cari(text, jsonb), public.lg_aktivitas_orang(text),
  public.lg_aktivitas_peran_ubah(text, text[], text, text), public.lg_galat_baca(text, jsonb), public.lg_galat_hapus(text) from public;
grant execute on function public.lg_tulis(text, jsonb), public.lg_impor_reset(text), public.lg_aktivitas_cari(text, jsonb), public.lg_aktivitas_orang(text),
  public.lg_aktivitas_peran_ubah(text, text[], text, text), public.lg_galat_baca(text, jsonb), public.lg_galat_hapus(text) to anon;
