-- Rancangan 06c bagian 3: hasil pembanding tersimpan + nl_diskusi ringan. create or replace: hak akses yang ada tetap.
-- 1) ops_catat: sumber 'banding' (nld_sama / nld_beda) ikut diterima. Sebelumnya dibuang diam-diam oleh daftar sumber.
--    Isi lain sama persis dengan versi lama.
create or replace function public.ops_catat(p_isi jsonb) returns integer
  language plpgsql security definer set search_path to ''
as $$
declare v_hari date := (now() at time zone 'Asia/Jakarta')::date; v_versi text; v_pf text; v_n int;
begin
  if jsonb_typeof(p_isi) <> 'object' or jsonb_typeof(p_isi -> 'b') <> 'array' then return 0; end if;
  if (select count(*) from public.ops_harian where hari = v_hari) >= 8000 then return 0; end if;   -- batas baris per hari
  v_versi := left(regexp_replace(coalesce(p_isi ->> 'v', ''), '[^0-9.]', '', 'g'), 12);
  v_pf := case when p_isi ->> 'pf' in ('web', 'android', 'gas') then p_isi ->> 'pf' else 'lain' end;
  insert into public.ops_harian as o (hari, sumber, fn, kode, versi, pf, n, total_ms, maks_ms, lambat)
  select v_hari, s, f, k, v_versi, v_pf, sum(n), sum(t), max(m), sum(l)
    from (
      select x ->> 0 s, x ->> 1 f, left(regexp_replace(coalesce(x ->> 2, ''), '[^A-Za-z0-9_ .:-]', '', 'g'), 60) k,
             least(greatest(coalesce((x ->> 3)::int, 1), 1), 100000) n,
             least(greatest(coalesce((x ->> 4)::bigint, 0), 0), 600000000) t,
             least(greatest(coalesce((x ->> 5)::int, 0), 0), 3600000) m,
             least(greatest(coalesce((x ->> 6)::int, 0), 0), 100000) l
        from (select x from jsonb_array_elements(p_isi -> 'b') x where jsonb_typeof(x) = 'array' limit 400) a
    ) b
   where s in ('gas', 'sb', 'cadangan', 'pemicu', 'kuota', 'srv', 'rinci', 'banding') and f ~ '^[A-Za-z0-9_]{1,60}$'
   group by s, f, k
  on conflict (hari, sumber, fn, kode, versi, pf) do update
    set n = o.n + excluded.n, total_ms = o.total_ms + excluded.total_ms, maks_ms = greatest(o.maks_ms, excluded.maks_ms), lambat = o.lambat + excluded.lambat;
  get diagnostics v_n = row_count;
  if random() < 0.01 then delete from public.ops_harian where hari < v_hari - 120; end if;
  return v_n;
end $$;

-- 2) nl_diskusi: hampir semua nilai berupa bilangan bulat, jadi diperiksa dulu dengan pola ringan; pola lengkap (desimal, koma,
--    spasi, minus) hanya untuk sisanya. Hasil sama dengan versi 20_nilai06c.sql, yang mendekati batas 3 detik anon.
create or replace function public.nl_diskusi(p_rahasia text, p_dari text default null, p_sampai text default null) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_array(x.id_mapel, x.nama, x.jumlah, x.banyak)), '[]')
    from (select a.id_mapel, a.nama, sum(a.angka) jumlah, count(a.angka) banyak
            from (select j.id_mapel, j.nama,
                         case when j.nilai is null or j.nilai = '' then null
                              when j.nilai ~ '^[0-9]+$' then j.nilai::numeric
                              when replace(btrim(j.nilai), ',', '.') ~ '^-?([0-9]+\.?[0-9]*|\.[0-9]+)$' then replace(btrim(j.nilai), ',', '.')::numeric
                         end angka
                    from public.bl_jawaban j
                   where j.jenis = 'Diskusi'
                     and (j.waktu_kirim is null
                          or ((nullif(p_dari, '') is null or (j.waktu_kirim at time zone 'Asia/Jakarta')::date >= p_dari::date)
                          and (nullif(p_sampai, '') is null or (j.waktu_kirim at time zone 'Asia/Jakarta')::date <= p_sampai::date)))) a
           group by a.id_mapel, a.nama
          having count(a.angka) > 0) x);
end $$;
