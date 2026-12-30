-- 32 (v1.201.0): layar tutor hanya memuat siswa unit yang dipegangnya (Reguler maupun Flexi).
-- Daftarnya sudah ada di bl_izin.saring (kunci nama; null = semua siswa: admin, pimpinan, tutor semua unit) dan dikirim ulang otomatis saat penugasan
-- atau label unit berubah. Selama ini hanya penilaian diskusi yang mematuhinya; sekarang juga absensi sesi, buka sesi, sudah/belum membaca, tanggapan,
-- kode akses, ujian terkunci, dan "belum dinilai" (lingkup membawa s = kunci nama siswa unit; tanpa s = semua).
-- Tidak mengubah data. Aman diterapkan sebelum atau sesudah Apps Script v1.201.0.

create or replace function private.staf_lihat_siswa(p_id text, p_mapel text, p_kunci text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select not exists (select 1 from public.bl_izin z where z.id_pengguna = p_id and z.id_mapel = p_mapel and z.saring is not null and not (p_kunci = any(z.saring)));
$$;
revoke all on function private.staf_lihat_siswa(text, text, text) from public;

create or replace function private.bl_buka_riwayat_staf(p_id text, p_id_mapel text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce(jsonb_agg(x.o order by x.n), '[]'::jsonb) from jsonb_array_elements(private.bl_buka_riwayat(p_id_mapel)) with ordinality x(o, n)
   where private.staf_lihat_siswa(p_id, p_id_mapel, private.norm_nama(x.o->>'nama'));
$$;
revoke all on function private.bl_buka_riwayat_staf(text, text) from public;

create or replace function private.uj_kode_daftar_staf(p_id text, p_id_mapel text, p_r text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce(jsonb_agg(x.o order by x.n), '[]'::jsonb) from jsonb_array_elements(private.uj_kode_daftar_r(p_r)) with ordinality x(o, n)
   where private.staf_lihat_siswa(p_id, p_id_mapel, private.norm_nama(x.o->>'nama'));
$$;
revoke all on function private.uj_kode_daftar_staf(text, text, text) from public;

create or replace function public.bl_staf_absensi(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  v_id text := private.tanda_staf(p_tanda); v_now bigint := private.ms_kini(); k jsonb; mp public.bl_mapel; v_rombel text;
  v_sesi jsonb; v_berakhir int; v_kini record; v_siswa jsonb; v_hadir int; v_dari int;
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  if not exists (select 1 from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel) then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  select data into k from public.ta_konfig where id = 1;
  if k is null then return jsonb_build_object('lama', true, 'alasan', 'ta'); end if;
  select * into mp from public.bl_mapel where id_mapel = p_id_mapel and aktif;
  if not found then return jsonb_build_object('lama', true, 'alasan', 'mapel'); end if;
  select coalesce(nama, mp.id_rombel) into v_rombel from public.m_rombel where id = mp.id_rombel;
  -- sesi wajib absen (bukan UTS/UAS) yang sudah dimulai
  create temp table if not exists _ab_sesi (smt int, n int, k text, nama text, status text, rentang text, mulai_ms bigint, selesai_ms bigint) on commit drop;
  truncate _ab_sesi;
  insert into _ab_sesi
  select s.smt, s.n, s.smt || '|' || s.n, s.nama, case when v_now > s.selesai_ms then 'lewat' else 'berjalan' end, s.rentang, s.mulai_ms, s.selesai_ms
    from public.ta_sesi s
   where v_now >= s.mulai_ms and s.n <> coalesce((k->>'uts')::int, -1) and s.n <> coalesce((k->>'uas')::int, -1);
  select coalesce(jsonb_agg(jsonb_build_object('smt', smt, 'n', n, 'key', a.k, 'nama', nama, 'status', status, 'rentang', rentang, 'mulaiMs', mulai_ms, 'selesaiMs', selesai_ms)
    order by smt, n), '[]'), count(*) filter (where status = 'lewat')
    into v_sesi, v_berakhir from _ab_sesi a;
  select * into v_kini from _ab_sesi where status = 'berjalan' order by smt, n limit 1;
  with sw as (select distinct on (s.nama) s.nama, s.kunci_nama from public.bl_siswa s where s.id_rombel = mp.id_rombel and btrim(s.nama) <> '' and private.staf_lihat_siswa(v_id, p_id_mapel, s.kunci_nama)),
  hd as (
    select sw.nama,
      coalesce(jsonb_object_agg(a.k, ab.waktu) filter (where ab.kunci_nama is not null), '{}') hadir,
      count(*) filter (where ab.kunci_nama is not null and a.status = 'lewat') jml,
      bool_or(ab.kunci_nama is not null and a.status = 'berjalan') kini
    from sw cross join _ab_sesi a
    left join lateral (select x.kunci_nama, x.waktu from public.bl_absensi x where x.id_mapel = p_id_mapel and x.smt = a.smt and x.n = a.n and x.kunci_nama = sw.kunci_nama limit 1) ab on true
    group by sw.nama)
  select coalesce(jsonb_agg(jsonb_build_object('nama', sw.nama, 'hadir', coalesce(hd.hadir, '{}'), 'jumlah', coalesce(hd.jml, 0), 'dari', v_berakhir,
      'persen', case when v_berakhir > 0 then round(coalesce(hd.jml, 0) * 1000.0 / v_berakhir) / 10 end, 'sudahKini', coalesce(hd.kini, false)) order by sw.nama), '[]'),
    count(*) filter (where coalesce(hd.kini, false)), count(*)
    into v_siswa, v_hadir, v_dari
    from sw left join hd on hd.nama = sw.nama;
  return jsonb_build_object('namaMapel', mp.nama_mapel, 'namaRombel', coalesce(v_rombel, mp.id_rombel), 'sekarangMs', v_now,
    'sesi', v_sesi, 'siswa', v_siswa, 'sesiBerakhir', v_berakhir,
    'kini', case when v_kini.nama is null then null else jsonb_build_object('nama', v_kini.nama, 'rentang', v_kini.rentang, 'hadir', v_hadir, 'dari', v_dari) end);
end $$;

create or replace function public.bl_staf_buka_daftar(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); mp public.bl_mapel; k jsonb; v_now bigint := private.ms_kini(); v_sesi jsonb; v_siswa jsonb;
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  if not exists (select 1 from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel) then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  if not exists (select 1 from private.induk_sidik where tabel = 'salin:buka')
     or not exists (select 1 from private.induk_sidik where tabel = 'km:' || p_id_mapel and ms > v_now - 45 * 60000::bigint) then
    return jsonb_build_object('lama', true, 'alasan', 'basi');
  end if;
  select data into k from public.ta_konfig where id = 1;
  select * into mp from public.bl_mapel where id_mapel = p_id_mapel and aktif;
  if k is null or mp.id_mapel is null then return jsonb_build_object('lama', true, 'alasan', 'ta'); end if;
  select coalesce(jsonb_agg(private.ta_info(s, v_now) order by s.smt desc, s.n desc), '[]') into v_sesi
    from public.ta_sesi s where v_now > s.selesai_ms and s.nama in (select nama from private.bl_sesi_bertugas(p_id_mapel, k));
  select coalesce(jsonb_agg(x.nama order by x.nama), '[]') into v_siswa
    from (select distinct s.nama from public.bl_siswa s where s.id_rombel = mp.id_rombel and btrim(s.nama) <> '' and private.staf_lihat_siswa(v_id, p_id_mapel, s.kunci_nama)) x;
  return jsonb_build_object('mapel', mp.nama_mapel, 'rombel', coalesce((select nama from public.m_rombel where id = mp.id_rombel), mp.id_rombel),
    'masaBukaHari', coalesce((k->>'masaBukaHari')::int, 7), 'minAlasan', 15, 'siswa', v_siswa, 'sesi', v_sesi, 'riwayat', private.bl_buka_riwayat_staf(v_id, p_id_mapel));
end $$;

create or replace function public.bl_staf_buka_sesi(p_tanda text, p_id_mapel text, p_nama text, p_sesi text, p_alasan text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  v_id text := private.tanda_staf(p_tanda); st public.m_staf; mp public.bl_mapel; k jsonb; v_now bigint := private.ms_kini(); s public.ta_sesi;
  v_siswa text; v_p jsonb; v_alasan text; v_berlaku bigint; v_bid text; v_waktu text := to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS');
begin
  if v_id is null or not exists (select 1 from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel) then return jsonb_build_object('lama', true); end if;
  select * into st from public.m_staf where id = v_id;
  select data into k from public.ta_konfig where id = 1;
  select * into mp from public.bl_mapel where id_mapel = p_id_mapel and aktif;
  if st.id is null or k is null or mp.id_mapel is null or not exists (select 1 from private.induk_sidik where tabel = 'salin:buka') then return jsonb_build_object('lama', true); end if;
  select nama into v_siswa from public.bl_siswa where id_rombel = mp.id_rombel and kunci_nama = private.norm_nama(p_nama) and private.staf_lihat_siswa(v_id, p_id_mapel, kunci_nama) limit 1;
  v_p := private.ta_parse(p_sesi, k);
  select * into s from public.ta_sesi where nama = v_p->>'sesiKey';
  v_alasan := btrim(regexp_replace(left(coalesce(p_alasan, ''), 300), '\s+', ' ', 'g'));
  if v_siswa is null or s.nama is null or v_now <= s.selesai_ms or char_length(v_alasan) < 15
     or s.nama not in (select nama from private.bl_sesi_bertugas(p_id_mapel, k))
     or private.buka_untuk(p_id_mapel, private.norm_nama(v_siswa), s.nama) is not null then
    return jsonb_build_object('lama', true);
  end if;
  v_berlaku := v_now + coalesce((k->>'masaBukaHari')::int, 7) * 86400000::bigint;
  v_bid := 'BKS-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
  insert into public.bl_buka (id, waktu, id_rombel, nama, kunci_nama, id_mapel, smt, n, sesi, alasan, oleh, berlaku_ms, asal)
  values (v_bid, v_waktu, mp.id_rombel, v_siswa, private.norm_nama(v_siswa), p_id_mapel, s.smt, s.n, s.nama, v_alasan, st.nama, v_berlaku, 'supabase');
  insert into public.buka_siswa (id_mapel, kunci_nama, sesi, berlaku_ms) values (p_id_mapel, private.norm_nama(v_siswa), s.nama, v_berlaku);
  insert into public.bl_antrean (jenis, data) values ('buka_sesi', jsonb_build_object('id', v_bid, 'waktu', v_waktu, 'idRombel', mp.id_rombel, 'nama', v_siswa,
    'idMapel', p_id_mapel, 'smt', s.smt, 'n', s.n, 'sesi', s.nama, 'alasan', v_alasan, 'oleh', st.nama, 'peran', st.peran, 'idStaf', st.id, 'berlakuMs', v_berlaku));
  return jsonb_build_object('riwayat', private.bl_buka_riwayat_staf(v_id, p_id_mapel),
    'berlaku', to_char(to_timestamp(v_berlaku / 1000.0) at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS'));
end $$;

create or replace function public.bl_staf_buka_cabut(p_tanda text, p_id_mapel text, p_id_buka text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.m_staf; b public.bl_buka; v_teks text;
begin
  if v_id is null or not exists (select 1 from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel) then return jsonb_build_object('lama', true); end if;
  select * into st from public.m_staf where id = v_id;
  select * into b from public.bl_buka where id = p_id_buka;
  if st.id is null or b.id is null or b.id_mapel <> p_id_mapel or not private.staf_lihat_siswa(v_id, p_id_mapel, b.kunci_nama) then return jsonb_build_object('lama', true); end if;
  v_teks := 'Dicabut ' || to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS') || ' oleh ' || st.nama;
  update public.bl_buka set dicabut = v_teks where id = b.id;
  delete from public.buka_siswa where id_mapel = b.id_mapel and kunci_nama = b.kunci_nama and sesi = b.sesi and berlaku_ms = b.berlaku_ms;
  insert into public.bl_antrean (jenis, data) values ('buka_cabut', jsonb_build_object('id', b.id, 'teks', v_teks, 'idMapel', b.id_mapel, 'nama', b.nama, 'sesi', b.sesi,
    'oleh', st.nama, 'peran', st.peran, 'idStaf', st.id));
  return jsonb_build_object('riwayat', private.bl_buka_riwayat_staf(v_id, p_id_mapel));
end $$;

create or replace function public.bl_staf_sesi_baca(p_tanda text, p_id_mapel text, p_id_materi text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); mp public.bl_mapel; v_siswa jsonb; v_total int; v_sudah int;
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  if not exists (select 1 from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel) then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  if not exists (select 1 from private.induk_sidik where tabel = 'salin:baca') then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  select * into mp from public.bl_mapel where id_mapel = p_id_mapel and aktif;
  if not found then return jsonb_build_object('lama', true, 'alasan', 'mapel'); end if;
  with sw as (select distinct on (s.kunci_nama) s.nama, s.kunci_nama from public.bl_siswa s where s.id_rombel = mp.id_rombel and btrim(s.nama) <> '' and private.staf_lihat_siswa(v_id, p_id_mapel, s.kunci_nama))
  select coalesce(jsonb_agg(jsonb_build_object('nama', sw.nama, 'sudah', b.kunci_nama is not null, 'terakhir', coalesce(b.terakhir, ''), 'jumlah', coalesce(b.jumlah, 0)) order by sw.nama), '[]'),
         count(*), count(b.kunci_nama)
    into v_siswa, v_total, v_sudah
    from sw left join public.bl_baca b on b.id_rombel = mp.id_rombel and b.id_materi = btrim(p_id_materi) and b.kunci_nama = sw.kunci_nama;
  return jsonb_build_object('total', v_total, 'sudah', v_sudah, 'belum', v_total - v_sudah, 'siswa', v_siswa);
end $$;

create or replace function public.bl_staf_diskusi(p_tanda text, p_id_mapel text, p_id_materi text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); iz public.bl_izin; m public.bl_materi; mp public.bl_mapel; v_jw jsonb; v_belum jsonb; v_total int;
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into iz from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel;
  if not found then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  select * into m from public.bl_materi where id_materi = p_id_materi;
  if not found or m.id_mapel <> p_id_mapel or m.jenis <> 'Diskusi' then return jsonb_build_object('lama', true, 'alasan', 'materi'); end if;
  select * into mp from public.bl_mapel where id_mapel = p_id_mapel;
  select coalesce(jsonb_agg(jsonb_build_object(
      'siswa', j.nama, 'jawaban', j.jawaban, 'nilai', j.nilai, 'waktu', coalesce(private.waktu_teks(j.waktu_kirim), ''),
      'kata', (private.nd_hitung(j.jawaban)).kata, 'tautan', (private.nd_hitung(j.jawaban)).tautan, 'komentar', j.komentar,
      'bolehNilai', true) order by j.waktu_kirim nulls last), '[]'::jsonb)
    into v_jw from public.bl_jawaban j where j.id_mapel = p_id_mapel and j.id_materi = p_id_materi
      and left(btrim(coalesce(j.jawaban, '')), 20) <> '[Diselesaikan Admin]'
      and (iz.saring is null or j.kunci_nama = any(iz.saring));
  select count(*), coalesce(jsonb_agg(s.nama order by s.nama) filter (where not exists (
      select 1 from public.bl_jawaban j where j.id_mapel = p_id_mapel and j.id_materi = p_id_materi and j.kunci_nama = s.kunci_nama)), '[]'::jsonb)
    into v_total, v_belum from public.bl_siswa s where s.id_rombel = mp.id_rombel and (iz.saring is null or s.kunci_nama = any(iz.saring));
  return jsonb_build_object('judul', m.judul, 'pertanyaan', '', 'total', v_total, 'jawaban', v_jw, 'belum', v_belum, 'bolehNilai', iz.nilai);
end;
$$;

create or replace function public.uj_kode_daftar(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb := private.uj_kode_ctx(p_tanda, p_id_mapel);
begin
  if c is null then return jsonb_build_object('lama', true); end if;
  return jsonb_build_object('siswa', private.uj_kode_daftar_staf(c->>'id', p_id_mapel, c->>'idRombel'), 'panjang', 6, 'sumber', 'supabase');
end $$;

create or replace function public.uj_kode_buat(p_tanda text, p_id_mapel text, p_opsi jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb := private.uj_kode_ctx(p_tanda, p_id_mapel); v_mode text; v_target text; r record; v_baru text; v_coba int; v_ubah jsonb := '[]';
begin
  if c is null then return jsonb_build_object('lama', true); end if;
  v_mode := case when coalesce((p_opsi->>'semua')::boolean, false) then 'semua' when coalesce((p_opsi->>'hanyaKosong')::boolean, false) then 'kosong' else 'satu' end;
  v_target := lower(btrim(coalesce(p_opsi->>'nama', '')));
  if v_mode = 'satu' and v_target = '' then return jsonb_build_object('galat', 'Pilih satu siswa, atau buat kode untuk seluruh kelas.'); end if;
  perform pg_advisory_xact_lock(hashtext('uj_kode'));
  for r in select * from public.uj_kode where id_rombel = c->>'idRombel' order by nama loop
    if not private.staf_lihat_siswa(c->>'id', p_id_mapel, r.kunci_nama) then continue; end if;
    if v_mode = 'satu' and lower(r.nama) <> v_target then continue; end if;
    if v_mode = 'kosong' and r.kode <> '' then continue; end if;
    v_coba := 0;
    loop
      v_baru := private.uj_kode_acak(); v_coba := v_coba + 1;
      exit when not exists (select 1 from public.uj_kode where kode = v_baru) or v_coba >= 500;
    end loop;
    if exists (select 1 from public.uj_kode where kode = v_baru) then return jsonb_build_object('galat', 'Gagal membuat kode yang unik. Coba lagi.'); end if;
    update public.uj_kode set kode = v_baru, diubah_ms = private.ms_kini() where id_rombel = r.id_rombel and nama = r.nama;
    update public.uj_status set bahan = bahan || jsonb_build_object('kodeHash', private.sha256_hex(v_baru))
      where id_rombel = r.id_rombel and kunci_nama = r.kunci_nama and bahan is not null;
    v_ubah := v_ubah || jsonb_build_array(jsonb_build_object('r', r.id_rombel, 'nama', r.nama, 'kode', v_baru));
  end loop;
  if jsonb_array_length(v_ubah) = 0 then
    return jsonb_build_object('galat', case v_mode when 'satu' then 'Siswa itu tidak ditemukan di kelas ini.' when 'kosong' then 'Semua siswa sudah punya kode akses.' else 'Belum ada siswa di kelas ini.' end);
  end if;
  insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'kode', 'kode', v_ubah,
    'catat', jsonb_build_object('peran', c->>'peran', 'id', p_id_mapel, 'nama', c->>'nama', 'aksi', 'Generate kode akses',
      'detail', case v_mode when 'satu' then 'satu siswa' when 'kosong' then 'siswa tanpa kode' else 'seluruh kelas' end || ' · ' || jsonb_array_length(v_ubah) || ' kode baru')));
  return jsonb_build_object('diubah', jsonb_array_length(v_ubah), 'siswa', private.uj_kode_daftar_staf(c->>'id', p_id_mapel, c->>'idRombel'), 'sumber', 'supabase');
end $$;

create or replace function public.uj_staf_terkunci(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); v_rombel text; v_out jsonb;
begin
  if v_id is null or not exists (select 1 from public.bl_staf where id_pengguna = v_id) then return jsonb_build_object('lama', true); end if;
  if not private.uj_staf_mapel(v_id, p_id_mapel) then return jsonb_build_object('lama', true); end if;
  select id_rombel into v_rombel from public.bl_mapel where id_mapel = p_id_mapel;
  if v_rombel is null then return jsonb_build_object('lama', true); end if;
  select coalesce(jsonb_agg(jsonb_build_object('idUjian', s.id_ujian, 'judul', m.judul, 'nama', s.nama, 'percobaan', s.percobaan::text) order by s.nama), '[]'::jsonb)
    into v_out
    from public.uj_sesi s join public.bl_materi m on m.id_materi = s.id_ujian and m.id_mapel = p_id_mapel and m.jenis = 'Ujian'
   where s.id_rombel = v_rombel and s.terkunci and private.staf_lihat_siswa(v_id, p_id_mapel, s.kunci_nama);
  return jsonb_build_object('daftar', v_out, 'sumber', 'supabase');
end $$;

create or replace function public.uj_staf_buka_kunci(p_tanda text, p_id_mapel text, p_id_ujian text, p_nama text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.bl_staf; v_rombel text; s public.uj_sesi; v_now bigint := private.ms_kini();
begin
  select * into st from public.bl_staf where id_pengguna = v_id;
  if v_id is null or not found then return jsonb_build_object('lama', true); end if;
  if not private.uj_staf_mapel(v_id, p_id_mapel) then return jsonb_build_object('lama', true); end if;
  if not exists (select 1 from public.bl_materi where id_materi = p_id_ujian and id_mapel = p_id_mapel and jenis = 'Ujian') then
    return jsonb_build_object('galat', 'Ujian ini bukan milik mapel yang Anda ampu.');
  end if;
  if not private.staf_lihat_siswa(v_id, p_id_mapel, private.norm_nama(p_nama)) then
    return jsonb_build_object('galat', 'Siswa ini bukan di unit yang Anda pegang. Hubungi tutor unitnya atau admin.');
  end if;
  select id_rombel into v_rombel from public.bl_mapel where id_mapel = p_id_mapel;
  select * into s from public.uj_sesi where id_ujian = p_id_ujian and id_rombel = v_rombel and kunci_nama = private.norm_nama(p_nama) for update;
  if not found then return jsonb_build_object('galat', 'Data percobaan ujian siswa tidak ditemukan.'); end if;
  update public.uj_sesi set terkunci = false, percobaan = 0, diubah_ms = v_now, sumber = 'supabase'
   where id_ujian = s.id_ujian and id_rombel = s.id_rombel and kunci_nama = s.kunci_nama;
  update public.uj_status set bahan = bahan || jsonb_build_object('terkunci', false, 'percobaan', 0), lokal_ms = greatest(v_now, coalesce(cermin_ms, 0) + 1)
   where id_ujian = s.id_ujian and id_rombel = s.id_rombel and kunci_nama = s.kunci_nama and bahan is not null;
  insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'buka_kunci', 'idUjian', s.id_ujian, 'idRombel', s.id_rombel,
    'nama', s.nama, 'waktuMs', v_now, 'oleh', st.nama, 'olehId', st.id_pengguna, 'olehPeran', st.peran));
  return jsonb_build_object('sukses', true, 'sumber', 'supabase');
end $$;

create or replace function public.bdn_baca(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); l public.bdn_lingkup; o jsonb;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into l from public.bdn_lingkup where id_pengguna = v_id;
  if not found then return jsonb_build_object('lama', true); end if;
  if l.ms <= private.salinan_kotor('bdn') then return jsonb_build_object('lama', true, 'alasan', 'basi'); end if;
  with sc as (select * from jsonb_to_recordset(l.mapel) as sc(m text, nm text, rb text, nrb text, t jsonb, milik boolean, tp boolean, s jsonb)),
  g as (
    select j.id_mapel, max(sc.nm) nama_mapel, max(sc.rb) id_rombel, max(sc.nrb) nama_rombel, j.id_materi, coalesce(max(j.judul), '') judul,
           count(*) filter (where btrim(coalesce(j.nilai, '')) = '') belum, count(*) jawaban,
           coalesce(to_jsonb((array_agg(j.nama order by j.waktu_kirim nulls last) filter (where btrim(coalesce(j.nilai, '')) = ''))[1:12]), '[]'::jsonb) siswa,
           coalesce((extract(epoch from min(j.waktu_kirim) filter (where btrim(coalesce(j.nilai, '')) = '')) * 1000)::bigint, 0) terlama_ms,
           coalesce((extract(epoch from max(j.waktu_kirim) filter (where btrim(coalesce(j.nilai, '')) = '')) * 1000)::bigint, 0) terbaru_ms,
           coalesce(to_char(min(j.waktu_kirim) filter (where btrim(coalesce(j.nilai, '')) = '') at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS'), '') terlama,
           coalesce((array_agg(sc.t))[1], '[]'::jsonb) tutor, coalesce(bool_or(sc.milik), false) milik, coalesce(bool_or(sc.tp), false) tp
      from public.bl_jawaban j join sc on sc.m = j.id_mapel and (sc.s is null or jsonb_typeof(sc.s) <> 'array' or sc.s ? j.kunci_nama)
     where j.jenis = 'Diskusi' and btrim(coalesce(j.jawaban, '')) <> '' and left(btrim(j.jawaban), 20) <> '[Diselesaikan Admin]'
     group by j.id_mapel, j.id_materi
    having count(*) filter (where btrim(coalesce(j.nilai, '')) = '') > 0),
  pt as (select t.nama, sum(g.belum) b, count(*) d, coalesce(min(nullif(g.terlama_ms, 0)), 0) tl
           from g cross join lateral jsonb_array_elements_text(g.tutor) t(nama) group by t.nama)
  select jsonb_build_object('nama', l.nama, 'peran', l.peran, 'sekarangMs', private.ms_kini(),
    'total', (select coalesce(sum(belum), 0) from g),
    'diskusi', (select coalesce(jsonb_agg(jsonb_build_object('idMapel', id_mapel, 'namaMapel', nama_mapel, 'idRombel', id_rombel, 'namaRombel', nama_rombel,
           'idMateri', id_materi, 'judul', judul, 'belum', belum, 'jawaban', jawaban, 'siswa', siswa, 'terlama', terlama, 'terlamaMs', terlama_ms,
           'terbaruMs', terbaru_ms, 'tutor', tutor, 'milikSaya', milik, 'tanpaPengampu', tp)
           order by case when terlama_ms > 0 then terlama_ms else 9e15 end, belum desc), '[]'::jsonb) from g),
    'perTutor', (select coalesce(jsonb_agg(jsonb_build_object('nama', nama, 'belum', b, 'diskusi', d, 'terlamaMs', tl) order by b desc), '[]'::jsonb) from pt),
    'sumber', 'supabase') into o;
  return o;
end; $$;

