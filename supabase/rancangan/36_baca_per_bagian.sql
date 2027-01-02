-- 36: baca seluruh bl_jawaban / bl_absensi per bagian. Peran anon dibatasi 3 detik per permintaan; seluruh jawaban utuh butuh sampai 8 detik.
-- HANYA menambah dua fungsi baca. Tidak mengubah tabel, data, sakelar, atau fungsi lama (jw_baca & ab_baca tetap dipakai untuk satu mapel).
-- Bagian = hash ID materi / kunci nama, jadi satu baris selalu di bagian yang sama walau isinya berubah di tengah pembacaan. Urutan disusun di pemanggil.

create or replace function public.jw_baca_bagian(p_rahasia text, p_bagian integer, p_dari integer, p_potong integer default null) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_dari is null or p_dari < 1 or p_bagian is null or p_bagian < 0 or p_bagian >= p_dari then raise exception 'bagian tidak sah'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_array(j.id_rombel, j.id_mapel, j.nama_mapel, j.id_materi, j.judul, j.jenis, j.nama,
              case when p_potong is null then j.jawaban else left(ltrim(j.jawaban), p_potong) end,
              j.nilai, case when j.waktu_kirim is null then 0 else round(extract(epoch from j.waktu_kirim) * 1000)::bigint end,
              j.komentar, j.penilai, j.waktu_dinilai)), '[]')
          from public.bl_jawaban j where (hashtext(j.id_materi) & 2147483647) % p_dari = p_bagian);
end $$;

create or replace function public.ab_baca_bagian(p_rahasia text, p_bagian integer, p_dari integer) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_dari is null or p_dari < 1 or p_bagian is null or p_bagian < 0 or p_bagian >= p_dari then raise exception 'bagian tidak sah'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_array(a.id_rombel, a.id_mapel, a.smt, a.n, a.nama, a.status, a.waktu, a.catatan, a.kunci_nama)), '[]')
          from public.bl_absensi a where (hashtext(a.kunci_nama) & 2147483647) % p_dari = p_bagian);
end $$;

revoke all on function public.jw_baca_bagian(text, integer, integer, integer), public.ab_baca_bagian(text, integer, integer) from public, authenticated;
grant execute on function public.jw_baca_bagian(text, integer, integer, integer), public.ab_baca_bagian(text, integer, integer) to anon;
