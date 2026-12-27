-- v1.195.1: induk2_semua sesekali dibatalkan (batas 3 detik peran anon). Penyebab: `hasil || jsonb_build_object(...)` menyalin ulang
-- seluruh hasil (3 MB) di setiap tabel. Kini tiap tabel disusun sebagai teks JSON dan digabung sekali di akhir.
-- Terukur di produksi untuk 64 tabel: 580-926 ms menjadi 85-91 ms, isi sama. Tidak ada data yang berubah.
-- Tipe hasil berubah jsonb -> json, jadi fungsi harus dibuat ulang (satu transaksi) dan izinnya dipasang lagi.
begin;
drop function public.induk2_semua(text, text[]);
create function public.induk2_semua(p_rahasia text, p_jenis text[] default null) returns json
  language plpgsql stable security definer set search_path to ''
as $$
declare bagian text[]; n text; t record; v json;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  bagian := array['"sumber":' || to_json(case when private.induk2_utama() then 'supabase' else 'sheet' end)::text,
    '"utama":' || coalesce(to_json(private.induk2_utama_daftar())::text, 'null')];
  foreach n in array private.induk2_urut() loop
    if p_jenis is not null and not (n = any (p_jenis)) then continue; end if;
    select * into t from private.induk2_tabel(n);
    execute format('select coalesce(json_agg(row_to_json(x) order by %s), ''[]'') from public.%I x',
      case when n = 'pengguna' then 'x.dibuat, x.id'
           when t.tabel like 'keu\_%' or t.tabel like 'ref\_%' or t.tabel in ('pdm', 'pend_rombel', 'mitra', 'mitra_tawar', 'siswa', 'siswa_pin', 'profil_akun', 'siswa_nonaktif')
             or t.tabel like 'nilai%' or t.tabel like 'ujd\_%' or t.tabel like 'ujm\_%' or t.tabel like 'khd\_%' then 'x.urut, x.' || t.kunci
           else 'x.' || t.kunci end, t.tabel) into v;
    bagian := bagian || (to_json(n)::text || ':' || v::text);
  end loop;
  if p_jenis is null or 'kw' = any (p_jenis) or 'slip' = any (p_jenis) then
    bagian := bagian || ('"_nomor":' || (select coalesce(json_object_agg(awalan, terakhir), '{}')::text from public.keu_nomor));
  end if;
  return ('{' || array_to_string(bagian, ',') || '}')::json;
end $$;
revoke all on function public.induk2_semua(text, text[]) from public;
grant execute on function public.induk2_semua(text, text[]) to anon, authenticated;
commit;
notify pgrst, 'reload schema';
