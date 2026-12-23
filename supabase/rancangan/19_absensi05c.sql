-- Rancangan 05c: bl_absensi menjadi sumber utama tab Absensi (sakelar: 'abo' di private.konfig induk2_sumber_tabel).
-- Apps Script membaca/menulis lewat lembar tiruan khusus (abTiruan_), bukan mesin IN2 (tabel ini ditulis siswa setiap saat).

-- Baca: semua baris, atau satu mapel. Baris = [id_rombel, id_mapel, smt, n, nama, status, waktu, catatan, kunci_nama].
create or replace function public.ab_baca(p_rahasia text, p_mapel text default null) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_array(a.id_rombel, a.id_mapel, a.smt, a.n, a.nama, a.status, a.waktu, a.catatan, a.kunci_nama)
            order by a.id_mapel, a.smt, a.n, a.kunci_nama), '[]')
          from public.bl_absensi a where p_mapel is null or a.id_mapel = p_mapel);
end $$;

-- Ubah (satu transaksi): p_semua = kosongkan; p_hapus = [{m,smt,n,k}]; p_tulis = [{m,smt,n,k,r,nama,st,w,c}] (upsert).
create or replace function public.ab_ubah(p_rahasia text, p_tulis jsonb default '[]', p_hapus jsonb default '[]', p_semua boolean default false) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare v_h int := 0; v_t int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_semua then delete from public.bl_absensi where true; get diagnostics v_h = row_count; end if;
  delete from public.bl_absensi a using jsonb_array_elements(coalesce(p_hapus, '[]')) e
   where a.id_mapel = e->>'m' and a.smt = (e->>'smt')::int and a.n = (e->>'n')::int and a.kunci_nama = e->>'k';
  if not p_semua then get diagnostics v_h = row_count; end if;
  insert into public.bl_absensi as a (id_mapel, smt, n, kunci_nama, id_rombel, nama, status, waktu, catatan, asal, diubah)
  select e->>'m', (e->>'smt')::int, (e->>'n')::int, e->>'k', coalesce(e->>'r', ''), coalesce(e->>'nama', ''),
         coalesce(nullif(e->>'st', ''), 'Hadir'), coalesce(e->>'w', ''), coalesce(e->>'c', ''), 'supabase', now()
    from jsonb_array_elements(coalesce(p_tulis, '[]')) e
   where coalesce(e->>'m', '') <> '' and coalesce(e->>'k', '') <> ''
  on conflict (id_mapel, smt, n, kunci_nama) do update set id_rombel = excluded.id_rombel, nama = excluded.nama, status = excluded.status,
    waktu = excluded.waktu, catatan = excluded.catatan, asal = 'supabase', diubah = now();
  get diagnostics v_t = row_count;
  return jsonb_build_object('hapus', v_h, 'tulis', v_t);
end $$;
revoke all on function public.ab_baca(text, text), public.ab_ubah(text, jsonb, jsonb, boolean) from public;
grant execute on function public.ab_baca(text, text), public.ab_ubah(text, jsonb, jsonb, boolean) to anon;

-- bl_sinkron: bila 'abo' utama, absensi tidak lagi disinkronkan dari Sheet (dua arah dihapus).
do $$
declare f text;
begin
  f := pg_get_functiondef('public.bl_sinkron(jsonb,jsonb,boolean,bigint,text,jsonb)'::regprocedure);
  f := replace(f, '    insert into public.bl_absensi as a (', '    if not private.induk2_utama(''abo'') then' || chr(10) || '    insert into public.bl_absensi as a (');
  f := replace(f, 'where (e->>''smt'')::int = a.smt and (e->>''n'')::int = a.n);', 'where (e->>''smt'')::int = a.smt and (e->>''n'')::int = a.n);' || chr(10) || '    end if;');
  f := replace(f, 'delete from public.bl_absensi a where a.asal = ''sheet'' and a.diubah < to_timestamp(p_ms / 1000.0);',
                  'delete from public.bl_absensi a where a.asal = ''sheet'' and a.diubah < to_timestamp(p_ms / 1000.0) and not private.induk2_utama(''abo'');');
  if f not like '%induk2_utama(''abo'') then%' or f not like '%and not private.induk2_utama(''abo'');%' then raise exception 'bl_sinkron: pola tidak ditemukan'; end if;
  execute f;
end $$;
