-- Rancangan 05b: absen harian (tab PRESENSI HARIAN) -> public.khd_harian (jenis IN2 'ahr').
-- public.ah_hadir (hari ini, jalur cepat pindai QR) tetap; antrean ah_tulis kini ditulis Apps Script lewat lembar tiruan ke khd_harian.
create table public.khd_harian (id text primary key check (btrim(id) <> ''), urut bigint, tanggal text not null default '', warga_belajar text not null default '',
  nama text not null default '', rombel text not null default '', status text not null default '', jam_datang text not null default '', jam_pulang text not null default '',
  keterangan text not null default '', dicatat_oleh text not null default '', diubah_pada text not null default '');
select private.ujm_siapkan('khd_harian');
create index khd_harian_tanggal on public.khd_harian (tanggal, warga_belajar);

-- Perluasan daftar jenis (diterapkan dengan replace() atas definisi yang berlaku):
do $$
declare f text;
begin
  f := pg_get_functiondef('private.induk2_tabel(text)'::regprocedure);
  execute replace(f, '(''kdd'', ''khd_kode'', ''id'')', '(''kdd'', ''khd_kode'', ''id''), (''ahr'', ''khd_harian'', ''id'')');
  f := pg_get_functiondef('private.induk2_urut()'::regprocedure);
  execute replace(f, '''pks'', ''kdd'']', '''pks'', ''kdd'', ''ahr'']');
  f := pg_get_functiondef('public.induk2_impor(text,text,jsonb,boolean)'::regprocedure);
  execute replace(f, '''pks'', ''kdd'')', '''pks'', ''kdd'', ''ahr'')');
end $$;
