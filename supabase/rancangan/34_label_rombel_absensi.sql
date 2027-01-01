-- 34 (v1.205.1): label rombel dan nama di bl_absensi ikut diperbarui saat disinkronkan dari tab Absensi.
-- Dulu baris yang sudah ada hanya diperbarui status, catatan, dan waktunya, sehingga riwayat siswa yang dipindah rombel tetap berlabel lama.
-- Hanya mengubah satu perintah di dalam public.bl_sinkron. Tidak menghapus data. Label lama betul sendiri pada sinkron penuh berikutnya.
-- Aman sebelum atau sesudah aplikasi. Isi fungsi, pemilik, dan hak akses lain tetap.

do $do$
declare
  v_fn regprocedure := 'public.bl_sinkron(jsonb,jsonb,boolean,bigint,text,jsonb)'::regprocedure;
  v_def text := pg_get_functiondef(v_fn);
  v_lama text := 'on conflict (id_mapel, smt, n, kunci_nama) do update set status = excluded.status';
  v_baru text := 'on conflict (id_mapel, smt, n, kunci_nama) do update set id_rombel = excluded.id_rombel, nama = excluded.nama, status = excluded.status';
begin
  if position(v_baru in v_def) > 0 then return; end if;   -- sudah diterapkan
  if (length(v_def) - length(replace(v_def, v_lama, ''))) / length(v_lama) <> 1 then
    raise exception 'bl_sinkron berbeda dari yang diperiksa; tidak ada yang diubah';
  end if;
  execute replace(v_def, v_lama, v_baru);
end $do$;
