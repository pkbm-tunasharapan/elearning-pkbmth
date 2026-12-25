-- v1.185.0: satu sesi, satu diskusi. Fungsi baru saja; tidak ada tabel atau fungsi lama yang berubah.
-- Daftar materi yang Sesi Interaktifnya sedang terbuka untuk siswa itu pada satu mapel, supaya daftar sesi bisa menandai
-- diskusi pasangannya sebagai langkah terakhir. Aplikasi tetap berjalan tanpa fungsi ini (hanya tandanya yang tidak tampil).
create or replace function public.si_siswa_daftar(p_tanda text, p_nama text, p_id_mapel text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare t record;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  return jsonb_build_object('sesi', coalesce((
    select jsonb_object_agg(s.id_materi, h.selesai is not null)
      from public.si_sesi s
      left join public.si_hasil h on h.id_rombel = t.id_rombel and h.id_materi = s.id_materi and h.kunci_nama = t.kunci_nama
     where s.id_mapel = p_id_mapel and (private.si_untuk(t.id_rombel, s.id_materi)).id_materi is not null), '{}'::jsonb));
end $$;
revoke all on function public.si_siswa_daftar(text, text, text) from public;
grant execute on function public.si_siswa_daftar(text, text, text) to anon, authenticated;
