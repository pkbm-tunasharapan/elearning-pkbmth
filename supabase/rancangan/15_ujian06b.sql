-- Rancangan 06b: tab ujian (ujTabel_) di Supabase lewat mesin induk2. Diterapkan sebagai migrasi rancangan06b_ujian.
-- Jadwal Ujian -> ujd_jadwal (kunci = kolom Kunci), Pengajuan Ujian -> ujd_aju, Permohonan Ujian -> ujd_perm, Akses Ujian -> ujd_akses (kunci ID),
-- Hasil Ujian -> ujd_hasil (kunci turunan "ID Ujian|ID Rombel|Nama Siswa|Ronde|Jenis|Waktu"). Semua kolom teks + urut; RLS tertutup.
-- Isi bayangan lewat induk2_impor (bertahap), seperti 06a.
do $$
declare t text; k text; c text;
begin
  for t, k in select * from (values
    ('ujd_jadwal', 'id_mapel semester jenis id_ujian tanggal jam_mulai durasi_menit kkm jumlah_soal mudah sedang sulit dibuat_oleh dibuat_pada diubah_oleh diubah_pada catatan mode terpusat judul masa cakupan slot'),
    ('ujd_aju', 'waktu jenis id_mapel semester jenis_ujian id_ujian id_rombel nama_siswa alasan status tutor waktu_tutor catatan_tutor id_permohonan'),
    ('ujd_perm', 'waktu jenis id_mapel semester jenis_ujian id_ujian diajukan_oleh siswa alasan usulan_tanggal usulan_jam status tujuan waktu_disposisi putusan pemutus waktu_putusan catatan_putusan akses_mulai akses_selesai dibuka_oleh waktu_dibuka catatan_admin'),
    ('ujd_akses', 'id_ujian id_rombel nama_siswa jenis mulai selesai status id_permohonan dibuka_oleh waktu_dibuka ronde'),
    ('ujd_hasil', 'id_ujian id_rombel nama_siswa ronde jenis nilai maks persen benar total waktu')) x(a, b) loop
    execute format('create table public.%I (id text primary key check (btrim(id) <> ''''), urut bigint)', t);
    foreach c in array string_to_array(k, ' ') loop
      execute format('alter table public.%I add column %I text not null default ''''', t, c);
    end loop;
    execute format('create sequence public.%I', t || '_urut_seq');
    execute format('revoke all on sequence public.%I from anon, authenticated', t || '_urut_seq');
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('create trigger %I before insert or update on public.%I for each row execute function private.keu_urut()', t || '_urut', t);
    execute format('create trigger %I after insert or update or delete on public.%I for each row execute function private.induk2_jejak(%L)', t || '_jejak', t, 'id');
  end loop;
end $$;
create index ujd_akses_ujian on public.ujd_akses (id_ujian);
create index ujd_hasil_ujian on public.ujd_hasil (id_ujian);

create or replace function private.induk2_tabel(p text, out tabel text, out kunci text)
  language sql immutable set search_path to ''
as $$
  select x.t, x.k from (values ('program', 'program', 'kode'), ('tutor', 'tutor', 'id'), ('mapel', 'mapel', 'kode'),
    ('rombel', 'rombel', 'id'), ('enroll', 'enroll_mapel', 'id'),
    ('unit', 'unit_belajar', 'id'), ('ruang', 'ruang_belajar', 'kode'), ('pengaturan', 'pengaturan', 'id'),
    ('pengguna', 'pengguna', 'id'), ('peran', 'peran', 'id'), ('izin', 'izin_peran', 'id'), ('tugas', 'tugas_tambahan', 'id'),
    ('kat', 'keu_kat', 'kode'), ('tag', 'keu_tag', 'id'), ('ker', 'keu_ker', 'id'), ('tf', 'keu_tf', 'id'), ('trx', 'keu_trx', 'id'),
    ('hon', 'keu_hon', 'id'), ('hbyr', 'keu_hon_bayar', 'id'), ('slip', 'keu_slip', 'nomor'), ('kw', 'keu_kw', 'nomor'),
    ('va', 'keu_va', 'id'), ('gw', 'keu_gw', 'invoice'), ('aqr', 'keu_aqr', 'id_wb'), ('bs', 'keu_bs', 'id'), ('dis', 'keu_dis', 'id'),
    ('rfd', 'ref_daftar', 'id'), ('rfs', 'ref_saldo', 'id'), ('rft', 'ref_tarik', 'id'), ('rfp', 'ref_promotor', 'kunci'),
    ('rfn', 'ref_notif', 'id'), ('rfk', 'ref_kode', 'kode'), ('pdm', 'pdm', 'id'), ('prb', 'pend_rombel', 'id_rombel'),
    ('mtr', 'mitra', 'id'), ('pmw', 'mitra_tawar', 'id'),
    ('sis', 'siswa', 'id'), ('spin', 'siswa_pin', 'kunci'), ('prof', 'profil_akun', 'kunci'), ('snon', 'siswa_nonaktif', 'id'),
    ('nil', 'nilai', 'id'), ('nu', 'nilai_unit', 'id'), ('ndis', 'nilai_dispensasi', 'id'), ('rr', 'nilai_remedial', 'id'), ('knk', 'nilai_kenaikan', 'id'),
    ('ujj', 'ujd_jadwal', 'id'), ('uja', 'ujd_aju', 'id'), ('ujp', 'ujd_perm', 'id'), ('ujk', 'ujd_akses', 'id'), ('ujh', 'ujd_hasil', 'id')) x(n, t, k)
  where x.n = p
