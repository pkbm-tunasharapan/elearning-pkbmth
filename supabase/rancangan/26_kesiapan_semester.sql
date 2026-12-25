-- v1.186.0: Kesiapan Semester. Satu fungsi baca baru; tidak ada tabel atau fungsi lama yang berubah.
-- Merangkum hal yang belum tuntas di semester berjalan dari salinan nilai (nl_tampil, hitungan yang sama dengan leger) dan
-- kesiapan semester berikutnya (kalender, materi). Hanya Admin & Kepala Sekolah. Aplikasi menampilkan "belum bisa diperiksa"
-- bila fungsi ini tidak menjawab; tidak pernah dianggap tuntas.
create or replace function public.nl_staf_semester(p_tanda text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare s jsonb := private.sesi(p_tanda); kl jsonb; per jsonb; bobot jsonb; v_ms bigint; v_mulai text; v_smt int; v jsonb;
begin
  if s is null or s ->> 'jenis' <> 'staf' or s ->> 'peran' not in ('Admin', 'Kepala Sekolah') then
    return jsonb_build_object('lama', true, 'alasan', 'hak');
  end if;
  select isi into kl from public.nl_tampil where kunci = 'kelas:' || (s ->> 'id');
  select ms into v_ms from public.nl_sinkron where tabel = 'tampil';
  if kl is null or v_ms is null then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  per := kl -> 'periode'; bobot := kl -> 'aturan' -> 'bobot'; v_smt := (per ->> 'smt')::int;
  -- semester genap: kalender tahun ajaran berikutnya belum ada di sini
  if v_smt = 1 then select min(mulai_iso) into v_mulai from public.ta_sesi where smt = 2; end if;

  with w as (
    select t.isi -> 'kelas' kelas, x, x ->> 'nama' nama
      from public.nl_tampil t cross join lateral jsonb_array_elements(t.isi -> 'wb') x
     where t.kunci ~ '^rekap:[^:]+$'),
  h as (
    select kelas, count(*) siswa,
           coalesce(jsonb_agg(nama order by nama) filter (where (bobot ->> 'uts')::numeric > 0 and x -> 'uts' ->> 'nilai' is null and not coalesce((x ->> 'akhirManual')::boolean, false)), '[]') uts,
           coalesce(jsonb_agg(nama order by nama) filter (where (bobot ->> 'uas')::numeric > 0 and x -> 'uas' ->> 'nilai' is null and not coalesce((x ->> 'akhirManual')::boolean, false)), '[]') uas,
           coalesce(jsonb_agg(nama order by nama) filter (where (bobot ->> 'diskusi')::numeric > 0 and x ->> 'diskusi' is null and not coalesce((x ->> 'akhirManual')::boolean, false)), '[]') diskusi,
           coalesce(jsonb_agg(nama order by nama) filter (where (x ->> 'lengkap')::boolean and not (x ->> 'tuntas')::boolean), '[]') kkm
      from w group by kelas),
  -- input nilai yang ditolak saat disalin dan sampai sekarang nilainya masih kosong
  g as (
    select w.kelas, a.data ->> 'jenis' jenis, max(a.dibuat) dibuat, jsonb_agg(distinct w.nama || ': ' || (e ->> 'nilai')) siswa
      from public.bl_antrean a cross join lateral jsonb_array_elements(a.data -> 'nilai') e
      join w on w.kelas ->> 'idRombel' = a.data ->> 'idRombel' and w.kelas ->> 'kodeMapel' = a.data ->> 'kodeMapel' and w.x ->> 'idWb' = e ->> 'idWb'
     where a.jenis = 'nl_input' and a.mati is not null and a.selesai is null and btrim(coalesce(e ->> 'nilai', '')) <> ''
       and a.data ->> 'jenis' in ('UTS', 'UAS') and w.x -> lower(a.data ->> 'jenis') ->> 'nilai' is null
       and (a.dibuat at time zone 'Asia/Jakarta')::date >= (per ->> 'dari')::date
     group by w.kelas, a.data ->> 'jenis')
  select jsonb_build_object(
    'periode', per, 'peran', kl -> 'peran', 'dihitung', v_ms,
    'basi', v_ms <= coalesce((select ms from public.nl_sinkron where tabel = 'kotor'), 0)
            or exists (select 1 from public.bl_antrean where jenis = 'nl_input' and selesai is null and mati is null),
    'mulaiBerikut', v_mulai, 'hariLagi', v_mulai::date - (now() at time zone 'Asia/Jakarta')::date,
    'jumlahKelas', (select count(*) from h),
    'nilai', (select coalesce(jsonb_agg(jsonb_build_object('kelas', kelas, 'siswa', siswa, 'uts', uts, 'uas', uas, 'diskusi', diskusi, 'kkm', kkm)
                     order by kelas ->> 'namaRombel', kelas ->> 'namaMapel'), '[]')
                from h where jsonb_array_length(uts || uas || diskusi || kkm) > 0),
    'gagal', (select coalesce(jsonb_agg(jsonb_build_object('kelas', kelas, 'jenis', jenis, 'siswa', siswa,
                     'tanggal', to_char(dibuat at time zone 'Asia/Jakarta', 'YYYY-MM-DD')) order by kelas ->> 'namaRombel', kelas ->> 'namaMapel'), '[]') from g),
    'wali', (select coalesce(jsonb_agg(nama order by nama), '[]') from public.rombel where aktif and btrim(coalesce(tutor, '')) = ''),
    'materi', case when v_smt = 1 then (
        select coalesce(jsonb_agg(jsonb_build_object('idMapel', m.id_mapel, 'namaMapel', m.nama_mapel, 'idRombel', m.id_rombel) order by m.id_rombel, m.nama_mapel), '[]')
          from public.bl_mapel m
         where m.aktif and not exists (select 1 from public.bl_materi b where b.id_mapel = m.id_mapel and b.smt = 2 and b.jenis = 'Materi' and b.status = 'Aktif')) end
  ) into v;
  return v;
end $$;
revoke all on function public.nl_staf_semester(text) from public;
grant execute on function public.nl_staf_semester(text) to anon, authenticated;
