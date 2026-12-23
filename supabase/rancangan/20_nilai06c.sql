-- Rancangan 06c (jalur hemat): bahan hitungan Leger/Rapor diambil sekali dari Supabase, rumus tetap di Apps Script.
-- Bagian 1: nilai diskusi per mapel + siswa dari bl_jawaban (sumber penilaian terbaru: bl_staf_nilai_simpan menulis di sini dulu).
-- Aturan sama dengan nilKtx_ lama: jenis Diskusi, nilai angka (koma = titik), tanggal kirim (WIB) dalam periode bila ada.
-- Sakelar: 'nld' di private.konfig induk2_sumber_tabel. Selama mati, Apps Script membandingkan hasil (paling sering 30 menit sekali).
create or replace function public.nl_diskusi(p_rahasia text, p_dari text default null, p_sampai text default null) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_array(x.id_mapel, x.nama, x.jumlah, x.banyak)), '[]')
    from (select j.id_mapel, j.nama, sum(replace(btrim(j.nilai), ',', '.')::numeric) jumlah, count(*) banyak
            from public.bl_jawaban j
           where j.jenis = 'Diskusi'
             and replace(btrim(j.nilai), ',', '.') ~ '^-?([0-9]+\.?[0-9]*|\.[0-9]+)$'
             and (j.waktu_kirim is null
                  or ((nullif(p_dari, '') is null or (j.waktu_kirim at time zone 'Asia/Jakarta')::date >= p_dari::date)
                  and (nullif(p_sampai, '') is null or (j.waktu_kirim at time zone 'Asia/Jakarta')::date <= p_sampai::date)))
           group by j.id_mapel, j.nama) x);
end $$;
revoke all on function public.nl_diskusi(text, text, text) from public;
grant execute on function public.nl_diskusi(text, text, text) to anon;