$$;

create or replace function private.induk2_urut() returns text[]
  language sql immutable set search_path to ''
as $$ select array['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas',
  'kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis',
  'rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw', 'sis', 'spin', 'prof', 'snon', 'nil', 'nu', 'ndis', 'rr', 'knk',
  'ujj', 'uja', 'ujp', 'ujk', 'ujh'] $$;

create or replace function public.induk2_semua(p_rahasia text, p_jenis text[] default null) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare hasil jsonb; n text; t record; v jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  hasil := jsonb_build_object('sumber', case when private.induk2_utama() then 'supabase' else 'sheet' end,
    'utama', to_jsonb(private.induk2_utama_daftar()));
  foreach n in array private.induk2_urut() loop
    if p_jenis is not null and not (n = any (p_jenis)) then continue; end if;
    select * into t from private.induk2_tabel(n);
    execute format('select coalesce(jsonb_agg(to_jsonb(x) order by %s), ''[]'') from public.%I x',
      case when n = 'pengguna' then 'x.dibuat, x.id'
           when t.tabel like 'keu\_%' or t.tabel like 'ref\_%' or t.tabel in ('pdm', 'pend_rombel', 'mitra', 'mitra_tawar', 'siswa', 'siswa_pin', 'profil_akun', 'siswa_nonaktif')
             or t.tabel like 'nilai%' or t.tabel like 'ujd\_%' then 'x.urut, x.' || t.kunci
           else 'x.' || t.kunci end, t.tabel) into v;
    hasil := hasil || jsonb_build_object(n, v);
  end loop;
  if p_jenis is null or 'kw' = any (p_jenis) or 'slip' = any (p_jenis) then
    hasil := hasil || jsonb_build_object('_nomor', (select coalesce(jsonb_object_agg(awalan, terakhir), '{}') from public.keu_nomor));
  end if;
  return hasil;
end $$;

create or replace function public.induk2_impor(p_rahasia text, p_n text, p_baris jsonb, p_reset boolean default false) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare t record; v_n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_n not in ('nil', 'nu', 'ndis', 'rr', 'knk', 'ujj', 'uja', 'ujp', 'ujk', 'ujh') then raise exception 'jenis tidak boleh diimpor: %', p_n using errcode = 'P0001'; end if;
  if private.induk2_utama(p_n) then raise exception 'jenis % sudah utama', p_n using errcode = 'P0001'; end if;
  select * into t from private.induk2_tabel(p_n);
  perform pg_advisory_xact_lock(hashtext('induk2_impor_' || p_n));
  perform set_config('induk2.tanpa_jejak', '1', true);
  if p_reset then execute format('delete from public.%I where true', t.tabel); execute format('alter sequence public.%I restart', t.tabel || '_urut_seq'); end if;
  execute format('insert into public.%I select * from jsonb_populate_recordset(null::public.%I, $1) on conflict (id) do nothing', t.tabel, t.tabel)
    using (select coalesce(jsonb_agg(e || jsonb_build_object('urut', null)), '[]') from jsonb_array_elements(coalesce(p_baris, '[]')) e);
  get diagnostics v_n = row_count;
  return jsonb_build_object('masuk', v_n);
end $$;
