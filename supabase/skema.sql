--
-- PostgreSQL database dump
--



SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: private; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA private;


--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA public;


--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS 'standard public schema';


SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: abs_wb_catat; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.abs_wb_catat (
    uid text NOT NULL,
    id_pengguna text NOT NULL,
    tanggal text NOT NULL,
    id_rombel text NOT NULL,
    kode_mapel text NOT NULL,
    unit text DEFAULT ''::text NOT NULL,
    id_wb text NOT NULL,
    nama text,
    status text NOT NULL,
    ket text,
    oleh text,
    jam text,
    dibuat_ms bigint NOT NULL,
    diproses_ms bigint,
    galat text
);


--
-- Name: abs_wb_terbaru(text, text, text, text, text, bigint); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.abs_wb_terbaru(p_tanggal text, p_rombel text, p_mapel text, p_unit text, p_id_wb text, p_snap_ms bigint) RETURNS public.abs_wb_catat
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select c.* from public.abs_wb_catat c
   where c.tanggal = p_tanggal and c.id_rombel = p_rombel and c.kode_mapel = p_mapel and c.unit = p_unit and c.id_wb = p_id_wb
     and c.galat is null and (c.diproses_ms is null or c.diproses_ms > p_snap_ms or c.dibuat_ms > p_snap_ms)
   order by c.dibuat_ms desc limit 1;
$$;


--
-- Name: ah_cari(jsonb, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ah_cari(k jsonb, v_kode text) RETURNS jsonb
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $_$
  select w.value || jsonb_build_object('id', w.key) from jsonb_each(k -> 'wb') w
   where lower(w.key) = lower(btrim(v_kode))
      or (coalesce(w.value ->> 'nisn', '') <> '' and (w.value ->> 'nisn' = btrim(v_kode)
          or (btrim(v_kode) ~ '^\d+$' and w.value ->> 'nisn' ~ '^\d+$' and ltrim(w.value ->> 'nisn', '0') = ltrim(btrim(v_kode), '0'))))
   order by (coalesce(w.value ->> 'status', '') in ('', 'Aktif')) desc limit 1 $_$;


--
-- Name: ah_kategori(jsonb, text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ah_kategori(k jsonb, v_rombel text, v_unit text, v_datang text) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO ''
    AS $$
declare m text := ''; x jsonb; sel int;
begin
  for x in select * from jsonb_array_elements(coalesce(k -> 'acuan' -> v_rombel, '[]')) loop
    if coalesce(x ->> 'unit', '') <> '' and v_unit <> '' and not (v_unit = any (array(select btrim(u) from unnest(string_to_array(x ->> 'unit', ',')) u))) then continue; end if;
    if m = '' or (x ->> 'mulai') < m then m := x ->> 'mulai'; end if;
  end loop;
  if m = '' then m := left(coalesce(k ->> 'jamBuka', ''), 5); end if;
  if m = '' or private.ah_menit(m) < 0 or private.ah_menit(v_datang) < 0 then return jsonb_build_object('kategori', '', 'telat', 0, 'acuan', ''); end if;
  sel := private.ah_menit(v_datang) - private.ah_menit(m);
  return jsonb_build_object('kategori', case when sel > 15 then 'Terlambat' else 'Tepat waktu' end, 'telat', case when sel > 15 then sel else 0 end, 'acuan', m);
end $$;


--
-- Name: ah_menit(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ah_menit(j text) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when j ~ '^\d{1,2}:\d{2}' then split_part(j, ':', 1)::int * 60 + substr(split_part(j, ':', 2), 1, 2)::int else -1 end $$;


--
-- Name: ah_siap(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ah_siap(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_staf text; s record; k jsonb; v_ms bigint;
begin
  v_staf := private.tanda_staf(p_tanda);
  if v_staf is null then return null; end if;
  select * into s from public.m_staf where id = v_staf;
  if s is null or not s.aktif or coalesce(s.peran_kustom, '') <> '' or s.peran not in ('Admin', 'Kepala Sekolah') then return null; end if;
  select isi, ms into k, v_ms from public.ah_konteks where id = 1;
  if k is null or k ->> 'tanggal' <> to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD') or v_ms < private.ms_kini() - 7200000 then return null; end if;
  return jsonb_build_object('k', k, 'nama', s.nama, 'peran', s.peran);
end $$;


--
-- Name: ah_tulis(text, text, jsonb, text, text, text, text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ah_tulis(v_tgl text, v_wb text, w jsonb, v_status text, v_datang text, v_pulang text, v_ket text, v_oleh text, v_uid text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  insert into public.ah_hadir (tanggal, id_wb, nama, rombel, status, datang, pulang, ket, oleh, ms)
  values (v_tgl, v_wb, w ->> 'nama', w ->> 'rombel', v_status, v_datang, v_pulang, v_ket, v_oleh, private.ms_kini())
  on conflict (tanggal, id_wb) do update set status = excluded.status, datang = excluded.datang, pulang = excluded.pulang, ket = excluded.ket,
     oleh = excluded.oleh, ms = excluded.ms;
  insert into public.bl_antrean (jenis, data) values ('ah_tulis', jsonb_build_object('tanggal', v_tgl, 'idWb', v_wb, 'nama', w ->> 'nama', 'rombel', w ->> 'rombel',
    'status', v_status, 'datang', v_datang, 'pulang', v_pulang, 'ket', v_ket, 'oleh', v_oleh, 'uid', v_uid));
end $$;


--
-- Name: antrean_bangunkan(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.antrean_bangunkan() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_url text; v_ms bigint; v_kini bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  -- tidak pernah menunggu: transaksi lain yang sedang memegang baris ini pasti sedang membangunkan
  select ms into v_ms from private.antrean_bangun where id = 1 for update skip locked;
  if not found or v_ms > v_kini - 20000 then return null; end if;
  update private.antrean_bangun set ms = v_kini where id = 1;
  select nilai into v_url from private.konfig where kunci = 'url_apps_script';
  if v_url is not null then
    perform net.http_post(url := v_url, body := jsonb_build_object('fn', 'waSbAntrean', 'args', '[]'::jsonb),
      headers := '{"Content-Type": "application/json"}'::jsonb, timeout_milliseconds := 30000);
  end if;
  return null;
exception when others then return null;
end;
$$;


--
-- Name: bl_baca_ikut(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.bl_baca_ikut() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  insert into public.bl_baca (id_rombel, id_materi, kunci_nama, id_mapel, nama, pertama, terakhir, jumlah)
  values (new.id_rombel, new.id_materi, new.kunci_nama, new.id_mapel, new.nama, new.pertama, new.terakhir,
          case when tg_op = 'UPDATE' then greatest(new.jumlah - old.jumlah, 1) else new.jumlah end)
  on conflict (id_rombel, id_materi, kunci_nama) do update set terakhir = greatest(public.bl_baca.terakhir, excluded.terakhir),
    jumlah = public.bl_baca.jumlah + excluded.jumlah;
  return new;
end $$;


--
-- Name: bl_buka_riwayat(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.bl_buka_riwayat(p_id_mapel text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce(jsonb_agg(x.o order by x.waktu desc, x.id desc), '[]') from (
    select b.waktu, b.id, jsonb_build_object('id', b.id, 'waktu', b.waktu, 'nama', b.nama, 'sesi', b.sesi, 'alasan', b.alasan, 'oleh', b.oleh,
      'berlaku', to_char(to_timestamp(b.berlaku_ms / 1000.0) at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS'),
      'status', case when b.dicabut <> '' then 'Dicabut' when b.berlaku_ms > private.ms_kini() then 'Aktif' else 'Kedaluwarsa' end) o
    from public.bl_buka b where b.id_mapel = p_id_mapel order by b.waktu desc, b.id desc limit 60) x
$$;


--
-- Name: bl_sesi_bertugas(text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.bl_sesi_bertugas(p_id_mapel text, k jsonb) RETURNS TABLE(nama text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select distinct private.ta_parse(m.sesi, k)->>'sesiKey' from public.km_materi m
   where m.id_mapel = p_id_mapel and m.jenis in ('Diskusi', 'Ujian') and m.status = 'Aktif' and private.ta_parse(m.sesi, k)->>'sesiKey' <> ''
$$;


--
-- Name: buka_untuk(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.buka_untuk(p_id_mapel text, p_kunci text, p_sesi text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select case
    when exists (select 1 from public.buka_siswa where id_mapel = p_id_mapel and kunci_nama = p_kunci and sesi = p_sesi and berlaku_ms > private.ms_kini()) then 'tutor'
    when exists (select 1 from public.buka_massal where id_mapel = p_id_mapel and sesi = p_sesi and private.ms_kini() between dari_ms and sampai_ms) then 'susulan'
  end;
$$;


--
-- Name: bl_materi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_materi (
    id_materi text NOT NULL,
    id_mapel text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    judul text DEFAULT ''::text NOT NULL,
    smt integer,
    n integer
);


--
-- Name: gerbang_sesi(public.bl_materi, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.gerbang_sesi(p_materi public.bl_materi, p_kunci text) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s public.bl_sesi; v_now bigint := private.ms_kini();
begin
  if p_materi.jenis not in ('Diskusi', 'Ujian') or p_materi.smt is null then return ''; end if;
  select * into s from public.bl_sesi where smt = p_materi.smt and n = p_materi.n;
  if not found then return ''; end if;
  if v_now < s.mulai_ms then
    return 'Sesi ini belum dibuka. Dibuka pada ' || array_to_string(array[split_part(s.mulai_iso, '-', 3), split_part(s.mulai_iso, '-', 2), split_part(s.mulai_iso, '-', 1)], '/') || '.';
  end if;
  if v_now <= s.selesai_ms then return ''; end if;
  if private.buka_untuk(p_materi.id_mapel, p_kunci, s.nama) is not null then return ''; end if;
  return 'Sesi ini sudah berakhir pada ' || array_to_string(array[split_part(s.selesai_iso, '-', 3), split_part(s.selesai_iso, '-', 2), split_part(s.selesai_iso, '-', 1)], '/') ||
    ', jadi pengerjaan ditutup. Bila Anda berhalangan, minta tutor pengampu untuk membukakan sesi ini.';
end;
$$;


--
-- Name: hon_hak(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.hon_hak(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text; h jsonb;
begin
  v_id := private.tanda_staf(p_tanda);
  if v_id is null or not private.keu_segar() then return null; end if;
  if coalesce((select t.ms from public.keu_sinkron t where t.tabel = 'tampil'), 0)
     < coalesce((select k.ms from public.keu_sinkron k where k.tabel = 'kotor_hon'), 0) + 5000 then return null; end if;
  if (select isi #>> '{}' from public.keu_tampil where kunci = 'honHari') is distinct from to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD') then return null; end if;
  h := (select isi -> v_id from public.keu_tampil where kunci = 'honStaf');
  if h is null or jsonb_typeof(h) <> 'array' or jsonb_array_length(h) < 5 then return null; end if;
  return h;
end; $$;


--
-- Name: ind_ref_dari_baris(text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ind_ref_dari_baris(p_tabel text, p_baris jsonb) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if p_tabel = 'rombel' then
    perform private.ind_ref_ganti('rombel', p_baris ->> '_id', p_baris ->> 'NAMA ROMBEL', coalesce((p_baris ->> 'AKTIF')::boolean, false));
  elsif p_tabel = 'tutor' then
    perform private.ind_ref_ganti('tutor', p_baris ->> '_id', p_baris ->> 'NAMA TUTOR', coalesce((p_baris ->> 'AKTIF')::boolean, false));
  elsif p_tabel = 'mapel' then
    perform private.ind_ref_ganti('mapel', p_baris ->> '_id', p_baris ->> 'NAMA MAPEL', true);
  end if;
exception when others then null;
end $$;


--
-- Name: ind_ref_ganti(text, text, text, boolean); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ind_ref_ganti(p_ref text, p_id text, p_nama text, p_aktif boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare r record;
begin
  for r in select kunci from public.ind_tampil where kunci like 'ind:%' and jsonb_typeof(isi -> 'ref' -> p_ref) = 'array' loop
    update public.ind_tampil t set isi = jsonb_set(t.isi, array['ref', p_ref],
      coalesce((select jsonb_agg(e) from jsonb_array_elements(t.isi -> 'ref' -> p_ref) e where e ->> 'id' <> p_id), '[]'::jsonb)
      || jsonb_build_array(jsonb_build_object('id', p_id, 'nama', coalesce(nullif(p_nama, ''), p_id), 'aktif', p_aktif)))
    where t.kunci = r.kunci;
    perform private.ind_tulis_tandai(r.kunci);
  end loop;
end $$;


--
-- Name: m_staf; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.m_staf (
    id text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    kunci_nama text DEFAULT ''::text NOT NULL,
    peran text DEFAULT ''::text NOT NULL,
    peran_kustom text DEFAULT ''::text NOT NULL,
    aktif boolean DEFAULT false NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: ind_staf(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ind_staf(p_tanda text) RETURNS public.m_staf
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s public.m_staf; v_staf text;
begin
  v_staf := private.tanda_staf(p_tanda);
  if v_staf is null then return null; end if;
  select * into s from public.m_staf where id = v_staf;
  if s.id is null or not s.aktif or coalesce(s.peran_kustom, '') <> '' then return null; end if;
  if not coalesce((select t.ms > private.ms_kini() - 3600000 and t.ms > coalesce((select k.ms from public.ind_sinkron k where k.tabel = 'kotor'), 0)
                     from public.ind_sinkron t where t.tabel = 'tampil'), false) then return null; end if;
  return s;
end $$;


--
-- Name: ind_tulis_tandai(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ind_tulis_tandai(p_kunci text) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  insert into private.ind_tulis values (p_kunci, private.ms_kini()) on conflict (kunci) do update set ms = excluded.ms;
  update public.ind_tampil set sidik = '' where kunci = p_kunci;
$$;


--
-- Name: induk2_jejak(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.induk2_jejak() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_lama jsonb; v_baru jsonb;
begin
  if current_setting('induk2.tanpa_jejak', true) = '1' then return coalesce(new, old); end if;
  if tg_op <> 'INSERT' then v_lama := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then v_baru := to_jsonb(new); end if;
  if tg_op = 'UPDATE' and v_lama = v_baru then return new; end if;
  insert into public.induk2_riwayat (tabel, kunci, aksi, oleh, lama, baru)
  values (tg_table_name, coalesce(v_baru, v_lama) ->> tg_argv[0], lower(tg_op), coalesce(current_setting('induk2.oleh', true), ''), v_lama, v_baru);
  return coalesce(new, old);
end $$;


--
-- Name: induk2_pesan(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.induk2_pesan(p_state text, p_constraint text, p_pesan text) RETURNS text
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$
  select case
    when p_state = '23503' and p_pesan like 'update or delete on table%' then 'Data masih dipakai di tabel lain; nonaktifkan saja.'
    when p_state = '23503' and p_constraint like 'keu_ker%' then 'Tagihan tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%program%' then 'Program tidak ditemukan.'
    when p_state = '23503' and p_constraint like 'tugas_tambahan%' then 'Pengguna tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%tutor%' then 'Tutor tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%rombel%' then 'Rombel tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%mapel%' then 'Mapel tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%unit%' then 'Unit belajar tidak ditemukan.'
    when p_state = '23505' and p_constraint = 'keu_tf_menunggu' then 'Pembayaran untuk tagihan ini sudah dikonfirmasi dan sedang menunggu pemeriksaan bendahara. Tagihan dapat dibuka lagi setelah pemeriksaan selesai.'
    when p_state = '23505' and p_constraint = 'keu_kw_id_transaksi' then 'Kwitansi untuk transaksi ini sudah terbit. Cetak lagi.'
    when p_state = '23505' and p_constraint = 'keu_slip_id_rekap' then 'Slip untuk rekap honor ini sudah terbit. Unduh lagi.'
    when p_state = '23505' and p_constraint in ('keu_kw_kode', 'keu_slip_kode') then 'Kode verifikasi kembar. Cetak lagi.'
    when p_state = '23505' and p_constraint = 'enroll_mapel_aktif_unik' then 'Mapel ini sudah aktif di rombel tersebut.'
    when p_state = '23505' and p_constraint = 'unit_belajar_utama' then 'Hanya boleh satu unit utama.'
    when p_state = '23505' and p_constraint = 'pengaturan_satu' then 'Pengaturan lembaga hanya satu baris.'
    when p_state = '23505' and p_constraint = 'pengguna_nama_aktif' then 'Sudah ada pengguna aktif dengan nama yang sama. Beri pembeda (mis. tambah inisial).'
    when p_state = '23505' then 'Kode/ID sudah dipakai.'
    when p_state = '23514' and p_constraint like 'keu_%_jumlah_check' then 'Jumlah tidak boleh negatif.'
    when p_state = '23514' and p_constraint like 'keu_%_pokok_check' then 'Jumlah tidak boleh negatif.'
    when p_state = '23514' and p_constraint like 'keu_%_biaya_admin_check' then 'Biaya admin tidak boleh negatif.'
    when p_state = '23514' and p_constraint like 'keu_%_jenis_check' then 'Jenis tidak sah (Pemasukan, Pengeluaran, atau Mutasi).'
    when p_state = '23514' and p_constraint like 'keu_%_status_check' then 'Status tidak sah.'
    when p_state = '23514' and p_constraint like 'keu_tag_sasaran%' then 'Sasaran harus Semua, Program, Rombel, atau Siswa.'
    when p_state = '23514' and p_constraint like '%semester%' then 'Semester harus Ganjil atau Genap.'
    when p_state = '23514' and p_constraint like '%tahun_pelajaran%' then 'Tahun pelajaran harus seperti 2026/2027.'
    when p_state = '23514' and p_constraint like '%jam_%' then 'Jam harus seperti 09:00.'
    when p_state = '23514' and p_constraint like '%kode_hash%' then 'Kode akses hanya boleh disimpan sebagai hash.'
    when p_state = '23514' and p_constraint like 'pengguna_status%' then 'Status harus Aktif atau Nonaktif.'
    when p_state = '23514' and p_constraint = 'peran_bukan_bawaan' then 'Nama itu sudah dipakai peran bawaan.'
    when p_state = '23514' and p_constraint like 'peran_dasar%' then 'Pilih peran dasar.'
    when p_state = '23514' and p_constraint like 'izin_peran_peran%' then 'Peran Admin selalu penuh dan tidak dapat diubah.'
    when p_state = '23514' and p_constraint like 'izin_peran_tingkat%' then 'Tingkat izin harus tidak, lihat, atau ubah.'
    when p_state = '23514' and p_constraint like '%_kunci' then 'Kunci data tidak sesuai isinya (' || p_constraint || ').'
    when p_state = '23514' then 'Isian wajib kosong atau tidak sah (' || coalesce(p_constraint, '') || ').'
    when p_state = '23502' then 'Isian wajib kosong.'
    when p_state = '22P02' then 'Isian angka tidak sah.'
    else p_pesan end
$$;


--
-- Name: induk2_simpan(text, text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.induk2_simpan(p_n text, p_id text, p_isi jsonb) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare t record; v_lama jsonb; v_rek jsonb; v_kol text; v_bawaan jsonb;
begin
  select * into t from private.induk2_tabel(p_n);
  if t.tabel is null then raise exception 'tabel tidak dikenal: %', p_n using errcode = 'P0001'; end if;
  execute format('select to_jsonb(x) from public.%I x where %I = $1', t.tabel, t.kunci) into v_lama using p_id;
  if v_lama is null then
    select coalesce(jsonb_object_agg(column_name, case when data_type = 'boolean' then to_jsonb(coalesce(column_default, 'true')::boolean)
        else to_jsonb(coalesce(substring(column_default from '^''(.*)''::text$'), '')) end), '{}')
      into v_bawaan
      from information_schema.columns where table_schema = 'public' and table_name = t.tabel and is_nullable = 'NO';
  end if;
  v_rek := coalesce(v_lama, v_bawaan, '{}') || coalesce(p_isi, '{}') || jsonb_build_object(t.kunci, p_id);
  for v_kol in select column_name from information_schema.columns where table_schema = 'public' and table_name = t.tabel and is_nullable = 'YES' loop
    if v_rek ? v_kol and coalesce(v_rek ->> v_kol, '') = '' then v_rek := jsonb_set(v_rek, array[v_kol], 'null'); end if;
  end loop;
  if p_n = 'unit' and coalesce((v_rek ->> 'utama')::boolean, false) then
    update public.unit_belajar set utama = false where utama and id <> p_id;
  end if;
  select string_agg(format('%I = excluded.%I', column_name, column_name), ', ') into v_kol
    from information_schema.columns where table_schema = 'public' and table_name = t.tabel and column_name <> t.kunci;
  execute format('insert into public.%I as x select * from jsonb_populate_record(null::public.%I, $1) on conflict (%I) do update set %s'
    || ' where to_jsonb(x) is distinct from to_jsonb(excluded)', t.tabel, t.tabel, t.kunci, v_kol) using v_rek;
end $_$;


--
-- Name: induk2_tabel(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.induk2_tabel(p text, OUT tabel text, OUT kunci text) RETURNS record
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$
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
    ('ujj', 'ujd_jadwal', 'id'), ('uja', 'ujd_aju', 'id'), ('ujp', 'ujd_perm', 'id'), ('ujk', 'ujd_akses', 'id'), ('ujh', 'ujd_hasil', 'id'),
    ('muj', 'ujm_masa', 'id'), ('slu', 'ujm_slot', 'id'), ('jun', 'ujm_unit', 'id'), ('pwu', 'ujm_pengawas', 'id'), ('twu', 'ujm_tambah', 'id'),
    ('plu', 'ujm_langgar', 'id'), ('bau', 'ujm_ba', 'id'), ('pcu', 'ujm_percobaan', 'id'), ('slj', 'ujm_soal', 'id'), ('sbl', 'khd_sesi', 'id'), ('pwb', 'khd_presensi', 'id'), ('pks', 'khd_ks', 'id'), ('kdd', 'khd_kode', 'id'), ('ahr', 'khd_harian', 'id')) x(n, t, k)
  where x.n = p
$$;


--
-- Name: induk2_urut(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.induk2_urut() RETURNS text[]
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$ select array['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas',
  'kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis',
  'rfd', 'rfs', 'rft', 'rfp', 'rfn', 'rfk', 'pdm', 'prb', 'mtr', 'pmw', 'sis', 'spin', 'prof', 'snon', 'nil', 'nu', 'ndis', 'rr', 'knk',
  'ujj', 'uja', 'ujp', 'ujk', 'ujh', 'muj', 'slu', 'jun', 'pwu', 'twu', 'plu', 'bau', 'pcu', 'slj', 'sbl', 'pwb', 'pks', 'kdd', 'ahr'] $$;


--
-- Name: induk2_utama(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.induk2_utama() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$ select coalesce((select nilai from private.konfig where kunci = 'induk2_sumber'), '') = 'supabase' $$;


--
-- Name: induk2_utama(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.induk2_utama(p text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$ select coalesce(p, '') = any (private.induk2_utama_daftar()) $$;


--
-- Name: induk2_utama_daftar(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.induk2_utama_daftar() RETURNS text[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select case when not private.induk2_utama() then '{}'::text[]
    else array(select btrim(x) from unnest(string_to_array(coalesce((select nilai from private.konfig where kunci = 'induk2_sumber_tabel'),
      'program,tutor,mapel,rombel,enroll'), ',')) x where btrim(x) <> '') end
$$;


--
-- Name: jarak_m(double precision, double precision, double precision, double precision); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.jarak_m(a1 double precision, o1 double precision, a2 double precision, o2 double precision) RETURNS double precision
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$
  select 2 * 6371000 * asin(sqrt(power(sin(radians(a2 - a1) / 2), 2) + cos(radians(a1)) * cos(radians(a2)) * power(sin(radians(o2 - o1) / 2), 2)))
$$;


--
-- Name: js_round(double precision); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.js_round(x double precision) RETURNS double precision
    LANGUAGE sql IMMUTABLE
    AS $$ select floor(x + 0.5) $$;


--
-- Name: keu_ada_tertunda(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_ada_tertunda(p_wb text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select exists (select 1 from public.keu_antrean where (p_wb is null or id_wb = p_wb) and not termuat and status <> 'gagal');
$$;


--
-- Name: keu_antrean_kunci_isi(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_antrean_kunci_isi() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
  new.kunci := coalesce(nullif(current_setting('keu.kunci', true), ''), new.kunci);
  return new;
end; $$;


--
-- Name: keu_gw_jaga(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_gw_jaga() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
  if old.status = 'Lunas' and (new.status is distinct from old.status
      or (old.id_transaksi <> '' and new.id_transaksi is distinct from old.id_transaksi)) then
    raise exception 'Pesanan % sudah lunas.', old.invoice using errcode = 'P0001';
  end if;
  return new;
end $$;


--
-- Name: keu_hak(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_hak(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text;
begin
  v_id := private.tanda_staf(p_tanda);
  if v_id is null then return null; end if;
  return (select isi -> v_id from public.keu_tampil where kunci = 'staf');
end; $$;


--
-- Name: keu_hak_laporan(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_hak_laporan(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb;
begin
  h := private.keu_hak(p_tanda);
  if h is null or jsonb_array_length(h) < 5 or not coalesce((h ->> 0)::boolean, false) or not private.keu_segar() or private.keu_ada_tertunda(null) then return null; end if;
  return h;
end; $$;


--
-- Name: keu_idem(text, text, text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_idem(p_fn text, p_tanda text, p_jenis text, p_isi jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_k text; v_staf text; r jsonb; v jsonb;
begin
  v_k := case when jsonb_typeof(p_isi) = 'object' then left(btrim(coalesce(p_isi ->> 'kunci', '')), 64) else '' end;
  if v_k <> '' then
    v_staf := private.tanda_staf(p_tanda);
    if v_staf is null then return jsonb_build_object('lama', true); end if;
    v_k := v_staf || ':' || v_k;
    perform pg_advisory_xact_lock(hashtext('keu_tulis'));
    select a.balasan into r from public.keu_antrean a where a.kunci = v_k and a.status <> 'gagal' and a.balasan is not null order by a.ms desc limit 1;
    if r is not null then return r || jsonb_build_object('ulang', true); end if;
    perform set_config('keu.kunci', v_k, true);
  end if;
  if p_fn = 'trx' then v := private.keu_trx_tulis0(p_tanda, p_jenis, p_isi);
  else v := private.keu_tulis0(p_tanda, p_jenis, p_isi); end if;
  if v_k <> '' then
    perform set_config('keu.kunci', '', true);
    if coalesce((v ->> 'sukses')::boolean, false) then
      update public.keu_antrean set balasan = v where kunci = v_k and balasan is null;
    end if;
  end if;
  return v;
end; $$;


--
-- Name: keu_nomor_catat(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_nomor_catat() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $_$
declare m text[];
begin
  m := regexp_match(new.nomor, '^(.+)/(\d{1,9})$');
  if m is not null then
    insert into public.keu_nomor (awalan, terakhir) values (m[1], m[2]::integer)
      on conflict (awalan) do update set terakhir = greatest(public.keu_nomor.terakhir, excluded.terakhir), diubah = now()
      where public.keu_nomor.terakhir < excluded.terakhir;
  end if;
  return null;
end $_$;


--
-- Name: keu_nomor_jaga(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_nomor_jaga() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
declare v_lama text; v_baru text; v_jenis text;
begin
  if tg_table_name = 'keu_kw' then
    v_lama := old.id_transaksi; v_baru := new.id_transaksi; v_jenis := 'Kwitansi';
  else
    v_lama := old.id_rekap; v_baru := new.id_rekap; v_jenis := 'Slip honor';
  end if;
  if (v_lama <> '' and v_baru is distinct from v_lama) or (old.kode <> '' and new.kode is distinct from old.kode) then
    raise exception '% nomor % sudah dipakai. Cetak lagi untuk mendapat nomor baru.', v_jenis, old.nomor using errcode = 'P0001';
  end if;
  return new;
end $$;


--
-- Name: keu_segar(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_segar() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce((select t.ms > private.ms_kini() - 4500000
                      and t.ms >= coalesce((select max(k.ms) from public.keu_sinkron k where k.tabel in ('kotor', 'kotor_staf')), 0) + 5000
                     from public.keu_sinkron t where t.tabel = 'tampil'), false);
$$;


--
-- Name: keu_staf_segar(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_staf_segar() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce((select t.ms > private.ms_kini() - 4500000
                      and t.ms >= coalesce((select k.ms from public.keu_sinkron k where k.tabel = 'kotor_staf'), 0) + 5000
                     from public.keu_sinkron t where t.tabel = 'tampil'), false);
$$;


--
-- Name: keu_tandai(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_tandai() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  insert into public.keu_sinkron (tabel, sidik, jumlah, ms) values (tg_argv[0], '', 0, private.ms_kini())
  on conflict (tabel) do update set ms = greatest(public.keu_sinkron.ms, excluded.ms);
  return null;
end $$;


--
-- Name: keu_tandai_termuat(jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_tandai_termuat(p_termuat jsonb) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  update public.keu_antrean a set termuat = true
   where not a.termuat and a.status <> 'gagal'
     and (a.id in (select jsonb_array_elements_text(p_termuat)) or (a.data ->> 'idTf') in (select jsonb_array_elements_text(p_termuat)));
$$;


--
-- Name: keu_tertunda(text, text, text[]); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_tertunda(p_tag text, p_wb text, p_jenis text[]) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce(sum(a.jumlah), 0) from public.keu_antrean a
   where a.id_tagihan = p_tag and a.id_wb = p_wb and a.jenis = any(p_jenis) and a.status <> 'gagal'
     and a.ms > private.ms_kini() - 30 * 86400000::bigint
     and not exists (select 1 from public.keu_trx x where x.id = a.id)
     and not exists (select 1 from public.keu_ker k where k.id = a.id);
$$;


--
-- Name: keu_tf_jaga(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_tf_jaga() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
  if old.status in ('Diterima', 'Ditolak') and new.status is distinct from old.status then
    raise exception 'Pengajuan transfer % sudah %.', old.id, old.status using errcode = 'P0001';
  end if;
  return new;
end $$;


--
-- Name: keu_trx_jaga(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_trx_jaga() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Transaksi tidak bisa dihapus; batalkan saja.' using errcode = 'P0001';
  end if;
  if old.status in ('Dibatalkan', 'Ditolak') and new.status is distinct from old.status then
    raise exception 'Transaksi % sudah %.', old.id, old.status using errcode = 'P0001';
  end if;
  return new;
end $$;


--
-- Name: keu_trx_tulis0(text, text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_trx_tulis0(p_tanda text, p_jenis text, p_isi jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare
  h jsonb; v_staf text; k jsonb; ko jsonb; kt public.keu_kat; x public.keu_trx; v_id text; v_jml numeric; v_tgl text; v_jenis text; v_kat text;
  v_ur text; v_sumber text; v_akun text; v_wb text; v_pg text; v_alasan text; v_data jsonb; v_status text;
begin
  v_staf := private.tanda_staf(p_tanda);
  if v_staf is null or jsonb_typeof(p_isi) <> 'object' then return jsonb_build_object('lama', true); end if;
  perform pg_advisory_xact_lock(hashtext('keu_tulis'));
  select isi -> v_staf into h from public.keu_tampil where kunci = 'staf';
  if h is null or not coalesce((h ->> 1)::boolean, false) or jsonb_array_length(h) < 4 or not private.keu_staf_segar() then return jsonb_build_object('lama', true); end if;
  select isi into k from public.keu_tampil where kunci = 'konfig';
  select isi into ko from public.keu_tampil where kunci = 'konteks';
  if k is null or ko is null or not coalesce(k -> 'antreanJenis' ? p_jenis, false) then return jsonb_build_object('lama', true); end if;
  if p_jenis = 'trx' then
    if coalesce(p_isi ->> 'id', '') <> '' or coalesce(p_isi ->> 'bukti', '') <> ''
       or coalesce((p_isi -> 'ppn' ->> 'aktif')::boolean, false) or jsonb_typeof(p_isi -> 'pph') = 'object' then
      return jsonb_build_object('lama', true);
    end if;
    v_tgl := btrim(coalesce(p_isi ->> 'tanggal', ''));
    v_jenis := coalesce(p_isi ->> 'jenis', '');
    v_kat := coalesce(p_isi ->> 'kategori', '');
    v_ur := btrim(coalesce(p_isi ->> 'uraian', ''));
    v_jml := round(coalesce(nullif(regexp_replace(split_part(coalesce(p_isi ->> 'jumlah', ''), ',', 1), '[^0-9]', '', 'g'), ''), '0')::numeric);
    if v_tgl !~ '^\d{4}-\d{2}-\d{2}$' or v_jenis not in ('Pemasukan', 'Pengeluaran') or v_jml <= 0 or length(v_ur) < 3
       or v_kat in ('HON', 'PJK') then return jsonb_build_object('lama', true); end if;
    select * into kt from public.keu_kat where kode = v_kat;
    if not found or (coalesce(kt.jenis, '') <> '' and kt.jenis <> v_jenis) then return jsonb_build_object('lama', true); end if;
    v_sumber := coalesce(p_isi ->> 'sumber', '');
    if not exists (select 1 from jsonb_array_elements_text(ko -> 'sumber') s where s = v_sumber) then
      v_sumber := coalesce(ko -> 'sumberKat' ->> v_kat, 'Lainnya');
    end if;
    v_akun := upper(btrim(coalesce(p_isi ->> 'akun', '')));
    if v_akun = '' or not exists (select 1 from jsonb_array_elements(k -> 'akunSemua') a where upper(a ->> 'kode') = v_akun) then return jsonb_build_object('lama', true); end if;
    v_wb := coalesce(p_isi ->> 'idWb', ''); v_pg := coalesce(p_isi ->> 'idPengguna', '');
    if v_wb <> '' and not exists (select 1 from public.wb w where w.id = v_wb) then return jsonb_build_object('lama', true); end if;
    if v_pg <> '' and not exists (select 1 from jsonb_array_elements(ko -> 'pihakStaf') s where s ->> 'id' = v_pg) then return jsonb_build_object('lama', true); end if;
    v_id := 'TRX-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8));
    v_status := case when v_jenis = 'Pengeluaran' then 'Menunggu' else 'Disetujui' end;
    v_data := jsonb_build_object('tanggal', v_tgl, 'jenis', v_jenis, 'kategori', v_kat, 'jumlah', v_jml, 'uraian', left(v_ur, 300), 'sumber', v_sumber,
      'pihak', left(coalesce(p_isi ->> 'pihak', ''), 120), 'akun', v_akun, 'idWb', v_wb, 'idPengguna', v_pg, 'olehNama', h ->> 2, 'olehPeran', h ->> 3);
    insert into public.keu_antrean (id, jenis, id_tagihan, id_wb, jumlah, data, oleh_id, ms) values (v_id, 'trx', '', v_wb, v_jml, v_data, v_staf, private.ms_kini());
    return jsonb_build_object('sukses', true, 'id', v_id, 'status', v_status, 'sumber', 'supabase');
  elsif p_jenis = 'batal' then
    v_id := coalesce(p_isi ->> 'id', '');
    v_alasan := btrim(coalesce(p_isi ->> 'alasan', ''));
    if v_id = '' or length(v_alasan) < 3 then return jsonb_build_object('lama', true); end if;
    select * into x from public.keu_trx where id = v_id;
    if not found or x.kategori in ('HON', 'PJK') or x.status in ('Dibatalkan', 'Ditolak')
       or coalesce(x.pph, 0) > 0
       or exists (select 1 from public.keu_antrean a where a.id = 'batal:' || v_id) then
      return jsonb_build_object('lama', true);
    end if;
    insert into public.keu_antrean (id, jenis, id_tagihan, id_wb, jumlah, data, oleh_id, ms)
      values ('batal:' || v_id, 'batal', coalesce(x.tagihan, ''), coalesce(x.wb, ''), 0,
              jsonb_build_object('idTrx', v_id, 'alasan', left(v_alasan, 200), 'olehNama', h ->> 2, 'olehPeran', h ->> 3), v_staf, private.ms_kini());
    return jsonb_build_object('sukses', true, 'sumber', 'supabase');
  end if;
  return jsonb_build_object('lama', true);
end $_$;


--
-- Name: keu_tulis0(text, text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_tulis0(p_tanda text, p_jenis text, p_isi jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare
  h jsonb; v_staf text; k jsonb; v_id text; v_tag text; v_wb text; v_jml numeric; v_sisa numeric;
  v_tgl text; v_akun text; v_teks text; v_hari text := to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD'); v_data jsonb;
  tf public.keu_tf; v_tnama text; v_nama text; v_nisn text; v_rombel text;
begin
  v_staf := private.tanda_staf(p_tanda);
  if v_staf is null then return jsonb_build_object('lama', true); end if;
  perform pg_advisory_xact_lock(hashtext('keu_tulis'));
  select isi -> v_staf into h from public.keu_tampil where kunci = 'staf';
  if h is null or not coalesce((h ->> 1)::boolean, false) or jsonb_array_length(h) < 4 or not private.keu_staf_segar() then return jsonb_build_object('lama', true); end if;
  select isi into k from public.keu_tampil where kunci = 'konfig';
  if k is null then return jsonb_build_object('lama', true); end if;
  v_id := '';
  if p_jenis in ('tf_terima', 'tf_tolak') then
    v_id := coalesce(p_isi ->> 'id', '');
    select * into tf from public.keu_tf where id = v_id and status = 'Menunggu';
    if not found or exists (select 1 from public.keu_antrean where data ->> 'idTf' = v_id and status <> 'gagal') then return jsonb_build_object('lama', true); end if;
    v_tag := coalesce(tf.tagihan, ''); v_wb := coalesce(tf.id_wb, ''); v_jml := coalesce(tf.jumlah, 0);
    v_teks := left(btrim(coalesce(p_isi ->> 'catatan', '')), 300);
    if p_jenis = 'tf_tolak' then
      if length(v_teks) < 5 then return jsonb_build_object('lama', true); end if;
      insert into public.keu_antrean (id, jenis, id_tagihan, id_wb, jumlah, data, oleh_id, ms)
        values ('KQ-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 10)), 'tf_tolak', v_tag, v_wb, 0,
                jsonb_build_object('idTf', v_id, 'catatan', v_teks, 'olehNama', h ->> 2, 'olehPeran', h ->> 3), v_staf, private.ms_kini());
      return jsonb_build_object('sukses', true, 'sumber', 'supabase');
    end if;
  else
    v_tag := coalesce(p_isi ->> 'idTagihan', ''); v_wb := coalesce(p_isi ->> 'idWb', '');
    v_jml := round(coalesce(nullif(regexp_replace(coalesce(p_isi ->> 'jumlah', ''), '[^0-9.]', '', 'g'), ''), '0')::numeric);
  end if;
  select r.sisa into v_sisa from private.keu_rinci r where r.id_tagihan = v_tag and r.id_wb = v_wb;
  if not found then return jsonb_build_object('lama', true); end if;
  v_sisa := v_sisa - private.keu_tertunda(v_tag, v_wb, array['bayar', 'tf_terima', 'keringanan']);
  if v_jml <= 0 or v_jml > v_sisa then return jsonb_build_object('lama', true); end if;
  if p_jenis = 'keringanan' then
    v_teks := btrim(coalesce(p_isi ->> 'alasan', ''));
    if length(v_teks) < 5 then return jsonb_build_object('lama', true); end if;
    v_id := lower(substr(md5(random()::text || clock_timestamp()::text), 1, 8));
    v_data := jsonb_build_object('alasan', left(v_teks, 300));
  elsif p_jenis = 'bayar' then
    v_tgl := btrim(coalesce(p_isi ->> 'tanggal', ''));
    if v_tgl = '' then v_tgl := v_hari; elsif v_tgl !~ '^\d{4}-\d{2}-\d{2}$' then return jsonb_build_object('lama', true); end if;
    if coalesce(p_isi ->> 'bukti', '') <> '' then return jsonb_build_object('lama', true); end if;
    v_akun := upper(btrim(coalesce(p_isi ->> 'akun', '')));
    if v_akun <> '' and not exists (select 1 from jsonb_array_elements(k -> 'akunSemua') a where upper(a ->> 'kode') = v_akun) then v_akun := ''; end if;
    v_id := 'TRX-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8));
    v_data := jsonb_build_object('tanggal', v_tgl, 'akun', v_akun, 'catatan', left(coalesce(p_isi ->> 'catatan', ''), 100));
  elsif p_jenis = 'tf_terima' then
    v_akun := upper(btrim(coalesce(p_isi ->> 'akun', '')));
    if v_akun <> '' and not exists (select 1 from jsonb_array_elements(k -> 'akunSemua') a where upper(a ->> 'kode') = v_akun) then v_akun := ''; end if;
    v_data := jsonb_build_object('idTf', v_id, 'catatan', v_teks, 'akun', v_akun);
    v_id := 'TRX-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8));
  else
    return jsonb_build_object('lama', true);
  end if;
  v_data := v_data || jsonb_build_object('olehNama', h ->> 2, 'olehPeran', h ->> 3);
  insert into public.keu_antrean (id, jenis, id_tagihan, id_wb, jumlah, data, oleh_id, ms) values (v_id, p_jenis, v_tag, v_wb, v_jml, v_data, v_staf, private.ms_kini());
  if p_jenis = 'bayar' then
    select t.nama into v_tnama from public.keu_tag t where t.id = v_tag;
    select w.nama, coalesce(w.nisn, ''), coalesce(nullif(r.nama, ''), w.id_rombel, '') into v_nama, v_nisn, v_rombel
      from public.wb w left join public.rombel r on r.id = w.id_rombel where w.id = v_wb;
    return jsonb_build_object('sukses', true, 'id', v_id, 'tanggal', v_tgl, 'jumlah', v_jml, 'sisa', v_sisa - v_jml, 'nama', v_nama, 'nisn', v_nisn,
      'rombel', v_rombel, 'tagihan', v_tnama, 'petugas', h ->> 2, 'lembaga', k -> 'lembagaLengkap', 'sumber', 'supabase');
  elsif p_jenis = 'tf_terima' then
    return jsonb_build_object('sukses', true, 'idTransaksi', v_id, 'sumber', 'supabase');
  end if;
  return jsonb_build_object('sukses', true, 'sumber', 'supabase');
end $_$;


--
-- Name: keu_urut(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.keu_urut() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
  if tg_op = 'UPDATE' then new.urut := old.urut;
  else new.urut := coalesce(new.urut, nextval(format('public.%I', tg_table_name || '_urut_seq')::regclass)); end if;
  return new;
end $$;


--
-- Name: km_bersih(text, integer); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.km_bersih(t text, maks integer) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select left(regexp_replace(regexp_replace(coalesce(t, ''), E'\r\n?', E'\n', 'g'), '[ \t]*\[\s*cite(_start|_end)?\s*(:[^\]]*)?\]', '', 'gi'), maks)
$$;


--
-- Name: km_ctx(text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.km_ctx(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.m_staf; k jsonb;
begin
  if v_id is null then return null; end if;
  select * into st from public.m_staf where id = v_id and aktif;
  if st.id is null or st.peran not in ('Admin', 'Kepala Sekolah', 'Koordinator Kurikulum') then return null; end if;
  if not exists (select 1 from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel) then return null; end if;
  if not exists (select 1 from private.induk_sidik where tabel = 'km:' || p_id_mapel and ms > private.ms_kini() - 45 * 60000::bigint) then return null; end if;
  select data into k from public.ta_konfig where id = 1;
  if k is null then return null; end if;
  return jsonb_build_object('id', st.id, 'nama', st.nama, 'peran', st.peran, 'k', k);
end $$;


--
-- Name: km_materi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.km_materi (
    id_materi text NOT NULL,
    id_mapel text NOT NULL,
    urut integer DEFAULT 0 NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    judul text DEFAULT ''::text NOT NULL,
    konten text DEFAULT ''::text NOT NULL,
    youtube text DEFAULT ''::text NOT NULL,
    file text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'Draft'::text NOT NULL,
    sesi text DEFAULT 'Sesi 1'::text NOT NULL,
    dibuat text DEFAULT ''::text NOT NULL,
    durasi integer DEFAULT 0 NOT NULL,
    batas text DEFAULT ''::text NOT NULL,
    jumlah_soal integer DEFAULT 0 NOT NULL,
    terjadwal boolean DEFAULT false NOT NULL
);


--
-- Name: km_item(public.km_materi, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.km_item(m public.km_materi, k jsonb) RETURNS jsonb
    LANGUAGE sql STABLE
    AS $$
  select jsonb_build_object('id', m.id_materi, 'jenis', m.jenis, 'judul', m.judul, 'konten', m.konten, 'youtube', m.youtube, 'file', m.file,
    'status', m.status, 'sesi', m.sesi, 'dibuat', m.dibuat, 'durasi', m.durasi, 'batas', m.batas, 'boleh', m.jenis in ('Materi', 'Diskusi', 'Ujian'))
    || private.ta_parse(m.sesi, k) || case when m.jenis = 'Ujian' then jsonb_build_object('jumlahSoal', m.jumlah_soal) else '{}'::jsonb end
$$;


--
-- Name: km_soal_alasan(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.km_soal_alasan(p_id_ujian text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce((select 'Soal ke-' || x.no || ': ' || x.a || '.' from (
      select row_number() over (order by urut, id_soal) no,
        case when btrim(pertanyaan) = '' then 'pertanyaan kosong'
             when (select count(*) from jsonb_object_keys(opsi)) < 2 then 'opsi kurang dari 2'
             when kunci = '' or not opsi ? kunci then 'kunci jawaban belum dipilih/tidak cocok dengan opsi' end a
      from public.km_soal where id_ujian = p_id_ujian and (btrim(pertanyaan) <> '' or id_soal <> '')) x where x.a is not null order by x.no limit 1),
    case when not exists (select 1 from public.km_soal where id_ujian = p_id_ujian) then 'Ujian belum punya soal.' else '' end)
$$;


--
-- Name: lg_waktu(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.lg_waktu(t text) RETURNS timestamp without time zone
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO ''
    AS $$
begin
  return coalesce(nullif(btrim(t), '')::timestamp, (now() at time zone 'Asia/Jakarta'));
exception when others then return (now() at time zone 'Asia/Jakarta');
end $$;


--
-- Name: ms_kini(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ms_kini() RETURNS bigint
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select (extract(epoch from now()) * 1000)::bigint;
$$;


--
-- Name: nd_alasan(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.nd_alasan(p_teks text) RETURNS text
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO ''
    AS $_$
declare
  t text := replace(replace(coalesce(p_teks, ''), E'\r\n', E'\n'), E'\r', E'\n');
  pen text := 'sumber berita:';
  r int; m text[]; bersih text; host text[]; kunci text; daftar text[] := '{}'; kata int := 0; w text; kurang text[] := '{}';
begin
  for m in select regexp_matches(coalesce(p_teks, ''), 'https?://[^\s<>"'')\]]+', 'gi') loop
    bersih := regexp_replace(m[1], '[.,;:!?]+$', '');
    host := regexp_match(bersih, '^https?://([^/?#\s]+)', 'i');
    if host is null or position('.' in host[1]) < 2 or host[1] ~ '\.$' then continue; end if;
    kunci := regexp_replace(lower(bersih), '/+$', '');
    if kunci = any(daftar) then continue; end if;
    daftar := daftar || kunci;
  end loop;
  r := position(reverse(pen) in reverse(lower(t)));
  if r > 0 then t := left(t, length(t) - r + 1 - length(pen)); end if;
  t := regexp_replace(t, 'https?://[^\s<>"'')\]]+', ' ', 'gi');
  t := regexp_replace(t, '^\s+|\s+$', '', 'g');
  if t <> '' then
    foreach w in array regexp_split_to_array(t, '\s+') loop
      if w ~ '[A-Za-z0-9À-ɏ]' then kata := kata + 1; end if;
    end loop;
  end if;
  if kata < 150 then kurang := kurang || ('tanggapan baru ' || kata || ' kata, minimal 150 kata'); end if;
  if coalesce(array_length(daftar, 1), 0) < 3 then
    kurang := kurang || ('baru ' || coalesce(array_length(daftar, 1), 0) || ' tautan sumber berita, minimal 3 tautan berbeda');
  end if;
  if array_length(kurang, 1) is null then return ''; end if;
  return 'Tanggapan belum memenuhi syarat: ' || array_to_string(kurang, '; ') || '.';
end;
$_$;


--
-- Name: nd_hitung(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.nd_hitung(p_teks text, OUT kata integer, OUT tautan integer) RETURNS record
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO ''
    AS $_$
declare
  t text := replace(replace(coalesce(p_teks, ''), E'\r\n', E'\n'), E'\r', E'\n');
  pen text := 'sumber berita:'; r int; m text[]; bersih text; host text[]; k text; daftar text[] := '{}'; w text;
begin
  kata := 0;
  for m in select regexp_matches(coalesce(p_teks, ''), 'https?://[^\s<>"'')\]]+', 'gi') loop
    bersih := regexp_replace(m[1], '[.,;:!?]+$', '');
    host := regexp_match(bersih, '^https?://([^/?#\s]+)', 'i');
    if host is null or position('.' in host[1]) < 2 or host[1] ~ '\.$' then continue; end if;
    k := regexp_replace(lower(bersih), '/+$', '');
    if k = any(daftar) then continue; end if;
    daftar := daftar || k;
  end loop;
  tautan := coalesce(array_length(daftar, 1), 0);
  r := position(reverse(pen) in reverse(lower(t)));
  if r > 0 then t := left(t, length(t) - r + 1 - length(pen)); end if;
  t := regexp_replace(t, 'https?://[^\s<>"'')\]]+', ' ', 'gi');
  t := regexp_replace(t, '^\s+|\s+$', '', 'g');
  if t <> '' then
    foreach w in array regexp_split_to_array(t, '\s+') loop
      if w ~ '[A-Za-z0-9À-ɏ]' then kata := kata + 1; end if;
    end loop;
  end if;
end;
$_$;


--
-- Name: nl_dihitung(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.nl_dihitung() RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select t.ms from public.nl_sinkron t where t.tabel = 'tampil' and t.ms > private.ms_kini() - 43200000;
$$;


--
-- Name: nl_rekap(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.nl_rekap(v_staf text, p_rombel text, p_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare kl jsonb; v jsonb;
begin
  select isi into kl from public.nl_tampil where kunci = 'kelas:' || v_staf;
  if kl is null or not exists (select 1 from jsonb_array_elements(kl -> 'kelas') k where k ->> 'idRombel' = p_rombel and k ->> 'kodeMapel' = p_mapel) then return null; end if;
  if coalesce((kl -> 'peran' ->> 'tutor')::boolean, false) then
    select isi into v from public.nl_tampil where kunci = 'rekap:' || p_rombel || '|' || p_mapel || ':' || v_staf;
    return v;
  end if;
  select isi into v from public.nl_tampil where kunci = 'rekap:' || p_rombel || '|' || p_mapel;
  if v is null then return null; end if;
  return v || jsonb_build_object('bolehInput', coalesce((kl -> 'peran' ->> 'input')::boolean, false),
                                 'bolehDispensasi', coalesce((kl -> 'peran' ->> 'dispensasi')::boolean, false));
end $$;


--
-- Name: nl_segar(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.nl_segar() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce((select t.ms > private.ms_kini() - 2700000
                      and t.ms > coalesce((select k.ms from public.nl_sinkron k where k.tabel = 'kotor'), 0)
                     from public.nl_sinkron t where t.tabel = 'tampil'), false);
$$;


--
-- Name: norm_nama(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.norm_nama(p text) RETURNS text
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$
  select lower(btrim(regexp_replace(coalesce(p, ''), '\s+', ' ', 'g')));
$$;


--
-- Name: nt_pin(jsonb, date); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.nt_pin(p jsonb, p_hari date) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $_$
  select case when p is null then null
    when not (p ? 'tenggat') then p
    else (select jsonb_build_object(
      'id', 'PIN-' || to_char(p_hari, 'YYYY-MM-DD'), 'oleh', 'Sistem', 'waktu', to_char(p_hari, 'YYYY-MM-DD') || ' 07:00:00',
      'judul', case when r or s < 0 then 'Wajib buat PIN sekarang' else 'Segera buat PIN akun Anda' end,
      'isi', case when r then 'PIN Anda sudah di-reset. Masuk dengan TH- tanggal lahir lalu buat PIN baru.'
                  when s < 0 then 'Masa tenggang sudah habis. Buka aplikasi TH.E-Course dan buat PIN 6 angka agar tetap bisa belajar.'
                  else 'Buat PIN 6 angka agar akun Anda aman. Sisa ' || s || ' hari sebelum PIN diwajibkan.' end)
      from (select coalesce((p ->> 'reset')::boolean, false) r,
                   case when (p ->> 'tenggat') ~ '^\d{4}-\d{2}-\d{2}$' then (p ->> 'tenggat')::date - p_hari else 0 end s) x)
  end $_$;


--
-- Name: pengguna_admin_jaga(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pengguna_admin_jaga() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if lower(btrim(old.peran)) = 'admin' and old.status <> 'Nonaktif'
     and not exists (select 1 from public.pengguna where lower(btrim(peran)) = 'admin' and status <> 'Nonaktif') then
    raise exception 'Tidak bisa: ini satu-satunya admin aktif. Tambahkan admin lain dulu.' using errcode = 'P0001';
  end if;
  return null;
end $$;


--
-- Name: pengguna_jejak(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pengguna_jejak() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_lama jsonb; v_baru jsonb;
begin
  if tg_op <> 'INSERT' then v_lama := to_jsonb(old) - 'kode_hash' || jsonb_build_object('ada_kode', old.kode_hash <> ''); end if;
  if tg_op <> 'DELETE' then v_baru := to_jsonb(new) - 'kode_hash' || jsonb_build_object('ada_kode', new.kode_hash <> ''); end if;
  if tg_op = 'UPDATE' then
    if old.kode_hash is distinct from new.kode_hash then v_baru := v_baru || '{"kode_diubah": true}';
    elsif v_lama = v_baru then return new; end if;
  end if;
  insert into public.induk2_riwayat (tabel, kunci, aksi, oleh, lama, baru)
  values (tg_table_name, coalesce(v_baru, v_lama) ->> 'id', lower(tg_op), coalesce(current_setting('induk2.oleh', true), ''), v_lama, v_baru);
  return coalesce(new, old);
end $$;


--
-- Name: peran_bawaan(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.peran_bawaan() RETURNS text[]
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$ select array['Admin', 'Superadmin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Tutor', 'Front Office', 'Bendahara', 'Koordinator Unit', 'Dinas Pendidikan'] $$;


--
-- Name: peran_bawaan_kecil(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.peran_bawaan_kecil() RETURNS text[]
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$ select array(select lower(x) from unnest(private.peran_bawaan()) x) $$;


--
-- Name: pw_absen_aktif(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_absen_aktif() RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select exists (select 1 from public.pw_meta where k = 'absen_pw' and ms > 0) $$;


--
-- Name: pw_aksi_inti(text, text, text, text, text, text, text, text, integer); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_aksi_inti(p_id text, p_aksi text, p_slot text, p_ruang text, p_id_ujian text, p_id_rombel text, p_nama text, p_alasan text, p_menit integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  cx jsonb; d jsonb; ps jsonb; v_k text; v_a text; v_w text := private.pw_waktu(); v_now bigint := private.ms_kini();
  v_oleh text; s public.uj_status; rk record; v_tryout boolean; v_pim int; v_sudah int; v_tok text; v_abj text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; i int; v_kke int := 0; v_ktot int := 0;
begin
  cx := private.pw_ctx(p_id, p_slot, p_ruang);
  if cx ? 'lama' or cx ? 'galat' then return cx; end if;
  if cx->>'idPengawas' = p_id and private.pw_absen_aktif() and not exists (select 1 from public.pw_hadir h where h.slot = p_slot and h.id_pengawas = p_id) then
    return jsonb_build_object('galat', 'Absen pengawas dulu (selfie di lokasi ujian) sebelum membuka token atau melakukan tindakan pengawas.');
  end if;
  d := cx->'data'; v_oleh := cx->>'nama';
  v_tryout := coalesce((d->>'tryout')::boolean, false);
  v_pim := coalesce((d->'sanksi'->>'pimpinanMulai')::int, 2);
  if p_aksi = 'token' then
    v_tok := '';
    for i in 1..6 loop v_tok := v_tok || substr(v_abj, 1 + floor(random() * length(v_abj))::int, 1); end loop;
    insert into public.uj_token (slot, token) values (p_slot, v_tok) on conflict (slot) do update set token = excluded.token;
    insert into public.bl_antrean (jenis, data) values ('ujian_pw', jsonb_build_object('aksi', 'token', 'slot', p_slot, 'token', v_tok, 'mapel', d->'slot'->>'mapel',
      'oleh', v_oleh, 'olehId', p_id, 'olehPeran', cx->>'peran'));
    return jsonb_build_object('sukses', true, 'token', v_tok);
  end if;
  -- tindakan per siswa
  select e into ps from jsonb_array_elements(coalesce(d->'peserta', '[]'::jsonb)) e
   where e->>'idUjian' = p_id_ujian and e->>'idRombel' = p_id_rombel and e->>'nama' = p_nama limit 1;
  if ps is null then return jsonb_build_object('galat', 'Siswa ini bukan peserta ruang Anda.'); end if;
  v_k := ps->>'k';
  v_a := left(btrim(regexp_replace(coalesce(p_alasan, ''), '\s+', ' ', 'g')), 200);
  if length(v_a) < 5 then return jsonb_build_object('galat', 'Tulis alasan (minimal 5 huruf). Alasan dicatat di berita acara.'); end if;
  if p_aksi = 'buka' then
    if not v_tryout then
      select * into rk from private.pw_ringkas(p_id_ujian, p_id_rombel, v_k); v_kke := rk.kke; v_ktot := rk.total;
      if rk.berat then return jsonb_build_object('galat', 'Pelanggaran berat: jawaban sudah dikirim otomatis. Keputusan diambil Kepala Sekolah di Tinjauan Pelanggaran Berat.'); end if;
      if rk.kke >= v_pim and not coalesce((cx->>'pimpinan')::boolean, false) then
        return jsonb_build_object('galat', 'Ini kunci ke-' || rk.kke || '. Hanya Koordinator Kurikulum, Kepala Sekolah, atau Admin yang dapat membukanya. Gunakan "Minta pimpinan membuka".');
      end if;
    end if;
    select * into s from public.uj_status where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k for update;
    if not found or s.bahan is null or coalesce(s.bahan->>'st', '') in ('', 'Menunggu') then
      return jsonb_build_object('galat', 'Siswa ini belum memulai ujian.');
    end if;
    update public.uj_status set bahan = bahan || jsonb_build_object('terkunci', false, 'percobaan', 0), lokal_ms = greatest(v_now, coalesce(cermin_ms, 0) + 1)
     where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k;
    perform private.pw_log_tulis(p_id_ujian, p_id_rombel, v_k, v_w, 'Kunci dibuka pengawas', v_a, v_oleh);
  elsif p_aksi = 'tambah' then
    if coalesce(p_menit, 0) < 1 or p_menit > 30 then return jsonb_build_object('galat', 'Tambahan waktu 1 sampai 30 menit.'); end if;
    select menit into v_sudah from public.uj_tambah where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k;
    v_sudah := coalesce(v_sudah, 0);
    if v_sudah + p_menit > 60 then return jsonb_build_object('galat', 'Total tambahan waktu maksimal 60 menit (sudah ' || v_sudah || ' menit).'); end if;
    insert into public.uj_tambah (id_ujian, id_rombel, kunci_nama, menit) values (p_id_ujian, p_id_rombel, v_k, v_sudah + p_menit)
    on conflict (id_ujian, id_rombel, kunci_nama) do update set menit = excluded.menit;
    update public.uj_status set bahan = bahan || jsonb_build_object('tambah', v_sudah + p_menit), lokal_ms = greatest(v_now, coalesce(cermin_ms, 0) + 1)
     where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k and bahan is not null;
    perform private.pw_log_tulis(p_id_ujian, p_id_rombel, v_k, v_w, 'Tambah waktu ' || p_menit || ' menit', v_a, v_oleh);
  elsif p_aksi = 'perangkat' then
    delete from public.uj_perangkat where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k;
    perform private.pw_log_tulis(p_id_ujian, p_id_rombel, v_k, v_w, 'Perangkat baru diizinkan pengawas', v_a, v_oleh);
  elsif p_aksi = 'minta' then
    select * into rk from private.pw_ringkas(p_id_ujian, p_id_rombel, v_k); v_kke := rk.kke; v_ktot := rk.total;
    perform private.pw_log_tulis(p_id_ujian, p_id_rombel, v_k, v_w, 'Permintaan buka kunci ke pimpinan', v_a, v_oleh);
  else
    return jsonb_build_object('galat', 'Tindakan tidak dikenal.');
  end if;
  insert into public.bl_antrean (jenis, data) values ('ujian_pw', jsonb_build_object('aksi', p_aksi, 'idUjian', p_id_ujian, 'idRombel', p_id_rombel, 'nama', p_nama,
    'alasan', v_a, 'waktu', v_w, 'menit', coalesce(p_menit, 0), 'total', coalesce(v_sudah, 0) + coalesce(p_menit, 0),
    'kunciKe', v_kke, 'kunciTotal', v_ktot, 'namaRombel', d->>'namaRombel', 'mapel', d->'slot'->>'mapel',
    'oleh', v_oleh, 'olehId', p_id, 'olehPeran', cx->>'peran'));
  return jsonb_build_object('sukses', true, 'tambahMenit', case when p_aksi = 'tambah' then v_sudah + p_menit else null end, 'sumber', 'supabase');
end; $$;


--
-- Name: pw_ba_baca2_inti(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_ba_baca2_inti(p_id text, p_slot text, p_kel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v jsonb; v_kej jsonb; v_ba jsonb; b record; v_n int := 0; cx jsonb;
begin
  v := private.pw_pantau2_inti(p_id, p_slot, p_kel);
  if v ? 'lama' or v ? 'galat' then return v; end if;
  cx := private.pw_ctx(p_id, p_slot, v->>'rombel');
  select coalesce(jsonb_agg(jsonb_build_object('waktu', l.waktu, 'jam', substr(l.waktu, 12, 5), 'nama', p->>'nama', 'jenis', l.jenis, 'detail', l.detail,
           'oleh', l.oleh, 'sistem', l.oleh = 'Sistem', 'ruangId', r.ruang, 'namaRombel', r.data->>'namaRombel') order by l.waktu, r.data->>'namaRombel'), '[]'::jsonb)
    into v_kej
    from jsonb_array_elements(v->'daftarRombel') dr
    join public.pw_ruang r on r.slot = p_slot and r.ruang = dr->>'rombel'
    cross join lateral jsonb_array_elements(coalesce(r.data->'peserta', '[]'::jsonb)) p
    join public.pw_log l on l.id_ujian = p->>'idUjian' and l.id_rombel = p->>'idRombel' and l.kunci_nama = p->>'k'
   where l.oleh <> 'Jaringan';
  v_ba := '[]'::jsonb;
  for b in select dr->>'rombel' ruang, dr->>'namaRombel' nama, a.waktu, a.pengawas
             from jsonb_array_elements(v->'daftarRombel') dr left join public.pw_ba a on a.slot = p_slot and a.ruang = dr->>'rombel' loop
    if b.waktu is not null then v_n := v_n + 1; end if;
    v_ba := v_ba || jsonb_build_object('rombel', b.ruang, 'namaRombel', b.nama, 'waktu', coalesce(b.waktu, ''), 'pengawas', coalesce(b.pengawas, ''));
  end loop;
  return v || jsonb_build_object('kejadian', v_kej, 'namaPenyusun', cx->>'nama', 'baRombel', v_ba, 'jumlahBa', v_n,
    'beritaAcara', (select jsonb_build_object('waktu', a.waktu, 'pengawas', a.pengawas, 'keterangan', a.keterangan, 'ttd', a.ttd)
                      from jsonb_array_elements(v->'daftarRombel') dr join public.pw_ba a on a.slot = p_slot and a.ruang = dr->>'rombel'
                     order by a.waktu desc limit 1));
end $$;


--
-- Name: pw_ba_baca_inti(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_ba_baca_inti(p_id text, p_slot text, p_ruang text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare cx jsonb; v jsonb; b public.pw_ba; v_kej jsonb;
begin
  cx := private.pw_ctx(p_id, p_slot, p_ruang);
  if cx ? 'lama' or cx ? 'galat' then return cx; end if;
  v := private.pw_pantau_inti(p_id, p_slot, p_ruang);
  if v ? 'lama' then return v; end if;
  select coalesce(jsonb_agg(jsonb_build_object('waktu', l.waktu, 'jam', substr(l.waktu, 12, 5), 'nama', e->>'nama', 'jenis', l.jenis, 'detail', l.detail,
           'oleh', l.oleh, 'sistem', l.oleh = 'Sistem') order by l.waktu), '[]'::jsonb)
    into v_kej
    from jsonb_array_elements(coalesce(cx->'data'->'peserta', '[]'::jsonb)) e
    join public.pw_log l on l.id_ujian = e->>'idUjian' and l.id_rombel = e->>'idRombel' and l.kunci_nama = e->>'k'
   where l.oleh <> 'Jaringan';
  select * into b from public.pw_ba where slot = p_slot and ruang = p_ruang;
  return v || jsonb_build_object('kejadian', v_kej, 'namaPenyusun', cx->>'nama',
    'beritaAcara', case when b.slot is null then null else jsonb_build_object('waktu', b.waktu, 'pengawas', b.pengawas, 'keterangan', b.keterangan, 'ttd', b.ttd) end);
end; $$;


--
-- Name: pw_ba_simpan2_inti(text, text, text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_ba_simpan2_inti(p_id text, p_slot text, p_kel text, p_keterangan text, p_ttd text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare v jsonb; x jsonb; h jsonb; v_n int := 0; v_w text := '';
begin
  v := private.pw_pantau2_inti(p_id, p_slot, p_kel);
  if v ? 'lama' or v ? 'galat' then return v; end if;
  if length(btrim(coalesce(p_keterangan, ''))) < 10 then return jsonb_build_object('galat', 'Keterangan pengawas wajib diisi (minimal 10 huruf).'); end if;
  if coalesce(p_ttd, '') !~ '^data:image/png;base64,[A-Za-z0-9+/=]+$' then return jsonb_build_object('galat', 'Tanda tangan belum dibuat.'); end if;
  if length(p_ttd) > 45000 then return jsonb_build_object('galat', 'Gambar tanda tangan terlalu besar. Hapus lalu tanda tangani lagi dengan lebih sederhana.'); end if;
  begin
    for x in select * from jsonb_array_elements(v->'daftarRombel') loop
      h := private.pw_ba_simpan_inti(p_id, p_slot, x->>'rombel', p_keterangan, p_ttd);
      if h ? 'galat' or h ? 'lama' then raise exception using message = coalesce(h->>'galat', 'Data ruang sedang diperbarui. Coba lagi sebentar.'); end if;
      v_n := v_n + 1; v_w := coalesce(h->>'waktu', v_w);
    end loop;
  exception when others then
    return jsonb_build_object('galat', 'Berita acara belum tersimpan: ' || sqlerrm);
  end;
  return jsonb_build_object('sukses', true, 'waktu', v_w, 'jumlah', v_n, 'sumber', 'supabase');
end $_$;


--
-- Name: pw_ba_simpan_inti(text, text, text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_ba_simpan_inti(p_id text, p_slot text, p_ruang text, p_keterangan text, p_ttd text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare cx jsonb; v jsonb; x jsonb; v_ket text := btrim(coalesce(p_keterangan, '')); v_ttd text := coalesce(p_ttd, ''); v_w text := private.pw_waktu();
  v_hadir int := 0; v_tidak int := 0; v_pel int := 0; v_n int := 0;
begin
  cx := private.pw_ctx(p_id, p_slot, p_ruang);
  if cx ? 'lama' or cx ? 'galat' then return cx; end if;
  if length(v_ket) < 10 then return jsonb_build_object('galat', 'Keterangan pengawas wajib diisi (minimal 10 huruf).'); end if;
  if v_ttd !~ '^data:image/png;base64,[A-Za-z0-9+/=]+$' then return jsonb_build_object('galat', 'Tanda tangan belum dibuat.'); end if;
  if length(v_ttd) > 45000 then return jsonb_build_object('galat', 'Gambar tanda tangan terlalu besar. Hapus lalu tanda tangani lagi dengan lebih sederhana.'); end if;
  v := private.pw_pantau_inti(p_id, p_slot, p_ruang);
  if v ? 'lama' then return v; end if;
  for x in select * from jsonb_array_elements(v->'siswa') loop
    v_n := v_n + 1;
    if x->>'status' = 'Belum hadir' then v_tidak := v_tidak + 1; else v_hadir := v_hadir + 1; end if;
    v_pel := v_pel + coalesce((x->>'pelanggaran')::int, 0);
  end loop;
  insert into public.pw_ba (slot, ruang, waktu, id_pengawas, pengawas, keterangan, ttd)
  values (p_slot, p_ruang, v_w, p_id, cx->>'nama', left(v_ket, 2000), v_ttd)
  on conflict (slot, ruang) do update set waktu = excluded.waktu, id_pengawas = excluded.id_pengawas, pengawas = excluded.pengawas, keterangan = excluded.keterangan, ttd = excluded.ttd;
  insert into public.bl_antrean (jenis, data) values ('ujian_pw', jsonb_build_object('aksi', 'ba', 'slot', p_slot, 'ruang', p_ruang, 'masa', cx->'data'->'masa'->>'id',
    'namaMasa', cx->'data'->'masa'->>'nama', 'mapel', cx->'data'->'slot'->>'mapel', 'namaRombel', cx->'data'->>'namaRombel',
    'waktu', v_w, 'terdaftar', v_n, 'hadir', v_hadir, 'tidak', v_tidak, 'pelanggaran', v_pel, 'keterangan', left(v_ket, 2000), 'ttd', v_ttd,
    'oleh', cx->>'nama', 'olehId', p_id, 'olehPeran', cx->>'peran'));
  return jsonb_build_object('sukses', true, 'waktu', v_w, 'sumber', 'supabase');
end; $_$;


--
-- Name: pw_berat_aktif(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_berat_aktif(p_u text, p_r text, p_k text) RETURNS boolean
    LANGUAGE plpgsql STABLE
    SET search_path TO ''
    AS $$
declare r record; v boolean := false;
begin
  for r in select jenis from public.pw_log where id_ujian = p_u and id_rombel = p_r and kunci_nama = p_k order by waktu loop
    if r.jenis like 'Keputusan pimpinan%' then v := false;
    elsif r.jenis = 'Pelanggaran berat - perlu ditinjau' then v := true; end if;
  end loop;
  return v;
end $$;


--
-- Name: pw_ctx(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_ctx(p_id text, p_slot text, p_ruang text) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO ''
    AS $$
declare v_meta bigint; r public.pw_ruang; st public.pw_staf;
begin
  if p_id is null then return jsonb_build_object('lama', true); end if;
  select ms into v_meta from public.pw_meta where k = 'ruang';
  if v_meta is null or v_meta < private.ms_kini() - 3 * 3600000 then return jsonb_build_object('lama', true); end if;
  select * into r from public.pw_ruang where slot = p_slot and ruang = p_ruang;
  if not found then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = p_id;
  if not found then return jsonb_build_object('lama', true); end if;
  if r.id_pengawas <> p_id and not st.kelola then return jsonb_build_object('galat', 'Anda bukan pengawas ruang ini.'); end if;
  return jsonb_build_object('data', r.data, 'idPengawas', r.id_pengawas, 'nama', st.nama, 'peran', st.peran, 'pimpinan', st.pimpinan, 'kelola', st.kelola);
end; $$;


--
-- Name: pw_jam(bigint); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_jam(ms bigint) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when coalesce(ms, 0) > 0 then to_char(to_timestamp(ms / 1000.0) at time zone 'Asia/Jakarta', 'HH24:MI') else '' end
$$;


--
-- Name: pw_ruang; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pw_ruang (
    slot text NOT NULL,
    ruang text NOT NULL,
    masa text NOT NULL,
    id_pengawas text DEFAULT ''::text NOT NULL,
    tanggal text NOT NULL,
    data jsonb NOT NULL,
    ms bigint NOT NULL
);


--
-- Name: pw_kel_ruang(text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_kel_ruang(p_slot text, p_kel text) RETURNS SETOF public.pw_ruang
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select r.* from public.pw_ruang r
   where r.slot = p_slot
     and case when p_kel like 'pw:%' then r.id_pengawas <> '' and r.id_pengawas = substr(p_kel, 4)
              else r.ruang = p_kel end
   order by r.data->>'namaRombel', r.ruang
$$;


--
-- Name: pw_log_tulis(text, text, text, text, text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_log_tulis(p_u text, p_r text, p_k text, p_waktu text, p_jenis text, p_detail text, p_oleh text) RETURNS void
    LANGUAGE sql
    SET search_path TO ''
    AS $$
  insert into public.pw_log (kunci, id_ujian, id_rombel, kunci_nama, waktu, jenis, detail, oleh)
  values (md5(p_u || '|' || p_r || '|' || p_k || '|' || p_jenis || '|' || p_waktu), p_u, p_r, p_k, p_waktu, p_jenis, left(coalesce(p_detail, ''), 300), coalesce(p_oleh, ''))
  on conflict (kunci) do nothing $$;


--
-- Name: pw_ms_waktu(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_ms_waktu(t text) RETURNS bigint
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when t ~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}' then
    (extract(epoch from (left(t, 19)::timestamp at time zone 'Asia/Jakarta')) * 1000)::bigint else 0 end
$$;


--
-- Name: pw_pantau2_inti(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_pantau2_inti(p_id text, p_slot text, p_kel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare r public.pw_ruang; v jsonb; v_out jsonb; v_siswa jsonb := '[]'::jsonb; v_hit jsonb := '{}'::jsonb; v_rombel jsonb := '[]'::jsonb;
  x jsonb; v_k text; v_nama text[] := '{}'; v_fisik text[] := '{}'; v_ada boolean := false;
begin
  if p_id is null then return jsonb_build_object('lama', true); end if;
  for r in select * from private.pw_kel_ruang(p_slot, p_kel) loop
    v := private.pw_pantau_inti(p_id, p_slot, r.ruang);
    if v ? 'lama' then
      if not exists (select 1 from public.pw_meta m where m.k = 'ruang' and m.ms >= private.ms_kini() - 3 * 3600000) then return v; end if;
      continue;   -- ruang yang bukan haknya dilewati
    end if;
    v_ada := true;
    if v_out is null then v_out := v; end if;
    for x in select * from jsonb_array_elements(v->'siswa') loop
      v_siswa := v_siswa || (x || jsonb_build_object('ruangId', r.ruang, 'namaRombel', v->>'namaRombel'));
    end loop;
    for v_k in select * from jsonb_object_keys(coalesce(v->'ringkas', '{}'::jsonb)) loop
      v_hit := jsonb_set(v_hit, array[v_k], to_jsonb(coalesce((v_hit->>v_k)::int, 0) + coalesce((v->'ringkas'->>v_k)::int, 0)));
    end loop;
    v_rombel := v_rombel || jsonb_build_object('rombel', r.ruang, 'namaRombel', v->>'namaRombel', 'ruang', v->>'ruang',
      'jumlah', jsonb_array_length(v->'siswa'), 'ringkas', v->'ringkas', 'pengawas', v->>'pengawas');
    v_nama := v_nama || (v->>'namaRombel');
    if coalesce(v->>'ruang', '') <> '' and not (v->>'ruang' = any(v_fisik)) then v_fisik := v_fisik || (v->>'ruang'); end if;
  end loop;
  if not v_ada then
    if not exists (select 1 from private.pw_kel_ruang(p_slot, p_kel)) then return jsonb_build_object('lama', true); end if;
    return jsonb_build_object('galat', 'Anda bukan pengawas ruang ini.');
  end if;
  return v_out || jsonb_build_object('siswa', v_siswa, 'ringkas', v_hit, 'daftarRombel', v_rombel, 'kelompok', p_kel,
    'namaRombel', array_to_string(v_nama, ', '), 'ruang', array_to_string(v_fisik, ', '), 'rombel', v_rombel->0->>'rombel');
end $$;


--
-- Name: pw_pantau_inti(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_pantau_inti(p_id text, p_slot text, p_ruang text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  v_id text := p_id; v_now bigint := private.ms_kini(); v_meta bigint; r public.pw_ruang; d jsonb;
  v_kelola boolean; v_pimpinan boolean; v_milik boolean; p jsonb; s public.uj_status; b jsonb;
  v_st text; v_kunci boolean; v_mulai bigint; v_tw int; v_dt bigint; v_akhir bigint; v_status text; v_dur int;
  v_log jsonb; l record; v_pel int; v_kke int; v_berat boolean; v_minta boolean; v_akhir_pel text; v_akhir_jenis text;
  v_model text; v_token text; v_siswa jsonb := '[]'::jsonb; v_hitung jsonb := '{}'::jsonb; v_tryout boolean; v_pim int;
  v_hjam text; v_hsudah boolean := false;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select ms into v_meta from public.pw_meta where k = 'ruang';
  if v_meta is null or v_meta < v_now - 3 * 3600000 then return jsonb_build_object('lama', true); end if;
  select * into r from public.pw_ruang where slot = p_slot and ruang = p_ruang;
  if not found then return jsonb_build_object('lama', true); end if;
  select coalesce(kelola, false), coalesce(pimpinan, false) into v_kelola, v_pimpinan from public.pw_staf where id_staf = v_id;
  v_kelola := coalesce(v_kelola, false); v_pimpinan := coalesce(v_pimpinan, false);
  v_milik := r.id_pengawas = v_id;
  if not v_milik and not v_kelola then return jsonb_build_object('lama', true); end if;
  d := r.data;
  v_tryout := coalesce((d->>'tryout')::boolean, false);
  v_pim := coalesce((d->'sanksi'->>'pimpinanMulai')::int, 2);
  for p in select * from jsonb_array_elements(coalesce(d->'peserta', '[]'::jsonb)) loop
    select * into s from public.uj_status where id_ujian = p->>'idUjian' and id_rombel = p->>'idRombel' and kunci_nama = p->>'k';
    b := case when found then s.bahan else null end;
    v_st := coalesce(b->>'st', ''); if v_st in ('', 'Menunggu') and coalesce((b->>'hasilAda')::boolean, false) then v_st := 'Selesai'; end if; v_kunci := coalesce((b->>'terkunci')::boolean, false); v_mulai := coalesce((b->>'wm')::bigint, 0);
    select menit into v_tw from public.uj_tambah where id_ujian = p->>'idUjian' and id_rombel = p->>'idRombel' and kunci_nama = p->>'k';
    v_tw := coalesce(v_tw, (b->>'tambah')::int, 0);
    select terakhir_ms into v_dt from public.uj_detak where id_ujian = p->>'idUjian' and id_rombel = p->>'idRombel' and kunci_nama = p->>'k';
    v_dt := coalesce(v_dt, 0);
    select model into v_model from public.uj_perangkat where id_ujian = p->>'idUjian' and id_rombel = p->>'idRombel' and kunci_nama = p->>'k';
    v_dur := coalesce((p->>'durasi')::int, 0);
    v_akhir := case when v_mulai > 0 then v_mulai + (v_dur + v_tw) * 60000::bigint else 0 end;
    v_status := case when b is null or v_st in ('', 'Menunggu') then 'Belum hadir' when v_kunci then 'Terkunci' when v_st = 'Selesai' then 'Selesai' else 'Mengerjakan' end;
    if v_status = 'Mengerjakan' and v_akhir > 0 and v_now > v_akhir + 3 * 60000 then v_status := 'Waktu habis'; end if;
    if v_status = 'Mengerjakan' and (case when v_dt > 0 then v_now - v_dt else v_now - v_mulai end) > 3 * 60000 then v_status := 'Terputus'; end if;
    -- log & ringkasan sanksi (urut waktu; keputusan pimpinan mereset hitungan)
    v_log := '[]'::jsonb; v_pel := 0; v_kke := 0; v_berat := false; v_minta := false; v_akhir_pel := ''; v_akhir_jenis := '';
    for l in select waktu, jenis, detail, oleh from public.pw_log
              where id_ujian = p->>'idUjian' and id_rombel = p->>'idRombel' and kunci_nama = p->>'k' order by waktu loop
      v_log := v_log || jsonb_build_object('waktu', l.waktu, 'jenis', l.jenis, 'detail', l.detail, 'oleh', l.oleh);
      if l.oleh = 'Sistem' then v_pel := v_pel + 1; v_akhir_pel := l.waktu; v_akhir_jenis := l.jenis; end if;
      if position('Keputusan pimpinan' in l.jenis) = 1 then v_kke := 0; v_berat := false; v_minta := false; continue; end if;
      if position('ujian terkunci' in l.jenis) > 0 then v_kke := v_kke + 1; v_minta := false; end if;
      if l.jenis = 'Pelanggaran berat - perlu ditinjau' then v_berat := true; end if;
      if l.jenis = 'Permintaan buka kunci ke pimpinan' then v_minta := true; end if;
      if l.jenis = 'Kunci dibuka pengawas' then v_minta := false; end if;
    end loop;
    v_berat := v_berat or (not v_tryout and coalesce((b->>'berat')::boolean, false));
    v_siswa := v_siswa || jsonb_build_object(
      'nama', p->>'nama', 'nisn', coalesce(p->>'nisn', ''), 'idRombel', p->>'idRombel', 'idUjian', p->>'idUjian', 'status', v_status, 'terkunci', v_kunci,
      'percobaan', coalesce((b->>'percobaan')::int, 0), 'pelanggaran', v_pel, 'mulai', private.pw_jam(v_mulai),
      'selesai', case when v_st = 'Selesai' then private.pw_jam(coalesce(s.lokal_ms, 0)) else '' end,
      'sisaMenit', case when v_status in ('Mengerjakan', 'Terputus') then greatest(0, ceil((v_akhir - v_now) / 60000.0))::int else null end,
      'tambahMenit', v_tw, 'detak', private.pw_jam(v_dt), 'perangkat', coalesce(v_model, ''), 'log', v_log,
      'kurangHadir', coalesce(p->'kh', 'null'::jsonb),
      'kunciKe', v_kke, 'berat', v_berat, 'minta', v_minta, 'perluPimpinan', not v_tryout and v_kke >= v_pim,
      'pelanggaranTerakhirMs', private.pw_ms_waktu(v_akhir_pel), 'pelanggaranTerakhir', v_akhir_jenis);
    v_hitung := jsonb_set(v_hitung, array[v_status], to_jsonb(coalesce((v_hitung->>v_status)::int, 0) + 1));
  end loop;
  select token into v_token from public.uj_token where slot = p_slot;
  select h.jam into v_hjam from public.pw_hadir h where h.slot = p_slot and h.id_pengawas = v_id;
  v_hsudah := found or not private.pw_absen_aktif();
  return jsonb_build_object(
    'absen', jsonb_build_object('wajib', v_milik, 'sudah', v_hsudah, 'jam', coalesce(v_hjam, ''),
      'lokasi', coalesce(d->'absenPw'->>'lokasi', 'lokasi ujian'), 'radius', coalesce((d->'absenPw'->>'radius')::int, 30),
      'bukaMs', coalesce((d->'absenPw'->>'bukaMs')::bigint, 0), 'akhirMs', coalesce((d->'absenPw'->>'akhirMs')::bigint, 0)),
    'slot', (d->'slot') || jsonb_build_object('token', case when v_milik and not v_hsudah then '' else coalesce(v_token, d->'slot'->>'token', '') end,
      'tokenTertahan', v_milik and not v_hsudah and coalesce(v_token, d->'slot'->>'token', '') <> ''),
    'masa', d->'masa', 'rombel', r.ruang, 'namaRombel', d->>'namaRombel', 'offline', coalesce((d->>'offline')::boolean, false),
    'ruang', coalesce(d->>'ruang', ''), 'pengawas', coalesce(d->>'pengawas', ''), 'idPengawas', r.id_pengawas, 'milik', v_milik,
    'siswa', v_siswa, 'ringkas', v_hitung, 'sekarangMs', v_now, 'jumlahJadwal', coalesce((d->>'jumlahJadwal')::int, 0),
    'sekolah', d->'sekolah', 'sanksi', d->'sanksi', 'pimpinan', v_pimpinan, 'tryout', v_tryout, 'sumber', 'supabase');
end; $$;


--
-- Name: pw_penugasan_baca_inti(text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_penugasan_baca_inti(p_id text, p_masa text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare st public.pw_staf; kr public.pw_kerangka; v_now bigint := private.ms_kini();
begin
  if p_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = p_id;
  if not found then return jsonb_build_object('lama', true); end if;
  if not st.kelola then return jsonb_build_object('galat', 'Masa ujian dikelola Admin, Superadmin, Kepala Sekolah, atau Koordinator Kurikulum.'); end if;
  select * into kr from public.pw_kerangka where masa = p_masa;
  if not found or kr.ms <= 0 or kr.ms < v_now - 12 * 3600000 then return jsonb_build_object('lama', true); end if;
  return (kr.data - 'tugas') || jsonb_build_object(
    'tugas', coalesce((select jsonb_agg(jsonb_build_object('slot', t.slot, 'rombel', t.rombel, 'ruang', t.ruang, 'idPengawas', t.id_pengawas, 'namaPengawas', t.nama_pengawas)
                         order by t.rombel, t.slot) from public.pw_penugasan t where t.masa = p_masa), '[]'::jsonb),
    'staf', coalesce((select jsonb_agg(jsonb_build_object('id', s.id_staf, 'nama', s.nama, 'peran', coalesce(nullif(s.label, ''), s.peran)) order by lower(s.nama))
                        from public.pw_staf s where s.peran <> '' and s.peran <> 'Dinas Pendidikan'), '[]'::jsonb),
    'sumber', 'supabase');
end $$;


--
-- Name: pw_penugasan_simpan_inti(text, text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_penugasan_simpan_inti(p_id text, p_masa text, p_tugas jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare st public.pw_staf; kr public.pw_kerangka; t jsonb; v_slot text; v_rombel text; v_idp text; v_ruang text; v_nama text;
  v_unik text[] := '{}'; v_rows jsonb := '[]'::jsonb; v_now bigint := private.ms_kini(); v_w text := private.pw_waktu(); v_n int;
begin
  if p_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = p_id;
  if not found then return jsonb_build_object('lama', true); end if;
  if not st.kelola then return jsonb_build_object('galat', 'Masa ujian dikelola Admin, Superadmin, Kepala Sekolah, atau Koordinator Kurikulum.'); end if;
  select * into kr from public.pw_kerangka where masa = p_masa;
  if not found or kr.ms <= 0 or kr.ms < v_now - 12 * 3600000 then return jsonb_build_object('lama', true); end if;
  if jsonb_typeof(p_tugas) <> 'array' then return jsonb_build_object('galat', 'Data penugasan tidak valid.'); end if;
  for t in select * from jsonb_array_elements(p_tugas) loop
    v_slot := coalesce(nullif(t->>'slot', ''), '*');
    v_rombel := btrim(coalesce(t->>'rombel', ''));
    v_idp := btrim(coalesce(t->>'idPengawas', ''));
    v_ruang := left(btrim(regexp_replace(coalesce(t->>'ruang', ''), '\s+', ' ', 'g')), 40);
    if v_rombel = '' or (v_idp = '' and v_ruang = '') then continue; end if;
    v_nama := '';
    if v_idp <> '' then
      select s.nama into v_nama from public.pw_staf s where s.id_staf = v_idp and s.peran <> '' and s.peran <> 'Dinas Pendidikan';
      if v_nama is null then return jsonb_build_object('galat', 'Pengawas tidak ditemukan atau tidak aktif.'); end if;
    end if;
    if (v_slot || '|' || v_rombel) = any(v_unik) then continue; end if;
    v_unik := v_unik || (v_slot || '|' || v_rombel);
    v_rows := v_rows || jsonb_build_object('slot', v_slot, 'rombel', v_rombel, 'ruang', v_ruang, 'idPengawas', v_idp, 'namaPengawas', coalesce(v_nama, ''));
  end loop;
  delete from public.pw_penugasan where masa = p_masa;
  insert into public.pw_penugasan (masa, slot, rombel, ruang, id_pengawas, nama_pengawas, oleh, diubah)
  select p_masa, x->>'slot', x->>'rombel', x->>'ruang', x->>'idPengawas', x->>'namaPengawas', st.nama, v_w from jsonb_array_elements(v_rows) x;
  perform private.pw_penugasan_terapkan(p_masa);
  v_n := jsonb_array_length(v_rows);
  insert into public.bl_antrean (jenis, data) values ('ujian_pw', jsonb_build_object('aksi', 'penugasan', 'masa', p_masa, 'tugas', v_rows,
    'oleh', st.nama, 'olehId', p_id, 'olehPeran', st.peran, 'waktu', v_w));
  return jsonb_build_object('sukses', true, 'jumlah', v_n, 'sumber', 'supabase');
end $$;


--
-- Name: pw_penugasan_terapkan(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_penugasan_terapkan(p_masa text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare r record; v_n int := 0; k public.pw_penugasan; u public.pw_penugasan; v_id text; v_nama text; v_ruang text;
begin
  for r in select slot, ruang from public.pw_ruang where masa = p_masa loop
    select * into k from public.pw_penugasan where masa = p_masa and slot = r.slot and rombel = r.ruang;
    select * into u from public.pw_penugasan where masa = p_masa and slot = '*' and rombel = r.ruang;
    if k.masa is not null then v_id := k.id_pengawas; v_nama := k.nama_pengawas; v_ruang := coalesce(nullif(k.ruang, ''), u.ruang, '');
    elsif u.masa is not null then v_id := u.id_pengawas; v_nama := u.nama_pengawas; v_ruang := u.ruang;
    else v_id := ''; v_nama := ''; v_ruang := ''; end if;
    update public.pw_ruang w
       set id_pengawas = coalesce(v_id, ''),
           data = jsonb_set(jsonb_set(w.data || jsonb_build_object('pengawas', coalesce(v_nama, ''), 'ruang', coalesce(v_ruang, '')),
                    '{tugas,pengawas}', to_jsonb(coalesce(v_nama, ''))), '{tugas,ruang}', to_jsonb(coalesce(v_ruang, '')))
     where w.slot = r.slot and w.ruang = r.ruang;
    v_n := v_n + 1;
    k := null; u := null;
  end loop;
  return v_n;
end $$;


--
-- Name: pw_penugasan_tertunda(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_penugasan_tertunda(p_masa text) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select exists (select 1 from public.bl_antrean a where a.jenis = 'ujian_pw' and a.selesai is null
                   and a.data->>'aksi' = 'penugasan' and a.data->>'masa' = p_masa)
$$;


--
-- Name: pw_ringkas(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_ringkas(p_u text, p_r text, p_k text, OUT kke integer, OUT berat boolean, OUT total integer) RETURNS record
    LANGUAGE plpgsql STABLE
    SET search_path TO ''
    AS $$
declare l record;
begin
  kke := 0; berat := false; total := 0;
  for l in select jenis from public.pw_log where id_ujian = p_u and id_rombel = p_r and kunci_nama = p_k order by waktu loop
    if position('Keputusan pimpinan' in l.jenis) = 1 then kke := 0; berat := false; continue; end if;
    if position('ujian terkunci' in l.jenis) > 0 then kke := kke + 1; total := total + 1; end if;
    if l.jenis = 'Pelanggaran berat - perlu ditinjau' then berat := true; end if;
  end loop;
end; $$;


--
-- Name: pw_tugas2_inti(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_tugas2_inti(p_id text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_now bigint := private.ms_kini(); v_meta bigint; v_kelola boolean; v_batas text; v_out jsonb;
begin
  if p_id is null then return jsonb_build_object('lama', true); end if;
  select ms into v_meta from public.pw_meta where k = 'ruang';
  if v_meta is null or v_meta < v_now - 3 * 3600000 then return jsonb_build_object('lama', true); end if;
  v_kelola := coalesce((select kelola from public.pw_staf where id_staf = p_id), false);
  v_batas := to_char((now() at time zone 'Asia/Jakarta')::date - 2, 'YYYY-MM-DD');
  with r as (
    select r.slot, r.ruang, r.id_pengawas, r.tanggal, r.data->'tugas' t, coalesce(b.waktu, '') ba,
           case when r.id_pengawas <> '' then 'pw:' || r.id_pengawas else r.ruang end kel
      from public.pw_ruang r left join public.pw_ba b on b.slot = r.slot and b.ruang = r.ruang
     where r.tanggal >= v_batas and (r.id_pengawas = p_id or v_kelola)
  ), g as (
    select slot, kel, min(tanggal) tanggal, min(t->>'jam') jam,
           (array_agg(t order by t->>'namaRombel'))[1] t1,
           jsonb_agg(jsonb_build_object('rombel', ruang, 'namaRombel', t->>'namaRombel', 'ruang', coalesce(t->>'ruang', ''), 'beritaAcara', ba)
                     order by t->>'namaRombel', ruang) rombel,
           string_agg(t->>'namaRombel', ', ' order by t->>'namaRombel', ruang) nama,
           string_agg(distinct nullif(t->>'ruang', ''), ', ') fisik,
           count(*) n, count(*) filter (where ba <> '') nba, bool_or(id_pengawas = p_id) milik, max(id_pengawas) idp
      from r group by slot, kel
  )
  select coalesce(jsonb_agg(g.t1 || jsonb_build_object(
           'kelompok', g.kel, 'rombel', g.rombel->0->>'rombel', 'daftarRombel', g.rombel, 'namaRombel', g.nama, 'ruang', coalesce(g.fisik, ''),
           'jumlahRombel', g.n, 'jumlahBa', g.nba, 'beritaAcara', case when g.nba = 0 then '' when g.nba = g.n then 'lengkap' else g.nba || '/' || g.n end,
           'milik', g.milik, 'idPengawas', g.idp)
           order by g.tanggal, g.jam, g.nama), '[]'::jsonb)
    into v_out from g;
  return jsonb_build_object('tugas', v_out, 'kelola', v_kelola, 'sekarangMs', v_now, 'kelompok', true, 'sumber', 'supabase');
end $$;


--
-- Name: pw_tugas_inti(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_tugas_inti(p_id text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := p_id; v_now bigint := private.ms_kini(); v_meta bigint; v_kelola boolean; v_batas text; v_out jsonb;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select ms into v_meta from public.pw_meta where k = 'ruang';
  if v_meta is null or v_meta < v_now - 3 * 3600000 then return jsonb_build_object('lama', true); end if;
  v_kelola := coalesce((select kelola from public.pw_staf where id_staf = v_id), false);
  v_batas := to_char((now() at time zone 'Asia/Jakarta')::date - 2, 'YYYY-MM-DD');
  select coalesce(jsonb_agg((r.data->'tugas') || jsonb_build_object('milik', r.id_pengawas = v_id, 'beritaAcara', coalesce(b.waktu, ''))
           order by r.tanggal, r.data->'tugas'->>'jam', r.data->'tugas'->>'namaRombel'), '[]'::jsonb)
    into v_out
    from public.pw_ruang r left join public.pw_ba b on b.slot = r.slot and b.ruang = r.ruang
   where r.tanggal >= v_batas and (r.id_pengawas = v_id or v_kelola);
  return jsonb_build_object('tugas', v_out, 'kelola', v_kelola, 'sekarangMs', v_now, 'sumber', 'supabase');
end; $$;


--
-- Name: pw_waktu(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.pw_waktu() RETURNS text
    LANGUAGE sql STABLE
    AS $$
  select to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS') $$;


--
-- Name: rahasia_sah(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.rahasia_sah(p_rahasia text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select p_rahasia is not null and exists (
    select 1 from private.konfig k
    where k.kunci = 'penanda_rahasia_sha256'
      and k.nilai = encode(extensions.digest(p_rahasia, 'sha256'), 'hex')
  );
$$;


--
-- Name: rf_angka(text, numeric); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.rf_angka(p_k text, p_bawaan numeric) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce((select case when jsonb_typeof(v) = 'number' then (v #>> '{}')::numeric end from public.rf_aturan where k = p_k), p_bawaan)
$$;


--
-- Name: rf_antre(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.rf_antre() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'idDaftar', id_daftar, 'promotorKunci', promotor_kunci, 'promotorNama', promotor_nama,
    'komponen', komponen, 'jumlah', jumlah, 'keterangan', keterangan, 'ms', ms) order by ms, id), '[]'::jsonb)
  from public.rf_kredit where status = 'antre'
$$;


--
-- Name: rf_hitung(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.rf_hitung(p_id text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  d public.rf_daftar; n numeric; cb numeric; resmi numeric;
  bd numeric; bp numeric; kd numeric; tot numeric; eff_d numeric; ad numeric; ap numeric;
  dasar_lalu numeric; sudah numeric; delta numeric; jml numeric; c int := 0;
begin
  select * into d from public.rf_daftar where id = p_id for update;
  if not found or coalesce(d.id_wb, '') in ('', '-') or coalesce(d.tag_daftar, '') = '' then return 0; end if;
  n := greatest(0, least(100, private.rf_angka('bonusPersen', 10)));
  cb := greatest(0, private.rf_angka('cashback', 0));
  resmi := private.rf_angka('resmiDaftar', 200000);
  select coalesce(sum(jumlah), 0) into bd from public.keu_trx
    where tagihan = d.tag_daftar and wb = d.id_wb and jenis = 'Pemasukan' and status = 'Disetujui';
  bd := greatest(bd, d.lapor_daftar);
  bp := 0;
  if coalesce(d.tag_didik, '') <> '' then
    select coalesce(sum(jumlah), 0) into bp from public.keu_trx
      where tagihan = d.tag_didik and wb = d.id_wb and jenis = 'Pemasukan' and status = 'Disetujui';
  end if;
  bp := greatest(bp, d.lapor_didik);
  select coalesce(sum(jumlah), 0) into kd from public.keu_ker where tagihan = d.tag_daftar and wb = d.id_wb;
  tot := bd + bp;
  eff_d := greatest(0, d.biaya_daftar - kd);
  ad := least(tot, eff_d);
  ap := greatest(0, least(tot - ad, d.biaya_didik));
  if not d.lama_daftar and tot >= eff_d and (bd > 0 or eff_d = 0) then
    if cb > 0 then
      insert into public.rf_kredit (id_daftar, promotor_kunci, promotor_nama, komponen, jumlah, dasar, keterangan)
      values (d.id, d.promotor_kunci, d.promotor_nama, 'cashback', cb, ad, 'Cashback pendaftaran ' || coalesce(d.nama, d.id))
      on conflict do nothing;
      if found then c := c + 1; end if;
    end if;
    if d.biaya_daftar - resmi > 0 then
      insert into public.rf_kredit (id_daftar, promotor_kunci, promotor_nama, komponen, jumlah, dasar, keterangan)
      values (d.id, d.promotor_kunci, d.promotor_nama, 'selisih_daftar', d.biaya_daftar - resmi, ad,
        'Selisih biaya pendaftaran ' || coalesce(d.nama, d.id) || ' (di atas resmi ' || private.rf_rp(resmi) || ')')
      on conflict do nothing;
      if found then c := c + 1; end if;
    end if;
  end if;
  if not d.lama_didik and d.wajib and d.biaya_didik > 0 and ap > 0 then
    if d.biaya_didik <= d.bawaan_didik then
      select coalesce(sum(dasar), 0) into dasar_lalu from public.rf_kredit where id_daftar = d.id and komponen = 'persen_didik';
      delta := ap - dasar_lalu;
      jml := round(delta * n / 100);
      if delta > 0 and jml > 0 then
        insert into public.rf_kredit (id_daftar, promotor_kunci, promotor_nama, komponen, jumlah, dasar, keterangan)
        values (d.id, d.promotor_kunci, d.promotor_nama, 'persen_didik', jml, delta,
          'Bonus ' || trim(to_char(n, 'FM990.##')) || '% biaya pendidikan ' || coalesce(d.nama, d.id) || ' (dibayar ' || private.rf_rp(delta) ||
          ', total ' || private.rf_rp(ap) || ' dari ' || private.rf_rp(d.biaya_didik) || ')');
        c := c + 1;
      end if;
    else
      select coalesce(sum(jumlah), 0) into sudah from public.rf_kredit where id_daftar = d.id and komponen = 'selisih_didik';
      delta := greatest(0, ap - d.bawaan_didik) - sudah;
      if delta > 0 then
        insert into public.rf_kredit (id_daftar, promotor_kunci, promotor_nama, komponen, jumlah, dasar, keterangan)
        values (d.id, d.promotor_kunci, d.promotor_nama, 'selisih_didik', delta, ap,
          'Selisih biaya pendidikan ' || coalesce(d.nama, d.id) || ' (di atas bawaan ' || private.rf_rp(d.bawaan_didik) ||
          '; dibayar ' || private.rf_rp(ap) || ' dari ' || private.rf_rp(d.biaya_didik) || ')');
        c := c + 1;
      end if;
    end if;
  end if;
  return c;
end $$;


--
-- Name: rf_hitung_semua(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.rf_hitung_semua() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare r record; c int := 0;
begin
  for r in select id from public.rf_daftar where coalesce(id_wb, '') not in ('', '-') and coalesce(tag_daftar, '') <> '' loop
    c := c + private.rf_hitung(r.id);
  end loop;
  return c;
end $$;


--
-- Name: rf_pemicu_keu(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.rf_pemicu_keu() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  perform private.rf_hitung_semua();
  return null;
end $$;


--
-- Name: rf_rp(numeric); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.rf_rp(n numeric) RETURNS text
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$
  select 'Rp' || replace(to_char(round(coalesce(n, 0)), 'FM999G999G999G990'), ',', '.')
$$;


--
-- Name: ruang_detak_inti(text, text, text, bigint); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ruang_detak_inti(p_ruang text, p_nama text, p_peran text, p_sejak bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_kini bigint := private.ms_kini(); v_on jsonb; v_baru jsonb;
begin
  insert into public.ruang_hadir (ruang, nama, peran, ms) values (p_ruang, p_nama, p_peran, v_kini)
    on conflict (ruang, nama) do update set ms = excluded.ms, peran = excluded.peran
    where public.ruang_hadir.ms < excluded.ms - 8000;   -- tulis ulang paling sering tiap 8 detik per orang
  select coalesce(jsonb_agg(jsonb_build_object('nama', nama, 'peran', peran) order by nama), '[]'::jsonb) into v_on
    from public.ruang_hadir where ruang = p_ruang and ms >= v_kini - 20000;
  select coalesce(jsonb_agg(jsonb_build_object('nama', nama, 'pesan', pesan, 'waktu', ms, 'peran', peran) order by ms, id), '[]'::jsonb) into v_baru
    from (select * from public.ruang_pesan where ruang = p_ruang and ms > coalesce(p_sejak, 0) order by ms desc, id desc limit 80) x;
  return jsonb_build_object('online', v_on, 'chatBaru', v_baru, 'sekarangMs', v_kini);
end;
$$;


--
-- Name: sesi(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.sesi(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare b text[] := string_to_array(coalesce(p_tanda, ''), '.'); v_kunci text; v_id text; s public.m_staf; v2 record; v_nama text;
begin
  if b[1] in ('st1', 'st2') then
    if b[1] = 'st2' then
      if array_length(b, 1) <> 4 or b[2] !~ '^[0-9]{10,15}$' or b[3] !~ '^[0-9a-f]+$' or b[4] !~ '^[0-9a-f]{64}$' then return null; end if;
      if b[2]::bigint < private.ms_kini() then return null; end if;
      if exists (select 1 from private.tanda_cabut where h = b[4]) then return null; end if;
      select nilai into v_kunci from private.konfig where kunci = 'kunci_sesi';
      if v_kunci is null or encode(extensions.hmac(b[1] || '.' || b[2] || '.' || b[3], v_kunci, 'sha256'), 'hex') <> b[4] then return null; end if;
      v_id := convert_from(decode(b[3], 'hex'), 'UTF8');
    else
      v_id := private.tanda_staf(p_tanda);
    end if;
    if v_id is null then return null; end if;
    select * into s from public.m_staf where id = v_id and aktif and peran <> '';
    if not found then return null; end if;
    return jsonb_build_object('jenis', 'staf', 'id', s.id, 'nama', s.nama, 'peran', s.peran, 'peranKustom', s.peran_kustom);
  elsif b[1] = 'v2' then
    v2 := private.tanda_v2(p_tanda);
    if v2.kunci_nama is null then return null; end if;
    return jsonb_build_object('jenis', 'siswa', 'kunciNama', v2.kunci_nama, 'idRombel', v2.id_rombel);
  elsif b[1] = 'v1' then
    v_nama := private.tanda_siswa(p_tanda);
    if v_nama is null then return null; end if;
    return jsonb_build_object('jenis', 'siswa', 'kunciNama', v_nama, 'idRombel', null);
  end if;
  return null;
end $_$;


--
-- Name: sha256_hex(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.sha256_hex(t text) RETURNS text
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$
  select encode(extensions.digest(t, 'sha256'), 'hex') $$;


--
-- Name: si_diskusi_ringan(text, text, public.bl_materi); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.si_diskusi_ringan(p_rombel text, p_kunci text, p_diskusi public.bl_materi) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select m.id_materi from public.bl_materi m
    join public.si_hasil h on h.id_rombel = p_rombel and h.id_materi = m.id_materi and h.kunci_nama = p_kunci and h.maju >= 6
   where m.id_mapel = p_diskusi.id_mapel and m.smt = p_diskusi.smt and m.n = p_diskusi.n and m.jenis = 'Materi'
     and (private.si_untuk(p_rombel, m.id_materi)).id_materi is not null
   order by h.maju desc, m.id_materi limit 1
$$;


--
-- Name: si_hak(text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.si_hak(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.m_staf; v_atur boolean;
begin
  if v_id is null then return null; end if;
  select * into st from public.m_staf where id = v_id and aktif;
  if st.id is null or not exists (select 1 from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel) then return null; end if;
  v_atur := st.peran in ('Admin', 'Kepala Sekolah', 'Koordinator Kurikulum');
  return jsonb_build_object('nama', st.nama, 'atur', v_atur,
    'ubah', v_atur or (st.peran <> 'Dinas Pendidikan' and exists (select 1 from public.km_pengampu p where p.id_mapel = p_id_mapel and v_id = any(p.ids))));
end $$;


--
-- Name: si_periksa(jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.si_periksa(p_isi jsonb) RETURNS text
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO ''
    AS $$
declare b text;
begin
  if jsonb_typeof(p_isi) is distinct from 'object' then return 'Isi sesi tidak terbaca.'; end if;
  if octet_length(p_isi::text) > 60000 then return 'Isi sesi terlalu panjang.'; end if;
  foreach b in array array['masalah', 'tebak', 'jelajah', 'coba', 'putus', 'simpul', 'diskusi'] loop
    if jsonb_typeof(p_isi -> b) is distinct from 'object' then return 'Bagian "' || b || '" belum ada.'; end if;
  end loop;
  return '';
end $$;


--
-- Name: si_tanya(public.bl_materi); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.si_tanya(p_diskusi public.bl_materi) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce((select x.terbit -> 'diskusi' ->> 'tanya' from public.bl_materi m
    join public.bl_mapel mp on mp.id_mapel = m.id_mapel
    cross join lateral private.si_untuk(mp.id_rombel, m.id_materi) x
   where m.id_mapel = p_diskusi.id_mapel and m.smt = p_diskusi.smt and m.n = p_diskusi.n and m.jenis = 'Materi' and x.id_materi is not null
   order by m.id_materi limit 1), '')
$$;


--
-- Name: si_sesi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.si_sesi (
    id_materi text NOT NULL,
    id_mapel text NOT NULL,
    draf jsonb NOT NULL,
    terbit jsonb,
    ubah integer DEFAULT 1 NOT NULL,
    versi integer DEFAULT 0 NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL,
    penerbit text DEFAULT ''::text NOT NULL,
    waktu_terbit timestamp with time zone
);


--
-- Name: si_untuk(text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.si_untuk(p_rombel text, p_id_materi text) RETURNS public.si_sesi
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select x from public.si_sesi x
    join public.si_sakelar k on k.id_mapel = x.id_mapel and k.aktif
    join public.bl_mapel mp on mp.id_mapel = x.id_mapel and mp.aktif and mp.id_rombel = p_rombel
    join public.bl_materi m on m.id_materi = x.id_materi and m.id_mapel = x.id_mapel and m.jenis = 'Materi' and m.status = 'Aktif'
   where x.id_materi = p_id_materi and x.terbit is not null
$$;


--
-- Name: srt_romawi(integer); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.srt_romawi(b integer) RETURNS text
    LANGUAGE sql IMMUTABLE
    SET search_path TO ''
    AS $$
  select (array['I','II','III','IV','V','VI','VII','VIII','IX','X','XI','XII'])[b]
$$;


--
-- Name: ta_sesi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ta_sesi (
    smt integer NOT NULL,
    n integer NOT NULL,
    nama text NOT NULL,
    jenis text NOT NULL,
    mulai_ms bigint NOT NULL,
    selesai_ms bigint NOT NULL,
    mulai_iso text DEFAULT ''::text NOT NULL,
    selesai_iso text DEFAULT ''::text NOT NULL,
    rentang text DEFAULT ''::text NOT NULL,
    label text DEFAULT ''::text NOT NULL
);


--
-- Name: ta_info(public.ta_sesi, bigint); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ta_info(s public.ta_sesi, p_now bigint) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('nama', s.nama, 'smt', s.smt, 'n', s.n, 'jenis', s.jenis,
    'status', case when p_now < s.mulai_ms then 'mendatang' when p_now > s.selesai_ms then 'lewat' else 'berjalan' end,
    'mulaiIso', s.mulai_iso, 'selesaiIso', s.selesai_iso, 'mulaiMs', s.mulai_ms, 'selesaiMs', s.selesai_ms, 'rentang', s.rentang, 'label', s.label)
$$;


--
-- Name: ta_paket(bigint); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ta_paket(p_now bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare k jsonb; v_sesi jsonb; v_kini text; v_depan text; v_akhir text;
begin
  select data into k from public.ta_konfig where id = 1;
  if k is null then return null; end if;
  select jsonb_agg(private.ta_info(s, p_now) order by s.smt, s.n) into v_sesi from public.ta_sesi s;
  select nama into v_kini from public.ta_sesi where p_now between mulai_ms and selesai_ms order by smt, n limit 1;
  select nama into v_depan from public.ta_sesi where p_now < mulai_ms order by smt, n limit 1;
  select nama into v_akhir from public.ta_sesi order by smt desc, n desc limit 1;
  return k || jsonb_build_object('sesi', coalesce(v_sesi, '[]'), 'sekarang', coalesce(v_kini, ''), 'terdekat', coalesce(v_kini, v_depan, v_akhir, ''),
    'jeda', v_kini is null and v_depan is not null and coalesce((k->>'adaKaldik')::boolean, false));
end $$;


--
-- Name: ta_parse(text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ta_parse(p_teks text, k jsonb) RETURNS jsonb
    LANGUAGE plpgsql IMMUTABLE
    AS $_$
declare m text[]; v_smt int; v_n int; x int; per int := coalesce((k->>'sesiPerSemester')::int, 18); jml int := coalesce((k->>'jumlahSemester')::int, 2);
begin
  m := regexp_match(btrim(coalesce(p_teks, '')), '^semester\s*(\d+)\s*[-–·]\s*sesi\s*(\d+)$', 'i');
  if m is not null then v_smt := m[1]::int; v_n := m[2]::int;
  else
    m := regexp_match(btrim(coalesce(p_teks, '')), '^sesi\s*(\d+)$', 'i');
    if m is null then return jsonb_build_object('sesiKey', '', 'jenisSesi', ''); end if;
    x := m[1]::int;
    if x < 1 then return jsonb_build_object('sesiKey', '', 'jenisSesi', ''); end if;
    v_smt := (x - 1) / per + 1; v_n := (x - 1) % per + 1;
  end if;
  if v_smt < 1 or v_smt > jml or v_n < 1 or v_n > per then return jsonb_build_object('sesiKey', '', 'jenisSesi', ''); end if;
  return jsonb_build_object('sesiKey', 'Semester ' || v_smt || ' - Sesi ' || v_n,
    'jenisSesi', case when v_n = (k->>'uts')::int then 'UTS' when v_n = (k->>'uas')::int then 'UAS' else 'Biasa' end);
end $_$;


--
-- Name: tanda_siswa(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.tanda_siswa(p_tanda text) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare
  v_exp text := split_part(coalesce(p_tanda, ''), '.', 2);
  v_nama text := split_part(coalesce(p_tanda, ''), '.', 3);
  v_sig text := split_part(coalesce(p_tanda, ''), '.', 4);
  v_kunci text;
begin
  if split_part(coalesce(p_tanda, ''), '.', 1) = 'v2' then
    return (private.tanda_v2(p_tanda)).kunci_nama;
  end if;
  if split_part(coalesce(p_tanda, ''), '.', 1) <> 'v1' or v_exp !~ '^[0-9]{10,15}$'
     or v_nama !~ '^[0-9a-f]+$' or v_sig !~ '^[0-9a-f]{64}$' then return null; end if;
  if v_exp::bigint < private.ms_kini() then return null; end if;
  select nilai into v_kunci from private.konfig where kunci = 'kunci_sesi';
  if v_kunci is null then return null; end if;
  if encode(extensions.hmac('v1.' || v_exp || '.' || v_nama, v_kunci, 'sha256'), 'hex') <> v_sig then return null; end if;
  return convert_from(decode(v_nama, 'hex'), 'UTF8');
end;
$_$;


--
-- Name: tanda_staf(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.tanda_staf(p_tanda text) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare b text[] := string_to_array(coalesce(p_tanda, ''), '.'); v_kunci text; v_id text;
begin
  if b[1] = 'st2' then return private.sesi(p_tanda)->>'id'; end if;
  if array_length(b, 1) <> 4 or b[1] <> 'st1' or b[2] !~ '^[0-9]{10,15}$' or b[3] !~ '^[0-9a-f]+$' or b[4] !~ '^[0-9a-f]{64}$' then return null; end if;
  if b[2]::bigint < private.ms_kini() then return null; end if;
  select nilai into v_kunci from private.konfig where kunci = 'kunci_sesi';
  if v_kunci is null then return null; end if;
  if encode(extensions.hmac(b[1] || '.' || b[2] || '.' || b[3], v_kunci, 'sha256'), 'hex') <> b[4] then return null; end if;
  v_id := convert_from(decode(b[3], 'hex'), 'UTF8');
  if exists (select 1 from public.m_staf where id = v_id and not aktif) then return null; end if;
  return v_id;
end $_$;


--
-- Name: tanda_v2(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.tanda_v2(p_tanda text, OUT kunci_nama text, OUT id_rombel text) RETURNS record
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare
  b text[] := string_to_array(coalesce(p_tanda, ''), '.');
  v_kunci text;
begin
  kunci_nama := null; id_rombel := null;
  if array_length(b, 1) <> 5 or b[1] <> 'v2' or b[2] !~ '^[0-9]{10,15}$' or b[3] !~ '^[0-9a-f]+$'
     or b[4] !~ '^[0-9a-f]*$' or b[5] !~ '^[0-9a-f]{64}$' then return; end if;
  if b[2]::bigint < private.ms_kini() then return; end if;
  select nilai into v_kunci from private.konfig where kunci = 'kunci_sesi';
  if v_kunci is null then return; end if;
  if encode(extensions.hmac(b[1] || '.' || b[2] || '.' || b[3] || '.' || b[4], v_kunci, 'sha256'), 'hex') <> b[5] then return; end if;
  kunci_nama := convert_from(decode(b[3], 'hex'), 'UTF8');
  id_rombel := convert_from(decode(b[4], 'hex'), 'UTF8');
end;
$_$;


--
-- Name: uj_aju_obj(jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_aju_obj(a jsonb) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $_$
  select jsonb_build_object('id', a->>'ID', 'waktu', a->>'Waktu', 'jenis', a->>'Jenis', 'idMapel', a->>'ID Mapel',
    'namaMapel', coalesce(m.d->>'namaMapel', '(mapel nonaktif)'), 'namaRombel', coalesce(m.d->>'namaRombel', ''),
    'idRombel', a->>'ID Rombel', 'nama', a->>'Nama Siswa', 'smt', coalesce(nullif(regexp_replace(coalesce(a->>'Semester', ''), '\D.*$', ''), '')::int, 0),
    'jenisUjian', a->>'Jenis Ujian', 'judul', private.uj_judul(a->>'Jenis Ujian', a->>'Semester'), 'alasan', a->>'Alasan', 'status', a->>'Status',
    'tutor', a->>'Tutor', 'waktuTutor', a->>'Waktu Tutor', 'catatanTutor', a->>'Catatan Tutor', 'idPermohonan', a->>'ID Permohonan', 'idUjian', a->>'ID Ujian',
    'persen', (select max(h.persen) from public.uj_hasil h where h.id_ujian = a->>'ID Ujian' and h.id_rombel = a->>'ID Rombel' and h.kunci_nama = private.norm_nama(a->>'Nama Siswa')),
    'kkm', (select (j.data->>'kkm')::numeric from public.uj_lembar j where j.tab = 'JDW' and j.kunci = a->>'ID Ujian'))
  from (select (select data->'peta'->(a->>'ID Mapel') from public.uj_lembar where tab = 'REF' and kunci = 'mapel') d) m $_$;


--
-- Name: uj_akses_buka(text, text, text, text, bigint, bigint, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_akses_buka(p_u text, p_r text, p_nama text, p_jenis text, p_mulai bigint, p_selesai bigint, p_perm text, p_oleh text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_k text := private.norm_nama(p_nama); v_id text := private.uj_id('AKS-'); v_row jsonb; v_cabut jsonb;
begin
  select coalesce(jsonb_agg(id), '[]'::jsonb) into v_cabut from public.uj_akses where id_ujian = p_u and id_rombel = p_r and kunci_nama = v_k and status = 'Terbuka';
  update public.uj_akses set status = 'Dicabut', diubah_ms = private.ms_kini() where id_ujian = p_u and id_rombel = p_r and kunci_nama = v_k and status = 'Terbuka';
  insert into public.uj_akses (id, id_ujian, id_rombel, kunci_nama, nama, jenis, mulai, selesai, mulai_ms, selesai_ms, status, id_permohonan, dibuka_oleh, waktu_dibuka, ronde, diubah_ms)
  values (v_id, p_u, p_r, v_k, p_nama, p_jenis, private.uj_fmt(p_mulai, 'YYYY-MM-DD HH24:MI'), private.uj_fmt(p_selesai, 'YYYY-MM-DD HH24:MI'), p_mulai, p_selesai,
    'Terbuka', coalesce(p_perm, ''), p_oleh, private.uj_wkt(), '', private.ms_kini());
  v_row := jsonb_build_object('ID', v_id, 'ID Ujian', p_u, 'ID Rombel', p_r, 'Nama Siswa', p_nama, 'Jenis', p_jenis,
    'Mulai', private.uj_fmt(p_mulai, 'YYYY-MM-DD HH24:MI'), 'Selesai', private.uj_fmt(p_selesai, 'YYYY-MM-DD HH24:MI'), 'Status', 'Terbuka',
    'ID Permohonan', coalesce(p_perm, ''), 'Dibuka Oleh', p_oleh, 'Waktu Dibuka', private.uj_wkt(), 'Ronde', '');
  return jsonb_build_object('baru', v_row, 'cabut', v_cabut);
end $$;


--
-- Name: uj_status; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_status (
    id_ujian text NOT NULL,
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    id_mapel text DEFAULT ''::text NOT NULL,
    data jsonb,
    bahan jsonb,
    dibuat_ms bigint DEFAULT 0 NOT NULL,
    basi_ms bigint DEFAULT 0 NOT NULL,
    lokal_ms bigint DEFAULT 0 NOT NULL,
    cermin_ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: uj_cek(public.uj_status, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_cek(s public.uj_status, p_id_mapel text) RETURNS text
    LANGUAGE plpgsql STABLE
    SET search_path TO ''
    AS $$
declare v_basi bigint;
begin
  if s.id_ujian is null or s.data is null or s.bahan is null then return 'kosong'; end if;
  if s.id_mapel <> coalesce(p_id_mapel, '') then return 'mapel'; end if;
  if private.uj_usang(s) then return 'usang'; end if;
  select basi_ms into v_basi from public.uj_status where id_ujian = s.id_ujian and id_rombel = '*' and kunci_nama = '*';
  if s.basi_ms >= s.dibuat_ms or coalesce(v_basi, 0) >= s.dibuat_ms then return 'basi'; end if;
  return '';
end;
$$;


--
-- Name: uj_cermin(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_cermin() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if new.selesai is not null and old.selesai is null and new.jenis like 'ujian\_%' then
    update public.uj_status set cermin_ms = private.ms_kini()
     where id_ujian = new.data->>'idUjian' and id_rombel = new.data->>'idRombel' and kunci_nama = private.norm_nama(new.data->>'nama');
  end if;
  return new;
end;
$$;


--
-- Name: uj_fmt(bigint, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_fmt(p_ms bigint, p_f text) RETURNS text
    LANGUAGE sql STABLE
    AS $$
  select to_char(to_timestamp(p_ms / 1000.0) at time zone 'Asia/Jakarta', p_f) $$;


--
-- Name: uj_id(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_id(p_awal text) RETURNS text
    LANGUAGE sql
    AS $$
  select p_awal || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)) $$;


--
-- Name: uj_jam(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_jam(p text) RETURNS text
    LANGUAGE plpgsql IMMUTABLE
    AS $$
declare m text[];
begin
  m := coalesce(regexp_match(btrim(coalesce(p, '')), '^\d{4}-\d{2}-\d{2}[ T](\d{1,2}):(\d{2})'), regexp_match(btrim(coalesce(p, '')), '^(\d{1,2}):(\d{2})'));
  if m is null then return ''; end if;
  return lpad(m[1], 2, '0') || ':' || m[2];
end $$;


--
-- Name: uj_judul(text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_judul(p_jenis text, p_smt text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when p_jenis = 'UPK' then 'Ujian Pendidikan Kesetaraan (UPK)' when p_jenis = 'LAIN' then 'Ujian Lainnya Semester ' || coalesce(p_smt, '')
    when p_jenis = 'TRYOUT' then 'Tryout Semester ' || coalesce(p_smt, '') when p_jenis = 'UTS' then 'Ujian Tengah Semester ' || coalesce(p_smt, '')
    else 'Ujian Akhir Semester ' || coalesce(p_smt, '') end $$;


--
-- Name: uj_kode_acak(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_kode_acak() RETURNS text
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
declare k text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; b bytea := extensions.gen_random_bytes(6); s text := ''; i int;
begin
  for i in 0..5 loop s := s || substr(k, (get_byte(b, i) % 32) + 1, 1); end loop;
  return s;
end $$;


--
-- Name: uj_kode_ctx(text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_kode_ctx(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.bl_staf; v_r text;
begin
  if v_id is null then return null; end if;
  select * into st from public.bl_staf where id_pengguna = v_id;
  if not found then return null; end if;
  select data->'peta'->p_id_mapel->>'idRombel' into v_r from public.uj_lembar where tab = 'REF' and kunci = 'mapel';
  if coalesce(v_r, '') = '' then return null; end if;
  if st.peran not in ('Admin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Superadmin')
     and not coalesce((select (data->'peta'->v_id) ? p_id_mapel from public.uj_lembar where tab = 'REF' and kunci = 'enrol'), false) then return null; end if;
  if not exists (select 1 from public.uj_kode limit 1) then return null; end if;
  return jsonb_build_object('id', st.id_pengguna, 'nama', st.nama, 'peran', st.peran, 'idRombel', v_r);
end $$;


--
-- Name: staf_lihat_siswa(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.staf_lihat_siswa(p_id text, p_mapel text, p_kunci text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select not exists (select 1 from public.bl_izin z where z.id_pengguna = p_id and z.id_mapel = p_mapel and z.saring is not null and not (p_kunci = any(z.saring)));
$$;


--
-- Name: bl_buka_riwayat_staf(text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.bl_buka_riwayat_staf(p_id text, p_id_mapel text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce(jsonb_agg(x.o order by x.n), '[]'::jsonb) from jsonb_array_elements(private.bl_buka_riwayat(p_id_mapel)) with ordinality x(o, n)
   where private.staf_lihat_siswa(p_id, p_id_mapel, private.norm_nama(x.o->>'nama'));
$$;


--
-- Name: uj_kode_daftar_staf(text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_kode_daftar_staf(p_id text, p_id_mapel text, p_r text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce(jsonb_agg(x.o order by x.n), '[]'::jsonb) from jsonb_array_elements(private.uj_kode_daftar_r(p_r)) with ordinality x(o, n)
   where private.staf_lihat_siswa(p_id, p_id_mapel, private.norm_nama(x.o->>'nama'));
$$;


--
-- Name: uj_kode_daftar_r(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_kode_daftar_r(p_r text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce(jsonb_agg(jsonb_build_object('nama', nama, 'kode', kode) order by nama collate "C"), '[]') from public.uj_kode where id_rombel = p_r $$;


--
-- Name: uj_lembar_tulis(text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_lembar_tulis(p_tab text, p_row jsonb) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  insert into public.uj_lembar (tab, kunci, data, diubah_ms, sumber) values (p_tab, p_row->>'ID', p_row, private.ms_kini(), 'supabase')
  on conflict (tab, kunci) do update set data = excluded.data, diubah_ms = excluded.diubah_ms, sumber = 'supabase' $$;


--
-- Name: uj_ms_teks(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_ms_teks(p text) RETURNS bigint
    LANGUAGE plpgsql IMMUTABLE
    AS $$
declare m text[];
begin
  m := regexp_match(coalesce(p, ''), '^(\d{4}-\d{2}-\d{2})[ T](\d{1,2}):(\d{2})(?::(\d{2}))?');
  if m is null then return null; end if;
  return (extract(epoch from ((m[1] || ' ' || lpad(m[2], 2, '0') || ':' || m[3] || ':' || coalesce(m[4], '00'))::timestamp at time zone 'Asia/Jakarta')) * 1000)::bigint;
end $$;


--
-- Name: uj_perm_obj(jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_perm_obj(r jsonb) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $_$
  select jsonb_build_object('id', r->>'ID', 'waktu', r->>'Waktu', 'jenis', r->>'Jenis', 'idMapel', r->>'ID Mapel',
    'namaMapel', coalesce(m.d->>'namaMapel', '(mapel nonaktif)'), 'namaRombel', coalesce(m.d->>'namaRombel', ''),
    'smt', coalesce(nullif(regexp_replace(coalesce(r->>'Semester', ''), '\D.*$', ''), '')::int, 0), 'jenisUjian', r->>'Jenis Ujian',
    'judul', private.uj_judul(r->>'Jenis Ujian', r->>'Semester'), 'idUjian', r->>'ID Ujian', 'diajukanOleh', r->>'Diajukan Oleh',
    'siswa', case when coalesce(r->>'Siswa', '') ~ '^\s*\[' then (r->>'Siswa')::jsonb else '[]'::jsonb end,
    'alasan', r->>'Alasan', 'usulanTanggal', private.uj_tgl(r->>'Usulan Tanggal'), 'usulanJam', private.uj_jam(r->>'Usulan Jam'),
    'status', r->>'Status', 'tujuan', r->>'Tujuan', 'waktuDisposisi', r->>'Waktu Disposisi', 'putusan', r->>'Putusan', 'pemutus', r->>'Pemutus',
    'waktuPutusan', r->>'Waktu Putusan', 'catatanPutusan', r->>'Catatan Putusan', 'aksesMulai', r->>'Akses Mulai', 'aksesSelesai', r->>'Akses Selesai',
    'dibukaOleh', r->>'Dibuka Oleh', 'waktuDibuka', r->>'Waktu Dibuka', 'catatanAdmin', r->>'Catatan Admin',
    'jadwal', (select jsonb_build_object('tanggal', j.data->>'tanggal', 'jam', j.data->>'jam', 'durasi', (j.data->>'durasi')::int, 'teks', j.data->>'teks')
                 from public.uj_lembar j where j.tab = 'JDW' and j.kunci = r->>'ID Ujian'))
  from (select (select data->'peta'->(r->>'ID Mapel') from public.uj_lembar where tab = 'REF' and kunci = 'mapel') d) m $_$;


--
-- Name: bl_staf; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_staf (
    id_pengguna text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    peran text DEFAULT ''::text NOT NULL
);


--
-- Name: uj_ssm_admin(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_ssm_admin(p_tanda text) RETURNS public.bl_staf
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.bl_staf;
begin
  if v_id is null then return null; end if;
  select * into st from public.bl_staf where id_pengguna = v_id;
  return st;
end $$;


--
-- Name: uj_ssm_ringkas(jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_ssm_ringkas(s jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE
    SET search_path TO ''
    AS $$
declare v_now bigint := private.ms_kini(); v_st text;
begin
  if s is null or jsonb_typeof(s) <> 'object' then return 'null'::jsonb; end if;
  v_st := case when coalesce((s->>'diakhiri')::bigint, 0) > 0 then 'Diakhiri' when v_now > (s->>'sampaiMs')::bigint then 'Selesai'
               when v_now < (s->>'dariMs')::bigint then 'Menunggu' else 'Aktif' end;
  return jsonb_build_object('id', s->>'id', 'status', v_st, 'aktif', v_st = 'Aktif', 'dari', private.uj_wkt_ms((s->>'dariMs')::bigint),
    'sampai', private.uj_wkt_ms((s->>'sampaiMs')::bigint), 'rombel', coalesce(s->'rombel', '[]'), 'namaRombel', coalesce(s->'namaRombel', '[]'),
    'alasan', coalesce(s->>'alasan', ''), 'oleh', coalesce(s->>'oleh', ''), 'aksesUjian', coalesce((s->>'aksesUjian')::int, 0),
    'diakhiri', case when coalesce((s->>'diakhiri')::bigint, 0) > 0 then private.uj_wkt_ms((s->>'diakhiri')::bigint) else '' end,
    'diakhiriOleh', coalesce(s->>'diakhiriOleh', ''));
end $$;


--
-- Name: uj_staf_ctx(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_staf_ctx(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.bl_staf; v_ref jsonb; v_boleh jsonb := '{}'::jsonb; x text;
begin
  if v_id is null then return null; end if;
  select * into st from public.bl_staf where id_pengguna = v_id;
  if not found then return null; end if;
  select data into v_ref from public.uj_lembar where tab = 'REF' and kunci = 'mapel';
  if v_ref is null then return null; end if;
  if st.peran = 'Admin' then
    select coalesce(jsonb_object_agg(k, true), '{}'::jsonb) into v_boleh from jsonb_object_keys(v_ref->'peta') k;
  else
    for x in select jsonb_array_elements_text(coalesce((select data->'peta'->v_id from public.uj_lembar where tab = 'REF' and kunci = 'enrol'), '[]'::jsonb)) loop
      v_boleh := v_boleh || jsonb_build_object(x, true);
    end loop;
  end if;
  return jsonb_build_object('id', st.id_pengguna, 'nama', st.nama, 'peran', st.peran, 'boleh', v_boleh,
    'milik', coalesce((select data->'peta'->v_id from public.uj_lembar where tab = 'REF' and kunci = 'enrol'), '[]'::jsonb));
end $$;


--
-- Name: uj_staf_mapel(text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_staf_mapel(p_id text, p_mapel text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select exists (select 1 from public.bl_izin where id_pengguna = p_id and id_mapel = p_mapel and nilai);
$$;


--
-- Name: uj_teks_waktu(bigint); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_teks_waktu(p_ms bigint) RETURNS text
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select (array['Minggu','Senin','Selasa','Rabu','Kamis','Jumat','Sabtu'])[extract(dow from to_timestamp(p_ms / 1000.0) at time zone 'Asia/Jakarta')::int + 1]
    || ', ' || to_char(to_timestamp(p_ms / 1000.0) at time zone 'Asia/Jakarta', 'DD/MM/YYYY HH24:MI') $$;


--
-- Name: uj_tgl(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_tgl(p text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select coalesce((regexp_match(coalesce(p, ''), '(\d{4})-(\d{2})-(\d{2})'))[1] || '-' || (regexp_match(coalesce(p, ''), '(\d{4})-(\d{2})-(\d{2})'))[2] || '-' || (regexp_match(coalesce(p, ''), '(\d{4})-(\d{2})-(\d{2})'))[3], '') $$;


--
-- Name: uj_usang(public.uj_status); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_usang(s public.uj_status) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  -- keadaan sesi/hasil/akses kini dari tabel sumber; bahan persiapan (jadwal, kode, paket) cukup 12 jam.
  -- siswa yang tertahan gerbang (biaya/kelayakan) tetap diperiksa ulang tiap 40 menit agar pelunasan cepat terbaca.
  select s.dibuat_ms < private.ms_kini() - 12 * 3600000::bigint
      or (s.dibuat_ms < private.ms_kini() - 40 * 60000 and coalesce(s.bahan->>'gerbang', '') <> '');
$$;


--
-- Name: uj_wkt(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_wkt() RETURNS text
    LANGUAGE sql STABLE
    AS $$
  select to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS') $$;


--
-- Name: uj_wkt_ms(bigint, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.uj_wkt_ms(p_ms bigint, p_f text DEFAULT 'YYYY-MM-DD HH24:MI:SS'::text) RETURNS text
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select to_char(to_timestamp(p_ms / 1000.0) at time zone 'Asia/Jakarta', p_f) $$;


--
-- Name: ujm_siapkan(text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ujm_siapkan(t text) RETURNS void
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
begin
  execute format('create sequence public.%I', t || '_urut_seq');
  execute format('revoke all on sequence public.%I from anon, authenticated', t || '_urut_seq');
  execute format('alter table public.%I enable row level security', t);
  execute format('revoke all on public.%I from anon, authenticated', t);
  execute format('create trigger %I before insert or update on public.%I for each row execute function private.keu_urut()', t || '_urut', t);
  execute format('create trigger %I after insert or update or delete on public.%I for each row execute function private.induk2_jejak(%L)', t || '_jejak', t, 'id');
end $$;


--
-- Name: ul_dari_antrean(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ul_dari_antrean() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare d jsonb := new.data; v_u text; v_r text; v_k text; v_w bigint; v_ronde int; v_maks numeric; v_nilai numeric;
begin
  begin
    v_u := d->>'idUjian'; v_r := d->>'idRombel'; v_k := private.norm_nama(d->>'nama');
    if coalesce(v_u, '') = '' or coalesce(v_r, '') = '' or v_k = '' then return new; end if;
    v_w := coalesce(nullif(d->>'waktuMs', '')::bigint, private.ms_kini());
    if new.jenis = 'ujian_mulai' then
      insert into public.uj_sesi as s (id_ujian, id_rombel, kunci_nama, nama, status, wm, diubah_ms, sumber)
      values (v_u, v_r, v_k, d->>'nama', 'Berlangsung', v_w, v_w, 'supabase')
      on conflict (id_ujian, id_rombel, kunci_nama) do update set status = 'Berlangsung', wm = v_w, diubah_ms = v_w, sumber = 'supabase',
        percobaan = case when jsonb_typeof(d->'akses') = 'object' and s.status = 'Selesai' then 0 else s.percobaan end,
        nilai = case when jsonb_typeof(d->'akses') = 'object' and s.status = 'Selesai' then null else s.nilai end,
        ws = case when jsonb_typeof(d->'akses') = 'object' and s.status = 'Selesai' then 0 else s.ws end;
      if jsonb_typeof(d->'akses') = 'object' then
        update public.uj_akses set status = 'Dipakai', ronde = coalesce(d->>'ronde', ''), diubah_ms = v_w
         where id_ujian = v_u and id_rombel = v_r and kunci_nama = v_k and status = 'Terbuka'
           and mulai_ms = coalesce(nullif(d->'akses'->>'mulaiMs', '')::bigint, -1) and selesai_ms = coalesce(nullif(d->'akses'->>'selesaiMs', '')::bigint, -1);
      end if;
    elsif new.jenis = 'ujian_kirim' then
      v_nilai := nullif(d->>'nilai', '')::numeric; v_maks := nullif(d->>'maks', '')::numeric; v_ronde := coalesce(nullif(d->>'ronde', '')::int, 0);
      insert into public.uj_sesi as s (id_ujian, id_rombel, kunci_nama, nama, status, nilai, wm, ws, diubah_ms, sumber)
      values (v_u, v_r, v_k, d->>'nama', 'Selesai', v_nilai, v_w, v_w, v_w, 'supabase')
      on conflict (id_ujian, id_rombel, kunci_nama) do update set status = 'Selesai', nilai = v_nilai, ws = v_w, diubah_ms = v_w, sumber = 'supabase',
        terkunci = case when coalesce((d->>'berat')::boolean, false) then false else s.terkunci end;
      insert into public.uj_hasil as h (id_ujian, id_rombel, kunci_nama, ronde, nama, id_mapel, jenis, nilai, maks, persen, benar, total, waktu, waktu_ms, jawaban, berat, sumber, diubah_ms)
      values (v_u, v_r, v_k, v_ronde, d->>'nama', coalesce(d->>'idMapel', ''), coalesce(d->>'jenis', ''), v_nilai, v_maks,
        case when v_maks > 0 then round(v_nilai / v_maks * 1000) / 10 else 0 end,
        nullif(d->>'benar', '')::int, nullif(d->>'total', '')::int,
        to_char(to_timestamp(v_w / 1000.0) at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS'), v_w,
        d->'jawaban', coalesce((d->>'berat')::boolean, false), 'supabase', v_w)
      on conflict (id_ujian, id_rombel, kunci_nama, ronde) do update set nama = excluded.nama, id_mapel = excluded.id_mapel, jenis = excluded.jenis,
        nilai = excluded.nilai, maks = excluded.maks, persen = excluded.persen, benar = excluded.benar, total = excluded.total,
        waktu = excluded.waktu, waktu_ms = excluded.waktu_ms, jawaban = excluded.jawaban, berat = excluded.berat, sumber = 'supabase', diubah_ms = excluded.diubah_ms;
    elsif new.jenis = 'ujian_lapor' then
      insert into public.uj_sesi as s (id_ujian, id_rombel, kunci_nama, nama, status, percobaan, terkunci, wm, diubah_ms, sumber)
      values (v_u, v_r, v_k, d->>'nama', 'Berlangsung', coalesce(nullif(d->>'percobaan', '')::int, 0), coalesce((d->>'terkunci')::boolean, false), v_w, v_w, 'supabase')
      on conflict (id_ujian, id_rombel, kunci_nama) do update set percobaan = excluded.percobaan,
        terkunci = s.terkunci or excluded.terkunci, diubah_ms = v_w, sumber = 'supabase';
    elsif new.jenis = 'ujian_pw' and d->>'aksi' = 'buka' then
      update public.uj_sesi set terkunci = false, percobaan = 0, diubah_ms = private.ms_kini(), sumber = 'supabase'
       where id_ujian = v_u and id_rombel = v_r and kunci_nama = v_k;
    end if;
  exception when others then
    null;   -- tahap bayangan: jangan pernah mengganggu aksi ujian
  end;
  return new;
end $$;


--
-- Name: ul_ke_status(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ul_ke_status() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  begin
    if new.sumber = 'sheet' then
      update public.uj_status u set bahan = private.ul_timpa(u.id_ujian, u.id_rombel, u.kunci_nama, u.bahan)
       where u.id_ujian = new.id_ujian and u.id_rombel = new.id_rombel and u.kunci_nama = new.kunci_nama and u.bahan is not null;
    end if;
  exception when others then null;
  end;
  return new;
end $$;


--
-- Name: ul_ke_status_akses(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ul_ke_status_akses() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare r record;
begin
  begin
    r := coalesce(new, old);
    update public.uj_status u set bahan = private.ul_timpa(u.id_ujian, u.id_rombel, u.kunci_nama, u.bahan)
     where u.id_ujian = r.id_ujian and u.id_rombel = r.id_rombel and u.kunci_nama = r.kunci_nama and u.bahan is not null;
  exception when others then null;
  end;
  return null;
end $$;


--
-- Name: ul_timpa(text, text, text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ul_timpa(p_u text, p_r text, p_k text, p_bahan jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s public.uj_sesi; b jsonb := p_bahan; v_ada boolean; v_persen numeric; v_sus boolean; v_nak int; v_akses jsonb;
begin
  if b is null then return null; end if;
  select * into s from public.uj_sesi where id_ujian = p_u and id_rombel = p_r and kunci_nama = p_k;
  if found then
    b := b || jsonb_build_object('st', s.status, 'wm', s.wm, 'percobaan', s.percobaan, 'terkunci', s.terkunci);
  end if;
  select count(*) > 0, max(persen), coalesce(bool_or(jenis = 'Susulan'), false) into v_ada, v_persen, v_sus
    from public.uj_hasil where id_ujian = p_u and id_rombel = p_r and kunci_nama = p_k;
  if v_ada then
    b := b || jsonb_build_object('hasilAda', true, 'pernahSusulan', coalesce((b->>'pernahSusulan')::boolean, false) or v_sus);
    if v_persen is not null then b := b || jsonb_build_object('persen', v_persen); end if;
  end if;
  select count(*), coalesce(jsonb_agg(jsonb_build_object('jenis', jenis, 'mulai', mulai, 'mulaiMs', mulai_ms, 'selesai', selesai, 'selesaiMs', selesai_ms)
           order by mulai_ms) filter (where status = 'Terbuka'), '[]'::jsonb)
    into v_nak, v_akses from public.uj_akses where id_ujian = p_u and id_rombel = p_r and kunci_nama = p_k;
  if v_nak > 0 then b := b || jsonb_build_object('akses', v_akses); end if;
  return b;
end $$;


--
-- Name: ul_tunda(text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ul_tunda(p_u text, p_r text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select exists (select 1 from public.bl_antrean q where q.selesai is null and q.jenis = 'ujian_staf'
                  and strpos(q.data::text, p_u) > 0 and strpos(q.data::text, p_r) > 0) $$;


--
-- Name: ul_tutup_habis(text, text, text, text, text); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.ul_tutup_habis(p_u text, p_r text, p_k text, p_nama text, p_m text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s public.uj_status; b jsonb; d jsonb; uj jsonb; v_now bigint := private.ms_kini(); v_ronde int; v_jenis text;
begin
  select * into s from public.uj_status where id_ujian = p_u and id_rombel = p_r and kunci_nama = p_k for update;
  if not found or s.bahan is null or coalesce(s.bahan->>'st', '') <> 'Berlangsung' then return; end if;
  b := s.bahan; d := s.data;
  v_ronde := coalesce((b->>'rondeAktif')::int, (b->>'ronde')::int, 0);
  v_jenis := coalesce(b->>'jenisAktif', b->>'jenisSitting', 'Awal');
  insert into public.uj_sesi as x (id_ujian, id_rombel, kunci_nama, nama, status, nilai, wm, ws, diubah_ms, sumber)
  values (p_u, p_r, p_k, coalesce(p_nama, ''), 'Selesai', 0, coalesce((b->>'wm')::bigint, 0), v_now, v_now, 'supabase')
  on conflict (id_ujian, id_rombel, kunci_nama) do update set status = 'Selesai', nilai = 0, ws = v_now, diubah_ms = v_now, sumber = 'supabase';
  insert into public.uj_hasil (id_ujian, id_rombel, kunci_nama, ronde, nama, id_mapel, jenis, nilai, maks, persen, benar, total, waktu, waktu_ms, sumber, diubah_ms)
  values (p_u, p_r, p_k, v_ronde, coalesce(p_nama, ''), coalesce(p_m, ''), v_jenis, 0, 100, 0, 0, 0,
    to_char(to_timestamp(v_now / 1000.0) at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS'), v_now, 'supabase', v_now)
  on conflict (id_ujian, id_rombel, kunci_nama, ronde) do nothing;
  b := (b || jsonb_build_object('st', 'Selesai', 'hasilAda', true, 'terkunci', false,
         'pernahSusulan', coalesce((b->>'pernahSusulan')::boolean, false) or v_jenis = 'Susulan')) - 'rondeAktif' - 'jenisAktif';
  if b->>'persen' is null then b := b || jsonb_build_object('persen', 0); end if;
  uj := coalesce(d->'uj', '{}'::jsonb) || jsonb_build_object('sudahMengerjakan', true, 'jumlahSitting', coalesce((d->'uj'->>'jumlahSitting')::int, 0) + 1);
  if uj->'nilai' is null or jsonb_typeof(uj->'nilai') = 'null' then
    uj := uj || jsonb_build_object('nilai', jsonb_build_object('nilai', 0, 'maks', 100, 'persen', 0), 'lulus', false);
  end if;
  d := d || jsonb_build_object('uj', uj);
  update public.uj_status set bahan = b, data = d, lokal_ms = v_now where id_ujian = p_u and id_rombel = p_r and kunci_nama = p_k;
  insert into public.bl_antrean (jenis, data) values ('ujian_habis', jsonb_build_object('idUjian', p_u, 'idRombel', p_r, 'nama', p_nama,
    'idMapel', p_m, 'waktuMs', v_now, 'ronde', v_ronde, 'jenis', v_jenis));
end $$;


--
-- Name: waktu_teks(timestamp with time zone); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.waktu_teks(p timestamp with time zone) RETURNS text
    LANGUAGE sql STABLE
    SET search_path TO ''
    AS $$
  select to_char(p at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS');
$$;


--
-- Name: wb_jejak(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.wb_jejak() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text; v_lama jsonb; v_baru jsonb;
begin
  if tg_op = 'DELETE' then v_lama := to_jsonb(old); v_id := coalesce(v_lama ->> 'id', v_lama ->> 'id_wb');
  elsif tg_op = 'INSERT' then v_baru := to_jsonb(new); v_id := coalesce(v_baru ->> 'id', v_baru ->> 'id_wb');
  else
    v_lama := to_jsonb(old) - 'diubah' - 'versi'; v_baru := to_jsonb(new) - 'diubah' - 'versi';
    if v_lama = v_baru then return new; end if;
    v_id := coalesce(v_baru ->> 'id', v_baru ->> 'id_wb');
  end if;
  insert into public.wb_riwayat (id_wb, tabel, aksi, oleh, lama, baru)
  values (v_id, tg_table_name, lower(tg_op), coalesce(nullif(current_setting('wb.oleh', true), ''), current_user), v_lama, v_baru);
  return coalesce(new, old);
end $$;


--
-- Name: wb_pesan(text, text, text, jsonb); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.wb_pesan(p_state text, p_constraint text, p_pesan text, p_isi jsonb) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare w record;
begin
  if p_state = '23505' then
    if p_constraint = 'wb_nik_unik' then
      select id, nama into w from public.wb where nik = p_isi ->> 'nik' limit 1;
      return 'NIK ' || coalesce(p_isi ->> 'nik', '') || ' sudah dipakai ' || coalesce(w.id, '?') || ' (' || coalesce(w.nama, '?') || ').';
    elsif p_constraint = 'wb_nisn_unik' then
      select id, nama into w from public.wb where nisn = p_isi ->> 'nisn' limit 1;
      return 'NISN ' || coalesce(p_isi ->> 'nisn', '') || ' sudah dipakai ' || coalesce(w.id, '?') || ' (' || coalesce(w.nama, '?') || ').';
    elsif p_constraint = 'wb_pkey' then return 'ID WB sudah dipakai.';
    end if;
  elsif p_state = '23514' then
    if p_constraint like '%nisn%' then return 'NISN harus 10 angka.';
    elsif p_constraint like '%nik%' then return 'NIK harus 16 angka.';
    elsif p_constraint like '%nama%' then return 'Nama wajib diisi.';
    elsif p_constraint like '%jk%' then return 'Jenis kelamin harus L atau P.';
    elsif p_constraint like '%status%' then return 'Status harus Aktif, Calon, Nonaktif, Lulus, atau Keluar.';
    elsif p_constraint like '%id%' then return 'Format ID WB tidak sah.';
    end if;
  elsif p_state in ('22007', '22008') then return 'Tanggal lahir tidak sah.';
  end if;
  return p_pesan;
end $$;


--
-- Name: wb_utama(); Type: FUNCTION; Schema: private; Owner: -
--

CREATE FUNCTION private.wb_utama() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$ select coalesce((select nilai from private.konfig where kunci = 'wb_sumber'), '') = 'supabase' $$;


--
-- Name: ab_baca(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ab_baca(p_rahasia text, p_mapel text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_array(a.id_rombel, a.id_mapel, a.smt, a.n, a.nama, a.status, a.waktu, a.catatan, a.kunci_nama)
            order by a.id_mapel, a.smt, a.n, a.kunci_nama), '[]')
          from public.bl_absensi a where p_mapel is null or a.id_mapel = p_mapel);
end $$;


--
-- Name: ab_ubah(text, jsonb, jsonb, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ab_ubah(p_rahasia text, p_tulis jsonb DEFAULT '[]'::jsonb, p_hapus jsonb DEFAULT '[]'::jsonb, p_semua boolean DEFAULT false) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_h int := 0; v_t int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_semua then delete from public.bl_absensi where true; get diagnostics v_h = row_count; end if;
  delete from public.bl_absensi a using jsonb_array_elements(coalesce(p_hapus, '[]')) e
   where a.id_mapel = e->>'m' and a.smt = (e->>'smt')::int and a.n = (e->>'n')::int and a.kunci_nama = e->>'k';
  if not p_semua then get diagnostics v_h = row_count; end if;
  insert into public.bl_absensi as a (id_mapel, smt, n, kunci_nama, id_rombel, nama, status, waktu, catatan, asal, diubah)
  select e->>'m', (e->>'smt')::int, (e->>'n')::int, e->>'k', coalesce(e->>'r', ''), coalesce(e->>'nama', ''),
         coalesce(nullif(e->>'st', ''), 'Hadir'), coalesce(e->>'w', ''), coalesce(e->>'c', ''), 'supabase', now()
    from jsonb_array_elements(coalesce(p_tulis, '[]')) e
   where coalesce(e->>'m', '') <> '' and coalesce(e->>'k', '') <> ''
  on conflict (id_mapel, smt, n, kunci_nama) do update set id_rombel = excluded.id_rombel, nama = excluded.nama, status = excluded.status,
    waktu = excluded.waktu, catatan = excluded.catatan, asal = 'supabase', diubah = now();
  get diagnostics v_t = row_count;
  return jsonb_build_object('hapus', v_h, 'tulis', v_t);
end $$;


--
-- Name: abs_wb_baca(text, text, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.abs_wb_baca(p_tanda text, p_kunci text, p_umur_maks_ms bigint DEFAULT 900000) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); d public.abs_wb_daftar; k jsonb; v_unit text; v_siswa jsonb; v_galat jsonb; v_ada boolean;
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into d from public.abs_wb_daftar where id_pengguna = v_id and kunci = p_kunci;
  if not found then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  if d.tanggal <> to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD') then return jsonb_build_object('lama', true, 'alasan', 'hari'); end if;
  if d.dibuat_ms < private.ms_kini() - least(greatest(coalesce(p_umur_maks_ms, 900000), 0), 6 * 3600000) then
    return jsonb_build_object('lama', true, 'alasan', 'usang');
  end if;
  k := d.data -> 'kelas'; v_unit := coalesce(d.data ->> 'unit', '');
  select coalesce(jsonb_agg(case when c.uid is null then e - 'aqr'
           else (e - 'aqr') || jsonb_build_object('status', c.status, 'jam', coalesce(c.jam, ''), 'oleh', coalesce(c.oleh, ''), 'ket', coalesce(c.ket, '')) end
           order by o), '[]'::jsonb), bool_or(c.uid is not null)
    into v_siswa, v_ada
    from jsonb_array_elements(coalesce(d.data -> 'siswa', '[]'::jsonb)) with ordinality as x(e, o)
    left join lateral private.abs_wb_terbaru(d.tanggal, k ->> 'idRombel', k ->> 'kodeMapel', v_unit, x.e ->> 'id', d.dibuat_ms) c on true;
  select coalesce(jsonb_agg(jsonb_build_object('nama', c.nama, 'status', c.status, 'pesan', c.galat) order by c.dibuat_ms), '[]'::jsonb) into v_galat
    from public.abs_wb_catat c
   where c.tanggal = d.tanggal and c.id_rombel = k ->> 'idRombel' and c.kode_mapel = k ->> 'kodeMapel' and c.unit = v_unit
     and c.galat is not null and c.diproses_ms > d.dibuat_ms;
  return d.data || jsonb_build_object('siswa', v_siswa, 'galatSb', v_galat, 'sumber', 'supabase', 'umurMs', private.ms_kini() - d.dibuat_ms)
    || case when coalesce(v_ada, false) and jsonb_typeof(d.data -> 'sesi') is distinct from 'object'
            then jsonb_build_object('sesi', jsonb_build_object('id', '', 'tutorHadir', false, 'jamTutor', '')) else '{}'::jsonb end;
end; $$;


--
-- Name: abs_wb_daftar_set(text, text, text, jsonb, jsonb, text, text, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.abs_wb_daftar_set(p_id_pengguna text, p_kunci text, p_tanggal text, p_data jsonb, p_sim jsonb, p_oleh text, p_peran text, p_ms bigint, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.abs_wb_daftar as d (id_pengguna, kunci, tanggal, data, sim, oleh, peran, dibuat_ms)
  values (p_id_pengguna, p_kunci, p_tanggal, p_data, coalesce(p_sim, '{}'::jsonb), p_oleh, p_peran, p_ms)
  on conflict (id_pengguna, kunci) do update set tanggal = excluded.tanggal, data = excluded.data, sim = excluded.sim,
    oleh = excluded.oleh, peran = excluded.peran, dibuat_ms = excluded.dibuat_ms
  where d.dibuat_ms <= excluded.dibuat_ms;
  delete from public.abs_wb_daftar where tanggal < p_tanggal;
  delete from public.abs_wb_catat where dibuat_ms < private.ms_kini() - 14 * 86400000::bigint;
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: abs_wb_hasil(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.abs_wb_hasil(p_baris jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.abs_wb_catat c set diproses_ms = private.ms_kini(), galat = nullif(x ->> 'galat', '')
    from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) x where c.uid = x ->> 'uid';
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: abs_wb_tulis(text, text, text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.abs_wb_tulis(p_tanda text, p_kunci text, p_id_wb text, p_kode text, p_status text, p_ket text, p_uid text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare v_id text := private.tanda_staf(p_tanda); d public.abs_wb_daftar; k jsonb; v_unit text; s jsonb; kini text; v_kode text; v_angka text;
  v_eff text; c public.abs_wb_catat; v_jam text; v_uid text := left(coalesce(p_uid, ''), 64);
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  if coalesce(p_status, '') not in ('Hadir', 'Izin', 'Sakit', 'Alpa') or v_uid = '' then return jsonb_build_object('lama', true, 'alasan', 'isian'); end if;
  select * into d from public.abs_wb_daftar where id_pengguna = v_id and kunci = p_kunci;
  if not found then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  if d.tanggal <> to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD') or d.dibuat_ms < private.ms_kini() - 6 * 3600000 then
    return jsonb_build_object('lama', true, 'alasan', 'usang');
  end if;
  if coalesce(d.peran, '') not in ('Tutor', 'Kepala Sekolah', 'Admin', 'Front Office') then return jsonb_build_object('lama', true, 'alasan', 'peran'); end if;
  -- jendela jam absensi; di luar jam (kode buka) & absensi nonaktif -> Apps Script
  if coalesce((d.sim ->> 'aktif')::boolean, true) is not true then return jsonb_build_object('lama', true, 'alasan', 'nonaktif'); end if;
  kini := to_char(now() at time zone 'Asia/Jakarta', 'HH24:MI');
  if (coalesce(d.sim ->> 'buka', '') <> '' and kini < d.sim ->> 'buka') or (coalesce(d.sim ->> 'tutup', '') <> '' and kini > d.sim ->> 'tutup') then
    return jsonb_build_object('lama', true, 'alasan', 'jam');
  end if;
  v_kode := btrim(coalesce(p_kode, ''));
  if v_kode <> '' then
    v_angka := case when v_kode ~ '^\d+$' then ltrim(v_kode, '0') else '' end;
    select e into s from jsonb_array_elements(coalesce(d.data -> 'siswa', '[]'::jsonb)) e
     where lower(e ->> 'id') = lower(v_kode)
        or (coalesce(e ->> 'nisn', '') <> '' and (e ->> 'nisn' = v_kode or (v_angka <> '' and e ->> 'nisn' ~ '^\d+$' and ltrim(e ->> 'nisn', '0') = v_angka)))
     limit 1;
  else
    select e into s from jsonb_array_elements(coalesce(d.data -> 'siswa', '[]'::jsonb)) e where e ->> 'id' = coalesce(p_id_wb, '') limit 1;
  end if;
  if s is null then return jsonb_build_object('lama', true, 'alasan', 'siswa'); end if;
  if coalesce((s ->> 'aqr')::boolean, false) is not true then return jsonb_build_object('lama', true, 'alasan', 'aqr'); end if;
  if exists (select 1 from public.abs_wb_catat where uid = v_uid) then
    return jsonb_build_object('sukses', true, 'nama', s ->> 'nama', 'status', p_status, 'sumber', 'supabase');
  end if;
  k := d.data -> 'kelas'; v_unit := coalesce(d.data ->> 'unit', '');
  c := private.abs_wb_terbaru(d.tanggal, k ->> 'idRombel', k ->> 'kodeMapel', v_unit, s ->> 'id', d.dibuat_ms);
  v_eff := coalesce(c.status, s ->> 'status', '');
  if v_kode <> '' and v_eff = p_status then
    return jsonb_build_object('sukses', true, 'sudah', true, 'nama', s ->> 'nama', 'status', v_eff, 'pesan', (s ->> 'nama') || ' sudah tercatat ' || v_eff || '.', 'sumber', 'supabase');
  end if;
  v_jam := to_char(now() at time zone 'Asia/Jakarta', 'HH24:MI:SS');
  insert into public.abs_wb_catat (uid, id_pengguna, tanggal, id_rombel, kode_mapel, unit, id_wb, nama, status, ket, oleh, jam, dibuat_ms)
  values (v_uid, v_id, d.tanggal, k ->> 'idRombel', k ->> 'kodeMapel', v_unit, s ->> 'id', s ->> 'nama', p_status, left(coalesce(p_ket, ''), 200), d.oleh, v_jam, private.ms_kini());
  insert into public.bl_antrean (jenis, data) values ('absen_wb', jsonb_build_object(
    'uid', v_uid, 'idPengguna', v_id, 'oleh', d.oleh, 'peran', d.peran, 'tanggal', d.tanggal, 'kelas', k, 'unit', v_unit,
    'idWb', s ->> 'id', 'nama', s ->> 'nama', 'status', p_status, 'ket', left(coalesce(p_ket, ''), 200), 'jam', v_jam,
    'lama', case when v_eff = '' then null else v_eff end));
  return jsonb_build_object('sukses', true, 'nama', s ->> 'nama', 'status', p_status, 'diubah', v_eff <> '', 'sumber', 'supabase');
end; $_$;


--
-- Name: ah_set(text, jsonb, text, text, jsonb, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ah_set(p_rahasia text, p_konteks jsonb, p_sidik text, p_tanggal text, p_baris jsonb, p_mulai bigint) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_konteks is not null then
    insert into public.ah_konteks (id, isi, sidik, ms) values (1, p_konteks, coalesce(p_sidik, ''), p_mulai)
      on conflict (id) do update set isi = excluded.isi, sidik = excluded.sidik, ms = excluded.ms;
  else
    update public.ah_konteks set ms = p_mulai where id = 1 and isi ->> 'tanggal' = p_tanggal;
  end if;
  if jsonb_typeof(p_baris) = 'array' then
    insert into public.ah_hadir (tanggal, id_wb, nama, rombel, status, datang, pulang, ket, oleh, ms)
    select p_tanggal, e ->> 'idWb', coalesce(e ->> 'nama', ''), coalesce(e ->> 'rombel', ''), coalesce(e ->> 'status', ''), coalesce(e ->> 'datang', ''),
           coalesce(e ->> 'pulang', ''), coalesce(e ->> 'ket', ''), coalesce(e ->> 'oleh', ''), p_mulai
      from jsonb_array_elements(p_baris) e where coalesce(e ->> 'idWb', '') <> ''
    on conflict (tanggal, id_wb) do update set nama = excluded.nama, rombel = excluded.rombel, status = excluded.status, datang = excluded.datang,
           pulang = excluded.pulang, ket = excluded.ket, oleh = excluded.oleh, ms = excluded.ms
     where public.ah_hadir.ms <= p_mulai
       and not exists (select 1 from public.bl_antrean a where a.jenis = 'ah_tulis' and a.selesai is null
                        and a.data ->> 'tanggal' = public.ah_hadir.tanggal and a.data ->> 'idWb' = public.ah_hadir.id_wb);
    get diagnostics n = row_count;
  end if;
  delete from public.ah_hadir where tanggal < to_char((now() at time zone 'Asia/Jakarta') - interval '3 days', 'YYYY-MM-DD');
  delete from public.ah_uid where ms < private.ms_kini() - 86400000;
  return n;
end $$;


--
-- Name: ah_staf_catat(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ah_staf_catat(p_tanda text, p_d jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb; k jsonb; w jsonb; h record; v_tgl text; v_st text; v_ket text; v_jam text;
begin
  c := private.ah_siap(p_tanda);
  if c is null or jsonb_typeof(p_d) <> 'object' then return jsonb_build_object('lama', true); end if;
  k := c -> 'k'; v_tgl := k ->> 'tanggal';
  if coalesce(nullif(p_d ->> 'tanggal', ''), v_tgl) <> v_tgl then return jsonb_build_object('lama', true); end if;
  v_st := coalesce(p_d ->> 'status', '');
  if v_st not in ('Hadir', 'Izin', 'Sakit', 'Alpa') then return jsonb_build_object('lama', true); end if;
  select w0.value || jsonb_build_object('id', w0.key) into w from jsonb_each(k -> 'wb') w0 where w0.key = coalesce(p_d ->> 'idWb', '');
  if w is null or not coalesce((w ->> 'qr')::boolean, false) then return jsonb_build_object('lama', true); end if;
  perform pg_advisory_xact_lock(hashtext('ah_pindai'));
  v_ket := left(coalesce(p_d ->> 'keterangan', ''), 200);
  v_jam := to_char(now() at time zone 'Asia/Jakarta', 'HH24:MI');
  select * into h from public.ah_hadir where tanggal = v_tgl and id_wb = w ->> 'id';
  if h is null then
    perform private.ah_tulis(v_tgl, w ->> 'id', w, v_st, case when v_st = 'Hadir' then v_jam else '' end, '', v_ket, c ->> 'nama', '');
  elsif v_st <> 'Hadir' then
    perform private.ah_tulis(v_tgl, w ->> 'id', w, v_st, '', '', v_ket, c ->> 'nama', '');
  else
    perform private.ah_tulis(v_tgl, w ->> 'id', w, v_st, h.datang, h.pulang, v_ket, c ->> 'nama', '');
  end if;
  return jsonb_build_object('sukses', true, 'nama', w ->> 'nama', 'status', v_st, 'sumber', 'supabase');
end $$;


--
-- Name: ah_staf_daftar(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ah_staf_daftar(p_tanda text, p_q jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb; k jsonb; v_tgl text; v_rb text; v_kini int; v_siswa jsonb; v_jml jsonb;
begin
  c := private.ah_siap(p_tanda);
  if c is null then return jsonb_build_object('lama', true); end if;
  k := c -> 'k';
  v_tgl := coalesce(nullif(p_q ->> 'tanggal', ''), k ->> 'tanggal');
  if v_tgl <> k ->> 'tanggal' then return jsonb_build_object('lama', true); end if;   -- tanggal lain: Apps Script
  v_rb := coalesce(p_q ->> 'idRombel', '');
  v_kini := private.ah_menit(to_char(now() at time zone 'Asia/Jakarta', 'HH24:MI'));
  with s as (
    select w.key id, w.value v, h.*,
           case when h.status = 'Hadir' and h.datang <> '' then private.ah_kategori(k, w.value ->> 'rombel', coalesce(w.value ->> 'unit', ''), h.datang) end kat
      from jsonb_each(k -> 'wb') w left join public.ah_hadir h on h.tanggal = v_tgl and h.id_wb = w.key
     where coalesce(w.value ->> 'status', '') in ('', 'Aktif') and (v_rb = '' or w.value ->> 'rombel' = v_rb)
  ), r as (
    select *, coalesce(k -> 'rombel' -> (v ->> 'rombel') ->> 'nama', v ->> 'rombel') nrb,
           (status = 'Hadir' and datang <> '' and pulang = '' and coalesce(k ->> 'jamTutup', '') <> '' and v_kini > private.ah_menit(k ->> 'jamTutup')) tp
      from s
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'nisn', coalesce(v ->> 'nisn', ''), 'nama', v ->> 'nama', 'rombel', nrb,
           'status', coalesce(status, ''), 'datang', coalesce(datang, ''), 'pulang', coalesce(pulang, ''), 'ket', coalesce(ket, ''), 'oleh', coalesce(oleh, ''),
           'kategori', coalesce(kat ->> 'kategori', ''), 'telat', coalesce((kat ->> 'telat')::int, 0), 'acuan', coalesce(kat ->> 'acuan', ''), 'tanpaPulang', coalesce(tp, false))
           order by nrb collate "C", v ->> 'nama'), '[]'),
         jsonb_build_object('tepat', count(*) filter (where kat ->> 'kategori' = 'Tepat waktu'), 'telat', count(*) filter (where kat ->> 'kategori' = 'Terlambat'),
           'tanpaPulang', count(*) filter (where tp))
    into v_siswa, v_jml from r;
  return jsonb_build_object('tanggal', v_tgl, 'siswa', v_siswa, 'ketepatan', v_jml, 'toleransi', 15, 'sumber_data', 'supabase');
end $$;


--
-- Name: ah_staf_konteks(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ah_staf_konteks(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb; k jsonb;
begin
  c := private.ah_siap(p_tanda);
  if c is null then return jsonb_build_object('lama', true); end if;
  k := c -> 'k';
  return jsonb_build_object('peran', c ->> 'peran', 'hariIni', k ->> 'tanggal',
    'jam', jsonb_build_object('buka', k ->> 'jamBuka', 'tutup', k ->> 'jamTutup', 'aktif', k -> 'aktif'),
    'rombel', coalesce((select jsonb_agg(jsonb_build_object('id', e.key, 'nama', e.value ->> 'nama') order by e.value ->> 'nama')
                          from jsonb_each(k -> 'rombel') e where coalesce((e.value ->> 'aktif')::boolean, false)), '[]'),
    'status', '["Hadir","Izin","Sakit","Alpa"]'::jsonb, 'sumber_data', 'supabase');
end $$;


--
-- Name: ah_staf_pindai(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ah_staf_pindai(p_tanda text, p_d jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb; k jsonb; it jsonb; w jsonb; h record; v_uid text; v_umur int; m int; v_kini int; v_jam text; v_tgl text; v_buka int; v_tutup int;
  v_hasil jsonb := '[]'; siap jsonb := '[]'; x jsonb; o jsonb; kat jsonb; v_nrb text; v_ada jsonb;
begin
  c := private.ah_siap(p_tanda);
  if c is null or jsonb_typeof(p_d -> 'items') <> 'array' then return jsonb_build_object('lama', true); end if;
  k := c -> 'k';
  if not coalesce((k ->> 'aktif')::boolean, true) then return jsonb_build_object('lama', true); end if;
  perform pg_advisory_xact_lock(hashtext('ah_pindai'));
  v_tgl := k ->> 'tanggal';
  v_kini := private.ah_menit(to_char(now() at time zone 'Asia/Jakarta', 'HH24:MI'));
  v_buka := greatest(0, private.ah_menit(coalesce(nullif(k ->> 'jamBuka', ''), '00:00')));
  v_tutup := private.ah_menit(coalesce(nullif(k ->> 'jamTutup', ''), '23:59')); if v_tutup < 0 then v_tutup := 1439; end if;
  for it in select t.e from jsonb_array_elements(p_d -> 'items') with ordinality t(e, n) where t.n <= 40 order by t.n loop
    v_uid := left(coalesce(it ->> 'uid', ''), 48);
    if v_uid <> '' then
      select hasil into v_ada from public.ah_uid where uid = v_uid;
      if v_ada is not null then v_hasil := v_hasil || jsonb_build_array(v_ada); continue; end if;
    end if;
    v_umur := greatest(0, least(43200, round(coalesce(nullif(regexp_replace(coalesce(it ->> 'umur', ''), '[^0-9.]', '', 'g'), ''), '0')::numeric)::int));
    m := v_kini - (v_umur / 60);
    if m < 0 then
      v_hasil := v_hasil || jsonb_build_array(jsonb_build_object('uid', v_uid, 'ok', false, 'pesan', 'Pindaian kemarin tidak dapat dikirim. Catat manual dari daftar.', 'ulang', false));
      continue;
    end if;
    if m < v_buka or m > v_tutup then return jsonb_build_object('lama', true); end if;   -- Kode Buka: Apps Script
    w := private.ah_cari(k, coalesce(it ->> 'kode', ''));
    if w is null or coalesce(w ->> 'status', '') not in ('', 'Aktif') or not coalesce((w ->> 'qr')::boolean, false) then return jsonb_build_object('lama', true); end if;
    siap := siap || jsonb_build_array(jsonb_build_object('uid', v_uid, 'w', w, 'jam', lpad((m / 60)::text, 2, '0') || ':' || lpad((m % 60)::text, 2, '0')));
  end loop;
  for x in select e from jsonb_array_elements(siap) e order by e ->> 'jam' loop
    w := x -> 'w'; v_jam := x ->> 'jam'; v_uid := x ->> 'uid';
    v_nrb := coalesce(k -> 'rombel' -> (w ->> 'rombel') ->> 'nama', nullif(w ->> 'rombel', ''), '-');
    select * into h from public.ah_hadir where tanggal = v_tgl and id_wb = w ->> 'id';
    if h is null or h.status <> 'Hadir' or h.datang = '' then
      perform private.ah_tulis(v_tgl, w ->> 'id', w, 'Hadir', v_jam, coalesce(h.pulang, ''), coalesce(h.ket, ''), c ->> 'nama', v_uid);
      o := jsonb_build_object('aksi', 'datang', 'nama', w ->> 'nama', 'rombel', v_nrb, 'jam', v_jam,
        'pesan', (w ->> 'nama') || ' (' || v_nrb || ') datang ' || v_jam || case when h.status is not null and h.status not in ('', 'Hadir') then ' (sebelumnya ' || h.status || ')' else '' end);
      kat := private.ah_kategori(k, w ->> 'rombel', coalesce(w ->> 'unit', ''), v_jam);
      if kat ->> 'kategori' <> '' then
        o := o || jsonb_build_object('kategori', kat ->> 'kategori', 'telat', (kat ->> 'telat')::int,
          'pesan', (o ->> 'pesan') || case when kat ->> 'kategori' = 'Terlambat' then ' · terlambat ' || (kat ->> 'telat') || ' menit (mulai ' || (kat ->> 'acuan') || ')' else ' · tepat waktu' end);
      end if;
    elsif h.pulang <> '' then
      o := jsonb_build_object('aksi', 'sudah', 'nama', w ->> 'nama', 'rombel', v_nrb, 'pesan', (w ->> 'nama') || ' sudah tercatat datang ' || h.datang || ' dan pulang ' || h.pulang || '.');
    elsif private.ah_menit(v_jam) - private.ah_menit(h.datang) < 5 then
      o := jsonb_build_object('aksi', 'sudah', 'nama', w ->> 'nama', 'rombel', v_nrb, 'pesan', (w ->> 'nama') || ' sudah tercatat datang ' || h.datang || '. Scan lagi saat pulang.');
    else
      perform private.ah_tulis(v_tgl, w ->> 'id', w, 'Hadir', h.datang, v_jam, h.ket, h.oleh, v_uid);
      o := jsonb_build_object('aksi', 'pulang', 'nama', w ->> 'nama', 'rombel', v_nrb, 'jam', v_jam, 'pesan', (w ->> 'nama') || ' (' || v_nrb || ') pulang ' || v_jam);
    end if;
    o := o || jsonb_build_object('ok', true, 'uid', v_uid);
    if v_uid <> '' then insert into public.ah_uid values (v_uid, o, private.ms_kini()) on conflict (uid) do nothing; end if;
    v_hasil := v_hasil || jsonb_build_array(o);
  end loop;
  return jsonb_build_object('hasil', v_hasil, 'sumber', 'supabase');
end $$;


--
-- Name: app_info_set(text, jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.app_info_set(p_kunci text, p_nilai jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_kunci not in ('rilis', 'promosi', 'ult') or p_nilai is null then raise exception 'kunci tidak dikenal'; end if;
  insert into public.app_info (kunci, nilai, ms) values (p_kunci, p_nilai, private.ms_kini())
  on conflict (kunci) do update set nilai = excluded.nilai, ms = excluded.ms;
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: app_promosi(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.app_promosi(p_rev bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n jsonb;
begin
  select nilai into n from public.app_info where kunci = 'promosi';
  if n is null then return jsonb_build_object('lama', true); end if;
  if coalesce((n ->> 'aktif')::boolean, false) is not true then return jsonb_build_object('aktif', false); end if;
  if p_rev is not null and coalesce((n ->> 'rev')::bigint, -9) = p_rev then n := n - 'gambar'; end if;
  return n;
end; $$;


--
-- Name: app_versi(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.app_versi() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select coalesce((select nilai || jsonb_build_object('sumber', 'supabase') from public.app_info where kunci = 'rilis'), jsonb_build_object('lama', true));
$$;


--
-- Name: bdn_baca(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bdn_baca(p_tanda text) RETURNS jsonb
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


--
-- Name: bdn_lingkup_set(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bdn_lingkup_set(p_baris jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  delete from public.bdn_lingkup where id_pengguna not in (select x ->> 'id' from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) x);
  insert into public.bdn_lingkup (id_pengguna, nama, peran, mapel, ms)
  select x ->> 'id', x ->> 'nama', x ->> 'peran', coalesce(x -> 'mapel', '[]'::jsonb), private.ms_kini()
    from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) x where coalesce(x ->> 'id', '') <> ''
  on conflict (id_pengguna) do update set nama = excluded.nama, peran = excluded.peran, mapel = excluded.mapel, ms = excluded.ms;
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: bio_staf_rombel(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bio_staf_rombel(p_tanda text, p_rombel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s public.m_staf; v jsonb;
begin
  s := private.ind_staf(p_tanda);
  if s.id is null then return jsonb_build_object('lama', true); end if;
  if s.peran not in ('Admin', 'Kepala Sekolah')
     and not exists (select 1 from public.ind_tampil a, jsonb_array_elements_text(a.isi -> s.id) r where a.kunci = 'bioakses' and r = p_rombel) then
    return jsonb_build_object('lama', true);
  end if;
  select isi into v from public.ind_tampil where kunci = 'bio:' || coalesce(p_rombel, '');
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('sumber_data', 'supabase');
end $$;


--
-- Name: bl_absen_isi(text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_absen_isi(p_tanda text, p_nama text, p_id_mapel text, p_id_item text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare
  t record; mp public.bl_mapel; s public.bl_sesi; ref text[]; v_smt int; v_n int; v_now bigint := private.ms_kini();
  sudah public.bl_absensi; dibuka text; v_waktu text; v_cat text;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  ref := regexp_match(coalesce(p_id_item, ''), '^ABS\|(\d+)\|(\d+)$');
  if ref is null then return jsonb_build_object('sukses', false, 'pesan', 'Absensi tidak dikenali.'); end if;
  v_smt := ref[1]::int; v_n := ref[2]::int;
  select * into s from public.bl_sesi where smt = v_smt and n = v_n;
  if not found or not s.wajib_absen then return jsonb_build_object('sukses', false, 'pesan', 'Sesi ini tidak memerlukan absensi.'); end if;
  if exists (select 1 from public.bl_sesi_tutup where id_mapel = p_id_mapel and smt = v_smt and n = v_n) then
    return jsonb_build_object('lama', true, 'alasan', 'masa');   -- pesan rinci masa ujian tetap dari Apps Script
  end if;
  select * into mp from public.bl_mapel where id_mapel = p_id_mapel;
  if not found or mp.id_rombel <> t.id_rombel then
    return jsonb_build_object('sukses', false, 'pesan', 'Data siswa atau mata pelajaran tidak sesuai. Muat ulang halaman lalu coba lagi.');
  end if;
  if not mp.aktif then return jsonb_build_object('lama', true, 'alasan', 'mapel'); end if;
  if v_now < s.mulai_ms then
    return jsonb_build_object('sukses', false, 'pesan', 'Sesi ini belum dibuka. Absensi dapat diisi mulai ' ||
      split_part(s.mulai_iso, '-', 3) || '/' || split_part(s.mulai_iso, '-', 2) || '/' || split_part(s.mulai_iso, '-', 1) || '.');
  end if;
  if v_now > s.selesai_ms then
    dibuka := private.buka_untuk(p_id_mapel, t.kunci_nama, s.nama);
    if dibuka is null then
      return jsonb_build_object('sukses', false, 'pesan', 'Sesi ini sudah berakhir pada ' ||
        split_part(s.selesai_iso, '-', 3) || '/' || split_part(s.selesai_iso, '-', 2) || '/' || split_part(s.selesai_iso, '-', 1) ||
        ', jadi absensi ditutup. Bila Anda berhalangan, minta tutor pengampu untuk membukakan sesi ini.');
    end if;
  end if;
  select * into sudah from public.bl_absensi where id_mapel = p_id_mapel and smt = v_smt and n = v_n and kunci_nama = t.kunci_nama;
  if found then
    return jsonb_build_object('sukses', true, 'sudah', true, 'waktu', sudah.waktu, 'id', p_id_item,
      'pesan', 'Absensi Anda untuk sesi ini sudah tercatat pada ' || sudah.waktu || '. Absensi hanya dapat diisi satu kali.');
  end if;
  v_waktu := private.waktu_teks(now());
  v_cat := case dibuka when 'susulan' then 'Masa susulan' when 'tutor' then 'Dibuka tutor' else '' end;
  insert into public.bl_absensi (id_mapel, smt, n, kunci_nama, id_rombel, nama, status, waktu, catatan, asal)
  values (p_id_mapel, v_smt, v_n, t.kunci_nama, t.id_rombel, p_nama, 'Hadir', v_waktu, v_cat, 'supabase')
  on conflict do nothing;
  insert into public.bl_antrean (jenis, data) values ('absensi', jsonb_build_object(
    'idRombel', t.id_rombel, 'idMapel', p_id_mapel, 'smt', v_smt, 'n', v_n, 'nama', p_nama, 'waktu', v_waktu, 'catatan', v_cat, 'sesi', s.nama));
  return jsonb_build_object('sukses', true, 'sudah', false, 'pesan', 'Kehadiran Anda tercatat.', 'waktu', v_waktu, 'id', p_id_item);
end;
$_$;


--
-- Name: bl_antrean_ambil(integer, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_antrean_ambil(p_maks integer, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.bl_antrean set mati = now()
   where selesai is null and mati is null and percobaan >= 8 and (diambil is null or diambil < now() - interval '7 minutes');
  with pilih as (
    select id from public.bl_antrean
     where selesai is null and mati is null and (diambil is null or diambil < now() - interval '7 minutes')
     order by id limit greatest(1, least(coalesce(p_maks, 50), 200)) for update skip locked
  ), tandai as (
    update public.bl_antrean a set diambil = now(), percobaan = a.percobaan + 1 from pilih where a.id = pilih.id
    returning a.id, a.jenis, a.data, a.percobaan
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'jenis', jenis, 'data', data, 'percobaan', percobaan) order by id), '[]'::jsonb) into v from tandai;
  return v;
end;
$$;


--
-- Name: bl_antrean_galat(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_antrean_galat(p_galat jsonb, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.bl_antrean a set galat = left(x ->> 'galat', 500)
    from jsonb_array_elements(coalesce(p_galat, '[]'::jsonb)) x
   where a.id = (x ->> 'id')::bigint and a.selesai is null;
  get diagnostics v = row_count;
  return v;
end;
$$;


--
-- Name: bl_antrean_mati_lapor(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_antrean_mati_lapor(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  with t as (
    update public.bl_antrean set dilapor = now() where mati is not null and dilapor is null
    returning id, jenis, percobaan, galat, dibuat, left(data::text, 300) ringkas
  )
  select coalesce(jsonb_agg(to_jsonb(t) order by id), '[]'::jsonb) into v from t;
  return v;
end;
$$;


--
-- Name: bl_antrean_selesai(bigint[], text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_antrean_selesai(p_ids bigint[], p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.bl_antrean set selesai = now() where id = any(p_ids) and selesai is null;
  get diagnostics v = row_count;
  delete from public.bl_antrean where selesai < now() - interval '7 days';
  return v;
end;
$$;


--
-- Name: bl_antrean_ulang(bigint[], text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_antrean_ulang(p_ids bigint[], p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.bl_antrean set mati = null, dilapor = null, percobaan = 0, diambil = null
   where id = any(p_ids) and selesai is null;
  get diagnostics v = row_count;
  return v;
end;
$$;


--
-- Name: bl_baca_ambil(integer, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_baca_ambil(p_maks integer, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  with pilih as (
    select id_rombel, id_materi, kunci_nama from public.bl_baca_antre order by terakhir limit greatest(1, least(coalesce(p_maks, 500), 2000)) for update skip locked
  ), hapus as (
    delete from public.bl_baca_antre a using pilih p where a.id_rombel = p.id_rombel and a.id_materi = p.id_materi and a.kunci_nama = p.kunci_nama
    returning a.*
  )
  select coalesce(jsonb_agg(jsonb_build_object('r', id_rombel, 'm', id_mapel, 'i', id_materi, 'k', kunci_nama, 'n', nama, 'p', pertama, 't', terakhir, 'j', jumlah)), '[]'::jsonb) into v from hapus;
  return v;
end;
$$;


--
-- Name: bl_baca_kembali(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_baca_kembali(p_baris jsonb, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.bl_baca_antre (id_rombel, id_materi, kunci_nama, id_mapel, nama, pertama, terakhir, jumlah)
  select e->>'r', e->>'i', e->>'k', coalesce(e->>'m', ''), coalesce(e->>'n', ''), e->>'p', e->>'t', coalesce((e->>'j')::int, 1)
    from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) e
  on conflict (id_rombel, id_materi, kunci_nama) do update
    set pertama = least(public.bl_baca_antre.pertama, excluded.pertama), terakhir = greatest(public.bl_baca_antre.terakhir, excluded.terakhir),
        jumlah = public.bl_baca_antre.jumlah + excluded.jumlah;
  return 1;
end;
$$;


--
-- Name: bl_baca_tandai(text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_baca_tandai(p_tanda text, p_nama text, p_id_mapel text, p_id_materi text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; v_w text := to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS');
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama or coalesce(btrim(p_id_materi), '') = '' then
    return jsonb_build_object('lama', true, 'alasan', 'tanda');
  end if;
  insert into public.bl_baca_antre (id_rombel, id_materi, kunci_nama, id_mapel, nama, pertama, terakhir, jumlah)
  values (t.id_rombel, btrim(p_id_materi), t.kunci_nama, coalesce(p_id_mapel, ''), btrim(p_nama), v_w, v_w, 1)
  on conflict (id_rombel, id_materi, kunci_nama) do update set terakhir = excluded.terakhir, jumlah = public.bl_baca_antre.jumlah + 1;
  return jsonb_build_object('sukses', true);
end;
$$;


--
-- Name: bl_draf_baca(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_draf_baca(p_tanda text, p_nama text, p_id_materi text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; d public.bl_draf;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true); end if;
  select * into d from public.bl_draf where id_rombel = t.id_rombel and id_materi = p_id_materi and kunci_nama = t.kunci_nama;
  if not found then return jsonb_build_object('ada', false, 'teks', '', 'waktu', 0); end if;
  return jsonb_build_object('ada', true, 'teks', d.teks, 'waktu', (extract(epoch from d.diubah) * 1000)::bigint);
end;
$$;


--
-- Name: bl_draf_simpan(text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_draf_simpan(p_tanda text, p_nama text, p_id_mapel text, p_id_materi text, p_teks text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; m public.bl_materi; mp public.bl_mapel; g text; d public.bl_draf;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into m from public.bl_materi where id_materi = p_id_materi;
  if not found then return jsonb_build_object('sukses', false, 'pesan', 'Materi tidak ditemukan.'); end if;
  select * into mp from public.bl_mapel where id_mapel = p_id_mapel;
  if m.id_mapel <> p_id_mapel or mp.id_mapel is null or mp.id_rombel <> t.id_rombel or not mp.aktif then
    return jsonb_build_object('sukses', false, 'pesan', 'Materi ini bukan untuk kelas Anda.');
  end if;
  if m.jenis <> 'Diskusi' then return jsonb_build_object('sukses', false, 'pesan', 'Draft hanya untuk jawaban Diskusi.'); end if;
  g := private.gerbang_sesi(m, t.kunci_nama);
  if g <> '' then return jsonb_build_object('sukses', false, 'pesan', g); end if;
  if btrim(coalesce(p_teks, '')) = '' then return jsonb_build_object('sukses', false, 'pesan', 'Tulis sesuatu dulu sebelum menyimpan draft.'); end if;
  if length(p_teks) > 10000 then return jsonb_build_object('sukses', false, 'pesan', 'Draft terlalu panjang (maksimal 10000 karakter).'); end if;
  select * into d from public.bl_draf where id_rombel = t.id_rombel and id_materi = p_id_materi and kunci_nama = t.kunci_nama;
  if found and now() - d.diubah < interval '1 second' then
    return jsonb_build_object('sukses', false, 'pesan', 'Terlalu cepat. Tunggu sebentar lalu simpan lagi.');
  end if;
  insert into public.bl_draf (id_rombel, id_materi, kunci_nama, id_mapel, nama, teks, diubah)
  values (t.id_rombel, p_id_materi, t.kunci_nama, p_id_mapel, p_nama, p_teks, now())
  on conflict (id_rombel, id_materi, kunci_nama) do update set teks = excluded.teks, nama = excluded.nama, diubah = now();
  return jsonb_build_object('sukses', true, 'waktu', private.ms_kini());
end;
$$;


--
-- Name: bl_jawaban_kirim(text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_jawaban_kirim(p_tanda text, p_nama text, p_id_mapel text, p_id_materi text, p_jawaban text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  t record; m public.bl_materi; mp public.bl_mapel; lama public.bl_jawaban; g text; v_waktu timestamptz; baru boolean;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into m from public.bl_materi where id_materi = p_id_materi;
  if not found or m.jenis <> 'Diskusi' then return jsonb_build_object('lama', true, 'alasan', 'jenis'); end if;
  if m.id_mapel <> p_id_mapel then return jsonb_build_object('sukses', false, 'pesan', 'Materi ini bukan untuk mata pelajaran Anda.'); end if;
  select * into mp from public.bl_mapel where id_mapel = p_id_mapel;
  if not found or mp.id_rombel <> t.id_rombel then return jsonb_build_object('sukses', false, 'pesan', 'Materi ini bukan untuk mata pelajaran Anda.'); end if;
  g := private.gerbang_sesi(m, t.kunci_nama);
  if g <> '' then return jsonb_build_object('sukses', false, 'pesan', g); end if;
  select * into lama from public.bl_jawaban where id_materi = p_id_materi and nama = p_nama for update;
  baru := not found;
  if not baru and (lama.waktu_kirim is null or now() - lama.waktu_kirim > interval '5 minutes') then
    return jsonb_build_object('sukses', false, 'pesan', 'Jawaban diskusi hanya dapat diubah dalam 5 menit setelah dikirim. Waktu untuk mengubah sudah habis.');
  end if;
  g := private.nd_alasan(p_jawaban);
  -- v1.182.0: sesudah Sesi Interaktif, cukup 50 kata dan tautan tidak wajib
  if g <> '' and private.si_diskusi_ringan(t.id_rombel, t.kunci_nama, m) is not null then
    g := case when (private.nd_hitung(p_jawaban)).kata >= 50 then '' else 'Tanggapan belum memenuhi syarat: baru ' || (private.nd_hitung(p_jawaban)).kata || ' kata, minimal 50 kata.' end;
  end if;
  if g <> '' then return jsonb_build_object('sukses', false, 'pesan', g); end if;
  if m.status <> 'Aktif' then return jsonb_build_object('sukses', false, 'pesan', 'Materi ini sudah tidak aktif (tutor mungkin sudah menutupnya).'); end if;
  if btrim(coalesce(p_jawaban, '')) = '' then return jsonb_build_object('sukses', false, 'pesan', 'Jawaban tidak boleh kosong.'); end if;

  v_waktu := case when baru then now() else lama.waktu_kirim end;
  insert into public.bl_jawaban as j (id_materi, nama, kunci_nama, id_rombel, id_mapel, nama_mapel, judul, jenis, jawaban, nilai, waktu_kirim, asal, diubah)
  values (p_id_materi, p_nama, t.kunci_nama, t.id_rombel, p_id_mapel, mp.nama_mapel, m.judul, 'Diskusi', p_jawaban, '', v_waktu, 'supabase', now())
  on conflict (id_materi, nama) do update set jawaban = excluded.jawaban, nilai = '', id_rombel = excluded.id_rombel,
    nama_mapel = excluded.nama_mapel, judul = excluded.judul, asal = 'supabase', diubah = now();
  delete from public.bl_draf where id_rombel = t.id_rombel and id_materi = p_id_materi and kunci_nama = t.kunci_nama;
  insert into public.bl_antrean (jenis, data) values ('jawaban', jsonb_build_object(
    'idRombel', t.id_rombel, 'idMapel', p_id_mapel, 'namaMapel', mp.nama_mapel, 'idMateri', p_id_materi, 'judul', m.judul,
    'jenis', 'Diskusi', 'nama', p_nama, 'jawaban', p_jawaban, 'waktuMs', (extract(epoch from v_waktu) * 1000)::bigint, 'baru', baru));
  return jsonb_build_object('sukses', true, 'pesan', case when baru then 'Jawaban terkirim.' else 'Jawaban diperbarui.' end, 'nilai', '', 'jenis', 'Diskusi');
end;
$$;


--
-- Name: bl_salin_set(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_salin_set(p_rahasia text, p_tabel text, p_baris jsonb) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_tabel = 'baca' then
    insert into public.bl_baca (id_rombel, id_materi, kunci_nama, id_mapel, nama, pertama, terakhir, jumlah)
    select distinct on (e->>'r', e->>'i', private.norm_nama(e->>'n')) e->>'r', e->>'i', private.norm_nama(e->>'n'), coalesce(e->>'m', ''), e->>'n',
           coalesce(e->>'p', ''), coalesce(e->>'t', ''), coalesce((e->>'j')::int, 1)
      from jsonb_array_elements(p_baris) e where coalesce(e->>'r', '') <> '' and coalesce(e->>'i', '') <> '' and coalesce(e->>'n', '') <> ''
    on conflict (id_rombel, id_materi, kunci_nama) do update set id_mapel = excluded.id_mapel,
      terakhir = greatest(public.bl_baca.terakhir, excluded.terakhir), jumlah = greatest(public.bl_baca.jumlah, excluded.jumlah);
  elsif p_tabel = 'buka' then
    insert into public.bl_buka (id, waktu, id_rombel, nama, kunci_nama, id_mapel, smt, n, sesi, alasan, oleh, berlaku_ms, dicabut, asal)
    select distinct on (e->>'id') e->>'id', coalesce(e->>'waktu', ''), coalesce(e->>'idRombel', ''), e->>'nama', private.norm_nama(e->>'nama'), e->>'idMapel',
           (e->>'smt')::int, (e->>'n')::int, 'Semester ' || (e->>'smt') || ' - Sesi ' || (e->>'n'), coalesce(e->>'alasan', ''), coalesce(e->>'oleh', ''),
           coalesce((e->>'berlakuMs')::bigint, 0), coalesce(e->>'dicabut', ''), 'sheet'
      from jsonb_array_elements(p_baris) e where coalesce(e->>'id', '') <> ''
    on conflict (id) do update set dicabut = case when public.bl_buka.dicabut <> '' then public.bl_buka.dicabut else excluded.dicabut end,
      berlaku_ms = excluded.berlaku_ms, alasan = excluded.alasan, asal = 'sheet';
    -- baris yang sudah dihapus dari Spreadsheet (kecuali buatan Supabase yang belum sempat disalin)
    delete from public.bl_buka b where not exists (select 1 from jsonb_array_elements(p_baris) e where e->>'id' = b.id)
      and (b.asal = 'sheet' or b.dibuat < now() - interval '30 minutes');
  else raise exception 'tabel tidak dikenal: %', p_tabel;
  end if;
  insert into private.induk_sidik (tabel, sidik, jumlah, ms) values ('salin:' || p_tabel, '', jsonb_array_length(p_baris), private.ms_kini())
    on conflict (tabel) do update set jumlah = excluded.jumlah, ms = excluded.ms;
  return jsonb_array_length(p_baris);
end $$;


--
-- Name: bl_sinkron(jsonb, jsonb, boolean, bigint, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_sinkron(p_acuan jsonb, p_pasang jsonb, p_penuh boolean, p_ms bigint, p_rahasia text, p_izin jsonb DEFAULT NULL::jsonb) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare x jsonb; v_n int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;

  if jsonb_typeof(p_acuan) = 'object' then
    if jsonb_typeof(p_acuan->'materi') = 'array' then
      delete from public.bl_materi where true;
      insert into public.bl_materi (id_materi, id_mapel, jenis, status, judul, smt, n)
      select e->>'id', coalesce(e->>'m', ''), coalesce(e->>'j', ''), coalesce(e->>'s', ''), coalesce(e->>'t', ''),
             nullif(e->>'smt', '')::int, nullif(e->>'n', '')::int
        from jsonb_array_elements(p_acuan->'materi') e where coalesce(e->>'id', '') <> ''
      on conflict (id_materi) do nothing;
    end if;
    if jsonb_typeof(p_acuan->'mapel') = 'array' then
      delete from public.bl_mapel where true;
      insert into public.bl_mapel (id_mapel, id_rombel, nama_mapel, aktif)
      select e->>'id', coalesce(e->>'r', ''), coalesce(e->>'nm', ''), coalesce((e->>'a')::boolean, false)
        from jsonb_array_elements(p_acuan->'mapel') e where coalesce(e->>'id', '') <> ''
      on conflict (id_mapel) do nothing;
    end if;
    if jsonb_typeof(p_acuan->'sesi') = 'array' then
      delete from public.bl_sesi where true;
      insert into public.bl_sesi (smt, n, nama, mulai_ms, selesai_ms, mulai_iso, selesai_iso, wajib_absen)
      select (e->>'smt')::int, (e->>'n')::int, e->>'nama', (e->>'mulai')::bigint, (e->>'selesai')::bigint,
             e->>'mi', e->>'si', coalesce((e->>'w')::boolean, false)
        from jsonb_array_elements(p_acuan->'sesi') e;
    end if;
    if jsonb_typeof(p_acuan->'tutup') = 'array' then
      delete from public.bl_sesi_tutup where true;
      insert into public.bl_sesi_tutup (id_mapel, smt, n)
      select e->>'m', (e->>'smt')::int, (e->>'n')::int from jsonb_array_elements(p_acuan->'tutup') e
      on conflict do nothing;
    end if;
    if jsonb_typeof(p_acuan->'siswa') = 'array' then
      delete from public.bl_siswa where true;
      insert into public.bl_siswa (id_rombel, kunci_nama, nama)
      select e->>'r', e->>'k', e->>'nama' from jsonb_array_elements(p_acuan->'siswa') e
       where coalesce(e->>'r', '') <> '' and coalesce(e->>'k', '') <> ''
      on conflict do nothing;
    end if;
  end if;

  if jsonb_typeof(p_izin) = 'object' then
    delete from public.bl_staf where true;
    insert into public.bl_staf (id_pengguna, nama, peran)
    select e->>'id', coalesce(e->>'nama', ''), coalesce(e->>'peran', '') from jsonb_array_elements(coalesce(p_izin->'staf', '[]'::jsonb)) e
    on conflict do nothing;
    delete from public.bl_izin where true;
    insert into public.bl_izin (id_pengguna, id_mapel, nilai, saring)
    select e->>'p', e->>'m', coalesce((e->>'n')::boolean, false),
           case when jsonb_typeof(e->'s') = 'array' then array(select jsonb_array_elements_text(e->'s')) end
      from jsonb_array_elements(coalesce(p_izin->'izin', '[]'::jsonb)) e
    on conflict do nothing;
  end if;

  for x in select * from jsonb_array_elements(coalesce(p_pasang, '[]'::jsonb)) loop
    v_n := v_n + 1;
    insert into public.bl_jawaban as j (id_materi, nama, kunci_nama, id_rombel, id_mapel, nama_mapel, judul, jenis, jawaban, nilai,
      waktu_kirim, komentar, penilai, waktu_dinilai, asal, diubah)
    select e->>'id', e->>'nama', x->>'k', coalesce(e->>'r', ''), x->>'m', coalesce(e->>'nm', ''), coalesce(e->>'jd', ''), coalesce(e->>'je', ''),
           coalesce(e->>'jw', ''), coalesce(e->>'nl', ''), case when (e->>'wm')::bigint > 0 then to_timestamp((e->>'wm')::bigint / 1000.0) end,
           coalesce(e->>'ko', ''), coalesce(e->>'pe', ''), coalesce(e->>'wn', ''), 'sheet', now()
      from jsonb_array_elements(coalesce(x->'j', '[]'::jsonb)) e where coalesce(e->>'id', '') <> '' and coalesce(e->>'nama', '') <> ''
    on conflict (id_materi, nama) do update set
      nilai = case when j.nilai_sb > now() - interval '15 minutes' then j.nilai else excluded.nilai end,
      komentar = case when j.nilai_sb > now() - interval '15 minutes' then j.komentar else excluded.komentar end,
      penilai = case when j.nilai_sb > now() - interval '15 minutes' then j.penilai else excluded.penilai end,
      waktu_dinilai = case when j.nilai_sb > now() - interval '15 minutes' then j.waktu_dinilai else excluded.waktu_dinilai end,
      jawaban = case when j.asal = 'supabase' then j.jawaban else excluded.jawaban end,
      waktu_kirim = case when j.asal = 'supabase' then j.waktu_kirim else excluded.waktu_kirim end,
      id_rombel = excluded.id_rombel, nama_mapel = excluded.nama_mapel, judul = excluded.judul, jenis = excluded.jenis, diubah = now();
    delete from public.bl_jawaban j where j.id_mapel = x->>'m' and j.kunci_nama = x->>'k'
      and (j.asal = 'sheet' or j.diubah < now() - interval '15 minutes')
      and not exists (select 1 from jsonb_array_elements(coalesce(x->'j', '[]'::jsonb)) e where e->>'id' = j.id_materi and e->>'nama' = j.nama);
    if not private.induk2_utama('abo') then
    insert into public.bl_absensi as a (id_mapel, smt, n, kunci_nama, id_rombel, nama, status, waktu, catatan, asal, diubah)
    select x->>'m', (e->>'smt')::int, (e->>'n')::int, x->>'k', coalesce(e->>'r', ''), coalesce(e->>'nama', ''),
           coalesce(e->>'st', 'Hadir'), coalesce(e->>'w', ''), coalesce(e->>'c', ''), 'sheet', now()
      from jsonb_array_elements(coalesce(x->'a', '[]'::jsonb)) e
    on conflict (id_mapel, smt, n, kunci_nama) do update set status = excluded.status, catatan = excluded.catatan,
      waktu = case when a.asal = 'supabase' then a.waktu else excluded.waktu end, diubah = now();
    delete from public.bl_absensi a where a.id_mapel = x->>'m' and a.kunci_nama = x->>'k'
      and (a.asal = 'sheet' or a.diubah < now() - interval '15 minutes')
      and not exists (select 1 from jsonb_array_elements(coalesce(x->'a', '[]'::jsonb)) e where (e->>'smt')::int = a.smt and (e->>'n')::int = a.n);
    end if;
    delete from public.bl_tahan where id_mapel = x->>'m' and kunci_nama = x->>'k';
    insert into public.bl_tahan (id_mapel, kunci_nama, id_materi)
    select x->>'m', x->>'k', e #>> '{}' from jsonb_array_elements(coalesce(x->'t', '[]'::jsonb)) e on conflict do nothing;
  end loop;

  if p_penuh then
    delete from public.bl_jawaban j where j.asal = 'sheet' and j.diubah < to_timestamp(p_ms / 1000.0);
    delete from public.bl_absensi a where a.asal = 'sheet' and a.diubah < to_timestamp(p_ms / 1000.0) and not private.induk2_utama('abo');
    insert into private.konfig (kunci, nilai) values ('bl_sinkron_ms', p_ms::text)
    on conflict (kunci) do update set nilai = excluded.nilai;
  end if;
  return v_n;
end;
$$;


--
-- Name: bl_staf_absensi(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_staf_absensi(p_tanda text, p_id_mapel text) RETURNS jsonb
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


--
-- Name: bl_staf_buka_cabut(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_staf_buka_cabut(p_tanda text, p_id_mapel text, p_id_buka text) RETURNS jsonb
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


--
-- Name: bl_staf_buka_daftar(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_staf_buka_daftar(p_tanda text, p_id_mapel text) RETURNS jsonb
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


--
-- Name: bl_staf_buka_sesi(text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_staf_buka_sesi(p_tanda text, p_id_mapel text, p_nama text, p_sesi text, p_alasan text) RETURNS jsonb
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


--
-- Name: bl_staf_diskusi(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_staf_diskusi(p_tanda text, p_id_mapel text, p_id_materi text) RETURNS jsonb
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


--
-- Name: bl_staf_nilai_simpan(text, text, text, jsonb, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_staf_nilai_simpan(p_tanda text, p_id_mapel text, p_id_materi text, p_daftar jsonb, p_setuju boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare
  v_id text := private.tanda_staf(p_tanda); st public.bl_staf; iz public.bl_izin; m public.bl_materi; mp public.bl_mapel;
  x jsonb; j public.bl_jawaban; v_skor numeric; v_teks text; v_kom text; v_waktu text := private.waktu_teks(now()); n int := 0; kabar jsonb := '[]'::jsonb;
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into iz from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel;
  if not found or not iz.nilai then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  select * into st from public.bl_staf where id_pengguna = v_id;
  select * into m from public.bl_materi where id_materi = p_id_materi;
  if not found or m.id_mapel <> p_id_mapel or m.jenis <> 'Diskusi' then return jsonb_build_object('lama', true, 'alasan', 'materi'); end if;
  if p_setuju is not true then raise exception 'Centang pernyataan persetujuan terlebih dahulu sebelum menyimpan nilai.'; end if;
  if jsonb_typeof(p_daftar) <> 'array' or jsonb_array_length(p_daftar) = 0 then raise exception 'Tidak ada nilai yang disimpan.'; end if;
  select * into mp from public.bl_mapel where id_mapel = p_id_mapel;
  for x in select * from jsonb_array_elements(p_daftar) loop
    if coalesce(x->>'skor', '') = '' or (x->>'skor') !~ '^-?[0-9]+(\.[0-9]+)?$' then continue; end if;
    select * into j from public.bl_jawaban where id_mapel = p_id_mapel and id_materi = p_id_materi
      and lower(nama) = lower(btrim(coalesce(x->>'siswa', ''))) limit 1;
    if not found or (iz.saring is not null and not (j.kunci_nama = any(iz.saring))) then continue; end if;
    v_skor := (x->>'skor')::numeric;
    if v_skor < 0 or v_skor > 100 then raise exception 'Skor harus antara 0 dan 100 (%).', j.nama; end if;
    v_skor := round(v_skor * 10) / 10;
    v_teks := case when v_skor = trunc(v_skor) then trunc(v_skor)::text else rtrim(v_skor::text, '0') end;
    v_kom := case when x ? 'komentar' then left(btrim(replace(coalesce(x->>'komentar', ''), E'\r', '')), 600) else j.komentar end;
    update public.bl_jawaban set nilai = v_teks, komentar = v_kom, penilai = coalesce(st.nama, ''), waktu_dinilai = v_waktu,
      nilai_sb = now(), diubah = now() where id_materi = j.id_materi and nama = j.nama;
    n := n + 1;
    kabar := kabar || jsonb_build_object('rombel', j.id_rombel, 'siswa', j.nama, 'nilai', v_teks, 'komentar', v_kom,
      'ubahKomentar', x ? 'komentar', 'skorAi', coalesce(x->>'skorAi', ''), 'alasanAi', left(coalesce(x->>'alasanAi', ''), 300));
  end loop;
  if n > 0 then
    insert into public.bl_antrean (jenis, data) values ('nilai', jsonb_build_object(
      'idMapel', p_id_mapel, 'mapel', coalesce(mp.nama_mapel, ''), 'idMateri', p_id_materi, 'judul', m.judul,
      'oleh', coalesce(st.nama, ''), 'peran', coalesce(st.peran, ''), 'waktu', v_waktu, 'daftar', kabar));
  end if;
  return jsonb_build_object('tersimpan', n);
end;
$_$;


--
-- Name: bl_staf_sesi_baca(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_staf_sesi_baca(p_tanda text, p_id_mapel text, p_id_materi text) RETURNS jsonb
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


--
-- Name: br_basi_rombel(text[], text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_basi_rombel(p_rombel text[], p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.br_siswa set dibuat_ms = 0 where id_rombel = any(coalesce(p_rombel, '{}'::text[])) and dibuat_ms > 0;
  get diagnostics n = row_count;
  return n;
end $$;


--
-- Name: br_beranda(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_beranda(p_tanda text, p_nama text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; s public.br_siswa; v_hari text := to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD'); v_kartu jsonb := '[]'::jsonb; k jsonb;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into s from public.br_siswa where id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  if not found then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  if s.tanggal <> v_hari then return jsonb_build_object('lama', true, 'alasan', 'hari'); end if;
  if s.dibuat_ms < private.ms_kini() - 3 * 3600000::bigint then return jsonb_build_object('lama', true, 'alasan', 'usang'); end if;
  for k in select x from jsonb_array_elements(coalesce(s.data->'kartu', '[]'::jsonb)) x loop
    if jsonb_typeof(k->'item') = 'array' then
      k := jsonb_set(k, '{item}', coalesce((
        select jsonb_agg(i - 'idm' order by o) from jsonb_array_elements(k->'item') with ordinality as e(i, o)
         where coalesce(i->>'idm', '') = '' or not exists (
           select 1 from public.bl_jawaban j where j.id_materi = i->>'idm' and j.kunci_nama = t.kunci_nama and j.id_rombel = t.id_rombel)
      ), '[]'::jsonb));
    end if;
    v_kartu := v_kartu || jsonb_build_array(k);
  end loop;
  return s.data || jsonb_build_object('kartu', v_kartu, 'sumber', 'supabase',
    'basi', s.dibuat_ms <= greatest(s.basi_ms, private.salinan_kotor('beranda')));
end;
$$;


--
-- Name: br_dasbor_baca(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_dasbor_baca(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); v_peran text; d public.br_dasbor;
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select peran into v_peran from public.br_staf where id_pengguna = v_id;
  if v_peran is null or v_peran not in ('Admin', 'Kepala Sekolah', 'Koordinator Kurikulum', 'Superadmin', 'Dinas Pendidikan') then
    return jsonb_build_object('lama', true, 'alasan', 'peran');
  end if;
  select * into d from public.br_dasbor where id = 'lembaga';
  if not found then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  if d.tanggal <> to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD') then return jsonb_build_object('lama', true, 'alasan', 'hari'); end if;
  if d.dibuat_ms < private.ms_kini() - 30 * 60000 then return jsonb_build_object('lama', true, 'alasan', 'usang'); end if;
  return d.data || jsonb_build_object('sumber', 'supabase', 'basi', d.dibuat_ms <= private.salinan_kotor('dasbor')
    or exists (select 1 from public.ah_hadir h where h.tanggal = d.tanggal and h.ms > d.dibuat_ms));
end; $$;


--
-- Name: br_dasbor_set(jsonb, text, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_dasbor_set(p_data jsonb, p_tanggal text, p_ms bigint, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if jsonb_typeof(p_data) <> 'object' or coalesce(p_tanggal, '') = '' then return 0; end if;
  insert into public.br_dasbor (id, tanggal, data, dibuat_ms) values ('lembaga', p_tanggal, p_data, p_ms)
  on conflict (id) do update set tanggal = excluded.tanggal, data = excluded.data, dibuat_ms = excluded.dibuat_ms
    where public.br_dasbor.dibuat_ms <= excluded.dibuat_ms;
  get diagnostics n = row_count;
  return n;
end; $$;


--
-- Name: br_menu_baca(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_menu_baca(p_tanda text, p_jenis text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; m public.br_menu; kini bigint := private.ms_kini(); umur bigint; batas bigint; basi boolean;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null then return jsonb_build_object('lama', true); end if;
  select * into m from public.br_menu where id_rombel = t.id_rombel and kunci_nama = t.kunci_nama and jenis = p_jenis;
  if not found or m.ms < kini - 7 * 86400000::bigint then return jsonb_build_object('lama', true); end if;
  umur := kini - m.ms;
  batas := case p_jenis when 'kalender' then 21600000 when 'kisi' then 21600000 else 1800000 end;
  basi := umur > batas
    or m.ms < coalesce((select k.ms from public.br_menu_kotor k where k.jenis = p_jenis), 0)
    or (p_jenis in ('kelayakan', 'kartu') and (
         m.ms < coalesce((select s.ms from public.keu_sinkron s where s.tabel = 'kotor'), 0)
         or exists (select 1 from public.keu_antrean a where a.ms > m.ms or (not a.termuat and a.status <> 'gagal'))));
  return jsonb_build_object('data', m.data, 'umurMs', case when basi then greatest(umur, 600001) else 0 end, 'umurAsli', umur, 'basi', basi);
end; $$;


--
-- Name: br_menu_kotor_set(text, text[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_menu_kotor_set(p_rahasia text, p_jenis text[]) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.br_menu_kotor (jenis, ms) select j, private.ms_kini() + 30000 from unnest(coalesce(p_jenis, '{}')) j
    on conflict (jenis) do update set ms = excluded.ms;
  return true;
end; $$;


--
-- Name: br_menu_simpan(text, text, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_menu_simpan(p_rahasia text, p_rombel text, p_kunci text, p_jenis text, p_data jsonb) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.br_menu (id_rombel, kunci_nama, jenis, data, ms)
    values (p_rombel, private.norm_nama(p_kunci), p_jenis, coalesce(p_data, '{}'::jsonb), private.ms_kini())
    on conflict (id_rombel, kunci_nama, jenis) do update set data = excluded.data, ms = excluded.ms;
  return true;
end;
$$;


--
-- Name: br_profil_baca(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_profil_baca(p_tanda text, p_nama text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; s public.br_profil;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into s from public.br_profil where id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  if not found then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  if exists (select 1 from public.br_siswa b where b.id_rombel = t.id_rombel and b.kunci_nama = t.kunci_nama
       and coalesce(b.sesi_ms, b.dibuat_ms) <= greatest(b.basi_sesi_ms, private.salinan_kotor('sesi'))) then
    return jsonb_build_object('lama', true, 'alasan', 'basi');
  end if;
  return s.data || jsonb_build_object('sumber', 'supabase');
end;
$$;


--
-- Name: br_profil_set(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_profil_set(p_baris jsonb, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.br_profil (id_rombel, kunci_nama, data, sidik, diubah_ms)
  select e->>'r', e->>'k', e->'data', coalesce(e->>'sidik', ''), private.ms_kini() from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) e
   where coalesce(e->>'r', '') <> '' and coalesce(e->>'k', '') <> '' and jsonb_typeof(e->'data') = 'object'
  on conflict (id_rombel, kunci_nama) do update set data = excluded.data, sidik = excluded.sidik, diubah_ms = excluded.diubah_ms;
  get diagnostics n = row_count;
  return n;
end;
$$;


--
-- Name: br_profil_sidik(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_profil_sidik(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  select coalesce(jsonb_object_agg(id_rombel || '|' || kunci_nama, sidik), '{}'::jsonb) into v from public.br_profil;
  return v;
end;
$$;


--
-- Name: br_sesi_pulih(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_sesi_pulih(p_tanda text, p_nama text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; s public.br_siswa; b text[]; v_kunci text; v_pesan text;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into s from public.br_siswa where id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  if not found or s.sesi is null then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  if s.dibuat_ms < private.ms_kini() - 6 * 3600000::bigint then return jsonb_build_object('lama', true, 'alasan', 'usang'); end if;
  if coalesce(s.sesi_ms, s.dibuat_ms) <= greatest(s.basi_sesi_ms, private.salinan_kotor('sesi')) then return jsonb_build_object('lama', true, 'alasan', 'basi'); end if;
  select nilai into v_kunci from private.konfig where kunci = 'kunci_sesi';
  b := string_to_array(p_tanda, '.');
  v_pesan := 'v2.' || (private.ms_kini() + 7 * 86400000::bigint) || '.' || b[3] || '.' || b[4];
  return s.sesi || jsonb_build_object('sukses', true, 'idRombel', t.id_rombel, 'nama', p_nama, 'sumber', 'supabase',
    'tandaBelajar', v_pesan || '.' || encode(extensions.hmac(v_pesan, v_kunci, 'sha256'), 'hex'));
end;
$$;


--
-- Name: br_set(jsonb, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_set(p_baris jsonb, p_ms bigint, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.br_siswa (id_rombel, kunci_nama, data, tanggal, dibuat_ms, sesi, sesi_ms)
  select e->>'r', e->>'k', e->'data', e->>'tanggal', p_ms, case when jsonb_typeof(e->'sesi') = 'object' then e->'sesi' else null end,
         case when jsonb_typeof(e->'sesi') = 'object' then p_ms end
    from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) e
   where coalesce(e->>'r', '') <> '' and coalesce(e->>'k', '') <> '' and jsonb_typeof(e->'data') = 'object'
  on conflict (id_rombel, kunci_nama) do update set data = excluded.data, tanggal = excluded.tanggal, dibuat_ms = excluded.dibuat_ms,
    sesi = coalesce(excluded.sesi, public.br_siswa.sesi),
    sesi_ms = coalesce(excluded.sesi_ms, public.br_siswa.sesi_ms, public.br_siswa.dibuat_ms)
    where public.br_siswa.dibuat_ms <= excluded.dibuat_ms;
  get diagnostics n = row_count;
  delete from public.br_siswa where dibuat_ms < private.ms_kini() - 7 * 86400000::bigint;
  return n;
end;
$$;


--
-- Name: br_staf_beranda(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_staf_beranda(p_tanda text, p_peran text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); s public.br_staf;
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into s from public.br_staf where id_pengguna = v_id;
  if not found then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  if s.peran <> coalesce(p_peran, '') then return jsonb_build_object('lama', true, 'alasan', 'peran'); end if;
  if s.tanggal <> to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD') then return jsonb_build_object('lama', true, 'alasan', 'hari'); end if;
  if s.dibuat_ms < private.ms_kini() - 75 * 60000 then return jsonb_build_object('lama', true, 'alasan', 'usang'); end if;
  return s.data || jsonb_build_object('sumber', 'supabase', 'basi', s.dibuat_ms <= private.salinan_kotor('stafBeranda'));
end;
$$;


--
-- Name: br_staf_set(jsonb, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.br_staf_set(p_baris jsonb, p_ms bigint, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.br_staf (id_pengguna, peran, data, tanggal, dibuat_ms)
  select e->>'id', coalesce(e->>'peran', ''), e->'data', e->>'tanggal', p_ms from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) e
   where coalesce(e->>'id', '') <> '' and jsonb_typeof(e->'data') = 'object'
  on conflict (id_pengguna) do update set peran = excluded.peran, data = excluded.data, tanggal = excluded.tanggal, dibuat_ms = excluded.dibuat_ms
    where public.br_staf.dibuat_ms <= excluded.dibuat_ms;
  get diagnostics n = row_count;
  return n;
end;
$$;


--
-- Name: bs_siswa(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bs_siswa(p_tanda text, p_nama text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  return jsonb_build_object('buku', coalesce((
    select jsonb_agg(jsonb_build_object('judul', b.judul, 'url', b.url, 'ket', b.ket) order by b.id)
      from public.buku_sumber b join public.bl_mapel m on m.id_mapel = b.id_mapel and m.aktif and m.id_rombel = t.id_rombel
     where b.id_mapel = p_id_mapel and not b.tutor_saja), '[]'::jsonb));
end $$;


--
-- Name: bs_staf_daftar(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bs_staf_daftar(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.m_staf; v_atur boolean;
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  select * into st from public.m_staf where id = v_id and aktif;
  if st.id is null then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  v_atur := st.peran in ('Admin', 'Kepala Sekolah', 'Koordinator Kurikulum');
  return jsonb_build_object('mapel', coalesce((
    select jsonb_agg(jsonb_build_object('idMapel', m.id_mapel, 'namaMapel', m.nama_mapel, 'namaRombel', coalesce(r.nama, m.id_rombel),
        'ubah', v_atur or (st.peran <> 'Dinas Pendidikan' and exists (select 1 from public.km_pengampu p where p.id_mapel = m.id_mapel and v_id = any(p.ids))),
        'rujukan', coalesce(j.judul, ''),
        'buku', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'judul', b.judul, 'url', b.url, 'ket', b.ket, 'tutorSaja', b.tutor_saja) order by b.tutor_saja, b.id)
                            from public.buku_sumber b where b.id_mapel = m.id_mapel), '[]'::jsonb)) order by m.nama_mapel)
      from public.bl_mapel m
      left join public.m_rombel r on r.id = m.id_rombel
      left join lateral (select mode() within group (order by x.judul) judul from (
          select btrim((regexp_match(left(k.konten, 3000), 'Rujukan:\s*([^\n]+?),?\s+halaman\s'))[1]) judul
            from public.km_materi k where k.id_mapel = m.id_mapel and k.jenis = 'Materi') x) j on true
     where m.aktif and (p_id_mapel is null or m.id_mapel = p_id_mapel)
       and exists (select 1 from public.bl_izin z where z.id_pengguna = v_id and z.id_mapel = m.id_mapel)), '[]'::jsonb));
end $$;


--
-- Name: bs_staf_hapus(text, text, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bs_staf_hapus(p_tanda text, p_id_mapel text, p_id bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel);
begin
  if h is null or not (h ->> 'ubah')::boolean then return jsonb_build_object('sukses', false, 'pesan', 'Hanya tutor pengampu dan penyusun materi yang dapat mengubah buku sumber mapel ini.'); end if;
  delete from public.buku_sumber where id = p_id and id_mapel = p_id_mapel;
  return jsonb_build_object('sukses', true);
end $$;


--
-- Name: bs_staf_simpan(text, text, bigint, text, text, text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bs_staf_simpan(p_tanda text, p_id_mapel text, p_id bigint, p_judul text, p_url text, p_ket text, p_tutor_saja boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel); v_judul text := btrim(coalesce(p_judul, '')); v_url text := btrim(coalesce(p_url, '')); v bigint;
begin
  if h is null or not (h ->> 'ubah')::boolean then return jsonb_build_object('sukses', false, 'pesan', 'Hanya tutor pengampu dan penyusun materi yang dapat mengubah buku sumber mapel ini.'); end if;
  if v_judul = '' or length(v_judul) > 200 then return jsonb_build_object('sukses', false, 'pesan', 'Judul buku wajib diisi (maksimal 200 huruf).'); end if;
  if length(v_url) > 1000 or v_url !~* '^https://[^[:space:]/?#"''<>\\@]+[.][^[:space:]"''<>\\]+$' then
    return jsonb_build_object('sukses', false, 'pesan', 'Tautan buku tidak sah. Salin alamat lengkapnya, diawali https://'); end if;
  if p_id is null then
    perform pg_advisory_xact_lock(hashtext('buku_sumber|' || p_id_mapel));
    if (select count(*) from public.buku_sumber where id_mapel = p_id_mapel) >= 10 then
      return jsonb_build_object('sukses', false, 'pesan', 'Satu mapel paling banyak 10 buku.'); end if;
    insert into public.buku_sumber (id_mapel, judul, url, ket, tutor_saja, oleh)
    values (p_id_mapel, v_judul, v_url, left(btrim(coalesce(p_ket, '')), 200), coalesce(p_tutor_saja, false), h ->> 'nama') returning id into v;
  else
    update public.buku_sumber set judul = v_judul, url = v_url, ket = left(btrim(coalesce(p_ket, '')), 200), tutor_saja = coalesce(p_tutor_saja, false),
        oleh = h ->> 'nama', diubah = now()
     where id = p_id and id_mapel = p_id_mapel returning id into v;
    if v is null then return jsonb_build_object('sukses', false, 'pesan', 'Buku ini sudah dihapus orang lain. Muat ulang daftarnya.'); end if;
  end if;
  return jsonb_build_object('sukses', true, 'id', v);
end $_$;


--
-- Name: bs_staf_unggah(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bs_staf_unggah(p_tanda text, p_isi jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare e jsonb; r jsonb; v_id bigint; n int := 0; g jsonb := '[]'::jsonb;
begin
  if private.tanda_staf(p_tanda) is null then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  if jsonb_typeof(p_isi) is distinct from 'array' or jsonb_array_length(p_isi) > 300 then return jsonb_build_object('sukses', false, 'pesan', 'Isi templat tidak terbaca atau lebih dari 300 baris.'); end if;
  for e in select * from jsonb_array_elements(p_isi) loop
    select b.id into v_id from public.buku_sumber b
     where b.id_mapel = e ->> 'idMapel' and (b.url = btrim(e ->> 'url') or lower(b.judul) = lower(btrim(e ->> 'judul')))
     order by (b.url = btrim(e ->> 'url')) desc, b.id limit 1;
    r := public.bs_staf_simpan(p_tanda, e ->> 'idMapel', v_id, e ->> 'judul', e ->> 'url', e ->> 'ket', (e ->> 'tutorSaja')::boolean);
    if (r ->> 'sukses')::boolean then n := n + 1; else g := g || jsonb_build_array(coalesce(e ->> 'nama', '') || ': ' || (r ->> 'pesan')); end if;
  end loop;
  return jsonb_build_object('sukses', true, 'tersimpan', n, 'gagal', g);
end $$;


--
-- Name: hon_rekap(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.hon_rekap(p_tanda text, p_bulan text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; v jsonb; tt text; semua boolean; lengkap boolean; rk jsonb; bl jsonb;
begin
  h := private.hon_hak(p_tanda);
  if h is null then return jsonb_build_object('lama', true); end if;
  semua := (h ->> 0)::boolean; tt := coalesce(h ->> 4, '');
  if not semua and tt = '' then return jsonb_build_object('lama', true); end if;
  select isi into v from public.keu_tampil where kunci = 'hon:' || coalesce(p_bulan, '');
  if v is null then return jsonb_build_object('lama', true); end if;
  lengkap := (h ->> 3)::boolean or tt <> '';
  select coalesce(jsonb_agg((x - 'rekening' - 'rekeningSamar') || jsonb_build_object('rekening', case when lengkap then x -> 'rekening' else x -> 'rekeningSamar' end) order by o), '[]'::jsonb)
    into rk from jsonb_array_elements(v -> 'rekap') with ordinality as a(x, o)
    where tt = '' or x ->> 'tutor' = tt;
  select coalesce(jsonb_agg(x order by o), '[]'::jsonb) into bl
    from jsonb_array_elements(v -> 'belumDihitung') with ordinality as a(x, o)
    where tt = '' or x ->> 'tutor' = tt;
  return v || jsonb_build_object('rekap', rk, 'belumDihitung', bl,
    'peran', jsonb_build_object('kelola', (h ->> 1)::boolean, 'setuju', (h ->> 2)::boolean, 'bayar', (h ->> 3)::boolean), 'sumber_data', 'supabase');
end; $$;


--
-- Name: hon_saya(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.hon_saya(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; v jsonb;
begin
  h := private.hon_hak(p_tanda);
  if h is null or coalesce(h ->> 4, '') = '' then return jsonb_build_object('lama', true); end if;
  select isi into v from public.keu_tampil where kunci = 'honSaya:' || (h ->> 4);
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('sumber_data', 'supabase');
end; $$;


--
-- Name: hon_tunggakan(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.hon_tunggakan(p_tanda text, p_tutor text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; tt text; v jsonb;
begin
  h := private.hon_hak(p_tanda);
  if h is null then return jsonb_build_object('lama', true); end if;
  tt := coalesce(nullif(h ->> 4, ''), case when (h ->> 0)::boolean then coalesce(p_tutor, '') end);
  if tt is null then return jsonb_build_object('lama', true); end if;
  select isi -> tt into v from public.keu_tampil where kunci = 'honTg';
  if v is null then
    if not exists (select 1 from public.keu_tampil where kunci = 'honTg') then return jsonb_build_object('lama', true); end if;
    v := jsonb_build_object('ada', false, 'diskusi', 0, 'diskusiMapel', '[]'::jsonb, 'ujian', 0, 'ujianMapel', '[]'::jsonb);
  end if;
  return v || jsonb_build_object('sumber_data', 'supabase');
end; $$;


--
-- Name: ind_kotor(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ind_kotor(p_rahasia text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.ind_sinkron values ('kotor', private.ms_kini()) on conflict (tabel) do update set ms = excluded.ms;
end $$;


--
-- Name: ind_set(text, jsonb, jsonb, bigint, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ind_set(p_rahasia text, p_baris jsonb, p_kunci jsonb, p_mulai bigint, p_awal bigint DEFAULT NULL::bigint) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.ind_tampil (kunci, isi, sidik, ms)
  select e ->> 'kunci', e -> 'isi', coalesce(e ->> 'sidik', ''), private.ms_kini() from jsonb_array_elements(coalesce(p_baris, '[]')) e
  where p_awal is null or not exists (select 1 from private.ind_tulis t where t.kunci = e ->> 'kunci' and t.ms > p_awal)
  on conflict (kunci) do update set isi = excluded.isi, sidik = excluded.sidik, ms = excluded.ms;
  if jsonb_typeof(p_kunci) = 'array' then
    delete from public.ind_tampil where kunci not in (select jsonb_array_elements_text(p_kunci))
      and (p_awal is null or not exists (select 1 from private.ind_tulis t where t.kunci = ind_tampil.kunci and t.ms > p_awal));
  end if;
  insert into public.ind_sinkron values ('tampil', p_mulai) on conflict (tabel) do update set ms = excluded.ms;
  return jsonb_array_length(coalesce(p_baris, '[]'));
end $$;


--
-- Name: ind_sidik(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ind_sidik(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select jsonb_object_agg(kunci, sidik) from public.ind_tampil), '{}'::jsonb);
end $$;


--
-- Name: ind_staf_daftar(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ind_staf_daftar(p_tanda text, p_tabel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s public.m_staf; v jsonb;
begin
  s := private.ind_staf(p_tanda);
  if s.id is null or s.peran not in ('Admin', 'Superadmin', 'Kepala Sekolah') then return jsonb_build_object('lama', true); end if;
  select isi into v from public.ind_tampil where kunci = 'ind:' || coalesce(p_tabel, '');
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('tulis', s.peran in ('Admin', 'Superadmin'), 'sumber_data', 'supabase');
end $$;


--
-- Name: ind_staf_nonaktif(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ind_staf_nonaktif(p_tanda text, p_tabel text, p_id text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s public.m_staf; v jsonb; baris jsonb; brs jsonb; idx int := -1; i int; lama constant jsonb := '{"lama": true}';
begin
  s := private.ind_staf(p_tanda);
  if p_tabel = 'wb' and private.wb_utama() then return lama; end if;
  if private.induk2_utama(p_tabel) then return lama; end if;
  if s.id is null or s.peran not in ('Admin', 'Superadmin') then return lama; end if;
  perform pg_advisory_xact_lock(hashtext('ind_tulis'));
  select x.isi into v from public.ind_tampil x where x.kunci = 'ind:' || coalesce(p_tabel, '');
  if v is null or not (v ? 'manual') or jsonb_typeof(v -> 'hapus') <> 'object' then return lama; end if;
  baris := v -> 'baris';
  for i in 0 .. jsonb_array_length(baris) - 1 loop
    if baris -> i ->> '_id' = coalesce(p_id, '') then idx := i; exit; end if;
  end loop;
  if idx < 0 then return lama; end if;
  brs := (baris -> idx) || (v -> 'hapus');
  baris := jsonb_set(baris, array[idx::text], brs);
  update public.ind_tampil x set isi = jsonb_set(x.isi, '{baris}', baris) where x.kunci = 'ind:' || p_tabel;
  perform private.ind_tulis_tandai('ind:' || p_tabel);
  perform private.ind_ref_dari_baris(p_tabel, brs);
  insert into public.bl_antrean (jenis, data) values ('ind_nonaktif',
    jsonb_build_object('tabel', p_tabel, 'id', p_id, 'idStaf', s.id, 'oleh', s.nama, 'peran', s.peran));
  return jsonb_build_object('sukses', true, 'sumber', 'supabase');
end $$;


--
-- Name: ind_staf_simpan(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ind_staf_simpan(p_tanda text, p_tabel text, p_d jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare
  s public.m_staf; v jsonb; k jsonb; h text; j text; t text; val jsonb; e jsonb;
  v_kunci text; v_manual boolean; baru boolean; v_id text; isi jsonb := '{}'; kirim jsonb; baris jsonb; brs jsonb;
  idx int := -1; i int; lama constant jsonb := '{"lama": true}'; kini text;
begin
  s := private.ind_staf(p_tanda);
  if p_tabel = 'wb' and private.wb_utama() then return lama; end if;
  if private.induk2_utama(p_tabel) then return lama; end if;
  if s.id is null or s.peran not in ('Admin', 'Superadmin') or jsonb_typeof(p_d) <> 'object' then return lama; end if;
  perform pg_advisory_xact_lock(hashtext('ind_tulis'));
  select x.isi into v from public.ind_tampil x where x.kunci = 'ind:' || coalesce(p_tabel, '');
  if v is null or not (v ? 'manual') or jsonb_typeof(v -> 'kolom') <> 'array' or jsonb_typeof(v -> 'baris') <> 'array' then return lama; end if;
  v_kunci := v ->> 'kunci'; v_manual := coalesce((v ->> 'manual')::boolean, false);
  baru := coalesce(p_d ->> '_id', '') = '';
  baris := v -> 'baris';
  if coalesce((v ->> 'tunggal')::boolean, false) then
    if baru or jsonb_array_length(baris) = 0 then return lama; end if;
    idx := 0;
  end if;

  for k in select * from jsonb_array_elements(v -> 'kolom') loop
    h := k ->> 'nama'; j := coalesce(k ->> 'jenis', 'teks');
    if coalesce(h, '') = '' or not (p_d ? h) then continue; end if;
    if h = v_kunci then
      if not (v_manual and baru) then continue; end if;
    elsif coalesce((k ->> 'ro')::boolean, false) then continue;
    end if;
    if j = 'bool' then
      val := to_jsonb(coalesce(p_d ->> h, '') = 'true');
    elsif j = 'tanggal' then
      t := btrim(left(coalesce(p_d ->> h, ''), 10));
      if coalesce(p_d ->> h, '') <> '' and t !~ '^\d{4}-\d{2}-\d{2}$' then return lama; end if;
      val := to_jsonb(t);
    else
      t := left(btrim(coalesce(p_d ->> h, '')), 300);
      if j = 'pilihan' and t <> '' and not coalesce(k -> 'pilihan' ? t, false) then return lama; end if;
      if j = 'ref' and t <> '' and not exists (select 1 from jsonb_array_elements(coalesce(v -> 'ref' -> (k ->> 'ref'), '[]')) r where r ->> 'id' = t) then return lama; end if;
      if h = 'NISN' and t <> '' and t !~ '^\d{10}$' then return lama; end if;
      if h = 'NIK' and t <> '' and t !~ '^\d{16}$' then return lama; end if;
      if h = 'EMAIL' and t <> '' and t !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then return lama; end if;
      if h = 'NO WA' then
        t := regexp_replace(t, '[\s.\-()]', '', 'g');
        if t <> '' and t !~ '^\+?\d{9,15}$' then return lama; end if;
      end if;
      if h = 'HONOR PER HADIR' and t <> '' and regexp_replace(t, '[^\d]', '', 'g') = '' then return lama; end if;
      val := to_jsonb(t);
    end if;
    isi := isi || jsonb_build_object(h, val);
  end loop;

  if baru then
    for k in select * from jsonb_array_elements(v -> 'kolom') loop
      if coalesce((k ->> 'wajib')::boolean, false) and coalesce(isi ->> (k ->> 'nama'), '') = '' then return lama; end if;
    end loop;
    if v_manual then
      v_id := upper(regexp_replace(coalesce(isi ->> v_kunci, ''), '\s+', '', 'g'));
      if v_id !~ '^[A-Z0-9-]{2,12}$' then return lama; end if;
      if exists (select 1 from jsonb_array_elements(baris) b where btrim(coalesce(b ->> v_kunci, '')) = v_id or b ->> '_id' = v_id) then return lama; end if;
      isi := isi || jsonb_build_object(v_kunci, v_id);
    else
      loop
        v_id := coalesce(v ->> 'prefix', '') || substr(md5(random()::text || clock_timestamp()::text), 1, 8);
        exit when not exists (select 1 from jsonb_array_elements(baris) b where b ->> '_id' = v_id);
      end loop;
    end if;
    kirim := isi || jsonb_build_object('_idBaru', v_id);
    brs := '{}';
    for k in select * from jsonb_array_elements(v -> 'kolom') loop
      brs := brs || jsonb_build_object(k ->> 'nama', case when k ->> 'jenis' = 'bool' then 'false'::jsonb else '""'::jsonb end);
    end loop;
    brs := brs || isi;
    for e in select jsonb_build_object('k', key, 'v', value) from jsonb_each(coalesce(v -> 'bawaan', '{}')) loop
      if coalesce(isi ->> (e ->> 'k'), '') = '' then brs := brs || jsonb_build_object(e ->> 'k', e -> 'v'); end if;
    end loop;
    kini := to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS');
    if brs ? 'DICATAT PADA' then brs := brs || jsonb_build_object('DICATAT PADA', kini); end if;
    if brs ? 'DIAJUKAN OLEH' then brs := brs || jsonb_build_object('DIAJUKAN OLEH', s.nama); end if;
    brs := brs || jsonb_build_object(v_kunci, v_id, '_id', v_id);
    baris := baris || jsonb_build_array(brs);
  else
    if idx < 0 then
      for i in 0 .. jsonb_array_length(baris) - 1 loop
        if baris -> i ->> '_id' = p_d ->> '_id' then idx := i; exit; end if;
      end loop;
      if idx < 0 then return lama; end if;
    end if;
    for k in select * from jsonb_array_elements(v -> 'kolom') loop
      if coalesce((k ->> 'wajib')::boolean, false) and isi ? (k ->> 'nama') and coalesce(isi ->> (k ->> 'nama'), '') = '' then return lama; end if;
    end loop;
    v_id := baris -> idx ->> '_id';
    kirim := isi || jsonb_build_object('_id', p_d ->> '_id');
    brs := (baris -> idx) || isi;
    baris := jsonb_set(baris, array[idx::text], brs);
  end if;

  update public.ind_tampil x set isi = jsonb_set(x.isi, '{baris}', baris) where x.kunci = 'ind:' || p_tabel;
  perform private.ind_tulis_tandai('ind:' || p_tabel);
  perform private.ind_ref_dari_baris(p_tabel, brs);
  insert into public.bl_antrean (jenis, data) values ('ind_simpan',
    jsonb_build_object('tabel', p_tabel, 'd', kirim, 'idStaf', s.id, 'oleh', s.nama, 'peran', s.peran));
  return jsonb_build_object('sukses', true, 'id', v_id, 'siswaElearning', 0, 'sumber', 'supabase');
end $_$;


--
-- Name: induk2_bayangan_set(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.induk2_bayangan_set(p_rahasia text, p_data jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare n text; t record; r jsonb; v_id text; galat jsonb := '[]'; jumlah jsonb := '{}'; v_ada int; v_kirim int;
  v_state text; v_con text; v_msg text; dilewati text[] := '{}'; proses text[] := '{}'; v_utama int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext('induk2_tulis'));
  perform set_config('induk2.oleh', 'Bayangan Sheet', true);
  foreach n in array private.induk2_urut() loop
    if not (coalesce(p_data, '{}') ? n) then continue; end if;
    if private.induk2_utama(n) then v_utama := v_utama + 1; continue; end if;
    select * into t from private.induk2_tabel(n);
    execute format('select count(*) from public.%I', t.tabel) into v_ada;
    v_kirim := jsonb_array_length(coalesce(p_data -> n, '[]'));
    if v_ada >= 10 and v_kirim < v_ada / 2 then dilewati := dilewati || n; continue; end if;
    proses := proses || n;
    for r in select * from jsonb_array_elements(coalesce(p_data -> n, '[]')) loop
      v_id := nullif(btrim(coalesce(r ->> t.kunci, '')), '');
      begin
        if v_id is null then raise exception 'ID kosong' using errcode = 'P0001'; end if;
        perform private.induk2_simpan(n, v_id, r);
      exception when others then
        get stacked diagnostics v_state = returned_sqlstate, v_con = constraint_name, v_msg = message_text;
        galat := galat || jsonb_build_array(jsonb_build_object('tabel', n, 'id', v_id, 'nama', r ->> 'nama', 'galat', private.induk2_pesan(v_state, v_con, v_msg)));
      end;
    end loop;
    jumlah := jumlah || jsonb_build_object(n, v_kirim);
  end loop;
  if v_utama > 0 and cardinality(proses) = 0 and cardinality(dilewati) = 0 then return jsonb_build_object('utama', true); end if;
  foreach n in array array(select x from unnest(private.induk2_urut()) with ordinality u(x, i) order by i desc) loop
    if not (n = any (proses)) then continue; end if;
    select * into t from private.induk2_tabel(n);
    for v_id in execute format('select %I from public.%I x where not exists (select 1 from jsonb_array_elements($1) e where e ->> %L = x.%I)',
        t.kunci, t.tabel, t.kunci, t.kunci) using coalesce(p_data -> n, '[]') loop
      begin
        execute format('delete from public.%I where %I = $1', t.tabel, t.kunci) using v_id;
      exception when others then
        get stacked diagnostics v_state = returned_sqlstate, v_con = constraint_name, v_msg = message_text;
        galat := galat || jsonb_build_array(jsonb_build_object('tabel', n, 'id', v_id, 'galat', 'tidak bisa dihapus: ' || private.induk2_pesan(v_state, v_con, v_msg)));
      end;
    end loop;
  end loop;
  return jsonb_build_object('jumlah', jumlah, 'galat', galat, 'dilewati', to_jsonb(dilewati));
end $_$;


--
-- Name: induk2_impor(text, text, jsonb, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.induk2_impor(p_rahasia text, p_n text, p_baris jsonb, p_reset boolean DEFAULT false) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare t record; v_n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_n not in ('nil', 'nu', 'ndis', 'rr', 'knk', 'ujj', 'uja', 'ujp', 'ujk', 'ujh', 'muj', 'slu', 'jun', 'pwu', 'twu', 'plu', 'bau', 'pcu', 'slj', 'sbl', 'pwb', 'pks', 'kdd', 'ahr') then raise exception 'jenis tidak boleh diimpor: %', p_n using errcode = 'P0001'; end if;
  if private.induk2_utama(p_n) then raise exception 'jenis % sudah utama', p_n using errcode = 'P0001'; end if;
  select * into t from private.induk2_tabel(p_n);
  perform pg_advisory_xact_lock(hashtext('induk2_impor_' || p_n));
  perform set_config('induk2.tanpa_jejak', '1', true);
  if p_reset then execute format('delete from public.%I where true', t.tabel); execute format('alter sequence public.%I restart', t.tabel || '_urut_seq'); end if;
  execute format('insert into public.%I select * from jsonb_populate_recordset(null::public.%I, $1) on conflict (id) do nothing', t.tabel, t.tabel)
    using (select coalesce(jsonb_agg(e || jsonb_build_object('urut', null)), '[]') from jsonb_array_elements(coalesce(p_baris, '[]')) e);
  get diagnostics v_n = row_count;
  return jsonb_build_object('masuk', v_n);
end $_$;


--
-- Name: induk2_mode(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.induk2_mode(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object('sumber', case when private.induk2_utama() then 'supabase' else 'sheet' end,
    'utama', to_jsonb(private.induk2_utama_daftar()));
end $$;


--
-- Name: induk2_paritas_catat(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.induk2_paritas_catat(p_rahasia text, p_isi jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v bigint;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.induk2_paritas (jumlah_sheet, jumlah_sb, cocok, selisih, contoh)
  values (coalesce((p_isi ->> 'jumlahSheet')::int, 0), coalesce((p_isi ->> 'jumlahSb')::int, 0), coalesce((p_isi ->> 'cocok')::int, 0),
    coalesce((p_isi ->> 'selisih')::int, 0), coalesce(p_isi -> 'contoh', '[]'))
  returning id into v;
  delete from public.induk2_paritas where waktu < now() - interval '90 days';
  return v;
end $$;


--
-- Name: induk2_semua(text, text[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.induk2_semua(p_rahasia text, p_jenis text[] DEFAULT NULL::text[]) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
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
             or t.tabel like 'nilai%' or t.tabel like 'ujd\_%' or t.tabel like 'ujm\_%' or t.tabel like 'khd\_%' then 'x.urut, x.' || t.kunci
           else 'x.' || t.kunci end, t.tabel) into v;
    hasil := hasil || jsonb_build_object(n, v);
  end loop;
  if p_jenis is null or 'kw' = any (p_jenis) or 'slip' = any (p_jenis) then
    hasil := hasil || jsonb_build_object('_nomor', (select coalesce(jsonb_object_agg(awalan, terakhir), '{}') from public.keu_nomor));
  end if;
  return hasil;
end $$;


--
-- Name: induk2_sumber(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.induk2_sumber(p_rahasia text) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return case when private.induk2_utama() then 'supabase' else 'sheet' end;
end $$;


--
-- Name: induk2_tulis(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.induk2_tulis(p_rahasia text, p_oleh text, p_item jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare op jsonb; hasil jsonb := '[]'; t record; v_id text; v_state text; v_con text; v_msg text; v_n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext('induk2_tulis'));
  perform set_config('induk2.oleh', left(coalesce(p_oleh, ''), 100), true);
  for op in select * from jsonb_array_elements(coalesce(p_item, '[]')) loop
    v_id := nullif(btrim(coalesce(op ->> 'id', '')), '');
    begin
      select * into t from private.induk2_tabel(op ->> 'tabel');
      if t.tabel is null then raise exception 'tabel tidak dikenal' using errcode = 'P0001'; end if;
      if v_id is null then raise exception 'ID kosong' using errcode = 'P0001'; end if;
      if op ->> 'aksi' = 'simpan' then
        perform private.induk2_simpan(op ->> 'tabel', v_id, coalesce(op -> 'isi', '{}'));
      elsif op ->> 'aksi' = 'hapus' then
        execute format('delete from public.%I where %I = $1', t.tabel, t.kunci) using v_id;
        get diagnostics v_n = row_count;
      else raise exception 'aksi tidak dikenal' using errcode = 'P0001';
      end if;
      hasil := hasil || jsonb_build_array(jsonb_build_object('ok', true, 'tabel', op ->> 'tabel', 'id', v_id));
    exception when others then
      get stacked diagnostics v_state = returned_sqlstate, v_con = constraint_name, v_msg = message_text;
      hasil := hasil || jsonb_build_array(jsonb_build_object('ok', false, 'tabel', op ->> 'tabel', 'id', v_id,
        'galat', private.induk2_pesan(v_state, v_con, v_msg)));
    end;
  end loop;
  return hasil;
end $_$;


--
-- Name: induk2_tulis_utuh(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.induk2_tulis_utuh(p_rahasia text, p_oleh text, p_item jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare hasil jsonb; v_galat text;
begin
  hasil := public.induk2_tulis(p_rahasia, p_oleh, p_item);
  select string_agg(coalesce(e ->> 'tabel', '') || ' ' || coalesce(e ->> 'id', '') || ': ' || coalesce(e ->> 'galat', 'gagal'), ' · ')
    into v_galat from jsonb_array_elements(hasil) e where not coalesce((e ->> 'ok')::boolean, false);
  if v_galat is not null then
    raise exception 'Tidak ada yang disimpan: %', v_galat using errcode = 'P0001';
  end if;
  return hasil;
end $$;


--
-- Name: induk_baca(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.induk_baca(p_tanda text, p_tabel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s jsonb := private.sesi(p_tanda);
begin
  if s is null or s->>'jenis' <> 'staf' then return jsonb_build_object('lama', true); end if;
  if p_tabel = 'rombel' then
    return jsonb_build_object('data', coalesce((select jsonb_agg(to_jsonb(r) - 'diubah' order by r.nama) from public.m_rombel r), '[]'));
  elsif p_tabel = 'wb' then
    return jsonb_build_object('data', coalesce((select jsonb_agg(to_jsonb(w) - 'diubah' - 'kunci_nama' order by w.nama) from public.m_wb w), '[]'));
  elsif p_tabel = 'staf' and s->>'peran' = 'Admin' then
    return jsonb_build_object('data', coalesce((select jsonb_agg(to_jsonb(m) - 'diubah' - 'kunci_nama' order by m.nama) from public.m_staf m), '[]'));
  end if;
  return jsonb_build_object('lama', true);
end $$;


--
-- Name: induk_set(text, text, jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.induk_set(p_rahasia text, p_tabel text, p_baris jsonb, p_sidik text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare p jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if jsonb_typeof(p_baris) <> 'array' then raise exception 'baris harus array'; end if;
  if p_tabel = 'rombel' then
    delete from public.m_rombel where true;
    insert into public.m_rombel (id, nama, wali, aktif)
    select distinct on (e->>'id') e->>'id', coalesce(e->>'nama', ''), coalesce(e->>'wali', ''), coalesce((e->>'aktif')::boolean, true)
      from jsonb_array_elements(p_baris) e where coalesce(e->>'id', '') <> '';
  elsif p_tabel = 'wb' then
    delete from public.m_wb where true;
    insert into public.m_wb (id, nisn, nama, kunci_nama, id_rombel, nama_rombel, program, aktif, calon)
    select distinct on (e->>'id') e->>'id', coalesce(e->>'nisn', ''), coalesce(e->>'nama', ''), private.norm_nama(e->>'nama'),
           coalesce(e->>'idRombel', ''), coalesce(e->>'namaRombel', ''), coalesce(e->>'program', ''),
           coalesce((e->>'aktif')::boolean, false), coalesce((e->>'calon')::boolean, false)
      from jsonb_array_elements(p_baris) e where coalesce(e->>'id', '') <> '';
  elsif p_tabel = 'staf' then
    delete from public.m_staf where true;
    delete from private.staf_kred where true;
    insert into public.m_staf (id, nama, kunci_nama, peran, peran_kustom, aktif)
    select distinct on (e->>'id') e->>'id', coalesce(e->>'nama', ''), private.norm_nama(e->>'nama'), coalesce(e->>'peran', ''),
           coalesce(e->>'peranKustom', ''), coalesce((e->>'aktif')::boolean, false)
      from jsonb_array_elements(p_baris) e where coalesce(e->>'id', '') <> '';
    insert into private.staf_kred (id, kunci_nama, kode_hash)
    select distinct on (e->>'id') e->>'id', private.norm_nama(e->>'nama'), coalesce(e->>'h', '')
      from jsonb_array_elements(p_baris) e where coalesce(e->>'id', '') <> '';
  elsif p_tabel = 'ta' then
    p := p_baris->0;
    if jsonb_typeof(p->'sesi') <> 'array' or jsonb_array_length(p->'sesi') = 0 then raise exception 'paket sesi kosong'; end if;
    delete from public.ta_sesi where true;
    insert into public.ta_sesi (smt, n, nama, jenis, mulai_ms, selesai_ms, mulai_iso, selesai_iso, rentang, label)
    select (e->>'smt')::int, (e->>'n')::int, e->>'nama', coalesce(e->>'jenis', 'Biasa'), (e->>'mulaiMs')::bigint, (e->>'selesaiMs')::bigint,
           coalesce(e->>'mulaiIso', ''), coalesce(e->>'selesaiIso', ''), coalesce(e->>'rentang', ''), coalesce(e->>'label', '')
      from jsonb_array_elements(p->'sesi') e;
    insert into public.ta_konfig (id, data, diubah) values (1, p - 'sesi' - 'sekarang' - 'terdekat' - 'jeda', now())
      on conflict (id) do update set data = excluded.data, diubah = now();
  else
    raise exception 'tabel tidak dikenal: %', p_tabel;
  end if;
  insert into private.induk_sidik (tabel, sidik, jumlah, ms) values (p_tabel, coalesce(p_sidik, ''), jsonb_array_length(p_baris), private.ms_kini())
    on conflict (tabel) do update set sidik = excluded.sidik, jumlah = excluded.jumlah, ms = excluded.ms;
  return jsonb_array_length(p_baris);
end $$;


--
-- Name: keu_akun_kas(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_akun_kas(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text; boleh boolean; v jsonb;
begin
  v_id := private.tanda_staf(p_tanda);
  if v_id is null or not private.keu_segar() or private.keu_ada_tertunda(null) then return jsonb_build_object('lama', true); end if;
  select coalesce((select coalesce((isi -> v_id ->> 0)::boolean, false) from public.keu_tampil where kunci = 'staf'), false)
      or coalesce((select coalesce((isi -> v_id ->> 3)::boolean, false) from public.keu_tampil where kunci = 'honStaf'), false) into boleh;
  if not boleh then return jsonb_build_object('lama', true); end if;
  select isi into v from public.keu_tampil where kunci = 'akunKas';
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('sumber_data', 'supabase');
end; $$;


--
-- Name: keu_antrean_ambil(boolean, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_antrean_ambil(p_kotor boolean, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_kotor then
    insert into public.keu_sinkron values ('kotor', '', 0, private.ms_kini()) on conflict (tabel) do update set ms = excluded.ms;
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'jenis', jenis, 'idTagihan', id_tagihan, 'idWb', id_wb, 'jumlah', jumlah, 'data', data, 'olehId', oleh_id, 'ms', ms) order by ms)
                     from public.keu_antrean where status = 'antre'), '[]'::jsonb);
end; $$;


--
-- Name: keu_antrean_selesai(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_antrean_selesai(p_hasil jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.keu_antrean a set status = case when coalesce((x ->> 'ok')::boolean, false) then 'selesai' else 'gagal' end,
         ms_selesai = private.ms_kini(), galat = left(x ->> 'galat', 500)
    from jsonb_array_elements(p_hasil) x where a.id = x ->> 'id' and a.status = 'antre';
  get diagnostics n = row_count;
  return jsonb_build_object('ok', true, 'n', n);
end; $$;


--
-- Name: keu_arus(text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_arus(p_tanda text, p_dari text, p_sampai text, p_judul text DEFAULT ''::text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; v jsonb; l jsonb;
begin
  h := private.keu_hak_laporan(p_tanda);
  if h is null then return jsonb_build_object('lama', true); end if;
  select isi into v from public.keu_tampil where kunci = 'arus:' || coalesce(p_dari, '') || '|' || coalesce(p_sampai, '');
  select isi into l from public.keu_tampil where kunci = 'arusLamp';
  if v is null or l is null then return jsonb_build_object('lama', true); end if;
  return v || l || jsonb_build_object('judulPeriode', coalesce(p_judul, ''), 'dicetakOleh', coalesce(h ->> 2, ''),
    'tanggal', to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD'), 'sumber_data', 'supabase');
end; $$;


--
-- Name: keu_cermin_set(text, jsonb, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_cermin_set(p_tabel text, p_baris jsonb, p_sidik text, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object('ok', true, 'n', 0, 'pensiun', true);
end $$;


--
-- Name: keu_detak(bigint, jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_detak(p_mulai bigint, p_termuat jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  perform private.keu_tandai_termuat(coalesce(p_termuat, '[]'::jsonb));
  update public.keu_sinkron set ms = greatest(ms, p_mulai) where tabel = 'tampil';
  return jsonb_build_object('ok', found);
end; $$;


--
-- Name: keu_kecuali_set(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_kecuali_set(p_baris jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_hapus int; v_tambah int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  delete from public.keu_tag_kecuali k
   where not exists (select 1 from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) x where x ->> 0 = k.id_tagihan and x ->> 1 = k.id_wb);
  get diagnostics v_hapus = row_count;
  insert into public.keu_tag_kecuali
    select distinct x ->> 0, x ->> 1 from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) x
     where coalesce(x ->> 0, '') <> '' and coalesce(x ->> 1, '') <> ''
  on conflict do nothing;
  get diagnostics v_tambah = row_count;
  return jsonb_build_object('ok', true, 'hapus', v_hapus, 'tambah', v_tambah);
end $$;


--
-- Name: keu_konteks(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_konteks(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; v jsonb;
begin
  h := private.keu_hak_laporan(p_tanda);
  if h is null then return jsonb_build_object('lama', true); end if;
  select isi into v from public.keu_tampil where kunci = 'konteks';
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('peran', jsonb_build_object('catat', (h ->> 1)::boolean, 'putus', (h ->> 4)::boolean, 'lihat', true), 'sumber_data', 'supabase');
end; $$;


--
-- Name: keu_kotor(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_kotor(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.keu_sinkron values ('kotor', '', 0, private.ms_kini())
  on conflict (tabel) do update set ms = excluded.ms;
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: keu_kotor_hon(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_kotor_hon(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.keu_sinkron values ('kotor_hon', '', 0, private.ms_kini())
  on conflict (tabel) do update set ms = excluded.ms;
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: keu_kwitansi_saya(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_kwitansi_saya(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text; v jsonb;
begin
  v_id := private.tanda_staf(p_tanda);
  if v_id is null or not private.keu_segar() or private.keu_ada_tertunda(null) then return jsonb_build_object('lama', true); end if;
  select isi -> v_id into v from public.keu_tampil where kunci = 'kwSaya';
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('sumber_data', 'supabase');
end; $$;


--
-- Name: keu_laporan(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_laporan(p_tanda text, p_dari text, p_sampai text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; v jsonb;
begin
  h := private.keu_hak_laporan(p_tanda);
  if h is null then return jsonb_build_object('lama', true); end if;
  select isi into v from public.keu_tampil where kunci = 'lap:' || coalesce(p_dari, '') || '|' || coalesce(p_sampai, '');
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('tanggal', to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD'), 'sumber_data', 'supabase');
end; $$;


--
-- Name: keu_pajak(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_pajak(p_tanda text, p_dari text, p_sampai text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; v jsonb;
begin
  h := private.keu_hak_laporan(p_tanda);
  if h is null then return jsonb_build_object('lama', true); end if;
  select isi into v from public.keu_tampil where kunci = 'pjk:' || coalesce(p_dari, '') || '|' || coalesce(p_sampai, '');
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('catat', (h ->> 1)::boolean, 'sumber_data', 'supabase');
end; $$;


--
-- Name: keu_paritas_cek(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_paritas_cek(p_baris jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_pasang int; v_cocok int; v_contoh jsonb; v_hasil jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  with a as (select x ->> 0 id_tagihan, x ->> 1 id_wb, (x ->> 2)::numeric dib, (x ->> 3)::numeric ker, (x ->> 4)::numeric sisa from jsonb_array_elements(p_baris) x),
  s as (select id_tagihan, id_wb, dibayar dib, keringanan ker, sisa from private.keu_rinci),
  j as (select coalesce(a.id_tagihan, s.id_tagihan) t, coalesce(a.id_wb, s.id_wb) w, a.dib adib, s.dib sdib, a.ker aker, s.ker sker, a.sisa asisa, s.sisa ssisa,
               (a.id_tagihan is not null and s.id_tagihan is not null and abs(a.dib - s.dib) < 0.5 and abs(a.ker - s.ker) < 0.5 and abs(a.sisa - s.sisa) < 0.5) ok
          from a full join s on s.id_tagihan = a.id_tagihan and s.id_wb = a.id_wb)
  select count(*), count(*) filter (where ok),
         coalesce((select jsonb_agg(to_jsonb(z)) from (select * from j where not ok limit 20) z), '[]'::jsonb)
    into v_pasang, v_cocok, v_contoh from j;
  insert into public.keu_paritas (ms, tanggal, pasang, cocok, selisih, contoh)
    values (private.ms_kini(), to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI'), v_pasang, v_cocok, v_pasang - v_cocok, v_contoh);
  delete from public.keu_paritas where ms < private.ms_kini() - 60 * 86400000::bigint;
  v_hasil := jsonb_build_object('pasang', v_pasang, 'cocok', v_cocok, 'selisih', v_pasang - v_cocok);
  return v_hasil;
end; $$;


--
-- Name: keu_sidik(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_sidik(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select jsonb_object_agg(tabel, sidik) from public.keu_sinkron), '{}'::jsonb);
end; $$;


--
-- Name: keu_tagihan_daftar(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_tagihan_daftar(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; v_isi jsonb;
begin
  h := private.keu_hak(p_tanda);
  if h is null or not (h ->> 0)::boolean or not private.keu_segar() or private.keu_ada_tertunda(null) then return jsonb_build_object('lama', true); end if;
  select isi into v_isi from public.keu_tampil where kunci = 'daftar';
  if v_isi is null then return jsonb_build_object('lama', true); end if;
  return v_isi || jsonb_build_object('catat', (h ->> 1)::boolean, 'sumber', 'supabase');
end; $$;


--
-- Name: keu_tagihan_rinci(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_tagihan_rinci(p_tanda text, p_id text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; v_isi jsonb; v_k jsonb; v_wb jsonb;
begin
  h := private.keu_hak(p_tanda);
  if h is null or not (h ->> 0)::boolean or not private.keu_segar() then return jsonb_build_object('lama', true); end if;
  select isi into v_isi from public.keu_tampil where kunci = 'rinci:' || coalesce(p_id, '');
  select isi into v_k from public.keu_tampil where kunci = 'konfig';
  if v_isi is null or v_k is null then return jsonb_build_object('lama', true); end if;
  select coalesce(jsonb_agg(case when b.tambah = 0 and b.ker = 0 then x else
           x || jsonb_build_object('dibayar', b.dib, 'keringanan', b.krg, 'sisa', b.sisa,
                                  'status', case when b.sisa <= 0 then 'Lunas' when b.dib + b.krg > 0 then 'Sebagian' else 'Belum bayar' end) end order by o), '[]'::jsonb)
    into v_wb
    from jsonb_array_elements(v_isi -> 'wb') with ordinality t(x, o)
    cross join lateral (select private.keu_tertunda(p_id, x ->> 'idWb', array['bayar', 'tf_terima']) tambah,
                               private.keu_tertunda(p_id, x ->> 'idWb', array['keringanan']) ker) a
    cross join lateral (select a.tambah, a.ker, (x ->> 'dibayar')::numeric + a.tambah dib, (x ->> 'keringanan')::numeric + a.ker krg,
                               greatest(0, (x ->> 'tagihan')::numeric - (x ->> 'dibayar')::numeric - a.tambah - (x ->> 'keringanan')::numeric - a.ker) sisa) b;
  return jsonb_set(v_isi, '{wb}', v_wb) || jsonb_build_object('catat', (h ->> 1)::boolean, 'akun', v_k -> 'akun', 'onlineAktif', v_k -> 'onlineAktif', 'metode', v_k -> 'metodeStaf', 'sumber', 'supabase');
end; $$;


--
-- Name: keu_tagihan_saya(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_tagihan_saya(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_kn text; v_rb text; v_wb text; v_isi jsonb; v_k jsonb;
begin
  select kunci_nama, id_rombel into v_kn, v_rb from private.tanda_v2(p_tanda);
  if v_kn is null or coalesce(v_rb, '') = '' or not private.keu_segar() then return jsonb_build_object('lama', true); end if;
  select id_wb into v_wb from public.keu_akun where kunci_nama = v_kn and id_rombel = v_rb;
  if v_wb is null or private.keu_ada_tertunda(v_wb) then return jsonb_build_object('lama', true); end if;
  select isi into v_isi from public.keu_tampil where kunci = 'saya:' || v_wb;
  select isi into v_k from public.keu_tampil where kunci = 'konfig';
  if v_isi is null or v_k is null then return jsonb_build_object('lama', true); end if;
  return v_isi || jsonb_build_object('online', v_k -> 'online', 'metode', v_k -> 'metode', 'rekening', v_k -> 'rekening', 'lembaga', v_k -> 'lembaga', 'sumber', 'supabase');
end; $$;


--
-- Name: keu_tampil_set(jsonb, jsonb, text, bigint, jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_tampil_set(p_tampil jsonb, p_akun jsonb, p_sidik text, p_mulai bigint, p_termuat jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if jsonb_typeof(p_tampil) <> 'object' or jsonb_typeof(p_akun) <> 'array' or jsonb_typeof(p_termuat) <> 'array' or p_mulai is null then raise exception 'isi tidak sah'; end if;
  delete from public.keu_tampil where true;
  insert into public.keu_tampil (kunci, isi, ms) select key, value, p_mulai from jsonb_each(p_tampil);
  get diagnostics n = row_count;
  delete from public.keu_akun where true;
  insert into public.keu_akun select distinct on (x ->> 'k', x ->> 'r') x ->> 'k', x ->> 'r', x ->> 'w'
    from jsonb_array_elements(p_akun) x where coalesce(x ->> 'k', '') <> '' and coalesce(x ->> 'r', '') <> '' and coalesce(x ->> 'w', '') <> '';
  perform private.keu_tandai_termuat(p_termuat);
  insert into public.keu_sinkron values ('tampil', p_sidik, n, p_mulai)
  on conflict (tabel) do update set sidik = excluded.sidik, jumlah = excluded.jumlah, ms = excluded.ms;
  return jsonb_build_object('ok', true, 'n', n);
end; $$;


--
-- Name: keu_trx_daftar(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_trx_daftar(p_tanda text, p_q jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; v jsonb; v_kunci text; v_jenis text := coalesce(p_q ->> 'jenis', ''); v_trx jsonb; v_masuk numeric; v_keluar numeric;
begin
  h := private.keu_hak_laporan(p_tanda);
  if h is null or jsonb_typeof(p_q) <> 'object' then return jsonb_build_object('lama', true); end if;
  if p_q ->> 'status' = 'Menunggu' then
    if exists (select 1 from jsonb_object_keys(p_q) k where k <> 'status') then return jsonb_build_object('lama', true); end if;
    v_kunci := 'trx:menunggu';
  else
    if exists (select 1 from jsonb_object_keys(p_q) k where k not in ('dari', 'sampai', 'jenis')) then return jsonb_build_object('lama', true); end if;
    v_kunci := 'trx:' || coalesce(p_q ->> 'dari', '') || '|' || coalesce(p_q ->> 'sampai', '');
  end if;
  select isi into v from public.keu_tampil where kunci = v_kunci;
  if v is null then return jsonb_build_object('lama', true); end if;
  if v_jenis = '' then
    select coalesce(jsonb_agg(x order by o), '[]'::jsonb) into v_trx from jsonb_array_elements(v -> 'transaksi') with ordinality t(x, o) where o <= 500;
    return v || jsonb_build_object('transaksi', v_trx, 'sumber_data', 'supabase');
  end if;
  select coalesce(jsonb_agg(x order by o) filter (where n <= 500), '[]'::jsonb),
         coalesce(sum((x ->> 'jumlah')::numeric) filter (where x ->> 'status' = 'Disetujui' and x ->> 'jenis' not in ('Mutasi', 'Pengeluaran')), 0),
         coalesce(sum((x ->> 'jumlah')::numeric) filter (where x ->> 'status' = 'Disetujui' and x ->> 'jenis' = 'Pengeluaran'), 0)
    into v_trx, v_masuk, v_keluar
    from (select x, o, row_number() over (order by o) n from jsonb_array_elements(v -> 'transaksi') with ordinality t(x, o) where x ->> 'jenis' = v_jenis) s;
  return v || jsonb_build_object('transaksi', v_trx, 'masuk', v_masuk, 'keluar', v_keluar, 'sumber_data', 'supabase');
end; $$;


--
-- Name: keu_trx_tulis(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_trx_tulis(p_tanda text, p_jenis text, p_isi jsonb) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$ select private.keu_idem('trx', p_tanda, p_jenis, p_isi) $$;


--
-- Name: keu_tulis(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_tulis(p_tanda text, p_jenis text, p_isi jsonb) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$ select private.keu_idem('tulis', p_tanda, p_jenis, p_isi) $$;


--
-- Name: keu_tunggakan_wb(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_tunggakan_wb(p_tanda text, p_kode text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb; w text; v jsonb;
begin
  h := private.keu_hak_laporan(p_tanda);
  if h is null then return jsonb_build_object('lama', true); end if;
  select isi ->> trim(coalesce(p_kode, '')) into w from public.keu_tampil where kunci = 'tgkKode';
  if w is null then return jsonb_build_object('lama', true); end if;   -- tidak ditemukan: pesan galat dari Apps Script
  select isi into v from public.keu_tampil where kunci = 'tgk:' || w;
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('sumber_data', 'supabase');
end; $$;


--
-- Name: keu_va_daftar(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.keu_va_daftar(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text; v_peran text; v jsonb;
begin
  v_id := private.tanda_staf(p_tanda);
  if v_id is null or not private.keu_segar() or private.keu_ada_tertunda(null) then return jsonb_build_object('lama', true); end if;
  select isi ->> v_id into v_peran from public.keu_tampil where kunci = 'vaStaf';
  if v_peran is null then return jsonb_build_object('lama', true); end if;
  select isi into v from public.keu_tampil where kunci = 'vaDaftar';
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('peran', v_peran, 'sumber_data', 'supabase');
end; $$;


--
-- Name: km_set(text, text, jsonb, jsonb, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.km_set(p_rahasia text, p_id_mapel text, p_baris jsonb, p_pengampu jsonb, p_sidik text, p_soal jsonb DEFAULT '[]'::jsonb) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if jsonb_typeof(p_baris) <> 'array' then raise exception 'baris harus array'; end if;
  if p_id_mapel = '*' then
    delete from public.km_materi where id_mapel not in (select jsonb_array_elements_text(p_baris));
    delete from public.km_soal where id_mapel not in (select jsonb_array_elements_text(p_baris));
    delete from public.km_pengampu where id_mapel not in (select jsonb_array_elements_text(p_baris));
    delete from private.induk_sidik where tabel like 'km:%' and substr(tabel, 4) not in (select jsonb_array_elements_text(p_baris));
    update private.induk_sidik set ms = private.ms_kini() where tabel like 'km:%';
    return jsonb_array_length(p_baris);
  end if;
  delete from public.km_materi where id_mapel = p_id_mapel;
  insert into public.km_materi (id_materi, id_mapel, urut, jenis, judul, konten, youtube, file, status, sesi, dibuat, durasi, batas, jumlah_soal, terjadwal)
  select distinct on (e->>'id') e->>'id', p_id_mapel, (e->>'urut')::int, coalesce(e->>'jenis', ''), coalesce(e->>'judul', ''), coalesce(e->>'konten', ''),
         coalesce(e->>'youtube', ''), coalesce(e->>'file', ''), coalesce(e->>'status', 'Draft'), coalesce(e->>'sesi', 'Sesi 1'), coalesce(e->>'dibuat', ''),
         coalesce((e->>'durasi')::int, 0), coalesce(e->>'batas', ''), coalesce((e->>'jumlahSoal')::int, 0), coalesce((e->>'terjadwal')::boolean, false)
    from jsonb_array_elements(p_baris) e where coalesce(e->>'id', '') <> '';
  delete from public.km_soal where id_mapel = p_id_mapel;
  insert into public.km_soal (id_soal, id_ujian, id_mapel, urut, pertanyaan, opsi, kunci, poin)
  select distinct on (e->>'id') e->>'id', e->>'idUjian', p_id_mapel, coalesce((e->>'urut')::int, 0), coalesce(e->>'pertanyaan', ''),
         coalesce(e->'opsi', '{}'), coalesce(e->>'kunci', ''), coalesce((e->>'poin')::int, 100)
    from jsonb_array_elements(coalesce(p_soal, '[]')) e where coalesce(e->>'id', '') <> '' and coalesce(e->>'idUjian', '') <> '';
  insert into public.km_pengampu (id_mapel, ids, nama)
  values (p_id_mapel, array(select jsonb_array_elements_text(coalesce(p_pengampu->'ids', '[]'))), array(select jsonb_array_elements_text(coalesce(p_pengampu->'nama', '[]'))))
  on conflict (id_mapel) do update set ids = excluded.ids, nama = excluded.nama;
  insert into private.induk_sidik (tabel, sidik, jumlah, ms) values ('km:' || p_id_mapel, coalesce(p_sidik, ''), jsonb_array_length(p_baris), private.ms_kini())
    on conflict (tabel) do update set sidik = excluded.sidik, jumlah = excluded.jumlah, ms = excluded.ms;
  return jsonb_array_length(p_baris);
end $$;


--
-- Name: km_staf_hapus(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.km_staf_hapus(p_tanda text, p_id_mapel text, p_id text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb := private.km_ctx(p_tanda, p_id_mapel); m public.km_materi;
begin
  if c is null then return jsonb_build_object('lama', true); end if;
  select * into m from public.km_materi where id_materi = p_id and id_mapel = p_id_mapel;
  if m.id_materi is null or m.jenis not in ('Materi', 'Diskusi') then return jsonb_build_object('lama', true); end if;
  delete from public.km_materi where id_materi = p_id;
  insert into public.bl_antrean (jenis, data) values ('km_tulis', jsonb_build_object('aksi', 'hapus', 'id', p_id, 'idMapel', p_id_mapel,
    'judul', m.jenis || ': ' || m.judul, 'oleh', c->>'nama', 'peran', c->>'peran', 'idStaf', c->>'id'));
  return jsonb_build_object('sukses', true);
end $$;


--
-- Name: km_staf_materi(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.km_staf_materi(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  v_id text := private.tanda_staf(p_tanda); iz public.bl_izin; mp public.bl_mapel; pg public.km_pengampu; k jsonb; v_rombel text;
  v_ms bigint; v_items jsonb; v_pengampu_ini boolean; v_nama text;
begin
  if v_id is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into iz from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel;
  if not found then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  select ms into v_ms from private.induk_sidik where tabel = 'km:' || p_id_mapel;
  if v_ms is null or v_ms < private.ms_kini() - 45 * 60000::bigint then return jsonb_build_object('lama', true, 'alasan', 'basi'); end if;
  select data into k from public.ta_konfig where id = 1;
  if k is null then return jsonb_build_object('lama', true, 'alasan', 'ta'); end if;
  select * into mp from public.bl_mapel where id_mapel = p_id_mapel and aktif;
  if not found then return jsonb_build_object('lama', true, 'alasan', 'mapel'); end if;
  select nama into v_rombel from public.m_rombel where id = mp.id_rombel;
  select * into pg from public.km_pengampu where id_mapel = p_id_mapel;
  v_pengampu_ini := v_id = any(coalesce(pg.ids, '{}'));
  v_nama := case when v_pengampu_ini then '' else array_to_string(coalesce(pg.nama, '{}'), ', ') end;
  select coalesce(jsonb_agg(
      jsonb_build_object('id', m.id_materi, 'jenis', m.jenis, 'judul', m.judul, 'konten', m.konten, 'youtube', m.youtube, 'file', m.file,
        'status', m.status, 'sesi', m.sesi, 'dibuat', m.dibuat, 'durasi', m.durasi, 'batas', m.batas, 'boleh', m.jenis in ('Materi', 'Diskusi', 'Ujian'))
      || private.ta_parse(m.sesi, k)
      || case m.jenis when 'Ujian' then jsonb_build_object('jumlahSoal', m.jumlah_soal, 'terjadwal', m.terjadwal)
                      when 'Diskusi' then jsonb_build_object('bolehNilai', iz.nilai, 'pengampu', v_nama) else '{}'::jsonb end
      order by m.urut), '[]')
    into v_items from public.km_materi m where m.id_mapel = p_id_mapel;
  return jsonb_build_object('mapel', mp.nama_mapel, 'rombel', coalesce(v_rombel, mp.id_rombel), 'items', v_items,
    'sesiPaket', private.ta_paket(private.ms_kini()), 'sumber', 'supabase');
end $$;


--
-- Name: km_staf_simpan(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.km_staf_simpan(p_tanda text, p_id_mapel text, p_d jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare
  c jsonb := private.km_ctx(p_tanda, p_id_mapel); m public.km_materi; v_judul text; v_konten text; v_yt text; v_file text; v_jenis text;
  v_p jsonb; v_sesi text; v_batas text := ''; v_baru boolean := coalesce(p_d->>'id', '') = '';
begin
  if c is null then return jsonb_build_object('lama', true); end if;
  v_judul := btrim(private.km_bersih(p_d->>'judul', 200));
  v_konten := private.km_bersih(p_d->>'konten', 30000);
  v_yt := btrim(private.km_bersih(p_d->>'youtube', 300));
  v_file := btrim(private.km_bersih(p_d->>'file', 500));
  if v_judul = '' or (v_yt <> '' and v_yt !~* '^https?://[^\s]+$') or (v_file <> '' and v_file !~* '^https?://[^\s]+$') then return jsonb_build_object('lama', true); end if;
  if v_baru then v_jenis := btrim(coalesce(p_d->>'jenis', ''));
  else
    select * into m from public.km_materi where id_materi = p_d->>'id' and id_mapel = p_id_mapel;
    if m.id_materi is null then return jsonb_build_object('lama', true); end if;
    v_jenis := m.jenis;
  end if;
  if v_jenis not in ('Materi', 'Diskusi') then return jsonb_build_object('lama', true); end if;
  v_p := private.ta_parse(btrim(private.km_bersih(p_d->>'sesi', 60)), c->'k');
  if v_p->>'sesiKey' = '' or v_p->>'jenisSesi' <> 'Biasa' then return jsonb_build_object('lama', true); end if;
  v_sesi := v_p->>'sesiKey';
  if v_jenis = 'Diskusi' then
    select s.selesai_iso || ' ' || coalesce(c->'k'->>'jamBatas', '23:59') into v_batas from public.ta_sesi s where s.nama = v_sesi;
    v_batas := coalesce(v_batas, '');
  end if;
  if v_baru then
    insert into public.km_materi (id_materi, id_mapel, urut, jenis, judul, konten, youtube, file, status, sesi, dibuat, batas)
    values ('MTR-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)), p_id_mapel,
            coalesce((select max(urut) from public.km_materi where id_mapel = p_id_mapel), 0) + 1000000, v_jenis, v_judul, v_konten, v_yt, v_file, 'Draft', v_sesi,
            to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI'), v_batas)
    returning * into m;
  else
    update public.km_materi set judul = v_judul, konten = v_konten, youtube = v_yt, file = v_file, sesi = v_sesi, batas = v_batas
     where id_materi = m.id_materi returning * into m;
  end if;
  insert into public.bl_antrean (jenis, data) values ('km_tulis', jsonb_build_object('aksi', 'simpan', 'baru', v_baru, 'id', m.id_materi, 'idMapel', p_id_mapel,
    'jenis', m.jenis, 'judul', m.judul, 'konten', m.konten, 'youtube', m.youtube, 'file', m.file, 'sesi', m.sesi, 'batas', m.batas, 'dibuat', m.dibuat,
    'oleh', c->>'nama', 'peran', c->>'peran', 'idStaf', c->>'id'));
  return private.km_item(m, c->'k');
end $_$;


--
-- Name: km_staf_soal_daftar(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.km_staf_soal_daftar(p_tanda text, p_id_mapel text, p_id_ujian text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); m public.km_materi;
begin
  if v_id is null or not exists (select 1 from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel)
     or not exists (select 1 from private.induk_sidik where tabel = 'km:' || p_id_mapel and ms > private.ms_kini() - 45 * 60000::bigint) then
    return jsonb_build_object('lama', true);
  end if;
  select * into m from public.km_materi where id_materi = p_id_ujian and id_mapel = p_id_mapel and jenis = 'Ujian';
  if m.id_materi is null then return jsonb_build_object('lama', true); end if;
  return jsonb_build_object('judul', m.judul, 'status', m.status, 'soal', coalesce((select jsonb_agg(jsonb_build_object('id', s.id_soal, 'pertanyaan', s.pertanyaan,
    'opsi', s.opsi, 'kunci', s.kunci, 'poin', s.poin) order by s.urut, s.id_soal) from public.km_soal s where s.id_ujian = p_id_ujian), '[]'));
end $$;


--
-- Name: km_staf_soal_hapus(text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.km_staf_soal_hapus(p_tanda text, p_id_mapel text, p_id_ujian text, p_id_soal text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb := private.km_ctx(p_tanda, p_id_mapel);
begin
  if c is null or not exists (select 1 from public.km_soal where id_soal = p_id_soal and id_ujian = p_id_ujian and id_mapel = p_id_mapel) then return jsonb_build_object('lama', true); end if;
  delete from public.km_soal where id_soal = p_id_soal;
  update public.km_materi set jumlah_soal = (select count(*) from public.km_soal where id_ujian = p_id_ujian and pertanyaan <> '') where id_materi = p_id_ujian;
  insert into public.bl_antrean (jenis, data) values ('km_tulis', jsonb_build_object('aksi', 'soal_hapus', 'id', p_id_soal, 'idUjian', p_id_ujian, 'idMapel', p_id_mapel,
    'oleh', c->>'nama', 'peran', c->>'peran', 'idStaf', c->>'id'));
  return jsonb_build_object('sukses', true);
end $$;


--
-- Name: km_staf_soal_simpan(text, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.km_staf_soal_simpan(p_tanda text, p_id_mapel text, p_id_ujian text, p_s jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare c jsonb := private.km_ctx(p_tanda, p_id_mapel); s public.km_soal; v_q text; v_opsi jsonb := '{}'; h text; t text; v_kunci text; v_poin int; v_baru boolean;
begin
  if c is null or not exists (select 1 from public.km_materi where id_materi = p_id_ujian and id_mapel = p_id_mapel and jenis = 'Ujian') then return jsonb_build_object('lama', true); end if;
  v_q := btrim(private.km_bersih(p_s->>'pertanyaan', 1500));
  foreach h in array array['A', 'B', 'C', 'D', 'E'] loop
    t := btrim(private.km_bersih(p_s->'opsi'->>h, 400));
    if t <> '' then v_opsi := v_opsi || jsonb_build_object(h, t); end if;
  end loop;
  v_kunci := upper(btrim(coalesce(p_s->>'kunci', '')));
  v_poin := case when coalesce(p_s->>'poin', '') ~ '^[0-9]+(\.[0-9]+)?$' then least(greatest((p_s->>'poin')::numeric, 0), 1000)::int else 0 end;
  if v_poin <= 0 then v_poin := 100; end if;
  if v_q = '' or (select count(*) from jsonb_object_keys(v_opsi)) < 2 or v_kunci = '' or not v_opsi ? v_kunci then return jsonb_build_object('lama', true); end if;
  v_baru := coalesce(p_s->>'id', '') = '';
  if v_baru then
    if (select count(*) from public.km_soal where id_ujian = p_id_ujian and pertanyaan <> '') >= 100 then return jsonb_build_object('lama', true); end if;
    insert into public.km_soal (id_soal, id_ujian, id_mapel, urut, pertanyaan, opsi, kunci, poin)
    values ('SOAL-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)), p_id_ujian, p_id_mapel,
            coalesce((select max(urut) from public.km_soal where id_ujian = p_id_ujian), 0) + 1000000, v_q, v_opsi, v_kunci, v_poin) returning * into s;
  else
    update public.km_soal set pertanyaan = v_q, opsi = v_opsi, kunci = v_kunci, poin = v_poin where id_soal = p_s->>'id' and id_ujian = p_id_ujian returning * into s;
    if s.id_soal is null then return jsonb_build_object('lama', true); end if;
  end if;
  update public.km_materi set jumlah_soal = (select count(*) from public.km_soal where id_ujian = p_id_ujian and pertanyaan <> '') where id_materi = p_id_ujian;
  insert into public.bl_antrean (jenis, data) values ('km_tulis', jsonb_build_object('aksi', 'soal_simpan', 'baru', v_baru, 'id', s.id_soal, 'idUjian', p_id_ujian,
    'idMapel', p_id_mapel, 'pertanyaan', s.pertanyaan, 'opsi', s.opsi, 'kunci', s.kunci, 'poin', s.poin, 'oleh', c->>'nama', 'peran', c->>'peran', 'idStaf', c->>'id'));
  return jsonb_build_object('id', s.id_soal, 'pertanyaan', s.pertanyaan, 'opsi', s.opsi, 'kunci', s.kunci, 'poin', s.poin);
end $_$;


--
-- Name: km_staf_status(text, text, jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.km_staf_status(p_tanda text, p_id_mapel text, p_ids jsonb, p_status text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb := private.km_ctx(p_tanda, p_id_mapel); v_id text; m public.km_materi; v_alasan text; ok jsonb := '[]'; gg jsonb := '[]'; judul jsonb := '[]';
begin
  if c is null or p_status not in ('Draft', 'Aktif', 'Selesai') or jsonb_typeof(p_ids) <> 'array' or jsonb_array_length(p_ids) = 0 then return jsonb_build_object('lama', true); end if;
  if c->>'peran' <> 'Admin' and exists (select 1 from public.km_materi where id_materi in (select jsonb_array_elements_text(p_ids)) and terjadwal) then
    return jsonb_build_object('lama', true);
  end if;
  for v_id in select jsonb_array_elements_text(p_ids) loop
    select * into m from public.km_materi where id_materi = v_id;
    v_alasan := case when m.id_materi is null then 'Item tidak ditemukan (mungkin sudah dihapus).'
                     when m.id_mapel <> p_id_mapel then 'Item ini bukan milik mapel yang dipilih.' else '' end;
    if v_alasan = '' and p_status = 'Aktif' then
      v_alasan := case when m.jenis not in ('Materi', 'Diskusi', 'Ujian') then 'Jenis ' || m.jenis || ' tidak dikelola dari sini.'
        when btrim(m.judul) = '' then 'Judul masih kosong.'
        when m.jenis = 'Materi' and btrim(m.konten) = '' and btrim(m.youtube) = '' and btrim(m.file) = '' then 'Materi belum punya isi, tautan video, atau tautan file.'
        when m.jenis = 'Diskusi' and btrim(m.konten) = '' then 'Pertanyaan/instruksi diskusi masih kosong.'
        when m.jenis = 'Ujian' then private.km_soal_alasan(m.id_materi) else '' end;
    end if;
    if v_alasan <> '' then gg := gg || jsonb_build_object('id', v_id, 'judul', coalesce(nullif(m.judul, ''), v_id), 'alasan', v_alasan);
    else
      update public.km_materi set status = p_status where id_materi = v_id;
      ok := ok || to_jsonb(v_id); judul := judul || to_jsonb(m.jenis || ': ' || m.judul);
    end if;
  end loop;
  if jsonb_array_length(ok) > 0 then
    insert into public.bl_antrean (jenis, data) values ('km_tulis', jsonb_build_object('aksi', 'status', 'ids', ok, 'status', p_status, 'idMapel', p_id_mapel,
      'judul', judul, 'oleh', c->>'nama', 'peran', c->>'peran', 'idStaf', c->>'id'));
  end if;
  return jsonb_build_object('berhasil', ok, 'gagal', gg);
end $$;


--
-- Name: kunci_sesi_set(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.kunci_sesi_set(p_kunci text, p_rahasia text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then
    raise exception 'tidak diizinkan' using errcode = '42501';
  end if;
  if p_kunci is null or length(p_kunci) < 32 then
    raise exception 'kunci terlalu pendek' using errcode = '22023';
  end if;
  insert into private.konfig (kunci, nilai) values ('kunci_sesi', p_kunci)
  on conflict (kunci) do update set nilai = excluded.nilai;
  return true;
end;
$$;


--
-- Name: lg_aktivitas_cari(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.lg_aktivitas_cari(p_rahasia text, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare bt int := least(greatest(coalesce((p->>'batas')::int, 200), 1), 20000);
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_array(to_char(a.waktu, 'YYYY-MM-DD HH24:MI:SS'), a.peran, a.kelas, a.nama, a.aksi, a.detail, a.hasil) order by a.waktu desc, a.id desc)
    from (select * from public.lg_aktivitas x
          where (coalesce(p->>'nama_norm', '') = '' or x.nama_norm = p->>'nama_norm')
            and (coalesce(p->>'peran', '') = '' or x.peran = p->>'peran')
            and (coalesce(p->>'dari', '') = '' or x.waktu >= (p->>'dari')::date)
            and (coalesce(p->>'sampai', '') = '' or x.waktu < (p->>'sampai')::date + 1)
            and (coalesce(p->>'teks', '') = '' or x.nama ilike '%' || (p->>'teks') || '%' or x.detail ilike '%' || (p->>'teks') || '%')
          order by x.waktu desc, x.id desc limit bt) a), '[]'::jsonb);
end $$;


--
-- Name: lg_aktivitas_orang(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.lg_aktivitas_orang(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((
    with t as (select * from public.lg_aktivitas where nama_norm <> '' order by waktu desc limit 20000),
      pr as (select nama_norm, jsonb_object_agg(peran, n) h from (select nama_norm, peran, count(*) n from t where peran <> '' group by 1, 2) q group by 1),
      o as (select nama_norm, (array_agg(nama order by waktu desc))[1] nama, count(*) jumlah, to_char(max(waktu), 'YYYY-MM-DD HH24:MI:SS') terakhir from t group by 1)
    select jsonb_agg(jsonb_build_object('kunci', 'N|' || o.nama_norm, 'nama', o.nama, 'jumlah', o.jumlah, 'terakhir', o.terakhir, 'peranHit', coalesce(pr.h, '{}'::jsonb)) order by o.nama)
    from o left join pr using (nama_norm)), '[]'::jsonb);
end $$;


--
-- Name: lg_aktivitas_peran_ubah(text, text[], text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.lg_aktivitas_peran_ubah(p_rahasia text, p_nama_norm text[], p_dari text, p_ke text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.lg_aktivitas set peran = p_ke where peran = p_dari and nama_norm = any (p_nama_norm);
  get diagnostics n = row_count;
  return n;
end $$;


--
-- Name: lg_galat_baca(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.lg_galat_baca(p_rahasia text, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare bt int := least(greatest(coalesce((p->>'batas')::int, 200), 1), 20000);
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object('total', (select count(*) from public.lg_galat),
    'baris', coalesce((select jsonb_agg(jsonb_build_array(to_char(g.waktu, 'YYYY-MM-DD HH24:MI:SS'), g.sumber, g.fungsi, g.pesan, g.detail, g.versi, g.pengguna) order by g.waktu desc, g.id desc)
      from (select * from public.lg_galat x
            where (coalesce(p->>'dari', '') = '' or x.waktu >= (p->>'dari')::date)
              and (coalesce(p->>'sampai', '') = '' or x.waktu < (p->>'sampai')::date + 1)
            order by x.waktu desc, x.id desc limit bt) g), '[]'::jsonb));
end $$;


--
-- Name: lg_galat_hapus(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.lg_galat_hapus(p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  delete from public.lg_galat; get diagnostics n = row_count;
  return n;
end $$;


--
-- Name: lg_impor_reset(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.lg_impor_reset(p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int; m int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  delete from public.lg_aktivitas where impor; get diagnostics n = row_count;
  delete from public.lg_galat where impor; get diagnostics m = row_count;
  return n + m;
end $$;


--
-- Name: lg_tulis(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.lg_tulis(p_rahasia text, p jsonb) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int := 0; m int := 0; imp boolean := coalesce((p->>'impor')::boolean, false);
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.lg_aktivitas (waktu, peran, kelas, nama, aksi, detail, hasil, impor)
  select private.lg_waktu(x->>0), left(coalesce(x->>1, ''), 40), left(coalesce(x->>2, ''), 80), left(coalesce(x->>3, ''), 120),
    left(coalesce(x->>4, ''), 120), left(coalesce(x->>5, ''), 1000), case when x->>6 = 'GAGAL' then 'GAGAL' else 'OK' end, imp
  from jsonb_array_elements(coalesce(p->'a', '[]')) x;
  get diagnostics n = row_count;
  insert into public.lg_galat (waktu, sumber, fungsi, pesan, detail, versi, pengguna, impor)
  select private.lg_waktu(x->>0), left(coalesce(x->>1, ''), 40), left(coalesce(x->>2, ''), 120), left(coalesce(x->>3, ''), 1000),
    left(coalesce(x->>4, ''), 3000), left(coalesce(x->>5, ''), 40), left(coalesce(x->>6, ''), 120), imp
  from jsonb_array_elements(coalesce(p->'g', '[]')) x;
  get diagnostics m = row_count;
  if not imp and random() < 0.01 then
    delete from public.lg_aktivitas where waktu < (now() at time zone 'Asia/Jakarta') - interval '400 days';
    delete from public.lg_galat where waktu < (now() at time zone 'Asia/Jakarta') - interval '90 days';
  end if;
  return n + m;
end $$;


--
-- Name: lokasi_kirim(text, text, double precision, double precision, double precision, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.lokasi_kirim(p_tanda text, p_nama text, p_lat double precision, p_lng double precision, p_akurasi double precision, p_platform text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; kini bigint := private.ms_kini(); v_lama bigint;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or t.id_rombel is null or private.norm_nama(p_nama) <> t.kunci_nama then
    return jsonb_build_object('lama', true, 'alasan', 'tanda');
  end if;
  if p_lat is null or p_lng is null or p_lat < -90 or p_lat > 90 or p_lng < -180 or p_lng > 180 or (p_lat = 0 and p_lng = 0) then
    return jsonb_build_object('sukses', false, 'alasan', 'koordinat');
  end if;
  select ms into v_lama from public.lokasi_siswa where id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  if v_lama is not null and kini - v_lama < 15000 then return jsonb_build_object('sukses', true, 'lewat', true); end if;
  insert into public.lokasi_siswa (id_rombel, kunci_nama, nama, lat, lng, akurasi, platform, ms)
  values (t.id_rombel, t.kunci_nama, left(btrim(coalesce(p_nama, '')), 120), p_lat, p_lng, p_akurasi, left(coalesce(p_platform, ''), 20), kini)
  on conflict (id_rombel, kunci_nama) do update set nama = excluded.nama, lat = excluded.lat, lng = excluded.lng,
    akurasi = excluded.akurasi, platform = excluded.platform, ms = excluded.ms;
  -- lokasi lebih dari 7 hari tidak disimpan
  if random() < 0.02 then delete from public.lokasi_siswa where ms < kini - 7 * 86400000::bigint; end if;
  return jsonb_build_object('sukses', true);
end $$;


--
-- Name: lokasi_peta(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.lokasi_peta(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s jsonb := private.sesi(p_tanda); kini bigint := private.ms_kini();
begin
  if s is null or s->>'jenis' <> 'staf' then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  if (s->>'peran') not in ('Admin', 'Kepala Sekolah', 'Bendahara', 'Koordinator Kurikulum') then
    return jsonb_build_object('sukses', false, 'alasan', 'peran', 'pesan', 'Peta sebaran hanya untuk Admin, Kepala Sekolah, Bendahara, dan Koordinator Kurikulum.');
  end if;
  return jsonb_build_object('sukses', true, 'kini', kini, 'data', coalesce((
    select jsonb_agg(jsonb_build_object('idRombel', l.id_rombel, 'rombel', coalesce(r.nama, l.id_rombel), 'nama', l.nama,
      'lat', l.lat, 'lng', l.lng, 'akurasi', l.akurasi, 'platform', l.platform, 'umurMs', kini - l.ms) order by l.ms desc)
    from public.lokasi_siswa l left join public.m_rombel r on r.id = l.id_rombel
    where l.ms >= kini - 7 * 86400000::bigint), '[]'::jsonb));
end $$;


--
-- Name: materi_snapshot_baca(text, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.materi_snapshot_baca(p_id_mapel text, p_versi_klien bigint DEFAULT 0) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  with s as (
    select m.versi, m.berlaku_sampai, m.data,
           (m.berlaku_sampai > now()
            and m.versi >= coalesce((select p.ms from public.penanda p where p.jenis = 'dv'), 0)) as sah
      from public.materi_snapshot m
     where m.id_mapel = p_id_mapel
  )
  select coalesce(
    (select jsonb_build_object(
              'sah', s.sah,
              'versi', s.versi,
              'sama', s.sah and s.versi = coalesce(p_versi_klien, 0),
              'data', case when s.sah and s.versi <> coalesce(p_versi_klien, 0) then s.data end)
       from s),
    jsonb_build_object('sah', false));
$$;


--
-- Name: materi_snapshot_baca2(text, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.materi_snapshot_baca2(p_id_mapel text, p_versi_klien bigint DEFAULT 0) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare m public.materi_snapshot; v_sah boolean; v_segar boolean := false; v_basi boolean := false;
begin
  select * into m from public.materi_snapshot where id_mapel = p_id_mapel;
  if not found then return jsonb_build_object('sah', false); end if;
  v_sah := m.berlaku_sampai > now() and m.versi >= coalesce((select p.ms from public.penanda p where p.jenis = 'dv'), 0);
  if not v_sah then
    if (m.diubah at time zone 'Asia/Jakarta')::date <> (now() at time zone 'Asia/Jakarta')::date
       or m.diubah < now() - interval '6 hours' then
      return jsonb_build_object('sah', false);
    end if;
    v_basi := true;
    update public.materi_snapshot set klaim = now()
     where id_mapel = p_id_mapel and (klaim is null or klaim < now() - interval '60 seconds');
    v_segar := found;
  end if;
  return jsonb_build_object('sah', true, 'basi', v_basi, 'segarkan', v_segar, 'versi', m.versi,
    'sama', m.versi = coalesce(p_versi_klien, 0),
    'data', case when m.versi <> coalesce(p_versi_klien, 0) then m.data end);
end;
$$;


--
-- Name: materi_snapshot_set(text, bigint, bigint, jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.materi_snapshot_set(p_id_mapel text, p_versi bigint, p_berlaku_ms bigint, p_data jsonb, p_rahasia text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then
    raise exception 'tidak diizinkan' using errcode = '42501';
  end if;
  if p_id_mapel is null or char_length(p_id_mapel) not between 1 and 100
     or p_data is null or jsonb_typeof(p_data) <> 'array' or p_versi is null or p_berlaku_ms is null then
    raise exception 'data tidak sah' using errcode = '22023';
  end if;
  insert into public.materi_snapshot as s (id_mapel, versi, berlaku_sampai, data, diubah)
  values (p_id_mapel, p_versi, to_timestamp(p_berlaku_ms / 1000.0), p_data, now())
  on conflict (id_mapel) do update
     set versi = excluded.versi, berlaku_sampai = excluded.berlaku_sampai, data = excluded.data, diubah = now()
   where s.versi <= excluded.versi;
  return true;
end;
$$;


--
-- Name: nl_diskusi(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nl_diskusi(p_rahasia text, p_dari text DEFAULT NULL::text, p_sampai text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $_$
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
end $_$;


--
-- Name: bl_mapel_status(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bl_mapel_status(p_rahasia text, p_mapel jsonb) returns integer
  language plpgsql security definer set search_path to ''
as $$
declare n integer;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.bl_mapel m set aktif = (e ->> 'aktif')::boolean
    from jsonb_array_elements(coalesce(p_mapel, '[]')) e
   where m.id_mapel = e ->> 'id' and m.aktif is distinct from (e ->> 'aktif')::boolean;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.bl_mapel_status(text, jsonb) from public;
grant execute on function public.bl_mapel_status(text, jsonb) to anon, authenticated;


--
-- Name: nl_kotor(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nl_kotor(p_rahasia text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.nl_sinkron values ('kotor', private.ms_kini()) on conflict (tabel) do update set ms = excluded.ms;
end $$;


--
-- Name: nl_set(text, jsonb, boolean, jsonb, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nl_set(p_rahasia text, p_baris jsonb, p_selesai boolean, p_kunci jsonb, p_mulai bigint) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.nl_tampil (kunci, isi, sidik, ms)
  select e ->> 'kunci', e -> 'isi', coalesce(e ->> 'sidik', ''), private.ms_kini() from jsonb_array_elements(coalesce(p_baris, '[]')) e
  on conflict (kunci) do update set isi = excluded.isi, sidik = excluded.sidik, ms = excluded.ms;
  if p_selesai then
    if jsonb_typeof(p_kunci) = 'array' then
      delete from public.nl_tampil where kunci not in (select jsonb_array_elements_text(p_kunci));
    end if;
    insert into public.nl_sinkron values ('tampil', p_mulai) on conflict (tabel) do update set ms = excluded.ms;
  end if;
  return jsonb_array_length(coalesce(p_baris, '[]'));
end $$;


--
-- Name: nl_sidik(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nl_sidik(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select jsonb_object_agg(kunci, sidik) from public.nl_tampil), '{}'::jsonb);
end $$;


--
-- Name: nl_staf_input(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nl_staf_input(p_tanda text, p_d jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare v_staf text; kl jsonb; v jsonb; semua jsonb; it jsonb; w jsonb; s text; n numeric; v_jenis text; v_komp text;
  v_tolak jsonb := '[]'; v_isi jsonb := '[]'; v_simpan int := 0; v_ada boolean;
begin
  v_staf := private.tanda_staf(p_tanda);
  v_jenis := coalesce(p_d ->> 'jenis', '');
  if v_staf is null or jsonb_typeof(p_d) <> 'object' or v_jenis not in ('UTS', 'UAS') or jsonb_typeof(p_d -> 'nilai') <> 'array'
     or not private.nl_segar() then return jsonb_build_object('lama', true); end if;
  perform pg_advisory_xact_lock(hashtext('nl_input'));
  select isi into kl from public.nl_tampil where kunci = 'kelas:' || v_staf;
  if kl is null or not coalesce((kl -> 'peran' ->> 'input')::boolean, false) then return jsonb_build_object('lama', true); end if;
  v := private.nl_rekap(v_staf, coalesce(p_d ->> 'idRombel', ''), coalesce(p_d ->> 'kodeMapel', ''));
  select isi into semua from public.nl_tampil where kunci = 'rekap:' || coalesce(p_d ->> 'idRombel', '') || '|' || coalesce(p_d ->> 'kodeMapel', '');
  if v is null or semua is null then return jsonb_build_object('lama', true); end if;
  v_komp := lower(v_jenis);
  for it in select * from jsonb_array_elements(p_d -> 'nilai') loop
    select x into w from jsonb_array_elements(v -> 'wb') x where x ->> 'idWb' = coalesce(it ->> 'idWb', '') limit 1;
    if w is null then
      select x into w from jsonb_array_elements(semua -> 'wb') x where x ->> 'idWb' = coalesce(it ->> 'idWb', '') limit 1;
      if w is not null then v_tolak := v_tolak || to_jsonb((w ->> 'nama') || ' (siswa unit lain)'); end if;
      continue;
    end if;
    s := replace(btrim(coalesce(it ->> 'nilai', '')), ',', '.');
    if s <> '' then
      if s !~ '^\d+(\.\d+)?$' then v_tolak := v_tolak || to_jsonb((w ->> 'nama') || ' (nilai tidak sah)'); continue; end if;
      n := s::numeric;
      if n < 0 or n > 100 then v_tolak := v_tolak || to_jsonb((w ->> 'nama') || ' (nilai tidak sah)'); continue; end if;
    end if;
    v_ada := (w -> v_komp ->> 'manual') is not null;
    if v_ada or s <> '' then v_simpan := v_simpan + 1; end if;
    v_isi := v_isi || jsonb_build_object('idWb', w ->> 'idWb', 'nilai', s, 'ket', left(coalesce(it ->> 'ket', ''), 200));
  end loop;
  if jsonb_array_length(v_isi) > 0 then
    insert into public.bl_antrean (jenis, data) values ('nl_input', jsonb_build_object('idStaf', v_staf,
      'idRombel', p_d ->> 'idRombel', 'kodeMapel', p_d ->> 'kodeMapel', 'jenis', v_jenis, 'nilai', v_isi));
    insert into public.nl_sinkron values ('kotor', private.ms_kini()) on conflict (tabel) do update set ms = excluded.ms;
  end if;
  return jsonb_build_object('sukses', true, 'tersimpan', v_simpan, 'ditolak', v_tolak, 'sumber', 'supabase');
end $_$;


--
-- Name: nl_staf_kelas(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nl_staf_kelas(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_staf text; v jsonb;
begin
  v_staf := private.tanda_staf(p_tanda);
  if v_staf is null or not private.nl_segar() then return jsonb_build_object('lama', true); end if;
  select isi into v from public.nl_tampil where kunci = 'kelas:' || v_staf;
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('sumber_data', 'supabase');
end $$;


--
-- Name: nl_staf_leger(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nl_staf_leger(p_tanda text, p_q jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s jsonb := private.sesi(p_tanda); v_rombel text; v_ms bigint := private.nl_dihitung(); v_basi boolean; v jsonb;
begin
  if s is null or s ->> 'jenis' <> 'staf' or jsonb_typeof(p_q) is distinct from 'object' or v_ms is null
     or exists (select 1 from jsonb_object_keys(p_q) k where k not in ('idRombel', 'basi')) then
    return jsonb_build_object('lama', true);
  end if;
  v_basi := not private.nl_segar()
    or exists (select 1 from public.bl_antrean a where a.jenis = 'nl_input' and a.selesai is null and a.mati is null);
  if v_basi and p_q -> 'basi' is distinct from 'true'::jsonb then return jsonb_build_object('lama', true, 'alasan', 'basi'); end if;
  v_rombel := coalesce(p_q ->> 'idRombel', '');
  if not exists (select 1 from public.nl_tampil t, jsonb_array_elements(t.isi -> 'rombelRapor') r
                  where t.kunci = 'kelas:' || (s ->> 'id') and r ->> 'id' = v_rombel) then
    return jsonb_build_object('lama', true, 'alasan', 'hak');
  end if;
  select isi into v from public.nl_tampil where kunci = 'leger:' || v_rombel;
  if v is null then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  return v || jsonb_build_object('sumber_data', 'supabase', 'dihitung', v_ms, 'basi', v_basi);
end $$;


--
-- Name: nl_staf_rekap(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nl_staf_rekap(p_tanda text, p_q jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_staf text; v jsonb; v_basi boolean; v_ms bigint := private.nl_dihitung();
begin
  v_staf := private.tanda_staf(p_tanda);
  -- nilai yang baru diinput dan belum tersalin: jangan tampilkan salinan lama (tampak seperti gagal tersimpan)
  if v_staf is null or jsonb_typeof(p_q) <> 'object'
     or exists (select 1 from jsonb_object_keys(p_q) k where k not in ('idRombel', 'kodeMapel', 'basi'))
     or exists (select 1 from public.bl_antrean a where a.jenis = 'nl_input' and a.selesai is null and a.mati is null) then
    return jsonb_build_object('lama', true);
  end if;
  v_basi := not private.nl_segar();
  if v_basi and (p_q -> 'basi' is distinct from 'true'::jsonb or v_ms is null or private.sesi(p_tanda) is null) then
    return jsonb_build_object('lama', true, 'alasan', 'basi');
  end if;
  v := private.nl_rekap(v_staf, coalesce(p_q ->> 'idRombel', ''), coalesce(p_q ->> 'kodeMapel', ''));
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('sumber_data', 'supabase', 'dihitung', v_ms, 'basi', v_basi);
end $$;


--
-- Name: nl_staf_semester(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nl_staf_semester(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $_$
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
     where t.kunci ~ '^rekap:[^:]+$'
       -- v1.199.0: mapel yang baru dinonaktifkan di Enroll Mapel langsung hilang, tanpa menunggu salinan nilai dihitung ulang
       and (not exists (select 1 from public.enroll_mapel e where e.rombel = t.isi -> 'kelas' ->> 'idRombel' and e.mapel = t.isi -> 'kelas' ->> 'kodeMapel')
            or exists (select 1 from public.enroll_mapel e where e.rombel = t.isi -> 'kelas' ->> 'idRombel' and e.mapel = t.isi -> 'kelas' ->> 'kodeMapel'
                          and e.aktif and e.status = 'Disetujui'))),
  h as (
    select kelas, count(*) siswa,
           coalesce(jsonb_agg(nama order by nama) filter (where (bobot ->> 'uts')::numeric > 0 and x -> 'uts' ->> 'nilai' is null and not coalesce((x ->> 'akhirManual')::boolean, false)), '[]') uts,
           coalesce(jsonb_agg(nama order by nama) filter (where (bobot ->> 'uas')::numeric > 0 and x -> 'uas' ->> 'nilai' is null and not coalesce((x ->> 'akhirManual')::boolean, false)), '[]') uas,
           coalesce(jsonb_agg(nama order by nama) filter (where (bobot ->> 'diskusi')::numeric > 0 and x ->> 'diskusi' is null and not coalesce((x ->> 'akhirManual')::boolean, false)), '[]') diskusi,
           coalesce(jsonb_agg(nama order by nama) filter (where (x ->> 'lengkap')::boolean and not (x ->> 'tuntas')::boolean), '[]') kkm
      from w group by kelas),
  -- input nilai yang ditolak saat disalin (terakhir per siswa) dan nilainya sekarang masih kosong atau berbeda
  -- (koreksi yang hilang), kecuali sesudahnya ada input lain yang berhasil
  f as (
    select distinct on (a.data ->> 'idRombel', a.data ->> 'kodeMapel', a.data ->> 'jenis', e ->> 'idWb')
           w.kelas, a.data ->> 'jenis' jenis, a.dibuat, w.nama, e ->> 'nilai' nilai, w.x -> lower(a.data ->> 'jenis') ->> 'nilai' kini, e ->> 'idWb' wb
      from public.bl_antrean a cross join lateral jsonb_array_elements(a.data -> 'nilai') e
      join w on w.kelas ->> 'idRombel' = a.data ->> 'idRombel' and w.kelas ->> 'kodeMapel' = a.data ->> 'kodeMapel' and w.x ->> 'idWb' = e ->> 'idWb'
     where a.jenis = 'nl_input' and a.mati is not null and a.selesai is null and a.data ->> 'jenis' in ('UTS', 'UAS')
       and e ->> 'nilai' ~ '^[0-9]+([.][0-9]+)?$' and (a.dibuat at time zone 'Asia/Jakarta')::date >= (per ->> 'dari')::date
     order by a.data ->> 'idRombel', a.data ->> 'kodeMapel', a.data ->> 'jenis', e ->> 'idWb', a.dibuat desc),
  g as (
    select kelas, jenis, max(dibuat) dibuat, jsonb_agg(jsonb_build_object('nama', nama, 'nilai', nilai, 'kini', kini) order by nama) siswa
      from f where (kini is null or kini::numeric <> nilai::numeric)
       and not exists (select 1 from public.bl_antrean b cross join lateral jsonb_array_elements(b.data -> 'nilai') e
                        where b.jenis = 'nl_input' and b.selesai is not null and b.dibuat > f.dibuat and b.data ->> 'jenis' = f.jenis
                          and b.data ->> 'idRombel' = f.kelas ->> 'idRombel' and b.data ->> 'kodeMapel' = f.kelas ->> 'kodeMapel' and e ->> 'idWb' = f.wb)
     group by kelas, jenis)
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
end $_$;


--
-- Name: nt_basi_pin(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nt_basi_pin(p_kunci text, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.nt_perangkat set tanggal = '' where pin_kunci = p_kunci and p_kunci <> '' and tanggal <> '';
  get diagnostics n = row_count;
  return jsonb_build_object('ok', true, 'n', n);
end; $$;


--
-- Name: nt_basi_semua(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nt_basi_semua(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.nt_perangkat set tanggal = '' where tanggal <> '';
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: nt_bc_set(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nt_bc_set(p_baris jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  delete from public.nt_bc where true;
  insert into public.nt_bc (id, waktu, waktu_ms, berlaku_ms, judul, isi, oleh, sasaran)
  select x ->> 'id', x ->> 'waktu', (x ->> 'waktuMs')::bigint, (x ->> 'berlakuMs')::bigint, x ->> 'judul', x ->> 'isi', x ->> 'oleh', coalesce(x -> 'sasaran', '{}'::jsonb)
    from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) x where coalesce(x ->> 'id', '') <> '';
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: nt_cek(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nt_cek(p_kunci text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare d public.nt_perangkat; v_kini bigint := private.ms_kini(); v_bc jsonb; v_np jsonb; v_pesan jsonb;
  v_hari date := (now() at time zone 'Asia/Jakarta')::date; v_tgl date; v_umur int;
begin
  if length(coalesce(p_kunci, '')) < 40 then return jsonb_build_object('lama', true, 'alasan', 'kunci'); end if;
  select * into d from public.nt_perangkat where kunci_hash = private.sha256_hex(p_kunci);
  if not found then return jsonb_build_object('lama', true, 'alasan', 'perangkat'); end if;
  if d.tanggal !~ '^\d{4}-\d{2}-\d{2}$' then return jsonb_build_object('lama', true, 'alasan', 'hari'); end if;
  v_tgl := d.tanggal::date; v_umur := v_hari - v_tgl;
  if v_umur < 0 or v_umur >= 7
     or (v_umur >= 1 and ((d.jenis = 'siswa' and d.id_wb = '') or (d.jenis = 'staf' and d.peran = 'Tutor' and d.id_tutor = '')
                          or (d.pin is not null and not (d.pin ? 'tenggat'))))
  then return jsonb_build_object('lama', true, 'alasan', 'hari'); end if;
  select coalesce(jsonb_agg(jsonb_build_object('id', b.id, 'judul', b.judul, 'isi', b.isi, 'waktu', b.waktu, 'oleh', b.oleh,
           'sekali', coalesce((b.sasaran ->> 'sekali')::boolean, false)) order by b.waktu_ms desc), '[]'::jsonb) into v_bc
    from (select * from (select * from public.nt_bc where berlaku_ms > v_kini and waktu_ms >= v_kini - 7 * 86400000::bigint order by waktu_ms desc limit 30) b0
           where case when d.jenis = 'siswa' then coalesce((b0.sasaran ->> 'siswa')::boolean, false)
                        and (jsonb_array_length(coalesce(b0.sasaran -> 'rombel', '[]')) = 0 or b0.sasaran -> 'rombel' ? d.rombel)
                      when d.jenis = 'staf' then coalesce((b0.sasaran ->> 'staf')::boolean, false)
                        and (jsonb_array_length(coalesce(b0.sasaran -> 'peran', '[]')) = 0 or b0.sasaran -> 'peran' ? d.peran)
                      else false end
           order by waktu_ms desc limit 20) b;
  select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'judul', e.judul, 'isi', e.isi, 'waktu', e.waktu, 'oleh', 'TH.E-Course', 'tipe', 'event',
           'jenis', e.jenis, 'aksi', e.aksi) order by e.ms desc), '[]'::jsonb) into v_np
    from (select * from public.nt_event e0
           where e0.ms >= v_kini - 3 * 86400000::bigint
             and case e0.sasaran
                   when 'siswa' then d.jenis = 'siswa' and d.id_wb <> '' and d.id_wb = any(e0.siswa) and e0.jenis = any(d.jenis_ok)
                   when 'tutor' then d.jenis = 'staf' and d.id_tutor <> '' and d.id_tutor = any(e0.tutor) and e0.jenis = any(d.jenis_ok)
                   else d.jenis = 'staf' and e0.jenis = any(d.jenis_aktif)
                        and (d.id_pengguna = any(e0.staf) or (not e0.hanya_staf and e0.jenis = any(d.jenis_ok)))
                 end
           order by e0.ms desc limit 15) e;
  v_pesan := case when d.pin is not null then jsonb_build_array(private.nt_pin(d.pin, v_hari)) else '[]'::jsonb end || v_bc || v_np;
  return jsonb_build_object('sah', true, 'pesan', v_pesan, 'sekarangMs', v_kini, 'sumber', 'supabase');
end; $_$;


--
-- Name: nt_event_tambah(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nt_event_tambah(p_baris jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.nt_event (id, ms, waktu, jenis, sasaran, hanya_staf, judul, isi, aksi, siswa, tutor, staf)
  select x ->> 'id', (x ->> 'ms')::bigint, x ->> 'waktu', x ->> 'jenis', coalesce(x ->> 'sasaran', 'peran'), coalesce((x ->> 'hanyaStaf')::boolean, false),
         x ->> 'judul', x ->> 'isi', x ->> 'aksi',
         coalesce(array(select jsonb_array_elements_text(x -> 'siswa')), '{}'), coalesce(array(select jsonb_array_elements_text(x -> 'tutor')), '{}'),
         coalesce(array(select jsonb_array_elements_text(x -> 'staf')), '{}')
    from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) x where coalesce(x ->> 'id', '') <> ''
  on conflict (id) do nothing;
  delete from public.nt_event where ms < private.ms_kini() - 35 * 86400000::bigint;
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: nt_perangkat_hapus(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nt_perangkat_hapus(p_hash text, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  delete from public.nt_perangkat where kunci_hash = p_hash;
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: nt_perangkat_hash(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nt_perangkat_hash(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(kunci_hash) from public.nt_perangkat), '[]'::jsonb);
end; $$;


--
-- Name: nt_perangkat_set(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.nt_perangkat_set(p_baris jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.nt_perangkat as t (kunci_hash, jenis, id_pengguna, id_wb, id_tutor, rombel, peran, jenis_ok, jenis_aktif, pin, tanggal, dibuat_ms, pin_kunci)
  select x ->> 'h', x ->> 'jenis', coalesce(x ->> 'id', ''), coalesce(x ->> 'wb', ''), coalesce(x ->> 'tutor', ''), coalesce(x ->> 'rombel', ''),
         coalesce(x ->> 'peran', ''),
         coalesce(array(select jsonb_array_elements_text(x -> 'ok')), '{}'), coalesce(array(select jsonb_array_elements_text(x -> 'aktif')), '{}'),
         case when jsonb_typeof(x -> 'pin') = 'object' then x -> 'pin' end, x ->> 'tanggal', private.ms_kini(), coalesce(x ->> 'pk', '')
    from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) x where coalesce(x ->> 'h', '') <> '' and coalesce(x ->> 'jenis', '') in ('siswa', 'staf')
  on conflict (kunci_hash) do update set jenis = excluded.jenis, id_pengguna = excluded.id_pengguna, id_wb = excluded.id_wb, id_tutor = excluded.id_tutor,
    rombel = excluded.rombel, peran = excluded.peran, jenis_ok = excluded.jenis_ok, jenis_aktif = excluded.jenis_aktif, pin = excluded.pin,
    tanggal = excluded.tanggal, dibuat_ms = excluded.dibuat_ms, pin_kunci = excluded.pin_kunci;
  return jsonb_build_object('ok', true);
end; $$;


--
-- Name: ops_catat(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ops_catat(p_isi jsonb) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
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
end $_$;


--
-- Name: pdm_staf_daftar(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pdm_staf_daftar(p_tanda text, p_q jsonb) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s public.m_staf; v jsonb;
begin
  s := private.ind_staf(p_tanda);
  if s.id is null or s.peran not in ('Admin', 'Superadmin', 'Kepala Sekolah') then return jsonb_build_object('lama', true); end if;
  select isi into v from public.ind_tampil where kunci = case when p_q ->> 'status' = 'semua' then 'pdm:semua' else 'pdm:menunggu' end;
  if v is null then return jsonb_build_object('lama', true); end if;
  return v || jsonb_build_object('sumber_data', 'supabase');
end $$;


--
-- Name: pdm_staf_putus(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pdm_staf_putus(p_tanda text, p_id text, p_d jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare s public.m_staf; vm jsonb; vs jsonb; it jsonb; ubah jsonb; v_setuju boolean; v_cat text; v_rombel text := ''; v_nama_rombel text := '';
  kini text; lama constant jsonb := '{"lama": true}';
begin
  s := private.ind_staf(p_tanda);
  if s.id is null or s.peran not in ('Admin', 'Superadmin', 'Kepala Sekolah') or jsonb_typeof(p_d) <> 'object' then return lama; end if;
  perform pg_advisory_xact_lock(hashtext('ind_tulis'));
  select isi into vm from public.ind_tampil where kunci = 'pdm:menunggu';
  select isi into vs from public.ind_tampil where kunci = 'pdm:semua';
  if vm is null or not coalesce((vm ->> 'tulisSb')::boolean, false) then return lama; end if;
  select x into it from jsonb_array_elements(vm -> 'data') x where x ->> 'id' = coalesce(p_id, '') and x ->> 'status' = 'Menunggu' limit 1;
  if it is null then return lama; end if;
  v_setuju := coalesce(p_d ->> 'setuju', '') = 'true';
  v_cat := left(btrim(coalesce(p_d ->> 'catatan', '')), 300);
  if not v_setuju then
    if char_length(v_cat) < 5 then return lama; end if;
  else
    if exists (select 1 from jsonb_array_elements(coalesce(it -> 'mirip', '[]')) m where m ->> 'sumber' = 'Data Induk') then return lama; end if;
    v_rombel := btrim(coalesce(nullif(p_d ->> 'idRombel', ''), it ->> 'idRombel', ''));
    select r ->> 'nama' into v_nama_rombel from jsonb_array_elements(coalesce(vm -> 'rombel', '[]')) r where r ->> 'idRombel' = v_rombel limit 1;
    if v_rombel = '' or v_nama_rombel is null then return lama; end if;
  end if;
  kini := to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS');
  ubah := jsonb_build_object('status', case when v_setuju then 'Disetujui' else 'Ditolak' end, 'diputusOleh', s.nama, 'diputusPada', kini,
    'catatan', v_cat, 'mirip', '[]'::jsonb);
  if v_setuju then ubah := ubah || jsonb_build_object('idRombel', v_rombel, 'namaRombel', v_nama_rombel); end if;
  update public.ind_tampil set isi = jsonb_set(isi, '{data}',
    coalesce((select jsonb_agg(x) from jsonb_array_elements(isi -> 'data') x where x ->> 'id' <> p_id), '[]'::jsonb)) where kunci = 'pdm:menunggu';
  perform private.ind_tulis_tandai('pdm:menunggu');
  if vs is not null then
    update public.ind_tampil set isi = jsonb_set(isi, '{data}',
      coalesce((select jsonb_agg(case when x ->> 'id' = p_id then x || ubah else x end) from jsonb_array_elements(isi -> 'data') x), '[]'::jsonb)) where kunci = 'pdm:semua';
    perform private.ind_tulis_tandai('pdm:semua');
  end if;
  insert into public.bl_antrean (jenis, data) values ('pdm_putus', jsonb_build_object('id', p_id, 'setuju', v_setuju, 'catatan', v_cat,
    'idRombel', v_rombel, 'idStaf', s.id, 'oleh', s.nama, 'peran', s.peran));
  return jsonb_build_object('sukses', true, 'sumber', 'supabase');
end $$;


--
-- Name: penanda_baca(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.penanda_baca() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select jsonb_build_object(
    'sekarangMs', (extract(epoch from clock_timestamp()) * 1000)::bigint,
    'penanda', coalesce((select jsonb_object_agg(p.jenis, p.ms) from public.penanda p), '{}'::jsonb)
  );
$$;


--
-- Name: penanda_set(text, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.penanda_set(p_jenis text, p_ms bigint, p_rahasia text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then
    raise exception 'tidak diizinkan' using errcode = '42501';
  end if;
  if p_jenis not in ('chat', 'nv', 'bc', 'np', 'rf', 'dv') then
    raise exception 'jenis tidak dikenal' using errcode = '22023';
  end if;
  update public.penanda
     set ms = greatest(ms, coalesce(p_ms, 0)), diubah = now()
   where jenis = p_jenis;
  return true;
end;
$$;


--
-- Name: pw_aksi(text, text, text, text, text, text, text, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_aksi(p_tanda text, p_aksi text, p_slot text, p_ruang text, p_id_ujian text, p_id_rombel text, p_nama text, p_alasan text, p_menit integer) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_aksi_inti(private.tanda_staf(p_tanda), p_aksi, p_slot, p_ruang, p_id_ujian, p_id_rombel, p_nama, p_alasan, p_menit) $$;


--
-- Name: pw_ba_baca(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_ba_baca(p_tanda text, p_slot text, p_ruang text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_ba_baca_inti(private.tanda_staf(p_tanda), p_slot, p_ruang) $$;


--
-- Name: pw_ba_baca2(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_ba_baca2(p_tanda text, p_slot text, p_kelompok text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_ba_baca2_inti(private.tanda_staf(p_tanda), p_slot, p_kelompok) $$;


--
-- Name: pw_ba_simpan(text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_ba_simpan(p_tanda text, p_slot text, p_ruang text, p_keterangan text, p_ttd text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_ba_simpan_inti(private.tanda_staf(p_tanda), p_slot, p_ruang, p_keterangan, p_ttd) $$;


--
-- Name: pw_ba_simpan2(text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_ba_simpan2(p_tanda text, p_slot text, p_kelompok text, p_keterangan text, p_ttd text) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_ba_simpan2_inti(private.tanda_staf(p_tanda), p_slot, p_kelompok, p_keterangan, p_ttd) $$;


--
-- Name: pw_hadir_set(jsonb, text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_hadir_set(p_hadir jsonb, p_rahasia text, p_aktif boolean DEFAULT NULL::boolean) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_aktif is not null then
    insert into public.pw_meta (k, ms) values ('absen_pw', case when p_aktif then private.ms_kini() else 0 end) on conflict (k) do update set ms = excluded.ms;
  end if;
  if jsonb_typeof(p_hadir) = 'array' then
    insert into public.pw_hadir (slot, id_pengawas, jam, ms)
    select e->>'slot', e->>'id', coalesce(e->>'jam', ''), private.ms_kini()
      from jsonb_array_elements(p_hadir) e where coalesce(e->>'slot', '') <> '' and coalesce(e->>'id', '') <> ''
    on conflict (slot, id_pengawas) do update set jam = excluded.jam;
    get diagnostics n = row_count;
  end if;
  delete from public.pw_hadir where ms < private.ms_kini() - 14 * 86400000::bigint;
  return n;
end $$;


--
-- Name: pw_kerangka_set(jsonb, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_kerangka_set(p_kerangka jsonb, p_basi_masa text, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_now bigint := private.ms_kini(); e jsonb; v_m text;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if coalesce(p_basi_masa, '') <> '' then
    update public.pw_kerangka set ms = 0 where masa = p_basi_masa;
  end if;
  if jsonb_typeof(p_kerangka) = 'array' then
    delete from public.pw_kerangka where not (masa in (select x->>'masa' from jsonb_array_elements(p_kerangka) x));
    for e in select * from jsonb_array_elements(p_kerangka) loop
      v_m := e->>'masa';
      insert into public.pw_kerangka (masa, data, ms) values (v_m, e->'data', v_now)
      on conflict (masa) do update set data = excluded.data, ms = excluded.ms;
      if private.pw_penugasan_tertunda(v_m) then
        perform private.pw_penugasan_terapkan(v_m);   -- simpanan Supabase belum tersalin: jangan ditimpa spreadsheet
      else
        delete from public.pw_penugasan where masa = v_m;
        insert into public.pw_penugasan (masa, slot, rombel, ruang, id_pengawas, nama_pengawas)
        select v_m, coalesce(t->>'slot', '*'), t->>'rombel', coalesce(t->>'ruang', ''), coalesce(t->>'idPengawas', ''), coalesce(t->>'namaPengawas', '')
          from jsonb_array_elements(coalesce(e->'tugas', '[]'::jsonb)) t where coalesce(t->>'rombel', '') <> ''
        on conflict (masa, slot, rombel) do nothing;
      end if;
    end loop;
  end if;
  return 1;
end $$;


--
-- Name: pw_pantau(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_pantau(p_tanda text, p_slot text, p_ruang text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_pantau_inti(private.tanda_staf(p_tanda), p_slot, p_ruang) $$;


--
-- Name: pw_pantau2(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_pantau2(p_tanda text, p_slot text, p_kelompok text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_pantau2_inti(private.tanda_staf(p_tanda), p_slot, p_kelompok) $$;


--
-- Name: pw_penugasan_baca(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_penugasan_baca(p_tanda text, p_masa text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_penugasan_baca_inti(private.tanda_staf(p_tanda), p_masa) $$;


--
-- Name: pw_penugasan_simpan(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_penugasan_simpan(p_tanda text, p_masa text, p_tugas jsonb) RETURNS jsonb
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_penugasan_simpan_inti(private.tanda_staf(p_tanda), p_masa, p_tugas) $$;


--
-- Name: pw_set(jsonb, text[], boolean, jsonb, jsonb, jsonb, boolean, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_set(p_ruang jsonb, p_masa text[], p_penuh boolean, p_staf jsonb, p_log jsonb, p_ba jsonb, p_basi boolean, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_now bigint := private.ms_kini();
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if coalesce(p_basi, false) then
    insert into public.pw_meta (k, ms) values ('ruang', 0) on conflict (k) do update set ms = 0;
  end if;
  if jsonb_typeof(p_ruang) = 'array' then
    if coalesce(p_penuh, false) then delete from public.pw_ruang where true;
    elsif p_masa is not null then delete from public.pw_ruang where masa = any (p_masa); end if;
    insert into public.pw_ruang (slot, ruang, masa, id_pengawas, tanggal, data, ms)
    select e->>'slot', e->>'ruang', e->>'masa', coalesce(e->>'idPengawas', ''), e->>'tanggal', e->'data', v_now
      from jsonb_array_elements(p_ruang) e
    on conflict (slot, ruang) do update set masa = excluded.masa, id_pengawas = excluded.id_pengawas, tanggal = excluded.tanggal, data = excluded.data, ms = excluded.ms;
    insert into public.pw_meta (k, ms) values ('ruang', v_now) on conflict (k) do update set ms = excluded.ms;
  end if;
  if jsonb_typeof(p_staf) = 'array' then
    delete from public.pw_staf where true;
    insert into public.pw_staf (id_staf, kelola, pimpinan, nama, peran, label)
    select e->>'id', coalesce((e->>'kelola')::boolean, false), coalesce((e->>'pimpinan')::boolean, false), coalesce(e->>'nama', ''), coalesce(e->>'peran', ''),
           coalesce(nullif(e->>'label', ''), e->>'peran', '')
      from jsonb_array_elements(p_staf) e
    on conflict (id_staf) do nothing;
  end if;
  if jsonb_typeof(p_log) = 'array' then
    insert into public.pw_log (kunci, id_ujian, id_rombel, kunci_nama, waktu, jenis, detail, oleh)
    select e->>'kunci', e->>'u', e->>'r', e->>'k', e->>'waktu', coalesce(e->>'jenis', ''), coalesce(e->>'detail', ''), coalesce(e->>'oleh', '')
      from jsonb_array_elements(p_log) e where coalesce(e->>'kunci', '') <> ''
    on conflict (kunci) do nothing;
  end if;
  if jsonb_typeof(p_ba) = 'array' then
    insert into public.pw_ba (slot, ruang, waktu, id_pengawas, pengawas, keterangan, ttd)
    select e->>'slot', e->>'ruang', coalesce(e->>'waktu', ''), coalesce(e->>'idPengawas', ''), coalesce(e->>'pengawas', ''), coalesce(e->>'keterangan', ''), coalesce(e->>'ttd', '')
      from jsonb_array_elements(p_ba) e
    on conflict (slot, ruang) do update set waktu = excluded.waktu,
      id_pengawas = case when excluded.id_pengawas <> '' then excluded.id_pengawas else public.pw_ba.id_pengawas end,
      pengawas = case when excluded.pengawas <> '' then excluded.pengawas else public.pw_ba.pengawas end,
      keterangan = case when excluded.keterangan <> '' then excluded.keterangan else public.pw_ba.keterangan end,
      ttd = case when excluded.ttd <> '' then excluded.ttd else public.pw_ba.ttd end;
  end if;
  delete from public.pw_ruang where tanggal < to_char((now() at time zone 'Asia/Jakarta')::date - 14, 'YYYY-MM-DD');
  return 1;
end; $$;


--
-- Name: pw_tugas(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_tugas(p_tanda text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_tugas_inti(private.tanda_staf(p_tanda)) $$;


--
-- Name: pw_tugas2(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.pw_tugas2(p_tanda text) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
  select private.pw_tugas2_inti(private.tanda_staf(p_tanda)) $$;


--
-- Name: rf_aturan_baca(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rf_aturan_baca(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.pw_staf;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = v_id;
  if st.id_staf is null then return jsonb_build_object('lama', true); end if;
  return jsonb_build_object('bonusPersen', private.rf_angka('bonusPersen', 10), 'bolehUbah', st.peran in ('Admin', 'Superadmin'),
    'diubahOleh', (select oleh from public.rf_aturan where k = 'bonusPersen'), 'sumber', 'supabase');
end $$;


--
-- Name: rf_aturan_simpan(text, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rf_aturan_simpan(p_tanda text, p_persen numeric) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.pw_staf;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = v_id;
  if st.id_staf is null then return jsonb_build_object('lama', true); end if;
  if st.peran not in ('Admin', 'Superadmin') then return jsonb_build_object('galat', 'Bonus referral hanya dapat diubah Admin.'); end if;
  if p_persen is null or p_persen < 0 or p_persen > 100 then return jsonb_build_object('galat', 'Bonus biaya pendidikan 0–100%.'); end if;
  insert into public.rf_aturan (k, v, diubah_ms, oleh) values ('bonusPersen', to_jsonb(round(p_persen, 2)), private.ms_kini(), st.nama)
  on conflict (k) do update set v = excluded.v, diubah_ms = excluded.diubah_ms, oleh = excluded.oleh;
  return jsonb_build_object('sukses', true, 'bonusPersen', round(p_persen, 2), 'bolehUbah', true, 'diubahOleh', st.nama, 'sumber', 'supabase');
end $$;


--
-- Name: rf_kredit_ambil(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rf_kredit_ambil(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  perform private.rf_hitung_semua();
  return jsonb_build_object('ok', true, 'kredit', private.rf_antre(), 'bonusPersen', private.rf_angka('bonusPersen', 10));
end $$;


--
-- Name: rf_kredit_selesai(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rf_kredit_selesai(p_id jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.rf_kredit set status = 'selesai', ms_selesai = private.ms_kini()
    where status = 'antre' and id in (select jsonb_array_elements_text(coalesce(p_id, '[]'::jsonb)));
  get diagnostics n = row_count;
  return jsonb_build_object('ok', true, 'n', n);
end $$;


--
-- Name: rf_persen(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rf_persen(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object('bonusPersen', private.rf_angka('bonusPersen', 10));
end $$;


--
-- Name: rf_set(jsonb, jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rf_set(p_baris jsonb, p_aturan jsonb, p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare x jsonb; v_k text; n int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_aturan is not null and jsonb_typeof(p_aturan) = 'object' then
    foreach v_k in array array['cashback', 'resmiDaftar'] loop
      if jsonb_typeof(p_aturan -> v_k) = 'number' then
        insert into public.rf_aturan as a (k, v, diubah_ms, oleh) values (v_k, p_aturan -> v_k, private.ms_kini(), 'Apps Script')
        on conflict on constraint rf_aturan_pkey do update set v = excluded.v, diubah_ms = excluded.diubah_ms, oleh = excluded.oleh where a.v is distinct from excluded.v;
      end if;
    end loop;
  end if;
  for x in select * from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) loop
    if coalesce(x ->> 'id', '') = '' or coalesce(x ->> 'promotorKunci', '') = '' then continue; end if;
    insert into public.rf_daftar as t (id, promotor_kunci, promotor_nama, nama, program, paket, id_wb, tag_daftar, tag_didik, biaya_daftar, biaya_didik,
      bawaan_didik, wajib, lama_daftar, lama_didik, lapor_daftar, lapor_didik, dibuat_ms, diubah_ms)
    values (x ->> 'id', x ->> 'promotorKunci', x ->> 'promotorNama', x ->> 'nama', x ->> 'program', x ->> 'paket', x ->> 'idWb', x ->> 'tagDaftar', x ->> 'tagDidik',
      coalesce((x ->> 'biayaDaftar')::numeric, 0), coalesce((x ->> 'biayaDidik')::numeric, 0), coalesce((x ->> 'bawaanDidik')::numeric, 0),
      coalesce((x ->> 'wajib')::boolean, false), coalesce((x ->> 'lamaDaftar')::boolean, false), coalesce((x ->> 'lamaDidik')::boolean, false),
      coalesce((x ->> 'laporDaftar')::numeric, 0), coalesce((x ->> 'laporDidik')::numeric, 0), private.ms_kini(), private.ms_kini())
    on conflict on constraint rf_daftar_pkey do update set promotor_kunci = excluded.promotor_kunci, promotor_nama = excluded.promotor_nama, nama = excluded.nama,
      program = excluded.program, paket = excluded.paket, id_wb = excluded.id_wb, tag_daftar = excluded.tag_daftar, tag_didik = excluded.tag_didik,
      biaya_daftar = excluded.biaya_daftar, biaya_didik = excluded.biaya_didik,
      bawaan_didik = case when exists (select 1 from public.rf_kredit r where r.id_daftar = t.id and r.komponen in ('persen_didik', 'selisih_didik'))
        then t.bawaan_didik else excluded.bawaan_didik end,
      wajib = excluded.wajib,
      lapor_daftar = greatest(t.lapor_daftar, excluded.lapor_daftar), lapor_didik = greatest(t.lapor_didik, excluded.lapor_didik),
      diubah_ms = excluded.diubah_ms;
    n := n + private.rf_hitung(x ->> 'id');
  end loop;
  return jsonb_build_object('ok', true, 'baru', n, 'kredit', private.rf_antre());
end $$;


--
-- Name: riwayat_baca(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.riwayat_baca(p_id_mapel text, p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare v_k text := private.tanda_siswa(p_tanda); v_now bigint := private.ms_kini(); v_data jsonb; v_buka jsonb;
begin
  if v_k is null then return jsonb_build_object('sah', false, 'alasan', 'tanda'); end if;
  if not exists (select 1 from private.konfig where kunci = 'bl_sinkron_ms') then
    return jsonb_build_object('sah', false, 'alasan', 'belum_sinkron');
  end if;
  select coalesce(jsonb_object_agg(x.k, x.v), '{}'::jsonb) into v_data from (
    select j.id_materi as k,
      jsonb_build_object('jawaban', j.jawaban,
        'nilai', case when tb.id_materi is not null and j.nilai <> '' then '**' else j.nilai end,
        'waktu', coalesce(private.waktu_teks(j.waktu_kirim), ''),
        'waktuMs', coalesce((extract(epoch from j.waktu_kirim) * 1000)::bigint, 0))
      || case when j.nilai <> '' then jsonb_build_object('komentar', j.komentar, 'penilai', j.penilai, 'waktuNilai', j.waktu_dinilai) else '{}'::jsonb end
      || case when tb.id_materi is not null and j.nilai <> '' then jsonb_build_object('tertahan', true) else '{}'::jsonb end as v
    from public.bl_jawaban j
    left join public.bl_tahan tb on tb.id_mapel = j.id_mapel and tb.kunci_nama = j.kunci_nama and tb.id_materi = j.id_materi
    where j.id_mapel = p_id_mapel and j.kunci_nama = v_k
    union all
    select 'ABS|' || a.smt || '|' || a.n,
      jsonb_build_object('jawaban', a.status, 'nilai', '', 'waktu', a.waktu,
        'waktuMs', case when a.waktu ~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$' then (extract(epoch from (a.waktu::timestamp at time zone 'Asia/Jakarta')) * 1000)::bigint else 0 end,
        'catatan', a.catatan)
    from public.bl_absensi a where a.id_mapel = p_id_mapel and a.kunci_nama = v_k
  ) x;
  select coalesce(jsonb_object_agg(s.sesi, true), '{}'::jsonb) into v_buka from (
    select sesi from public.buka_siswa where id_mapel = p_id_mapel and kunci_nama = v_k and berlaku_ms > v_now
    union
    select sesi from public.buka_massal where id_mapel = p_id_mapel and v_now between dari_ms and sampai_ms
  ) s;
  return jsonb_build_object('sah', true, 'data', v_data || jsonb_build_object('__buka', v_buka, '__sekarang', v_now));
end;
$_$;


--
-- Name: riwayat_set(jsonb, boolean, bigint, jsonb, jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.riwayat_set(p_baris jsonb, p_penuh boolean, p_dihitung_ms bigint, p_buka jsonb, p_massal jsonb, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  v_n integer := 0;
begin
  if not private.rahasia_sah(p_rahasia) then
    raise exception 'tidak diizinkan' using errcode = '42501';
  end if;

  insert into public.riwayat_siswa as r (id_mapel, kunci_nama, data, dihitung_ms)
  select x->>'m', x->>'k', coalesce(x->'d', '{}'::jsonb), p_dihitung_ms
    from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) x
   where coalesce(x->>'m', '') <> '' and coalesce(x->>'k', '') <> ''
  on conflict (id_mapel, kunci_nama) do update
     set data = excluded.data, dihitung_ms = excluded.dihitung_ms
   where r.dihitung_ms <= excluded.dihitung_ms;
  get diagnostics v_n = row_count;

  if p_penuh then
    delete from public.riwayat_siswa where dihitung_ms < p_dihitung_ms;
  end if;

  if jsonb_typeof(p_buka) = 'array' then
    delete from public.buka_siswa where true;
    insert into public.buka_siswa (id_mapel, kunci_nama, sesi, berlaku_ms)
    select x->>'m', x->>'k', x->>'s', (x->>'b')::bigint
      from jsonb_array_elements(p_buka) x;
  end if;

  if jsonb_typeof(p_massal) = 'array' then
    delete from public.buka_massal where true;
    insert into public.buka_massal (id_mapel, sesi, dari_ms, sampai_ms)
    select x->>'m', x->>'s', (x->>'d')::bigint, (x->>'z')::bigint
      from jsonb_array_elements(p_massal) x;
  end if;

  if p_penuh then
    insert into private.konfig (kunci, nilai) values ('riwayat_sinkron_ms', p_dihitung_ms::text)
    on conflict (kunci) do update set nilai = excluded.nilai;
  end if;
  return v_n;
end;
$$;


--
-- Name: rls_auto_enable(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.rls_auto_enable() RETURNS event_trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'pg_catalog'
    AS $$
DECLARE
  cmd record;
  tbl name;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        SELECT c.relname INTO tbl FROM pg_catalog.pg_class c WHERE c.oid = cmd.objid;
        EXECUTE format('alter table if exists %I.%I enable row level security', cmd.schema_name, tbl);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$$;


--
-- Name: ruang_ada_baru(text, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ruang_ada_baru(p_tanda text, p_sejak bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; v_nama text;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or coalesce(p_sejak, 0) <= 0 then return jsonb_build_object('lama', true); end if;
  select nama into v_nama from public.bl_siswa where id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  if v_nama is null then return jsonb_build_object('lama', true); end if;
  return jsonb_build_object('baru', exists (
    select 1 from public.ruang_pesan p
     where p.ms > p_sejak and p.nama <> v_nama
       and (p.ruang = t.id_rombel or p.ruang in (select 'MAPEL:' || m.id_mapel from public.bl_mapel m where m.id_rombel = t.id_rombel))));
end;
$$;


--
-- Name: ruang_ada_baru_staf(text, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ruang_ada_baru_staf(p_tanda text, p_sejak bigint) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); v_nama text;
begin
  if v_id is null or coalesce(p_sejak, 0) <= 0 then return jsonb_build_object('lama', true); end if;
  select nama into v_nama from public.bl_staf where id_pengguna = v_id;
  if coalesce(v_nama, '') = '' then return jsonb_build_object('lama', true); end if;
  return jsonb_build_object('baru', exists (
    select 1 from public.ruang_pesan p
     where p.ms > p_sejak and p.nama <> v_nama
       and (p.ruang = 'STAF' or p.ruang in (select 'MAPEL:' || i.id_mapel from public.bl_izin i where i.id_pengguna = v_id))));
end;
$$;


--
-- Name: ruang_detak(text, text, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ruang_detak(p_tanda text, p_kunci text, p_sejak bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; v_nama text; v_ruang text; k text := coalesce(nullif(trim(p_kunci), ''), 'ROMBEL');
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or coalesce(p_sejak, 0) <= 0 then return jsonb_build_object('lama', true); end if;
  select nama into v_nama from public.bl_siswa where id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  if v_nama is null then return jsonb_build_object('lama', true); end if;
  if k = 'ROMBEL' then v_ruang := t.id_rombel;
  elsif k like 'MAPEL:%' and exists (select 1 from public.bl_mapel where id_mapel = substr(k, 7) and id_rombel = t.id_rombel) then v_ruang := k;
  else return jsonb_build_object('lama', true); end if;
  return private.ruang_detak_inti(v_ruang, v_nama, 'Siswa', p_sejak);
end;
$$;


--
-- Name: ruang_detak_staf(text, text, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ruang_detak_staf(p_tanda text, p_kunci text, p_sejak bigint) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); s public.bl_staf; k text := trim(coalesce(p_kunci, ''));
begin
  if v_id is null or coalesce(p_sejak, 0) <= 0 then return jsonb_build_object('lama', true); end if;
  select * into s from public.bl_staf where id_pengguna = v_id;
  if not found or s.nama = '' then return jsonb_build_object('lama', true); end if;
  if k = 'STAF' or (k like 'MAPEL:%' and exists (select 1 from public.bl_izin where id_pengguna = v_id and id_mapel = substr(k, 7))) then
    return private.ruang_detak_inti(k, s.nama, coalesce(nullif(s.peran, ''), 'Tutor'), p_sejak);
  end if;
  return jsonb_build_object('lama', true);
end;
$$;


--
-- Name: ruang_pesan_tambah(text, text, text, text, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ruang_pesan_tambah(p_rahasia text, p_ruang text, p_nama text, p_pesan text, p_ms bigint, p_peran text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.ruang_pesan (ruang, nama, pesan, ms, peran)
    values (p_ruang, p_nama, left(coalesce(p_pesan, ''), 500), p_ms, coalesce(nullif(p_peran, ''), 'Siswa'));
  delete from public.ruang_pesan where ms < private.ms_kini() - 3 * 86400000;
  delete from public.ruang_hadir where ms < private.ms_kini() - 86400000;
  return true;
end;
$$;


--
-- Name: si_baca(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_baca(p_tanda text, p_nama text, p_id_materi text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; x public.si_sesi; h public.si_hasil;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  x := private.si_untuk(t.id_rombel, p_id_materi);
  if x.id_materi is null then return jsonb_build_object('ada', false); end if;
  select * into h from public.si_hasil where id_rombel = t.id_rombel and id_materi = p_id_materi and kunci_nama = t.kunci_nama;
  return jsonb_build_object('ada', true, 'isi', x.terbit - 'tutor', 'versi', x.versi, 'keadaan', coalesce(h.keadaan, '{}'::jsonb),
    'maju', coalesce(h.maju, 0), 'versiKeadaan', coalesce(h.versi, 0), 'selesai', h.selesai is not null);
end $$;


--
-- Name: si_diskusi(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_diskusi(p_tanda text, p_nama text, p_id_materi text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; m public.bl_materi; v_id text; x public.si_sesi; h public.si_hasil;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  select * into m from public.bl_materi where id_materi = p_id_materi and jenis = 'Diskusi';
  if not found then return jsonb_build_object('ringan', false); end if;
  v_id := private.si_diskusi_ringan(t.id_rombel, t.kunci_nama, m);
  if v_id is null then return jsonb_build_object('ringan', false); end if;
  select * into x from public.si_sesi where id_materi = v_id;
  select * into h from public.si_hasil where id_rombel = t.id_rombel and id_materi = v_id and kunci_nama = t.kunci_nama;
  return jsonb_build_object('ringan', true, 'minKata', 50, 'isi', x.terbit - 'tutor', 'keadaan', h.keadaan);
end $$;


--
-- Name: si_gambar_baca(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_gambar_baca(p_id text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare d bytea;
begin
  select data into d from public.si_gambar where id = p_id;
  if d is null then return jsonb_build_object('ada', false); end if;
  perform set_config('response.headers', '[{"Cache-Control": "public, max-age=31536000, immutable"}]', true);
  return jsonb_build_object('ada', true, 'b64', translate(encode(d, 'base64'), E'\n', ''));
end $$;


--
-- Name: si_simpan(text, text, text, integer, integer, jsonb, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_simpan(p_tanda text, p_nama text, p_id_materi text, p_versi integer, p_maju integer, p_keadaan jsonb, p_selesai boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare t record; x public.si_sesi; v_maju int := greatest(0, least(coalesce(p_maju, 0), 6)); v_ubah int;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  if jsonb_typeof(p_keadaan) is distinct from 'object' or octet_length(p_keadaan::text) > 20000 then return jsonb_build_object('sukses', false, 'pesan', 'Jawaban terlalu panjang.'); end if;
  x := private.si_untuk(t.id_rombel, p_id_materi);
  if x.id_materi is null then return jsonb_build_object('sukses', false, 'pesan', 'Sesi interaktif ini sedang ditutup.'); end if;
  if coalesce(p_versi, 0) <> x.versi then return jsonb_build_object('sukses', false, 'usang', true, 'pesan', 'Isi sesi ini baru diperbarui tutor.'); end if;
  insert into public.si_hasil as h (id_rombel, id_materi, kunci_nama, id_mapel, nama, versi, maju, keadaan, selesai)
  values (t.id_rombel, p_id_materi, t.kunci_nama, x.id_mapel, left(btrim(p_nama), 120), x.versi, v_maju, p_keadaan, case when p_selesai and v_maju = 6 then now() end)
  on conflict (id_rombel, id_materi, kunci_nama) do update
    set maju = excluded.maju, keadaan = excluded.keadaan, versi = excluded.versi, nama = excluded.nama, diubah = now(), selesai = coalesce(h.selesai, excluded.selesai)
    where excluded.maju >= h.maju or excluded.versi > h.versi;
  get diagnostics v_ubah = row_count;
  return jsonb_build_object('sukses', true, 'lewat', v_ubah = 0);
end $$;


--
-- Name: si_siswa_daftar(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_siswa_daftar(p_tanda text, p_nama text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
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


--
-- Name: si_staf_baca(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_staf_baca(p_tanda text, p_id_mapel text, p_id_materi text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel); x public.si_sesi;
begin
  if h is null then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  select * into x from public.si_sesi where id_materi = p_id_materi and id_mapel = p_id_mapel;
  return jsonb_build_object('ada', x.id_materi is not null, 'draf', x.draf, 'terbit', x.terbit, 'ubahKe', coalesce(x.ubah, 0), 'versi', coalesce(x.versi, 0),
    'oleh', coalesce(x.oleh, ''), 'penerbit', coalesce(x.penerbit, ''), 'atur', h -> 'atur', 'ubah', h -> 'ubah',
    'aktif', coalesce((select aktif from public.si_sakelar where id_mapel = p_id_mapel), false));
end $$;


--
-- Name: si_staf_daftar(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_staf_daftar(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel);
begin
  if h is null then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  return jsonb_build_object('aktif', coalesce((select aktif from public.si_sakelar where id_mapel = p_id_mapel), false), 'atur', h -> 'atur', 'ubah', h -> 'ubah',
    'sesi', coalesce((select jsonb_object_agg(id_materi, case when terbit is null then 'Draf' when terbit <> draf then 'Ada perubahan' else 'Terbit' end)
                        from public.si_sesi where id_mapel = p_id_mapel), '{}'::jsonb),
    'tanya', coalesce((select jsonb_object_agg(q.id_materi, q.t) from (select m.id_materi, private.si_tanya(m) t from public.bl_materi m
                         where m.id_mapel = p_id_mapel and m.jenis = 'Diskusi') q where q.t <> ''), '{}'::jsonb));
end $$;


--
-- Name: si_staf_gambar(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_staf_gambar(p_tanda text, p_id_mapel text, p_b64 text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel); d bytea; v_id text; v_pakai bigint;
begin
  if h is null or not (h ->> 'ubah')::boolean then return jsonb_build_object('sukses', false, 'pesan', 'Hanya tutor pengampu dan penyusun materi yang dapat mengunggah gambar sesi ini.'); end if;
  if length(coalesce(p_b64, '')) > 170000 then return jsonb_build_object('sukses', false, 'pesan', 'Gambar terlalu besar.'); end if;
  begin
    d := decode(coalesce(p_b64, ''), 'base64');
  exception when others then d := null;
  end;
  if d is null or substring(d from 1 for 3) <> '\xffd8ff'::bytea then return jsonb_build_object('sukses', false, 'pesan', 'Gambar tidak terbaca.'); end if;
  -- Gambar yang tidak lagi dipakai draf maupun isi terbit dibuang; dua hari memberi waktu bagi penyunting yang belum menyimpan.
  delete from public.si_gambar g where g.diubah < now() - interval '2 days'
    and not exists (select 1 from public.si_sesi s where 'u:' || g.id in (s.draf ->> 'gambar', s.terbit ->> 'gambar'));
  v_id := md5(d);
  if not exists (select 1 from public.si_gambar where id = v_id) then
    select coalesce(sum(octet_length(data)), 0) into v_pakai from public.si_gambar;
    if v_pakai + octet_length(d) > 150 * 1048576::bigint or pg_database_size(current_database()) > 400 * 1048576::bigint then
      return jsonb_build_object('sukses', false, 'penuh', true, 'pesan', 'Ruang penyimpanan gambar sudah penuh. Hubungi Admin.'); end if;
  end if;
  insert into public.si_gambar (id, id_mapel, data, oleh) values (v_id, p_id_mapel, d, h ->> 'nama') on conflict (id) do update set diubah = now();
  return jsonb_build_object('sukses', true, 'id', v_id);
end $$;


--
-- Name: si_staf_hasil(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_staf_hasil(p_tanda text, p_id_mapel text, p_id_materi text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if private.si_hak(p_tanda, p_id_mapel) is null then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  return jsonb_build_object('isi', (select coalesce(terbit, draf) from public.si_sesi where id_materi = p_id_materi and id_mapel = p_id_mapel),
    'siswa', coalesce((select jsonb_agg(jsonb_build_object('nama', s.nama, 'mulai', h.kunci_nama is not null, 'maju', coalesce(h.maju, 0), 'selesai', h.selesai is not null,
        'keadaan', coalesce(h.keadaan, '{}'::jsonb), 'waktu', coalesce(to_char(h.diubah at time zone 'Asia/Jakarta', 'DD-MM-YYYY HH24:MI'), '')) order by s.nama)
      from (select distinct on (w.kunci_nama) w.* from public.bl_siswa w join public.bl_mapel mp on mp.id_rombel = w.id_rombel and mp.id_mapel = p_id_mapel where btrim(w.nama) <> '') s
      left join public.si_hasil h on h.id_rombel = s.id_rombel and h.kunci_nama = s.kunci_nama and h.id_materi = p_id_materi), '[]'::jsonb));
end $$;


--
-- Name: si_staf_sakelar(text, text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_staf_sakelar(p_tanda text, p_id_mapel text, p_aktif boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel);
begin
  if h is null or not (h ->> 'atur')::boolean then return jsonb_build_object('sukses', false, 'pesan', 'Hanya Admin, Kepala Sekolah, dan Koordinator Kurikulum yang dapat mengubah sakelar ini.'); end if;
  insert into public.si_sakelar (id_mapel, aktif, oleh) values (p_id_mapel, coalesce(p_aktif, false), h ->> 'nama')
  on conflict (id_mapel) do update set aktif = excluded.aktif, oleh = excluded.oleh, diubah = now();
  return jsonb_build_object('sukses', true, 'aktif', coalesce(p_aktif, false));
end $$;


--
-- Name: si_staf_simpan(text, text, text, jsonb, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_staf_simpan(p_tanda text, p_id_mapel text, p_id_materi text, p_isi jsonb, p_ubah_ke integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel); g text; v int;
begin
  if h is null or not (h ->> 'ubah')::boolean then return jsonb_build_object('sukses', false, 'pesan', 'Hanya tutor pengampu dan penyusun materi yang dapat mengubah sesi ini.'); end if;
  if not exists (select 1 from public.km_materi where id_materi = p_id_materi and id_mapel = p_id_mapel and jenis = 'Materi') then
    return jsonb_build_object('sukses', false, 'pesan', 'Materi tidak ditemukan pada mata pelajaran ini.'); end if;
  g := private.si_periksa(p_isi);
  if g <> '' then return jsonb_build_object('sukses', false, 'pesan', g); end if;
  if coalesce(p_ubah_ke, 0) = 0 then
    insert into public.si_sesi (id_materi, id_mapel, draf, oleh) values (p_id_materi, p_id_mapel, p_isi, h ->> 'nama') on conflict do nothing returning ubah into v;
  else
    update public.si_sesi set draf = p_isi, oleh = h ->> 'nama', diubah = now(), ubah = ubah + 1
     where id_materi = p_id_materi and id_mapel = p_id_mapel and ubah = p_ubah_ke returning ubah into v;
  end if;
  if v is null then return jsonb_build_object('sukses', false, 'usang', true, 'pesan', 'Sesi ini baru saja diubah orang lain. Muat ulang agar perubahannya tidak tertimpa.'); end if;
  return jsonb_build_object('sukses', true, 'ubahKe', v);
end $$;


--
-- Name: si_staf_terbit(text, text, text, boolean, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_staf_terbit(p_tanda text, p_id_mapel text, p_id_materi text, p_terbit boolean, p_ubah_ke integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel); v int;
begin
  if h is null or not (h ->> 'ubah')::boolean then return jsonb_build_object('sukses', false, 'pesan', 'Hanya tutor pengampu dan penyusun materi yang dapat menerbitkan sesi ini.'); end if;
  update public.si_sesi set terbit = case when p_terbit then draf end, versi = case when p_terbit and terbit is distinct from draf then versi + 1 else versi end,
      penerbit = h ->> 'nama', waktu_terbit = now()
   where id_materi = p_id_materi and id_mapel = p_id_mapel and ubah = p_ubah_ke returning versi into v;
  if v is null then return jsonb_build_object('sukses', false, 'usang', true, 'pesan', 'Sesi ini baru saja diubah orang lain. Muat ulang dan periksa dulu isinya.'); end if;
  return jsonb_build_object('sukses', true, 'versi', v);
end $$;


--
-- Name: si_tanya_diskusi(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.si_tanya_diskusi(p_id_materi text, p_rahasia text) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select private.si_tanya(m) from public.bl_materi m where m.id_materi = p_id_materi and m.jenis = 'Diskusi'), '');
end $$;


--
-- Name: siswa_kred_sinkron(text, jsonb, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.siswa_kred_sinkron(p_rahasia text, p_daftar jsonb, p_pemeliharaan boolean) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  delete from private.siswa_kred where true;
  insert into private.siswa_kred (id_rombel, kunci_nama, nama, tgl_hash, pin_hash, pin_garam)
  select distinct on (e->>'r', e->>'k') e->>'r', e->>'k', e->>'n', coalesce(e->>'t', ''), coalesce(e->>'h', ''), coalesce(e->>'g', '')
    from jsonb_array_elements(coalesce(p_daftar, '[]'::jsonb)) e
   where coalesce(e->>'r', '') <> '' and coalesce(e->>'k', '') <> '';
  get diagnostics n = row_count;
  delete from private.konfig where kunci = 'pemeliharaan';
  if p_pemeliharaan then insert into private.konfig (kunci, nilai) values ('pemeliharaan', '1'); end if;
  return n;
end;
$$;


--
-- Name: siswa_masuk(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.siswa_masuk(p_nama text, p_sandi text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare
  v_kn text := private.norm_nama(p_nama); v_sandi text := upper(btrim(coalesce(p_sandi, '')));
  g private.masuk_gagal; k private.siswa_kred; s public.br_siswa; v_pepper text; v_tgl text; v_cara text := '';
  v_kunci text; v_pesan text;
begin
  if v_kn = '' or exists (select 1 from private.konfig where kunci = 'pemeliharaan') then return jsonb_build_object('lama', true); end if;
  select * into g from private.masuk_gagal where kunci = v_kn;
  if found and g.sampai > now() and g.n >= 5 then return jsonb_build_object('lama', true, 'alasan', 'blokir'); end if;
  select nilai into v_pepper from private.konfig where kunci = 'pepper';
  if v_pepper is null then return jsonb_build_object('lama', true); end if;
  if v_sandi ~ '^[0-9]{6}$' then
    v_cara := 'PIN';
    select * into k from private.siswa_kred c
     where c.kunci_nama = v_kn and c.pin_hash <> '' and c.pin_hash = private.sha256_hex(v_pepper || ':pin:' || c.pin_garam || ':' || v_sandi)
     limit 1;
  elsif v_sandi ~ '^TH-[0-9]{8}$' then
    v_tgl := substr(v_sandi, 8, 4) || '-' || substr(v_sandi, 6, 2) || '-' || substr(v_sandi, 4, 2);
    select * into k from private.siswa_kred c
     where c.kunci_nama = v_kn and c.tgl_hash <> '' and c.tgl_hash = private.sha256_hex(v_pepper || ':tgl:' || v_kn || ':' || v_tgl)
     limit 1;
    if found and k.pin_hash <> '' then return jsonb_build_object('lama', true, 'alasan', 'pin'); end if;
  else
    return jsonb_build_object('lama', true);
  end if;
  if not found then
    insert into private.masuk_gagal as m (kunci, n, sampai) values (v_kn, 1, now() + interval '30 minutes')
      on conflict (kunci) do update set
        n = case when m.sampai < now() then 1 else m.n + 1 end,
        sampai = case when m.sampai < now() then now() + interval '30 minutes' else m.sampai end;
    return jsonb_build_object('lama', true, 'alasan', 'gagal');
  end if;
  delete from private.masuk_gagal where kunci = v_kn;
  select * into s from public.br_siswa where id_rombel = k.id_rombel and kunci_nama = k.kunci_nama;
  if not found or s.sesi is null or s.dibuat_ms < private.ms_kini() - 6 * 3600000::bigint
     or coalesce(s.sesi_ms, s.dibuat_ms) <= greatest(s.basi_sesi_ms, private.salinan_kotor('sesi')) then
    return jsonb_build_object('lama', true, 'alasan', 'kosong');
  end if;
  select nilai into v_kunci from private.konfig where kunci = 'kunci_sesi';
  if v_kunci is null then return jsonb_build_object('lama', true); end if;
  v_pesan := 'v2.' || (private.ms_kini() + 7 * 86400000::bigint) || '.' || encode(convert_to(k.kunci_nama, 'UTF8'), 'hex')
          || '.' || encode(convert_to(k.id_rombel, 'UTF8'), 'hex');
  insert into public.bl_antrean (jenis, data) values ('masuk', jsonb_build_object('nama', k.nama, 'idRombel', k.id_rombel, 'cara', v_cara));
  return s.sesi || jsonb_build_object('sukses', true, 'idRombel', k.id_rombel, 'nama', k.nama, 'sumber', 'supabase', 'sesi', '',
    'tandaBelajar', v_pesan || '.' || encode(extensions.hmac(v_pesan, v_kunci, 'sha256'), 'hex'));
end;
$_$;


--
-- Name: srt_agenda_batal(text, bigint, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.srt_agenda_batal(p_rahasia text, p_id bigint, p_alasan text, p_oleh text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare hasil public.srt_agenda;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if btrim(coalesce(p_alasan, '')) = '' then raise exception 'Alasan pembatalan wajib diisi.' using errcode = 'P0001'; end if;
  update public.srt_agenda set batal = true, batal_oleh = left(coalesce(p_oleh, ''), 100), batal_pada = now(), batal_alasan = left(btrim(p_alasan), 300),
    ref = case when ref is null or ref = '' then ref else ref || '#batal-' || id end
  where id = p_id and not batal returning * into hasil;
  if hasil.id is null then raise exception 'Nomor tidak ditemukan atau sudah dibatalkan.' using errcode = 'P0001'; end if;
  return to_jsonb(hasil);
end $$;


--
-- Name: srt_agenda_daftar(text, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.srt_agenda_daftar(p_rahasia text, p_register text, p_tahun integer) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(a) order by a.tanggal, a.kode_jenis, a.urut nulls first, a.id)
    from public.srt_agenda a where a.register = p_register and a.tahun = p_tahun), '[]'::jsonb);
end $$;


--
-- Name: srt_agenda_impor(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.srt_agenda_impor(p_rahasia text, p jsonb) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare x jsonb; n int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  for x in select * from jsonb_array_elements(p) loop
    if exists (select 1 from public.srt_agenda where register = x->>'register' and nomor = x->>'nomor'
               and tanggal = (x->>'tanggal')::date and perihal = coalesce(x->>'perihal', '')) then continue; end if;
    insert into public.srt_agenda (register, tanggal, tahun, jenis, kode_jenis, bagian, kode_bagian, urut, nomor, perihal, tujuan, sumber, ref, dibuat_oleh)
    values (x->>'register', (x->>'tanggal')::date, extract(year from (x->>'tanggal')::date), x->>'jenis', x->>'kode_jenis', x->>'bagian',
      x->>'kode_bagian', nullif(x->>'urut', '')::int, x->>'nomor', coalesce(x->>'perihal', ''), coalesce(x->>'tujuan', ''),
      coalesce(x->>'sumber', 'impor'), nullif(x->>'ref', ''), coalesce(x->>'oleh', ''));
    n := n + 1;
  end loop;
  return n;
end $$;


--
-- Name: srt_agenda_ref(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.srt_agenda_ref(p_rahasia text, p_ref text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return (select to_jsonb(a) from public.srt_agenda a where a.ref = p_ref and coalesce(p_ref, '') <> '');
end $$;


--
-- Name: srt_agenda_tambah(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.srt_agenda_tambah(p_rahasia text, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare r text := p->>'register'; tg date := (p->>'tanggal')::date; th int; kj text := p->>'kode_jenis';
  kb text := p->>'kode_bagian'; u int; nm text := nullif(btrim(coalesce(p->>'nomor', '')), ''); hasil public.srt_agenda;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if coalesce(p->>'ref', '') <> '' then
    select * into hasil from public.srt_agenda where ref = p->>'ref';
    if found then return to_jsonb(hasil); end if;
  end if;
  if r is null or tg is null or coalesce(kj, '') = '' or coalesce(kb, '') = '' then raise exception 'data surat belum lengkap'; end if;
  th := extract(year from tg);
  perform pg_advisory_xact_lock(hashtext('srt|' || r || '|' || th || '|' || kj));
  if nm is not null then
    -- nomor khusus (format sendiri): dicatat apa adanya, tidak memakai/menggeser urutan otomatis
    perform pg_advisory_xact_lock(hashtext('srtn|' || r));
    if exists (select 1 from public.srt_agenda where register = r and upper(nomor) = upper(nm)) then
      raise exception 'Nomor % sudah tercatat di agenda.', nm;
    end if;
    u := null;
  else
    select coalesce(max(urut), 0) + 1 into u from public.srt_agenda where register = r and tahun = th and kode_jenis = kj;
    nm := lpad(u::text, 3, '0') || '/' || kj || case when kb = r then '' else '-' || kb end || '/' || r || '/'
      || private.srt_romawi(extract(month from tg)::int) || '/' || th;
  end if;
  insert into public.srt_agenda (register, tanggal, tahun, jenis, kode_jenis, bagian, kode_bagian, urut, nomor, perihal, tujuan, sumber, ref, dibuat_oleh)
  values (r, tg, th, p->>'jenis', kj, p->>'bagian', kb, u, nm, coalesce(p->>'perihal', ''), coalesce(p->>'tujuan', ''),
    coalesce(nullif(p->>'sumber', ''), case when u is null then 'khusus' else 'manual' end), nullif(p->>'ref', ''), coalesce(p->>'oleh', ''))
  returning * into hasil;
  return to_jsonb(hasil);
end $$;


--
-- Name: srt_agenda_ubah(text, bigint, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.srt_agenda_ubah(p_rahasia text, p_id bigint, p_perihal text, p_tujuan text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare hasil public.srt_agenda;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.srt_agenda set perihal = coalesce(p_perihal, perihal), tujuan = coalesce(p_tujuan, tujuan) where id = p_id returning * into hasil;
  return to_jsonb(hasil);
end $$;


--
-- Name: srt_kode_daftar(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.srt_kode_daftar(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('kelompok', k.kelompok, 'nama', k.nama, 'kode', k.kode, 'aktif', k.aktif, 'urut', k.urut,
      'terkunci', (k.kelompok = 'jenis' and k.kode = 'SKet') or (k.kelompok = 'bagian' and k.kode in ('YSA', 'PKBM-TH')),
      'dipakai', exists (select 1 from public.srt_agenda a where (k.kelompok = 'jenis' and a.kode_jenis = k.kode) or (k.kelompok = 'bagian' and a.kode_bagian = k.kode)))
    order by k.kelompok, k.urut, k.nama) from public.srt_kode k), '[]'::jsonb);
end $$;


--
-- Name: srt_kode_simpan(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.srt_kode_simpan(p_rahasia text, p jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $_$
declare kl text := p->>'kelompok'; lama text := nullif(btrim(coalesce(p->>'nama_lama', '')), ''); nm text := btrim(coalesce(p->>'nama', ''));
  kd text := btrim(coalesce(p->>'kode', '')); ak boolean := coalesce((p->>'aktif')::boolean, true); r public.srt_kode;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if kl not in ('jenis', 'bagian') or nm = '' then raise exception 'Nama wajib diisi.'; end if;
  if kd !~ '^[A-Za-z0-9][A-Za-z0-9.-]{0,19}$' then raise exception 'Kode hanya huruf, angka, titik atau tanda hubung (maks. 20), tanpa spasi atau garis miring.'; end if;
  if exists (select 1 from public.srt_kode where kelompok = kl and upper(kode) = upper(kd) and nama is distinct from coalesce(lama, '')) then
    raise exception 'Kode % sudah dipakai.', kd; end if;
  if exists (select 1 from public.srt_kode where kelompok = kl and nama = nm and nama is distinct from coalesce(lama, '')) then
    raise exception 'Nama % sudah ada.', nm; end if;
  if lama is null then
    insert into public.srt_kode (kelompok, nama, kode, aktif, urut, diubah_oleh)
    values (kl, nm, kd, ak, coalesce((select max(urut) from public.srt_kode where kelompok = kl), 0) + 1, coalesce(p->>'oleh', ''))
    returning * into r;
  else
    select * into r from public.srt_kode where kelompok = kl and nama = lama for update;
    if not found then raise exception 'Data kode tidak ditemukan.'; end if;
    if ((kl = 'jenis' and r.kode = 'SKet') or (kl = 'bagian' and r.kode in ('YSA', 'PKBM-TH'))) and (nm <> r.nama or kd <> r.kode or not ak) then
      raise exception '% dipakai sistem; nama, kode & status tidak bisa diubah.', r.nama; end if;
    if kd <> r.kode and exists (select 1 from public.srt_agenda a where (kl = 'jenis' and a.kode_jenis = r.kode) or (kl = 'bagian' and a.kode_bagian = r.kode)) then
      raise exception 'Kode % sudah dipakai surat; tidak bisa diganti. Tambahkan kode baru lalu nonaktifkan yang lama.', r.kode; end if;
    update public.srt_kode set nama = nm, kode = kd, aktif = ak, diubah_oleh = coalesce(p->>'oleh', ''), diubah = now()
      where kelompok = kl and nama = lama returning * into r;
  end if;
  return to_jsonb(r);
end $_$;


--
-- Name: ss_aksi(text, text, text, text, text, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ss_aksi(p_tanda text, p_aksi text, p_id_ujian text, p_id_rombel text, p_nama text, p_alasan text, p_menit integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.pw_staf; v_k text; ak public.uj_akses; v_a text; v_w text := private.pw_waktu();
  v_now bigint := private.ms_kini(); rk record; s public.uj_status; v_sudah int := 0; v_tot int := 0;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = v_id;
  if not found then return jsonb_build_object('lama', true); end if;
  if not st.kelola then return jsonb_build_object('galat', 'Hanya pengelola ujian.'); end if;
  select * into ak from public.uj_akses where id_ujian = p_id_ujian and id_rombel = p_id_rombel and nama = p_nama and status <> 'Dicabut'
   order by mulai_ms desc limit 1;
  if not found then return jsonb_build_object('galat', 'Siswa ini tidak punya akses susulan / remedial pada ujian ini.'); end if;
  v_k := ak.kunci_nama;
  v_a := left(btrim(regexp_replace(coalesce(p_alasan, ''), '\s+', ' ', 'g')), 200);
  if length(v_a) < 5 then return jsonb_build_object('galat', 'Tulis alasan (minimal 5 huruf).'); end if;
  if p_aksi = 'buka' then
    select * into rk from private.pw_ringkas(p_id_ujian, p_id_rombel, v_k); v_tot := rk.total;
    if rk.berat then return jsonb_build_object('galat', 'Pelanggaran berat: jawaban sudah dikirim otomatis. Keputusan diambil Kepala Sekolah di Tinjauan Pelanggaran Berat.'); end if;
    if rk.kke >= 2 and not st.pimpinan then
      return jsonb_build_object('galat', 'Ini kunci ke-' || rk.kke || '. Hanya Koordinator Kurikulum, Kepala Sekolah, atau Admin yang dapat membukanya.');
    end if;
    select * into s from public.uj_status where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k for update;
    if not found or s.bahan is null or coalesce(s.bahan->>'st', '') in ('', 'Menunggu') then return jsonb_build_object('galat', 'Siswa ini belum memulai ujian.'); end if;
    update public.uj_status set bahan = bahan || jsonb_build_object('terkunci', false, 'percobaan', 0), lokal_ms = greatest(v_now, coalesce(cermin_ms, 0) + 1)
     where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k;
    perform private.pw_log_tulis(p_id_ujian, p_id_rombel, v_k, v_w, 'Kunci dibuka pengawas', v_a, st.nama);
  elsif p_aksi = 'tambah' then
    if coalesce(p_menit, 0) < 1 or p_menit > 30 then return jsonb_build_object('galat', 'Tambahan waktu 1 sampai 30 menit.'); end if;
    select menit into v_sudah from public.uj_tambah where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k;
    v_sudah := coalesce(v_sudah, 0);
    if v_sudah + p_menit > 60 then return jsonb_build_object('galat', 'Total tambahan waktu maksimal 60 menit (sudah ' || v_sudah || ' menit).'); end if;
    insert into public.uj_tambah (id_ujian, id_rombel, kunci_nama, menit) values (p_id_ujian, p_id_rombel, v_k, v_sudah + p_menit)
    on conflict (id_ujian, id_rombel, kunci_nama) do update set menit = excluded.menit;
    update public.uj_status set bahan = bahan || jsonb_build_object('tambah', v_sudah + p_menit), lokal_ms = greatest(v_now, coalesce(cermin_ms, 0) + 1)
     where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k and bahan is not null;
    perform private.pw_log_tulis(p_id_ujian, p_id_rombel, v_k, v_w, 'Tambah waktu ' || p_menit || ' menit', v_a, st.nama);
  elsif p_aksi = 'perangkat' then
    delete from public.uj_perangkat where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k;
    perform private.pw_log_tulis(p_id_ujian, p_id_rombel, v_k, v_w, 'Perangkat baru diizinkan pengawas', v_a, st.nama);
  else
    return jsonb_build_object('galat', 'Tindakan tidak dikenal.');
  end if;
  insert into public.bl_antrean (jenis, data) values ('ujian_pw', jsonb_build_object('aksi', p_aksi, 'idUjian', p_id_ujian, 'idRombel', p_id_rombel, 'nama', p_nama,
    'alasan', v_a, 'waktu', v_w, 'menit', coalesce(p_menit, 0), 'total', v_sudah + coalesce(p_menit, 0), 'kunciKe', 0, 'kunciTotal', v_tot,
    'namaRombel', '', 'mapel', '', 'oleh', st.nama, 'olehId', v_id, 'olehPeran', st.peran));
  return jsonb_build_object('sukses', true, 'tambahMenit', case when p_aksi = 'tambah' then v_sudah + p_menit else null end, 'sumber', 'supabase');
end $$;


--
-- Name: ss_pantau(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ss_pantau(p_tanda text, p_ujian jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.pw_staf; v_now bigint := private.ms_kini();
  a record; s public.uj_status; b jsonb; v_dur int; v_st text; v_kunci boolean; v_mulai bigint; v_tw int; v_dt bigint; v_akhir bigint;
  v_status text; v_model text; l record; v_pel int; v_akhir_pel text; v_akhir_jenis text; v_kke int; v_berat boolean; h record; v_out jsonb := '[]'::jsonb;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = v_id;
  if not found then return jsonb_build_object('lama', true); end if;
  if not st.kelola then return jsonb_build_object('galat', 'Dasbor susulan & remedial hanya untuk pengelola ujian.'); end if;
  for a in
    select distinct on (x.id_ujian, x.id_rombel, x.kunci_nama) x.*, coalesce((e->>'d')::int, 0) dur
      from public.uj_akses x join jsonb_array_elements(coalesce(p_ujian, '[]'::jsonb)) e on e->>'u' = x.id_ujian
     where x.status <> 'Dicabut'
     order by x.id_ujian, x.id_rombel, x.kunci_nama, x.mulai_ms desc, x.diubah_ms desc
  loop
    v_dur := a.dur; b := null; v_st := ''; v_kunci := false; v_mulai := 0; v_tw := 0; v_dt := 0; v_akhir := 0; v_model := '';
    v_pel := 0; v_akhir_pel := ''; v_akhir_jenis := ''; v_kke := 0; v_berat := false;
    if a.status = 'Terbuka' then
      v_status := case when v_now > a.selesai_ms then 'Tidak dikerjakan' when v_now < a.mulai_ms then 'Terjadwal' else 'Belum mulai' end;
    else
      select * into s from public.uj_status where id_ujian = a.id_ujian and id_rombel = a.id_rombel and kunci_nama = a.kunci_nama;
      b := case when found then s.bahan else null end;
      v_st := coalesce(b->>'st', '');
      if v_st in ('', 'Menunggu') and coalesce((b->>'hasilAda')::boolean, false) then v_st := 'Selesai'; end if;
      v_kunci := coalesce((b->>'terkunci')::boolean, false); v_mulai := coalesce((b->>'wm')::bigint, 0);
      select menit into v_tw from public.uj_tambah where id_ujian = a.id_ujian and id_rombel = a.id_rombel and kunci_nama = a.kunci_nama;
      v_tw := coalesce(v_tw, (b->>'tambah')::int, 0);
      select terakhir_ms into v_dt from public.uj_detak where id_ujian = a.id_ujian and id_rombel = a.id_rombel and kunci_nama = a.kunci_nama;
      v_dt := coalesce(v_dt, 0);
      select model into v_model from public.uj_perangkat where id_ujian = a.id_ujian and id_rombel = a.id_rombel and kunci_nama = a.kunci_nama;
      v_akhir := case when v_mulai > 0 then v_mulai + (v_dur + v_tw) * 60000::bigint else 0 end;
      v_status := case when v_kunci then 'Terkunci' when v_st = 'Selesai' then 'Selesai' else 'Mengerjakan' end;
      if v_status = 'Mengerjakan' and v_akhir > 0 and v_now > v_akhir + 3 * 60000 then v_status := 'Waktu habis'; end if;
      if v_status = 'Mengerjakan' and v_mulai > 0 and (case when v_dt > 0 then v_now - v_dt else v_now - v_mulai end) > 3 * 60000 then v_status := 'Terputus'; end if;
    end if;
    -- v1.138.1: hanya catatan sejak akses susulan/remedial dibuka; log ujian utama (mis. "Token salah") tidak ikut
    for l in select jenis, waktu, oleh from public.pw_log where id_ujian = a.id_ujian and id_rombel = a.id_rombel and kunci_nama = a.kunci_nama
               and (coalesce(a.mulai_ms, 0) = 0 or private.pw_ms_waktu(waktu) >= a.mulai_ms) order by waktu loop
      if l.oleh = 'Sistem' then v_pel := v_pel + 1; v_akhir_pel := l.waktu; v_akhir_jenis := l.jenis; end if;
      if position('Keputusan pimpinan' in l.jenis) = 1 then v_kke := 0; v_berat := false; continue; end if;
      if position('ujian terkunci' in l.jenis) > 0 then v_kke := v_kke + 1; end if;
      if l.jenis = 'Pelanggaran berat - perlu ditinjau' then v_berat := true; end if;
    end loop;
    select nilai, persen into h from public.uj_hasil where id_ujian = a.id_ujian and id_rombel = a.id_rombel and kunci_nama = a.kunci_nama
     order by coalesce(waktu_ms, 0) desc limit 1;
    v_out := v_out || jsonb_build_object(
      'id', a.id, 'idUjian', a.id_ujian, 'idRombel', a.id_rombel, 'nama', a.nama, 'jenis', coalesce(a.jenis, 'Susulan'),
      'mulaiAkses', a.mulai, 'selesaiAkses', a.selesai, 'mulaiAksesMs', a.mulai_ms, 'selesaiAksesMs', a.selesai_ms, 'statusAkses', a.status,
      'status', v_status, 'terkunci', v_kunci, 'percobaan', coalesce((b->>'percobaan')::int, 0), 'mulai', private.pw_jam(v_mulai),
      'sisaMenit', case when v_status in ('Mengerjakan', 'Terputus') and v_akhir > 0 then greatest(0, ceil((v_akhir - v_now) / 60000.0))::int else null end,
      'tambahMenit', v_tw, 'detak', private.pw_jam(v_dt), 'perangkat', coalesce(v_model, ''),
      'pelanggaran', v_pel, 'pelanggaranTerakhirMs', private.pw_ms_waktu(v_akhir_pel), 'pelanggaranTerakhir', v_akhir_jenis,
      'kunciKe', v_kke, 'berat', v_berat or coalesce((b->>'berat')::boolean, false),
      'nilai', case when v_status = 'Selesai' and h.nilai is not null then h.nilai else null end);
  end loop;
  return jsonb_build_object('siswa', v_out, 'sekarangMs', v_now, 'pimpinan', st.pimpinan, 'sumber', 'supabase');
end $$;


--
-- Name: staf_keluar(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.staf_keluar(p_tanda text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare b text[] := string_to_array(coalesce(p_tanda, ''), '.');
begin
  if private.sesi(p_tanda) is null or b[1] <> 'st2' then return false; end if;
  delete from private.tanda_cabut where sampai < private.ms_kini();
  insert into private.tanda_cabut (h, sampai) values (b[4], b[2]::bigint) on conflict do nothing;
  return true;
end $$;


--
-- Name: staf_masuk(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.staf_masuk(p_nama text, p_kode text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  v_kn text := private.norm_nama(p_nama); v_kode text := upper(btrim(coalesce(p_kode, '')));
  g private.masuk_gagal; s public.m_staf; v_pepper text; v_kunci text; v_pesan text; v_gk text;
begin
  if v_kn = '' or v_kode = '' then return jsonb_build_object('lama', true); end if;
  v_gk := 'staf:' || v_kn;
  select * into g from private.masuk_gagal where kunci = v_gk;
  if found and g.sampai > now() and g.n >= 5 then
    return jsonb_build_object('sukses', false, 'pesan', 'Terlalu banyak percobaan yang salah. Tunggu 30 menit lalu coba lagi.');
  end if;
  select nilai into v_pepper from private.konfig where kunci = 'pepper';
  select nilai into v_kunci from private.konfig where kunci = 'kunci_sesi';
  if v_pepper is null or v_kunci is null or not exists (select 1 from private.induk_sidik where tabel = 'staf') then
    return jsonb_build_object('lama', true);
  end if;
  select m.* into s from private.staf_kred c join public.m_staf m on m.id = c.id
   where c.kunci_nama = v_kn and c.kode_hash <> '' and m.aktif and m.peran <> ''
     and c.kode_hash = private.sha256_hex(v_pepper || ':staf:' || c.id || ':' || v_kode)
   limit 1;
  if not found then
    -- salinan bisa tertinggal dari Spreadsheet (akun/kode baru): biarkan Apps Script yang memutuskan
    insert into private.masuk_gagal as m (kunci, n, sampai) values (v_gk, 1, now() + interval '30 minutes')
      on conflict (kunci) do update set
        n = case when m.sampai < now() then 1 else m.n + 1 end,
        sampai = case when m.sampai < now() then now() + interval '30 minutes' else m.sampai end;
    return jsonb_build_object('lama', true, 'alasan', 'gagal');
  end if;
  delete from private.masuk_gagal where kunci = v_gk;
  if s.peran <> 'Admin' and exists (select 1 from private.konfig where kunci = 'pemeliharaan') then
    return jsonb_build_object('lama', true, 'alasan', 'pemeliharaan');
  end if;
  v_pesan := 'st2.' || (private.ms_kini() + 12 * 3600000::bigint) || '.' || encode(convert_to(s.id, 'UTF8'), 'hex');
  insert into public.bl_antrean (jenis, data) values ('staf_masuk', jsonb_build_object('id', s.id, 'nama', s.nama, 'peran', s.peran));
  return jsonb_build_object('sukses', true, 'sumber', 'supabase', 'nama', s.nama, 'peran', s.peran,
    'token', v_pesan || '.' || encode(extensions.hmac(v_pesan, v_kunci, 'sha256'), 'hex'));
end $$;


--
-- Name: staf_profil_baca(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.staf_profil_baca(p_tanda text, p_jenis text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); m public.staf_profil; kini bigint := private.ms_kini();
begin
  if v_id is null or p_jenis not in ('utama', 'akun') then return jsonb_build_object('lama', true); end if;
  select * into m from public.staf_profil where id_staf = v_id and jenis = p_jenis;
  if not found or m.ms < kini - 21600000
     or m.ms < coalesce((select k.ms from public.br_menu_kotor k where k.jenis = 'stafProfil'), 0)
  then return jsonb_build_object('lama', true); end if;
  return jsonb_build_object('data', m.data, 'umurMs', kini - m.ms);
end; $$;


--
-- Name: staf_profil_simpan(text, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.staf_profil_simpan(p_rahasia text, p_id text, p_jenis text, p_data jsonb) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if coalesce(p_id, '') = '' or p_jenis not in ('utama', 'akun') or jsonb_typeof(p_data) <> 'object' then return false; end if;
  insert into public.staf_profil (id_staf, jenis, data, ms) values (p_id, p_jenis, p_data, private.ms_kini())
    on conflict (id_staf, jenis) do update set data = excluded.data, ms = excluded.ms;
  return true;
end; $$;


--
-- Name: staf_simpan_baca(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.staf_simpan_baca(p_tanda text, p_fn text, p_kunci text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); kini bigint := private.ms_kini();
  v_kel text; v_batas bigint; v_keu boolean := false; h public.staf_simpan; m public.staf_simpan;
begin
  select k, b, u into v_kel, v_batas, v_keu from (values
    ('waStafMasaDaftar', 'masa', 21600000::bigint, false), ('waStafMasaDraf', 'masa', 21600000, false),
    ('waStafMasaRinci', 'masa', 21600000, false), ('waStafMasaRekapNilai', 'masa', 1800000, false),
    ('waStafMasaKesiapan', 'masa', 1800000, true), ('waStafMasaKartu', 'masa', 1800000, true)) t(f, k, b, u) where f = p_fn;
  if v_id is null or v_kel is null then return jsonb_build_object('lama', true); end if;
  select * into h from public.staf_simpan where fn = '_hak' and kunci = v_kel;
  if not found or not (h.data ? v_id)
     or h.ms < coalesce((select k.ms from public.br_menu_kotor k where k.jenis = 'stafProfil'), 0)
  then return jsonb_build_object('lama', true); end if;
  select * into m from public.staf_simpan where fn = p_fn and kunci = coalesce(p_kunci, '');
  if not found or kini - m.ms > v_batas
     or m.ms < coalesce((select k.ms from public.br_menu_kotor k where k.jenis = 'masaStaf'), 0)
     or (v_keu and (m.ms < coalesce((select s.ms from public.keu_sinkron s where s.tabel = 'kotor'), 0)
                    or exists (select 1 from public.keu_antrean a where a.ms > m.ms or (not a.termuat and a.status <> 'gagal'))))
     -- v1.124.1: label fase masa ujian (akan datang / berlangsung / berakhir) bergantung tanggal -> salinan hari sebelumnya basi
     or (p_fn in ('waStafMasaDaftar', 'waStafMasaRinci')
         and to_char(to_timestamp(m.ms / 1000.0) at time zone 'Asia/Jakarta', 'YYYY-MM-DD') <> to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD'))
  then return jsonb_build_object('lama', true); end if;
  return jsonb_build_object('data', m.data, 'umurMs', kini - m.ms);
end; $$;


--
-- Name: staf_simpan_set(text, text, text, text, jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.staf_simpan_set(p_rahasia text, p_kelompok text, p_fn text, p_kunci text, p_data jsonb, p_id text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare kini bigint := private.ms_kini(); h public.staf_simpan; v_basi bigint;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if coalesce(p_fn, '') = '' or coalesce(p_kelompok, '') = '' or coalesce(p_id, '') = '' or p_data is null then return false; end if;
  insert into public.staf_simpan (fn, kunci, data, ms) values (p_fn, coalesce(p_kunci, ''), p_data, kini)
    on conflict (fn, kunci) do update set data = excluded.data, ms = excluded.ms;
  v_basi := coalesce((select k.ms from public.br_menu_kotor k where k.jenis = 'stafProfil'), 0);
  select * into h from public.staf_simpan where fn = '_hak' and kunci = p_kelompok;
  if not found or h.ms < v_basi or jsonb_typeof(h.data) <> 'array' then
    insert into public.staf_simpan (fn, kunci, data, ms) values ('_hak', p_kelompok, jsonb_build_array(p_id), kini)
      on conflict (fn, kunci) do update set data = excluded.data, ms = excluded.ms;
  elsif not (h.data ? p_id) then
    update public.staf_simpan set data = h.data || jsonb_build_array(p_id) where fn = '_hak' and kunci = p_kelompok;
  end if;
  return true;
end; $$;


--
-- Name: ta_paket_baca(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ta_paket_baca(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare p jsonb;
begin
  if private.sesi(p_tanda) is null then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  p := private.ta_paket(private.ms_kini());
  return coalesce(p, jsonb_build_object('lama', true, 'alasan', 'kosong'));
end $$;


--
-- Name: uj_aju_proses(text, jsonb, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_aju_proses(p_tanda text, p_ids jsonb, p_keputusan text, p_catatan text, p_jadwal jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb := private.uj_staf_ctx(p_tanda); v_peran text; v_pimrem boolean; v_cat text; v_now text := private.uj_wkt(); a jsonb; v_pilih jsonb := '[]';
  v_id text; v_upd jsonb := jsonb_build_object('AJU', '[]'::jsonb, 'PERM', '[]'::jsonb, 'AKSES', '[]'::jsonb, 'CABUT', '[]'::jsonb); v_notif jsonb := '[]';
  v_perm_baru jsonb := '[]'; v_dibuka int := 0; v_m bigint; v_s bigint; ak jsonb; g record; v_pid text; v_tk text; v_jam numeric;
begin
  if c is null then return jsonb_build_object('lama', true); end if;
  v_peran := c->>'peran';
  v_pimrem := v_peran in ('Admin', 'Kepala Sekolah', 'Superadmin');
  if v_peran <> 'Tutor' and not v_pimrem then return jsonb_build_object('galat', 'Hanya tutor pengampu yang dapat memproses pengajuan siswa.'); end if;
  if jsonb_typeof(p_ids) <> 'array' or jsonb_array_length(p_ids) = 0 then return jsonb_build_object('galat', 'Centang minimal satu siswa.'); end if;
  if coalesce(p_keputusan, '') not in ('setuju', 'tolak') then return jsonb_build_object('galat', 'Pilih setuju atau tolak.'); end if;
  v_cat := left(btrim(regexp_replace(coalesce(p_catatan, ''), '\s+', ' ', 'g')), 300);
  if p_keputusan = 'tolak' and length(v_cat) < 5 then return jsonb_build_object('galat', 'Tuliskan alasan penolakan (minimal 5 karakter).'); end if;
  for v_id in select jsonb_array_elements_text(p_ids) loop
    select data into a from public.uj_lembar where tab = 'AJU' and kunci = v_id for update;
    if a is null then return jsonb_build_object('galat', 'Pengajuan tidak ditemukan.'); end if;
    if a->>'Jenis' = 'Remedial' then
      v_jam := (private.ms_kini() - coalesce(private.uj_ms_teks(a->>'Waktu'), private.ms_kini())) / 3600000.0;
      if not ((c->'milik') ? (a->>'ID Mapel')) and not (v_pimrem and v_jam >= 48) then
        return jsonb_build_object('galat', case when v_pimrem then 'Remedial ' || (a->>'Nama Siswa') || ' masih menunggu tutor. Admin / Kepala Sekolah baru dapat memutuskan setelah 2 hari.'
          else 'Pengajuan ' || (a->>'Nama Siswa') || ' bukan untuk mapel yang Anda ampu.' end);
      end if;
    elsif not ((c->'boleh') ? (a->>'ID Mapel')) or v_peran in ('Kepala Sekolah', 'Superadmin') then
      return jsonb_build_object('galat', 'Pengajuan ' || (a->>'Nama Siswa') || ' bukan untuk mapel yang Anda ampu.');
    end if;
    if a->>'Status' <> 'Menunggu Tutor' then return jsonb_build_object('galat', 'Pengajuan ' || (a->>'Nama Siswa') || ' sudah diproses.'); end if;
    v_pilih := v_pilih || jsonb_build_array(a);
  end loop;
  if p_keputusan = 'tolak' then
    for a in select x from jsonb_array_elements(v_pilih) x loop
      a := a || jsonb_build_object('Status', 'Ditolak Tutor', 'Tutor', c->>'nama', 'Waktu Tutor', v_now, 'Catatan Tutor', v_cat);
      perform private.uj_lembar_tulis('AJU', a);
      v_upd := jsonb_set(v_upd, '{AJU}', (v_upd->'AJU') || jsonb_build_array(a));
      if a->>'Jenis' = 'Remedial' then v_notif := v_notif || jsonb_build_array(jsonb_build_object('fn', 'remedialPutus', 'aju', a, 'setuju', false,
        'teks', 'Ditolak ' || (c->>'nama') || case when v_cat <> '' then ': ' || v_cat else '.' end)); end if;
    end loop;
  else
    for a in select x from jsonb_array_elements(v_pilih) x where x->>'Jenis' = 'Remedial' loop
      v_m := private.uj_ms_teks(coalesce(p_jadwal->>'mulaiTanggal', '') || ' ' || coalesce(p_jadwal->>'mulaiJam', ''));
      v_s := private.uj_ms_teks(coalesce(p_jadwal->>'selesaiTanggal', '') || ' ' || coalesce(p_jadwal->>'selesaiJam', ''));
      if v_m is null or v_s is null then return jsonb_build_object('galat', 'Pilih waktu mulai dan selesai akses remedial.'); end if;
      if v_s <= v_m then return jsonb_build_object('galat', 'Waktu selesai harus setelah waktu mulai.'); end if;
      if v_s < private.ms_kini() then return jsonb_build_object('galat', 'Waktu selesai sudah lewat.'); end if;
      ak := private.uj_akses_buka(a->>'ID Ujian', a->>'ID Rombel', a->>'Nama Siswa', 'Remedial', v_m, v_s, a->>'ID', c->>'nama');
      v_upd := jsonb_set(v_upd, '{AKSES}', (v_upd->'AKSES') || jsonb_build_array(ak->'baru'));
      v_upd := jsonb_set(v_upd, '{CABUT}', (v_upd->'CABUT') || (ak->'cabut'));
      v_tk := to_char(to_timestamp(v_m / 1000.0) at time zone 'Asia/Jakarta', 'TMDay') ;
      v_tk := (array['Minggu','Senin','Selasa','Rabu','Kamis','Jumat','Sabtu'])[extract(dow from to_timestamp(v_m / 1000.0) at time zone 'Asia/Jakarta')::int + 1]
              || ', ' || private.uj_fmt(v_m, 'DD/MM/YYYY HH24:MI') || ' s.d. ' || private.uj_fmt(v_s, 'DD/MM HH24:MI');
      a := a || jsonb_build_object('Status', 'Akses Dibuka', 'Tutor', c->>'nama', 'Waktu Tutor', v_now, 'Catatan Tutor', v_cat);
      perform private.uj_lembar_tulis('AJU', a);
      v_upd := jsonb_set(v_upd, '{AJU}', (v_upd->'AJU') || jsonb_build_array(a));
      v_notif := v_notif || jsonb_build_array(jsonb_build_object('fn', 'remedialPutus', 'aju', a, 'setuju', true, 'teks', 'Akses remedial dibuka ' || v_tk || '.'));
      v_dibuka := v_dibuka + 1;
    end loop;
    for g in select x->>'ID Ujian' u, x->>'Jenis' j, jsonb_agg(x) d from jsonb_array_elements(v_pilih) x where x->>'Jenis' <> 'Remedial' group by 1, 2 loop
      v_pid := private.uj_id('PRM-');
      a := g.d->0;
      perform private.uj_lembar_tulis('PERM', jsonb_build_object('ID', v_pid, 'Waktu', v_now, 'Jenis', a->>'Jenis', 'ID Mapel', a->>'ID Mapel', 'Semester', a->>'Semester',
        'Jenis Ujian', a->>'Jenis Ujian', 'ID Ujian', a->>'ID Ujian', 'Diajukan Oleh', c->>'nama',
        'Siswa', (select jsonb_agg(jsonb_build_object('idRombel', y->>'ID Rombel', 'nama', y->>'Nama Siswa', 'idAju', y->>'ID')) from jsonb_array_elements(g.d) y)::text,
        'Alasan', v_cat, 'Usulan Tanggal', '', 'Usulan Jam', '', 'Status', 'Menunggu Admin', 'Tujuan', '', 'Waktu Disposisi', '', 'Putusan', '', 'Pemutus', '',
        'Waktu Putusan', '', 'Catatan Putusan', '', 'Akses Mulai', '', 'Akses Selesai', '', 'Dibuka Oleh', '', 'Waktu Dibuka', '', 'Catatan Admin', ''));
      v_upd := jsonb_set(v_upd, '{PERM}', (v_upd->'PERM') || jsonb_build_array((select data from public.uj_lembar where tab = 'PERM' and kunci = v_pid)));
      v_perm_baru := v_perm_baru || to_jsonb(v_pid);
      for a in select y from jsonb_array_elements(g.d) y loop
        a := a || jsonb_build_object('Status', 'Diteruskan', 'Tutor', c->>'nama', 'Waktu Tutor', v_now, 'Catatan Tutor', v_cat, 'ID Permohonan', v_pid);
        perform private.uj_lembar_tulis('AJU', a);
        v_upd := jsonb_set(v_upd, '{AJU}', (v_upd->'AJU') || jsonb_build_array(a));
      end loop;
    end loop;
  end if;
  insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'lembar', 'upd', v_upd, 'notif', v_notif,
    'catat', jsonb_build_object('peran', c->>'peran', 'id', v_pilih->0->>'ID Mapel', 'nama', c->>'nama',
      'aksi', case when p_keputusan = 'setuju' then 'Setujui pengajuan ujian' else 'Tolak pengajuan ujian' end, 'detail', jsonb_array_length(v_pilih) || ' siswa')));
  return jsonb_build_object('sukses', true, 'diproses', jsonb_array_length(v_pilih), 'permohonan', v_perm_baru, 'remedialDibuka', v_dibuka, 'sumber', 'supabase');
end $$;


--
-- Name: uj_ajukan(text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_ajukan(p_tanda text, p_nama text, p_id_ujian text, p_id_mapel text, p_alasan text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  t record; d jsonb; uj jsonb; v_tombol text; v_jenis text; v_teks text; v_id text; v_row jsonb; v_peng jsonb;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  if coalesce(p_id_mapel, '') = '' then
    select id_mapel into p_id_mapel from public.uj_status where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  end if;
  perform pg_advisory_xact_lock(hashtext('uj_ajukan|' || p_id_ujian || '|' || t.id_rombel || '|' || t.kunci_nama));
  d := public.uj_status(p_tanda, p_nama, p_id_ujian, p_id_mapel);
  if d ? 'lama' then return d; end if;
  if exists (select 1 from public.uj_lembar where tab = 'AJU' and data->>'ID Ujian' = p_id_ujian and data->>'ID Rombel' = t.id_rombel
      and private.norm_nama(data->>'Nama Siswa') = t.kunci_nama and data->>'Status' in ('Menunggu Tutor', 'Diteruskan')) then
    return jsonb_build_object('galat', 'Pengajuan Anda untuk ujian ini masih diproses.');
  end if;
  uj := d->'uj';
  v_tombol := coalesce(uj->>'tombol', '');
  if v_tombol = '' and jsonb_typeof(uj->'rencanaRemedial') = 'object' then
    return jsonb_build_object('galat', 'Remedial Anda untuk ujian ini sudah ditentukan tutor. Lihat rinciannya di beranda.');
  end if;
  if v_tombol = '' then return jsonb_build_object('galat', 'Saat ini Anda belum dapat mengajukan susulan atau remedial untuk ujian ini.'); end if;
  v_jenis := case when v_tombol like 'remedial%' then 'Remedial' else 'Susulan' end;
  v_teks := left(btrim(regexp_replace(coalesce(p_alasan, ''), '\s+', ' ', 'g')), 300);
  if v_jenis = 'Susulan' and length(v_teks) < 10 then return jsonb_build_object('galat', 'Tuliskan alasan Anda (minimal 10 karakter).'); end if;
  if v_tombol = 'remedial_susulan' then v_teks := '[Remedial setelah susulan] ' || v_teks; end if;
  v_id := private.uj_id('AJU-');
  v_row := jsonb_build_object('ID', v_id, 'Waktu', private.uj_wkt(), 'Jenis', v_jenis, 'ID Mapel', p_id_mapel, 'Semester', coalesce(uj->>'smt', ''),
    'Jenis Ujian', coalesce(uj->>'jenisUjian', ''), 'ID Ujian', p_id_ujian, 'ID Rombel', t.id_rombel, 'Nama Siswa', p_nama, 'Alasan', v_teks,
    'Status', 'Menunggu Tutor', 'Tutor', '', 'Waktu Tutor', '', 'Catatan Tutor', '', 'ID Permohonan', '');
  perform private.uj_lembar_tulis('AJU', v_row);
  v_peng := jsonb_build_object('id', v_id, 'jenis', v_jenis, 'status', 'Menunggu Tutor', 'teks', 'Menunggu persetujuan tutor.', 'waktu', v_row->>'Waktu', 'terbuka', true);
  update public.uj_status set bahan = bahan || jsonb_build_object('ajuTerbuka', true),
    data = jsonb_set(data, '{uj,pengajuan}', v_peng)
  where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'lembar', 'upd', jsonb_build_object('AJU', jsonb_build_array(v_row)),
    'notif', case when v_jenis = 'Remedial' then jsonb_build_array(jsonb_build_object('fn', 'remedialBaru', 'idUjian', p_id_ujian, 'idRombel', t.id_rombel, 'nama', p_nama, 'id', v_id)) else '[]'::jsonb end,
    'catat', jsonb_build_object('peran', 'Siswa', 'id', t.id_rombel, 'nama', p_nama, 'aksi', 'Ajukan ' || lower(v_jenis) || ' ujian',
      'detail', coalesce(uj->>'jenisUjian', '') || ' Semester ' || coalesce(uj->>'smt', ''))));
  d := public.uj_status(p_tanda, p_nama, p_id_ujian, p_id_mapel);
  return jsonb_build_object('sukses', true, 'id', v_id, 'jenis', v_jenis, 'uj', d->'uj', 'sumber', 'supabase');
end $$;


--
-- Name: uj_awasan_set(jsonb, jsonb, boolean, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_awasan_set(p_perangkat jsonb, p_tambah jsonb, p_penuh boolean, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if jsonb_typeof(p_perangkat) = 'array' then
    if p_penuh then delete from public.uj_perangkat where true; end if;
    delete from public.uj_perangkat p using jsonb_array_elements(p_perangkat) e
     where p.id_ujian = e->>'u' and p.id_rombel = e->>'r' and p.kunci_nama = e->>'k';
    insert into public.uj_perangkat (id_ujian, id_rombel, kunci_nama, sidik, model)
    select e->>'u', e->>'r', e->>'k', e->>'sidik', coalesce(e->>'model', '') from jsonb_array_elements(p_perangkat) e
     where coalesce(e->>'sidik', '') <> '' on conflict do nothing;
  end if;
  if jsonb_typeof(p_tambah) = 'array' then
    if p_penuh then delete from public.uj_tambah where true; end if;
    insert into public.uj_tambah (id_ujian, id_rombel, kunci_nama, menit)
    select e->>'u', e->>'r', e->>'k', coalesce((e->>'menit')::int, 0) from jsonb_array_elements(p_tambah) e
    on conflict (id_ujian, id_rombel, kunci_nama) do update set menit = excluded.menit;
  end if;
  delete from public.uj_detak where terakhir_ms < private.ms_kini() - 7 * 86400000::bigint;
  return 1;
end;
$$;


--
-- Name: uj_detak(text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_detak(p_tanda text, p_nama text, p_id_ujian text, p_perangkat text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  t record; v_now bigint := private.ms_kini(); v_id text; v_model text; v_sidik text; pd public.uj_perangkat; v_sbl bigint; v_tw int;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama or coalesce(p_id_ujian, '') = '' then
    return jsonb_build_object('lama', true, 'alasan', 'tanda');
  end if;
  v_id := btrim(split_part(coalesce(p_perangkat, ''), '|', 1));
  v_model := left(btrim(substr(coalesce(p_perangkat, ''), length(split_part(coalesce(p_perangkat, ''), '|', 1)) + 2)), 60);
  if v_model = '' then v_model := 'perangkat tidak dikenal'; end if;
  if v_id <> '' then
    v_sidik := md5(v_id);
    select * into pd from public.uj_perangkat where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
    if found and pd.sidik <> v_sidik then
      return jsonb_build_object('sukses', true, 'perangkatLain', true, 'pesan', 'Ujian ini terdaftar di perangkat lain (' || pd.model || ').');
    end if;
  end if;
  select terakhir_ms into v_sbl from public.uj_detak where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  if v_sbl is not null and v_now - v_sbl > 3 * 60000 then
    insert into public.bl_antrean (jenis, data) values ('pelanggaran', jsonb_build_object(
      'idUjian', p_id_ujian, 'idRombel', t.id_rombel, 'nama', p_nama, 'jenis', 'Koneksi terputus',
      'detail', 'Tidak tersambung ' || round((v_now - v_sbl) / 60000.0) || ' menit', 'oleh', 'Jaringan'));
  end if;
  insert into public.uj_detak (id_ujian, id_rombel, kunci_nama, terakhir_ms) values (p_id_ujian, t.id_rombel, t.kunci_nama, v_now)
  on conflict (id_ujian, id_rombel, kunci_nama) do update set terakhir_ms = excluded.terakhir_ms;
  select menit into v_tw from public.uj_tambah where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  return jsonb_build_object('sukses', true, 'tambahMenit', coalesce(v_tw, 0), 'detik', 60);
end;
$$;


--
-- Name: uj_detak_baca(text[], text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_detak_baca(p_kunci text[], p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  select coalesce(jsonb_object_agg(d.id_ujian || '|' || d.id_rombel || '|' || d.kunci_nama, d.terakhir_ms), '{}'::jsonb) into v
    from public.uj_detak d where (d.id_ujian || '|' || d.id_rombel || '|' || d.kunci_nama) = any(p_kunci);
  return v;
end;
$$;


--
-- Name: uj_kirim(text, text, text, text, text, jsonb, text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_kirim(p_tanda text, p_nama text, p_id_ujian text, p_id_mapel text, p_kode text, p_jawaban jsonb, p_perangkat text, p_paksa boolean) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  t record; s public.uj_status; b jsonb; d jsonb; uj jsonb; v_now bigint := private.ms_kini(); v_alasan text; v_tw int; v_wm bigint;
  v_durasi int; v_dmateri int; v_ronde int; v_jenis text; pk public.uj_paket; pd public.uj_perangkat; v_id text;
  v_n int; v_poin float8; v_total float8 := 0; v_maks float8 := 0; v_benar int := 0; e jsonb; v_pilih text;
  v_nilai float8; v_maksb float8; v_persen float8; v_lama float8; v_akhir float8; v_persen_akhir float8; v_kkm float8;
  v_tahan jsonb; v_terbaik boolean; r jsonb; v_berat boolean;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama or coalesce(p_id_ujian, '') = '' then
    return jsonb_build_object('lama', true, 'alasan', 'tanda');
  end if;
  select * into s from public.uj_status where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama for update;
  v_alasan := private.uj_cek(s, p_id_mapel);
  if v_alasan <> '' then return jsonb_build_object('lama', true, 'alasan', v_alasan); end if;
  b := s.bahan; d := s.data;
  if coalesce(b->>'kodeHash', '') = '' or private.sha256_hex(upper(btrim(coalesce(p_kode, '')))) <> b->>'kodeHash' then
    return jsonb_build_object('lama', true, 'alasan', 'kode');
  end if;
  if coalesce(b->>'st', '') <> 'Berlangsung' then return jsonb_build_object('lama', true, 'alasan', 'sesi'); end if;
  -- E3b: kirim otomatis sesudah pelanggaran berat (kunci sementara dilepas, seperti pwLepasUntukKirim_)
  v_berat := coalesce(p_paksa, false) and coalesce((b->>'berat')::boolean, false);
  if coalesce(p_paksa, false) and not v_berat then return jsonb_build_object('lama', true, 'alasan', 'paksa'); end if;
  if coalesce((b->>'terkunci')::boolean, false) and not v_berat then return jsonb_build_object('lama', true, 'alasan', 'terkunci'); end if;
  select menit into v_tw from public.uj_tambah where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  v_tw := coalesce(v_tw, 0);
  v_wm := coalesce((b->>'wm')::bigint, 0); v_durasi := coalesce((b->>'durasi')::int, 0);
  v_dmateri := case when v_durasi > 0 then 0 else coalesce(nullif((d->>'durasiMenit')::int, 0), 0) end;
  if v_wm <= 0 or v_now > v_wm + (v_durasi + v_tw + 3) * 60000::bigint
     or (v_dmateri > 0 and v_now > v_wm + (v_dmateri + 3) * 60000::bigint) then
    return jsonb_build_object('lama', true, 'alasan', 'waktu');
  end if;
  v_id := btrim(split_part(coalesce(p_perangkat, ''), '|', 1));
  if v_id <> '' then
    select * into pd from public.uj_perangkat where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
    if found and pd.sidik <> md5(v_id) then return jsonb_build_object('lama', true, 'alasan', 'perangkat'); end if;
  end if;
  v_ronde := coalesce((b->>'rondeAktif')::int, (b->>'ronde')::int, 0);
  v_jenis := coalesce(b->>'jenisAktif', b->>'jenisSitting', 'Awal');
  select * into pk from public.uj_paket where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama and ronde = v_ronde;
  if not found or jsonb_array_length(pk.kunci) = 0 then return jsonb_build_object('lama', true, 'alasan', 'paket'); end if;

  -- penilaian: sama dengan waSubmitUjianAsli_ + ujSetelahKirim_ (urutan penjumlahan float sama)
  v_n := jsonb_array_length(pk.kunci); v_poin := 100.0::float8 / v_n;
  for e in select x from jsonb_array_elements(pk.kunci) x loop
    v_maks := v_maks + v_poin;
    v_pilih := upper(btrim(coalesce(p_jawaban->>(e->>0), '')));
    if v_pilih <> '' and v_pilih = e->>1 then v_total := v_total + v_poin; v_benar := v_benar + 1; end if;
  end loop;
  v_nilai := private.js_round(v_total * 100) / 100;
  v_maksb := private.js_round(v_maks * 100) / 100;
  if v_maksb = 0 then v_maksb := 100; end if;
  v_persen := case when v_maksb > 0 then private.js_round((v_nilai / v_maksb) * 1000) / 10 else 0 end;
  v_lama := (b->>'nilaiLama')::float8;
  v_akhir := case when v_ronde > 0 and v_lama is not null and v_lama > v_nilai then v_lama else v_nilai end;
  v_persen_akhir := case when v_akhir = v_nilai then v_persen when v_maksb > 0 then private.js_round((v_akhir / v_maksb) * 1000) / 10 else 0 end;
  v_kkm := coalesce((b->>'kkm')::float8, 0);
  v_tahan := case when jsonb_typeof(d->'nilaiTertahan') = 'object' then d->'nilaiTertahan' else null end;

  r := jsonb_build_object('sukses', true, 'nilaiTotal', v_nilai, 'nilaiMaks', v_maksb, 'jumlahBenar', v_benar, 'totalSoal', v_n,
    'nilaiRonde', v_nilai, 'nilaiAkhir', v_akhir, 'persen', v_persen_akhir, 'kkm', v_kkm, 'lulus', v_persen_akhir >= v_kkm,
    'ronde', v_ronde, 'jenisSitting', v_jenis, 'sumber', 'supabase');
  if v_tahan is not null then r := r || jsonb_build_object('nilaiTotal', null, 'jumlahBenar', null, 'nilaiTertahan', v_tahan); end if;
  if v_berat then r := r || jsonb_build_object('pelanggaranBerat', true); end if;

  -- status siswa seketika: selesai + nilai terbaik (hasil = baris HASIL; terbaik menurut persen)
  v_terbaik := (b->>'persen') is null or v_persen > (b->>'persen')::float8;
  b := b || jsonb_build_object('st', 'Selesai', 'hasilAda', true, 'terkunci', false, 'nilaiLama', v_akhir,
    'pernahSusulan', coalesce((b->>'pernahSusulan')::boolean, false) or v_jenis = 'Susulan');
  if v_terbaik then b := b || jsonb_build_object('persen', v_persen); end if;
  b := b - 'rondeAktif' - 'jenisAktif';
  uj := coalesce(d->'uj', '{}'::jsonb) || jsonb_build_object('sudahMengerjakan', true,
    'jumlahSitting', coalesce((d->'uj'->>'jumlahSitting')::int, 0) + 1);
  if v_terbaik and v_tahan is null then
    uj := uj || jsonb_build_object('nilai', jsonb_build_object('nilai', v_nilai, 'maks', v_maksb, 'persen', v_persen), 'lulus', v_persen >= v_kkm);
    d := d || jsonb_build_object('nilaiTotal', v_nilai, 'nilaiMaks', v_maksb);
  end if;
  d := d || jsonb_build_object('uj', uj);
  update public.uj_status set bahan = b, data = d, lokal_ms = v_now
   where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;

  insert into public.bl_antrean (jenis, data) values ('ujian_kirim', jsonb_build_object(
    'idUjian', p_id_ujian, 'idRombel', t.id_rombel, 'nama', p_nama, 'idMapel', p_id_mapel, 'waktuMs', v_now,
    'jawaban', coalesce(p_jawaban, '{}'::jsonb), 'nilai', v_nilai, 'maks', v_maksb, 'benar', v_benar, 'total', v_n,
    'ronde', v_ronde, 'jenis', v_jenis, 'berat', v_berat));
  return r;
end;
$$;


--
-- Name: uj_kode_buat(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_kode_buat(p_tanda text, p_id_mapel text, p_opsi jsonb) RETURNS jsonb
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


--
-- Name: uj_kode_daftar(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_kode_daftar(p_tanda text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb := private.uj_kode_ctx(p_tanda, p_id_mapel);
begin
  if c is null then return jsonb_build_object('lama', true); end if;
  return jsonb_build_object('siswa', private.uj_kode_daftar_staf(c->>'id', p_id_mapel, c->>'idRombel'), 'panjang', 6, 'sumber', 'supabase');
end $$;


--
-- Name: uj_kode_massal(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_kode_massal(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.pw_staf; r record; v_baru text; v_coba int; v_ubah jsonb := '[]'; v_sudah int := 0; v_total int := 0;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = v_id;
  if not found or not exists (select 1 from public.uj_kode limit 1) then return jsonb_build_object('lama', true); end if;
  if not st.kelola then return jsonb_build_object('galat', 'Masa ujian dikelola Admin, Superadmin, Kepala Sekolah, atau Koordinator Kurikulum.'); end if;
  perform pg_advisory_xact_lock(hashtext('uj_kode'));
  for r in select * from public.uj_kode order by id_rombel, nama loop
    v_total := v_total + 1;
    if r.kode <> '' then v_sudah := v_sudah + 1; continue; end if;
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
  if jsonb_array_length(v_ubah) > 0 then
    insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'kode', 'kode', v_ubah,
      'catat', jsonb_build_object('peran', st.peran, 'id', '-', 'nama', st.nama, 'aksi', 'Generate kode akses massal',
        'detail', jsonb_array_length(v_ubah) || ' kode baru (' || v_sudah || ' sudah punya)')));
  end if;
  return jsonb_build_object('dibuat', jsonb_array_length(v_ubah), 'sudahAda', v_sudah, 'total', v_total, 'sumber', 'supabase');
end $$;


--
-- Name: uj_lapor(text, text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_lapor(p_tanda text, p_nama text, p_id_ujian text, p_id_mapel text, p_kode text, p_jenis text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  t record; s public.uj_status; b jsonb; v_now bigint := private.ms_kini(); v_alasan text; v_batas int; v_pim int; v_brt int;
  v_coba int; v_kunci boolean; v_ke int; v_tryout boolean; v_berat_lama boolean; v_berat boolean := false; v_baru_berat boolean := false;
  v_otomatis boolean := false; r jsonb;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama or coalesce(p_id_ujian, '') = '' then
    return jsonb_build_object('lama', true, 'alasan', 'tanda');
  end if;
  select * into s from public.uj_status where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama for update;
  v_alasan := private.uj_cek(s, p_id_mapel);
  if v_alasan <> '' then return jsonb_build_object('lama', true, 'alasan', v_alasan); end if;
  b := s.bahan;
  if coalesce(b->>'kodeHash', '') = '' or private.sha256_hex(upper(btrim(coalesce(p_kode, '')))) <> b->>'kodeHash' then
    return jsonb_build_object('lama', true, 'alasan', 'kode');
  end if;
  if coalesce(b->>'st', '') <> 'Berlangsung' or jsonb_typeof(b->'sanksi') <> 'object' or b->>'percobaan' is null then
    return jsonb_build_object('lama', true, 'alasan', 'sesi');
  end if;
  v_batas := coalesce((b->'sanksi'->>'batas')::int, 3); v_pim := coalesce((b->'sanksi'->>'pimpinanMulai')::int, 2);
  v_brt := coalesce((b->'sanksi'->>'beratMulai')::int, 3);
  v_coba := coalesce((b->>'percobaan')::int, 0) + 1;
  v_kunci := v_coba >= v_batas;
  v_tryout := coalesce((b->>'tryout')::boolean, false);
  v_berat_lama := coalesce((b->>'berat')::boolean, false);
  v_ke := coalesce((b->>'kunciLog')::int, 0);
  r := jsonb_build_object('percobaan', v_coba, 'terkunci', v_kunci, 'batasPercobaan', v_batas, 'sumber', 'supabase');
  if v_kunci then
    v_ke := v_ke + 1;
    if v_ke >= v_brt and not v_berat_lama then
      v_baru_berat := true;
      if not v_tryout then v_otomatis := true; v_berat := true; end if;
    elsif v_berat_lama and not v_tryout then
      v_otomatis := true; v_berat := true;
    end if;
    r := r || jsonb_build_object('kunciKe', v_ke, 'kirimOtomatis', v_otomatis, 'perluPimpinan', not v_tryout and v_ke >= v_pim);
  end if;
  b := b || jsonb_build_object('percobaan', v_coba, 'kunciLog', v_ke);
  if v_kunci then b := b || jsonb_build_object('terkunci', true); end if;
  if v_baru_berat and not v_tryout then b := b || jsonb_build_object('berat', true); end if;
  update public.uj_status set bahan = b, lokal_ms = v_now
   where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  insert into public.bl_antrean (jenis, data) values ('ujian_lapor', jsonb_build_object(
    'idUjian', p_id_ujian, 'idRombel', t.id_rombel, 'nama', p_nama, 'jenis', coalesce(p_jenis, ''), 'percobaan', v_coba,
    'terkunci', v_kunci, 'batas', v_batas, 'waktuMs', v_now));
  return r;
end;
$$;


--
-- Name: uj_mulai(text, text, text, text, text, text, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_mulai(p_tanda text, p_nama text, p_id_ujian text, p_id_mapel text, p_kode text, p_pin text, p_token text, p_perangkat text, p_lokasi jsonb DEFAULT NULL::jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  t record; s public.uj_status; b jsonb; d jsonb; v_now bigint := private.ms_kini(); v_alasan text; v_tw int; v_st text; v_wm bigint;
  v_durasi int; v_ronde int; v_jenis text; v_akses jsonb := null; a jsonb; v_lanjut boolean := false; v_mulai bigint; v_token text;
  v_id text; v_model text; v_sidik text := ''; pd public.uj_perangkat; v_baru boolean := false; pk public.uj_paket; v_pepper text;
  v_dmateri int;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama or coalesce(p_id_ujian, '') = '' then
    return jsonb_build_object('lama', true, 'alasan', 'tanda');
  end if;
  select * into s from public.uj_status where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama for update;
  v_alasan := private.uj_cek(s, p_id_mapel);
  if v_alasan <> '' then return jsonb_build_object('lama', true, 'alasan', v_alasan); end if;
  b := s.bahan; d := s.data;
  -- v1.114.0: perangkat web hanya untuk masa ujian APK+Web (selain itu Apps Script menolak dengan pesan)
  if coalesce(p_perangkat, '') like 'web-%' and not coalesce((b->>'bolehWeb')::boolean, false) then
    return jsonb_build_object('lama', true, 'alasan', 'web');
  end if;
  if coalesce(b->>'gerbang', 'x') <> '' or coalesce(b->>'mode', '') = 'Kertas' or coalesce(b->>'kodeHash', '') = '' then
    return jsonb_build_object('lama', true, 'alasan', 'gerbang');
  end if;
  if private.sha256_hex(upper(btrim(coalesce(p_kode, '')))) <> b->>'kodeHash' then return jsonb_build_object('lama', true, 'alasan', 'kode'); end if;
  if coalesce(b->>'pinHash', '') <> '' then
    select nilai into v_pepper from private.konfig where kunci = 'pepper';
    if v_pepper is null or coalesce(p_pin, '') = ''
       or private.sha256_hex(v_pepper || ':pin:' || coalesce(b->>'pinGaram', '') || ':' || btrim(p_pin)) <> b->>'pinHash' then
      return jsonb_build_object('lama', true, 'alasan', 'pin');
    end if;
  end if;
  if coalesce((b->>'terkunci')::boolean, false) then return jsonb_build_object('lama', true, 'alasan', 'terkunci'); end if;
  -- v1.131.0: verifikasi lokasi GPS (masa ujian yang mewajibkan). Gagal -> Apps Script memberi pesan & mencatat (fake GPS = pelanggaran).
  if jsonb_typeof(b->'lokasi') = 'object' and coalesce(b->>'st', '') <> 'Berlangsung' then
    if p_lokasi is null or jsonb_typeof(p_lokasi->'lat') <> 'number' or jsonb_typeof(p_lokasi->'lng') <> 'number'
       or p_lokasi->'palsu' = 'true'::jsonb
       or (jsonb_typeof(p_lokasi->'akurasi') = 'number' and (p_lokasi->>'akurasi')::float8 > 100)
       or private.jarak_m((p_lokasi->>'lat')::float8, (p_lokasi->>'lng')::float8, (b->'lokasi'->>'lat')::float8, (b->'lokasi'->>'lng')::float8)
          > coalesce((b->'lokasi'->>'radius')::float8, 30) then
      return jsonb_build_object('lama', true, 'alasan', 'lokasi');
    end if;
  end if;

  select menit into v_tw from public.uj_tambah where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  v_tw := coalesce(v_tw, 0);
  v_st := coalesce(b->>'st', ''); v_wm := coalesce((b->>'wm')::bigint, 0); v_durasi := coalesce((b->>'durasi')::int, 0);
  v_ronde := coalesce((b->>'ronde')::int, 0); v_jenis := coalesce(b->>'jenisSitting', 'Awal');
  if v_st = 'Berlangsung' then
    if v_wm <= 0 or v_now > v_wm + (v_durasi + v_tw + 3) * 60000::bigint then return jsonb_build_object('lama', true, 'alasan', 'kedaluwarsa'); end if;
    v_lanjut := true; v_mulai := v_wm; v_ronde := coalesce((b->>'rondeAktif')::int, v_ronde);
  else
    for a in select x from jsonb_array_elements(coalesce(b->'akses', '[]'::jsonb)) x loop
      if v_now >= (a->>'mulaiMs')::bigint and v_now <= (a->>'selesaiMs')::bigint then v_akses := a; end if;
    end loop;
    if v_akses is not null then
      v_ronde := v_ronde + 1; v_jenis := coalesce(v_akses->>'jenis', v_jenis);
    else
      if v_now < (b->>'mulaiMs')::bigint or v_now > (b->>'masukSampaiMs')::bigint then return jsonb_build_object('lama', true, 'alasan', 'jadwal'); end if;
      if v_st = 'Selesai' or coalesce((b->>'hasilAda')::boolean, false) then return jsonb_build_object('lama', true, 'alasan', 'selesai'); end if;
      if coalesce(b->>'slot', '') <> '' then
        select token into v_token from public.uj_token where slot = b->>'slot';
        if v_token is null then return jsonb_build_object('lama', true, 'alasan', 'token'); end if;
        if v_token <> '' and upper(btrim(coalesce(p_token, ''))) <> upper(v_token) then return jsonb_build_object('lama', true, 'alasan', 'token'); end if;
      end if;
    end if;
    v_mulai := v_now;
  end if;

  -- satu perangkat per siswa per ujian
  v_id := btrim(split_part(coalesce(p_perangkat, ''), '|', 1));
  v_model := left(btrim(substr(coalesce(p_perangkat, ''), length(split_part(coalesce(p_perangkat, ''), '|', 1)) + 2)), 60);
  if v_model = '' then v_model := 'perangkat tidak dikenal'; end if;
  if v_id = '' then
    if coalesce((b->>'masa')::boolean, false) then return jsonb_build_object('lama', true, 'alasan', 'perangkat'); end if;
  else
    v_sidik := md5(v_id);
    select * into pd from public.uj_perangkat where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
    if found and pd.sidik <> v_sidik then return jsonb_build_object('lama', true, 'alasan', 'perangkat'); end if;
    if not found then
      insert into public.uj_perangkat (id_ujian, id_rombel, kunci_nama, sidik, model) values (p_id_ujian, t.id_rombel, t.kunci_nama, v_sidik, v_model);
      v_baru := true;
    end if;
  end if;

  select * into pk from public.uj_paket where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama and ronde = v_ronde;
  if not found or jsonb_array_length(pk.soal) = 0 then
    if v_baru then delete from public.uj_perangkat where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama; end if;
    return jsonb_build_object('lama', true, 'alasan', 'paket');
  end if;

  -- status siswa diperbarui seketika (halaman status & kirim membaca ini)
  b := b || jsonb_build_object('st', 'Berlangsung', 'wm', v_mulai, 'rondeAktif', v_ronde, 'jenisAktif', v_jenis, 'terkunci', false);
  if v_akses is not null then
    b := b || jsonb_build_object('ronde', v_ronde, 'jenisSitting', v_jenis, 'akses',
      coalesce((select jsonb_agg(x) from jsonb_array_elements(b->'akses') x where x <> v_akses), '[]'::jsonb));
  end if;
  d := jsonb_set(d, '{uj,ronde}', to_jsonb(v_ronde));
  update public.uj_status set bahan = b, data = d, lokal_ms = v_now
   where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;

  if not v_lanjut then
    insert into public.bl_antrean (jenis, data) values ('ujian_mulai', jsonb_build_object(
      'idUjian', p_id_ujian, 'idRombel', t.id_rombel, 'nama', p_nama, 'idMapel', p_id_mapel, 'waktuMs', v_mulai, 'ronde', v_ronde,
      'jenis', v_jenis, 'akses', v_akses, 'perangkat', case when v_baru then jsonb_build_object('sidik', v_sidik, 'model', v_model) else null end));
  elsif v_baru then
    insert into public.bl_antrean (jenis, data) values ('ujian_perangkat', jsonb_build_object(
      'idUjian', p_id_ujian, 'idRombel', t.id_rombel, 'nama', p_nama, 'sidik', v_sidik, 'model', v_model));
  end if;

  v_dmateri := case when v_durasi > 0 then v_durasi else coalesce(nullif((d->>'durasiMenit')::int, 0), 0) end;
  return jsonb_build_object('sukses', true, 'soal', pk.soal, 'durasiMenit', v_dmateri + v_tw, 'waktuMulaiMs', v_mulai,
    'tambahMenit', case when v_tw > 0 then v_tw else null end, 'jenisSitting', v_jenis, 'sumber', 'supabase', 'sekarangMs', v_now);
end;
$$;


--
-- Name: uj_paket_set(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_paket_set(p_baris jsonb, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.uj_paket (id_ujian, id_rombel, kunci_nama, ronde, soal, kunci, sidik)
  select e->>'u', e->>'r', e->>'k', (e->>'ronde')::int, e->'soal', e->'kunci', coalesce(e->>'sidik', '')
    from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) e
  on conflict (id_ujian, id_rombel, kunci_nama, ronde) do update set soal = excluded.soal, kunci = excluded.kunci, sidik = excluded.sidik;
  get diagnostics n = row_count;
  return n;
end;
$$;


--
-- Name: uj_paket_sidik(text[], text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_paket_sidik(p_ujian text[], p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  select coalesce(jsonb_object_agg(id_ujian || '|' || id_rombel || '|' || kunci_nama || '|' || ronde, sidik), '{}'::jsonb) into v
    from public.uj_paket where id_ujian = any(coalesce(p_ujian, array[]::text[]));
  return v;
end;
$$;


--
-- Name: uj_pepper_set(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_pepper_set(p_pepper text, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  delete from private.konfig where kunci = 'pepper';
  if coalesce(p_pepper, '') <> '' then insert into private.konfig (kunci, nilai) values ('pepper', p_pepper); end if;
  return 1;
end;
$$;


--
-- Name: uj_perm_aksi(text, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_perm_aksi(p_tanda text, p_aksi text, p_id_perm text, p_isi jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb := private.uj_staf_ctx(p_tanda); v_peran text; x jsonb; v_cat text; v_now text := private.uj_wkt(); v_upd jsonb := jsonb_build_object('AJU', '[]'::jsonb, 'PERM', '[]'::jsonb, 'AKSES', '[]'::jsonb, 'CABUT', '[]'::jsonb);
  a jsonb; v_tujuan text; v_put text; v_m bigint; v_s bigint; s jsonb; ak jsonb; v_n int := 0; v_ret jsonb; v_catat jsonb; v_ajust text;
begin
  if c is null then return jsonb_build_object('lama', true); end if;
  v_peran := c->>'peran';
  select data into x from public.uj_lembar where tab = 'PERM' and kunci = coalesce(p_id_perm, '') for update;
  if x is null then return jsonb_build_object('galat', 'Permohonan tidak ditemukan.'); end if;
  v_cat := left(btrim(regexp_replace(coalesce(p_isi->>'catatan', ''), '\s+', ' ', 'g')), 300);
  if p_aksi = 'disposisi' then
    if v_peran <> 'Admin' then return jsonb_build_object('galat', 'Fitur ini khusus admin.'); end if;
    v_tujuan := coalesce(p_isi->>'tujuan', '');
    if v_tujuan not in ('Kepala Sekolah', 'Koordinator Kurikulum') then return jsonb_build_object('galat', 'Pilih tujuan disposisi: Kepala Sekolah atau Koordinator Kurikulum.'); end if;
    if x->>'Status' not in ('Menunggu Admin', 'Didisposisikan') then return jsonb_build_object('galat', 'Permohonan ini tidak dapat didisposisikan (status: ' || (x->>'Status') || ').'); end if;
    x := x || jsonb_build_object('Status', 'Didisposisikan', 'Tujuan', v_tujuan, 'Waktu Disposisi', v_now, 'Catatan Admin', case when v_cat <> '' then v_cat else coalesce(x->>'Catatan Admin', '') end);
    v_ret := jsonb_build_object('sukses', true, 'peringatan', case when coalesce(((select data->'peta' from public.uj_lembar where tab = 'REF' and kunci = 'pimpinan')->>v_tujuan)::int, 0) > 0 then ''
      else 'Belum ada akun aktif berperan ' || v_tujuan || '. Tambahkan di menu Kelola Pengguna agar permohonan dapat diputuskan.' end);
    v_catat := jsonb_build_object('aksi', 'Disposisi permohonan ujian', 'detail', (x->>'Jenis') || ' ke ' || v_tujuan);
  elsif p_aksi = 'tolak' then
    if v_peran <> 'Admin' then return jsonb_build_object('galat', 'Fitur ini khusus admin.'); end if;
    if length(v_cat) < 5 then return jsonb_build_object('galat', 'Tuliskan alasan penolakan (minimal 5 karakter).'); end if;
    if x->>'Status' not in ('Menunggu Admin', 'Didisposisikan') then return jsonb_build_object('galat', 'Permohonan ini sudah diputuskan (status: ' || (x->>'Status') || ').'); end if;
    x := x || jsonb_build_object('Status', 'Ditolak', 'Putusan', 'Ditolak admin', 'Pemutus', c->>'nama', 'Waktu Putusan', v_now, 'Catatan Admin', v_cat);
    v_ajust := 'Ditolak Admin';
    v_ret := jsonb_build_object('sukses', true);
    v_catat := jsonb_build_object('aksi', 'Tolak permohonan ujian', 'detail', x->>'Jenis');
  elsif p_aksi = 'putusan' then
    if v_peran not in ('Kepala Sekolah', 'Koordinator Kurikulum') then return jsonb_build_object('galat', 'Fitur ini khusus Kepala Sekolah dan Koordinator Kurikulum.'); end if;
    v_put := coalesce(p_isi->>'putusan', '');
    if v_put not in ('Setuju', 'Tolak') then return jsonb_build_object('galat', 'Pilih Setuju atau Tolak.'); end if;
    if v_put = 'Tolak' and length(v_cat) < 5 then return jsonb_build_object('galat', 'Tuliskan alasan penolakan (minimal 5 karakter).'); end if;
    if coalesce(x->>'Tujuan', '') <> v_peran then return jsonb_build_object('galat', 'Permohonan ini tidak didisposisikan kepada ' || v_peran || '.'); end if;
    if x->>'Status' <> 'Didisposisikan' then return jsonb_build_object('galat', 'Permohonan ini sudah diputuskan atau belum didisposisikan (status: ' || (x->>'Status') || ').'); end if;
    x := x || jsonb_build_object('Status', case when v_put = 'Setuju' then 'Disetujui' else 'Ditolak' end,
      'Putusan', case when v_put = 'Setuju' then 'Disetujui ' else 'Ditolak ' end || v_peran, 'Pemutus', c->>'nama', 'Waktu Putusan', v_now, 'Catatan Putusan', v_cat);
    if v_put = 'Tolak' then v_ajust := 'Ditolak Pimpinan'; end if;
    v_ret := jsonb_build_object('sukses', true);
    v_catat := jsonb_build_object('aksi', case when v_put = 'Setuju' then 'Setujui permohonan ujian' else 'Tolak permohonan ujian' end,
      'detail', (x->>'Jenis') || ' ' || (x->>'Jenis Ujian') || ' Semester ' || (x->>'Semester'));
  elsif p_aksi = 'buka' then
    if v_peran <> 'Admin' then return jsonb_build_object('galat', 'Fitur ini khusus admin.'); end if;
    if x->>'Status' <> 'Disetujui' then return jsonb_build_object('galat', 'Permohonan ini belum disetujui pimpinan (status: ' || (x->>'Status') || ').'); end if;
    if x->>'Jenis' = 'Perubahan' then return jsonb_build_object('lama', true, 'alasan', 'perubahan'); end if;   -- jadwal masih di Apps Script
    if not exists (select 1 from public.uj_lembar where tab = 'JDW' and kunci = x->>'ID Ujian') then return jsonb_build_object('galat', 'Jadwal ujian tidak ditemukan.'); end if;
    v_m := private.uj_ms_teks(coalesce(p_isi->>'mulaiTanggal', '') || ' ' || coalesce(p_isi->>'mulaiJam', ''));
    v_s := private.uj_ms_teks(coalesce(p_isi->>'selesaiTanggal', '') || ' ' || coalesce(p_isi->>'selesaiJam', ''));
    if v_m is null or v_s is null then return jsonb_build_object('galat', 'Isi tanggal dan jam akses dibuka serta ditutup.'); end if;
    if v_s <= v_m then return jsonb_build_object('galat', 'Waktu akses ditutup harus setelah waktu dibuka.'); end if;
    if v_s < private.ms_kini() then return jsonb_build_object('galat', 'Waktu akses sudah lewat.'); end if;
    if v_s - v_m > 60 * 24 * 3600000::bigint then return jsonb_build_object('galat', 'Rentang akses maksimal 60 hari.'); end if;
    if not (coalesce(x->>'Siswa', '') ~ '^\s*\[') or jsonb_array_length((x->>'Siswa')::jsonb) = 0 then return jsonb_build_object('galat', 'Permohonan tidak memuat siswa.'); end if;
    for s in select y from jsonb_array_elements((x->>'Siswa')::jsonb) y loop
      ak := private.uj_akses_buka(x->>'ID Ujian', s->>'idRombel', s->>'nama', x->>'Jenis', v_m, v_s, x->>'ID', c->>'nama');
      v_upd := jsonb_set(v_upd, '{AKSES}', (v_upd->'AKSES') || jsonb_build_array(ak->'baru'));
      v_upd := jsonb_set(v_upd, '{CABUT}', (v_upd->'CABUT') || (ak->'cabut'));
      v_n := v_n + 1;
    end loop;
    x := x || jsonb_build_object('Status', 'Akses Dibuka', 'Akses Mulai', private.uj_fmt(v_m, 'YYYY-MM-DD HH24:MI'), 'Akses Selesai', private.uj_fmt(v_s, 'YYYY-MM-DD HH24:MI'),
      'Dibuka Oleh', c->>'nama', 'Waktu Dibuka', v_now, 'Catatan Admin', case when v_cat <> '' then v_cat else coalesce(x->>'Catatan Admin', '') end);
    v_ajust := 'Akses Dibuka';
    v_ret := jsonb_build_object('sukses', true, 'jenis', x->>'Jenis', 'siswa', v_n,
      'mulai', (array['Minggu','Senin','Selasa','Rabu','Kamis','Jumat','Sabtu'])[extract(dow from to_timestamp(v_m / 1000.0) at time zone 'Asia/Jakarta')::int + 1] || ', ' || private.uj_fmt(v_m, 'DD/MM/YYYY HH24:MI'),
      'selesai', (array['Minggu','Senin','Selasa','Rabu','Kamis','Jumat','Sabtu'])[extract(dow from to_timestamp(v_s / 1000.0) at time zone 'Asia/Jakarta')::int + 1] || ', ' || private.uj_fmt(v_s, 'DD/MM/YYYY HH24:MI'));
    v_catat := jsonb_build_object('aksi', 'Buka akses ujian ' || lower(x->>'Jenis'), 'detail', v_n || ' siswa · ' || private.uj_fmt(v_m, 'YYYY-MM-DD HH24:MI') || ' s/d ' || private.uj_fmt(v_s, 'YYYY-MM-DD HH24:MI'));
  else
    return jsonb_build_object('galat', 'Tindakan tidak dikenal.');
  end if;
  perform private.uj_lembar_tulis('PERM', x);
  v_upd := jsonb_set(v_upd, '{PERM}', jsonb_build_array(x));
  if v_ajust is not null then
    for a in select data from public.uj_lembar where tab = 'AJU' and data->>'ID Permohonan' = x->>'ID' loop
      a := a || jsonb_build_object('Status', v_ajust);
      perform private.uj_lembar_tulis('AJU', a);
      v_upd := jsonb_set(v_upd, '{AJU}', (v_upd->'AJU') || jsonb_build_array(a));
    end loop;
  end if;
  insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'lembar', 'upd', v_upd, 'notif', '[]'::jsonb,
    'catat', v_catat || jsonb_build_object('peran', c->>'peran', 'id', x->>'ID Mapel', 'nama', c->>'nama')));
  return v_ret || jsonb_build_object('sumber', 'supabase');
end $$;


--
-- Name: uj_perubahan_ajukan(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_perubahan_ajukan(p_tanda text, p_id_mapel text, p_d jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb := private.uj_staf_ctx(p_tanda); v_smt int; v_jenis text; j jsonb; v_tgl text; v_jam text; v_ms bigint; v_alasan text; v_id text; v_row jsonb;
begin
  if c is null then return jsonb_build_object('lama', true); end if;
  if c->>'peran' not in ('Tutor', 'Admin') or not coalesce((c->'boleh'->>p_id_mapel)::boolean, false) then return jsonb_build_object('lama', true); end if;
  v_smt := nullif(p_d->>'smt', '')::int; v_jenis := upper(coalesce(p_d->>'jenis', ''));
  select l.data into j from public.uj_lembar l where l.tab = 'JDW' and l.data->>'kunci' = p_id_mapel || '|' || v_smt || '|' || v_jenis limit 1;
  if j is null then return jsonb_build_object('galat', 'Jadwal belum ditetapkan.'); end if;
  if (j->>'mulaiMs')::bigint <= private.ms_kini() then return jsonb_build_object('galat', 'Ujian sudah dimulai atau lewat. Siswa yang berhalangan mengajukan susulan.'); end if;
  v_tgl := private.uj_tgl(p_d->>'tanggal'); v_jam := private.uj_jam(p_d->>'jam');
  v_alasan := left(btrim(regexp_replace(coalesce(p_d->>'alasan', ''), '\s+', ' ', 'g')), 300);
  begin v_ms := (extract(epoch from ((v_tgl || ' ' || v_jam)::timestamp at time zone 'Asia/Jakarta')) * 1000)::bigint;
  exception when others then v_ms := null; end;
  if coalesce(v_tgl, '') = '' or coalesce(v_jam, '') = '' or v_ms is null then return jsonb_build_object('galat', 'Tanggal dan jam usulan wajib diisi.'); end if;
  if v_ms < private.ms_kini() then return jsonb_build_object('galat', 'Usulan waktu sudah lewat.'); end if;
  if length(v_alasan) < 15 then return jsonb_build_object('galat', 'Tuliskan alasan perubahan (minimal 15 karakter).'); end if;
  perform pg_advisory_xact_lock(hashtext('uj_perubahan|' || (j->>'idUjian')));
  if exists (select 1 from public.uj_lembar where tab = 'PERM' and data->>'ID Ujian' = j->>'idUjian' and data->>'Jenis' = 'Perubahan'
             and data->>'Status' in ('Menunggu Admin', 'Didisposisikan', 'Disetujui')) then
    return jsonb_build_object('galat', 'Sudah ada permohonan perubahan yang sedang diproses untuk ujian ini.');
  end if;
  v_id := private.uj_id('PRM-');
  v_row := jsonb_build_object('ID', v_id, 'Waktu', private.uj_wkt(), 'Jenis', 'Perubahan', 'ID Mapel', p_id_mapel, 'Semester', v_smt::text, 'Jenis Ujian', v_jenis,
    'ID Ujian', j->>'idUjian', 'Diajukan Oleh', c->>'nama', 'Siswa', '[]', 'Alasan', v_alasan, 'Usulan Tanggal', v_tgl, 'Usulan Jam', v_jam, 'Status', 'Menunggu Admin',
    'Tujuan', '', 'Waktu Disposisi', '', 'Putusan', '', 'Pemutus', '', 'Waktu Putusan', '', 'Catatan Putusan', '', 'Akses Mulai', '', 'Akses Selesai', '',
    'Dibuka Oleh', '', 'Waktu Dibuka', '', 'Catatan Admin', '');
  perform private.uj_lembar_tulis('PERM', v_row);
  insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'lembar', 'upd', jsonb_build_object('PERM', jsonb_build_array(v_row)),
    'catat', jsonb_build_object('peran', c->>'peran', 'id', p_id_mapel, 'nama', c->>'nama', 'aksi', 'Ajukan perubahan jadwal ' || v_jenis,
      'detail', 'Semester ' || v_smt || ' · usulan ' || v_tgl || ' ' || v_jam)));
  return jsonb_build_object('sukses', true, 'id', v_id, 'sumber', 'supabase');
end $$;


--
-- Name: uj_sanksi_baca(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_sanksi_baca(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.pw_staf; s jsonb;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = v_id;
  select data->'peta' into s from public.uj_lembar where tab = 'SANKSI' and kunci = 'cfg';
  if st.id_staf is null or s is null then return jsonb_build_object('lama', true); end if;
  if not st.kelola then return jsonb_build_object('galat', 'Masa ujian dikelola Admin, Superadmin, Kepala Sekolah, atau Koordinator Kurikulum.'); end if;
  return jsonb_build_object('sanksi', s, 'bisaUbah', st.peran in ('Admin', 'Superadmin'), 'sumber', 'supabase');
end $$;


--
-- Name: uj_sanksi_simpan(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_sanksi_simpan(p_tanda text, p_d jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.pw_staf; s jsonb; a int; b int;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = v_id;
  select data->'peta' into s from public.uj_lembar where tab = 'SANKSI' and kunci = 'cfg';
  if st.id_staf is null or s is null then return jsonb_build_object('lama', true); end if;
  if st.peran not in ('Admin', 'Superadmin') then return jsonb_build_object('galat', 'Aturan sanksi hanya dapat diubah Admin atau Superadmin.'); end if;
  begin a := (p_d->>'pimpinanMulai')::int; b := (p_d->>'beratMulai')::int; exception when others then a := null; end;
  if a is null or b is null or a < 1 or a > 9 or b < 1 or b > 9 then return jsonb_build_object('galat', 'Isi angka 1 sampai 9.'); end if;
  if b < a then return jsonb_build_object('galat', 'Kunci "pelanggaran berat" tidak boleh lebih kecil dari kunci "dibuka pimpinan".'); end if;
  s := s || jsonb_build_object('pimpinanMulai', a, 'beratMulai', b);
  update public.uj_lembar set data = jsonb_build_object('peta', s), diubah_ms = private.ms_kini(), sumber = 'supabase' where tab = 'SANKSI' and kunci = 'cfg';
  insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'sanksi', 'sanksi', jsonb_build_object('pimpinanMulai', a, 'beratMulai', b),
    'catat', jsonb_build_object('peran', st.peran, 'id', v_id, 'nama', st.nama, 'aksi', 'Aturan sanksi ujian',
      'detail', 'dibuka pimpinan mulai kunci ke-' || a || ', pelanggaran berat mulai kunci ke-' || b)));
  return jsonb_build_object('sukses', true, 'sanksi', s, 'sumber', 'supabase');
end $$;


--
-- Name: uj_ssm_akhiri(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_ssm_akhiri(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare st public.bl_staf := private.uj_ssm_admin(p_tanda); v_now bigint := private.ms_kini(); s jsonb; v_cabut jsonb;
begin
  if st.id_pengguna is null then return jsonb_build_object('lama', true); end if;
  if st.peran <> 'Admin' then return jsonb_build_object('galat', 'Fitur ini khusus admin.'); end if;
  perform pg_advisory_xact_lock(hashtext('uj_ssm'));
  if not exists (select 1 from public.uj_lembar where tab = 'SSM' and kunci = 'cfg') then return jsonb_build_object('lama', true); end if;
  select data->'peta' into s from public.uj_lembar where tab = 'SSM' and kunci = 'cfg';
  if s is null or jsonb_typeof(s) <> 'object' or coalesce((s->>'diakhiri')::bigint, 0) > 0 then
    return jsonb_build_object('galat', 'Tidak ada masa susulan yang sedang berjalan.');
  end if;
  select coalesce(jsonb_agg(id), '[]') into v_cabut from public.uj_akses where id_permohonan = s->>'id' and status = 'Terbuka';
  update public.uj_akses set status = 'Dicabut', diubah_ms = v_now where id_permohonan = s->>'id' and status = 'Terbuka';
  s := s || jsonb_build_object('diakhiri', v_now, 'diakhiriOleh', st.nama);
  update public.uj_lembar set data = jsonb_build_object('peta', s), diubah_ms = v_now, sumber = 'supabase' where tab = 'SSM' and kunci = 'cfg';
  insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'lembar', 'upd', jsonb_build_object('CABUT', v_cabut), 'ssm', s,
    'catat', jsonb_build_object('peran', st.peran, 'id', '', 'nama', st.nama, 'aksi', 'Akhiri susulan massal', 'detail', (s->>'id') || ' · ' || jsonb_array_length(v_cabut) || ' akses ujian dicabut')));
  return public.uj_ssm_baca(p_tanda);
end $$;


--
-- Name: uj_ssm_baca(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_ssm_baca(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare st public.bl_staf := private.uj_ssm_admin(p_tanda); v_cfg jsonb; v_rombel jsonb; v_ada boolean;
begin
  if st.id_pengguna is null then return jsonb_build_object('lama', true); end if;
  if st.peran <> 'Admin' then return jsonb_build_object('galat', 'Fitur ini khusus admin.'); end if;
  select true, data->'peta' into v_ada, v_cfg from public.uj_lembar where tab = 'SSM' and kunci = 'cfg';
  select data->'daftar' into v_rombel from public.uj_lembar where tab = 'REF' and kunci = 'rombel';
  if v_ada is null or v_rombel is null then return jsonb_build_object('lama', true); end if;
  return jsonb_build_object('masa', private.uj_ssm_ringkas(v_cfg), 'rombel', v_rombel, 'maksHari', 60,
    'sekarang', private.uj_wkt_ms(private.ms_kini()), 'sumber', 'supabase');
end $$;


--
-- Name: uj_ssm_mulai(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_ssm_mulai(p_tanda text, p_d jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare st public.bl_staf := private.uj_ssm_admin(p_tanda); v_now bigint := private.ms_kini(); v_sampai bigint; v_semua jsonb; v_rombel jsonb := '[]';
  v_nama jsonb := '[]'; x text; v_lama jsonb; v_cabut jsonb := '[]'; s jsonb; v_alasan text; v_rows jsonb := '[]'; v_id text; v_mapel jsonb;
  j record; sw record; v_tm text; v_ts text; v_kini text := private.uj_wkt(); v_aks text; v_row jsonb;
begin
  if st.id_pengguna is null then return jsonb_build_object('lama', true); end if;
  if st.peran <> 'Admin' then return jsonb_build_object('galat', 'Fitur ini khusus admin.'); end if;
  select data->'daftar' into v_semua from public.uj_lembar where tab = 'REF' and kunci = 'rombel';
  select data->'peta' into v_mapel from public.uj_lembar where tab = 'REF' and kunci = 'mapel';
  if v_semua is null or v_mapel is null or not exists (select 1 from public.uj_lembar where tab = 'SSM' and kunci = 'cfg') then return jsonb_build_object('lama', true); end if;
  begin
    v_sampai := (extract(epoch from (left(btrim(coalesce(p_d->>'sampai', '')), 16)::timestamp at time zone 'Asia/Jakarta')) * 1000)::bigint;
  exception when others then v_sampai := null; end;
  if v_sampai is null then return jsonb_build_object('galat', 'Tanggal dan jam berakhir tidak valid.'); end if;
  if v_sampai <= v_now + 5 * 60000 then return jsonb_build_object('galat', 'Waktu berakhir harus setidaknya 5 menit dari sekarang.'); end if;
  if v_sampai > v_now + 60 * 86400000::bigint then return jsonb_build_object('galat', 'Masa susulan paling lama 60 hari.'); end if;
  for x in select jsonb_array_elements_text(case when jsonb_typeof(p_d->'rombel') = 'array' then p_d->'rombel' else '[]' end) loop
    if exists (select 1 from jsonb_array_elements(v_semua) r where r->>'id' = btrim(x)) and not v_rombel ? btrim(x) then
      v_rombel := v_rombel || to_jsonb(btrim(x));
      v_nama := v_nama || to_jsonb((select r->>'nama' from jsonb_array_elements(v_semua) r where r->>'id' = btrim(x) limit 1));
    end if;
  end loop;
  if jsonb_array_length(v_rombel) = jsonb_array_length(v_semua) then v_rombel := '[]'; v_nama := '[]'; end if;
  v_alasan := left(btrim(regexp_replace(coalesce(p_d->>'alasan', ''), '\s+', ' ', 'g')), 300);
  perform pg_advisory_xact_lock(hashtext('uj_ssm'));
  select data->'peta' into v_lama from public.uj_lembar where tab = 'SSM' and kunci = 'cfg';
  if v_lama is not null and jsonb_typeof(v_lama) = 'object' and coalesce((v_lama->>'diakhiri')::bigint, 0) = 0 and v_now <= (v_lama->>'sampaiMs')::bigint then
    select coalesce(jsonb_agg(id), '[]') into v_cabut from public.uj_akses where id_permohonan = v_lama->>'id' and status = 'Terbuka';
    update public.uj_akses set status = 'Dicabut', diubah_ms = v_now where id_permohonan = v_lama->>'id' and status = 'Terbuka';
  end if;
  v_id := 'SUSULAN-MASSAL-' || private.uj_wkt_ms(v_now, 'YYYYMMDDHH24MISS');
  v_tm := private.uj_wkt_ms(v_now, 'YYYY-MM-DD HH24:MI'); v_ts := private.uj_wkt_ms(v_sampai, 'YYYY-MM-DD HH24:MI');
  for j in select l.data d from public.uj_lembar l where l.tab = 'JDW' and coalesce(l.data->>'mode', '') <> 'Kertas'
             and coalesce((l.data->>'masukSampaiMs')::bigint, 0) > 0 and (l.data->>'masukSampaiMs')::bigint <= v_now loop
    x := v_mapel->(j.d->>'idMapel')->>'idRombel';
    if coalesce(x, '') = '' or (jsonb_array_length(v_rombel) > 0 and not v_rombel ? x) then continue; end if;
    for sw in select s2.kunci_nama, s2.nama from public.bl_siswa s2 where s2.id_rombel = x loop
      if exists (select 1 from public.uj_hasil h where h.id_ujian = j.d->>'idUjian' and h.id_rombel = x and h.kunci_nama = sw.kunci_nama) then continue; end if;
      if exists (select 1 from public.uj_akses a where a.id_ujian = j.d->>'idUjian' and a.id_rombel = x and a.kunci_nama = sw.kunci_nama
                 and a.status = 'Terbuka' and a.selesai_ms > v_now) then continue; end if;
      v_aks := private.uj_id('AKS-');
      insert into public.uj_akses (id, id_ujian, id_rombel, kunci_nama, nama, jenis, mulai, selesai, mulai_ms, selesai_ms, status, id_permohonan, dibuka_oleh, waktu_dibuka, ronde, diubah_ms)
      values (v_aks, j.d->>'idUjian', x, sw.kunci_nama, sw.nama, 'Susulan', v_tm, v_ts, v_now, v_sampai, 'Terbuka', v_id, st.nama, v_kini, '', v_now);
      v_rows := v_rows || jsonb_build_array(jsonb_build_object('ID', v_aks, 'ID Ujian', j.d->>'idUjian', 'ID Rombel', x, 'Nama Siswa', sw.nama, 'Jenis', 'Susulan',
        'Mulai', v_tm, 'Selesai', v_ts, 'Status', 'Terbuka', 'ID Permohonan', v_id, 'Dibuka Oleh', st.nama, 'Waktu Dibuka', v_kini, 'Ronde', ''));
    end loop;
  end loop;
  s := jsonb_build_object('id', v_id, 'dariMs', v_now, 'sampaiMs', v_sampai, 'rombel', v_rombel, 'namaRombel', v_nama, 'alasan', v_alasan,
    'oleh', st.nama, 'aksesUjian', jsonb_array_length(v_rows), 'diakhiri', 0);
  insert into public.uj_lembar (tab, kunci, data, diubah_ms, sumber) values ('SSM', 'cfg', jsonb_build_object('peta', s), v_now, 'supabase')
    on conflict (tab, kunci) do update set data = excluded.data, diubah_ms = v_now, sumber = 'supabase';
  insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'lembar', 'upd', jsonb_build_object('CABUT', v_cabut),
    'ssm', s, 'aksesMassal', v_rows,
    'catat', jsonb_build_object('peran', st.peran, 'id', '', 'nama', st.nama, 'aksi', 'Buka susulan massal',
      'detail', case when jsonb_array_length(v_rombel) > 0 then (select string_agg(n, ', ') from jsonb_array_elements_text(v_nama) n) else 'Semua rombel' end
        || ' · sampai ' || private.uj_wkt_ms(v_sampai) || ' · ' || jsonb_array_length(v_rows) || ' akses ujian' || case when v_alasan <> '' then ' · ' || v_alasan else '' end)));
  return public.uj_ssm_baca(p_tanda);
end $$;


--
-- Name: uj_staf_buka_kunci(text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_staf_buka_kunci(p_tanda text, p_id_mapel text, p_id_ujian text, p_nama text) RETURNS jsonb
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


--
-- Name: uj_staf_kotak(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_staf_kotak(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare c jsonb := private.uj_staf_ctx(p_tanda); v_peran text; v_aju jsonb := '[]'; v_perm jsonb; v_rem jsonb;
  h jsonb := jsonb_build_object('menungguTutor', 0, 'remedial', 0, 'menungguAdmin', 0, 'siapDibuka', 0, 'menungguPutusan', 0, 'total', 0); out jsonb;
  v_pim boolean;
begin
  if c is null then return jsonb_build_object('lama', true); end if;
  v_peran := c->>'peran';
  v_pim := v_peran in ('Kepala Sekolah', 'Koordinator Kurikulum');
  if v_peran in ('Tutor', 'Admin') then
    if v_peran = 'Tutor' then
      select coalesce(jsonb_agg(private.uj_aju_obj(l.data) order by l.data->>'Waktu' desc), '[]'::jsonb) into v_aju
        from (select data from public.uj_lembar where tab = 'AJU' and (c->'boleh') ? (data->>'ID Mapel') order by data->>'Waktu' desc limit 300) l;
      h := h || jsonb_build_object(
        'menungguTutor', (select count(*) from public.uj_lembar where tab = 'AJU' and (c->'boleh') ? (data->>'ID Mapel') and data->>'Status' = 'Menunggu Tutor'),
        'remedial', (select count(*) from public.uj_lembar where tab = 'AJU' and (c->'boleh') ? (data->>'ID Mapel') and data->>'Status' = 'Menunggu Tutor' and data->>'Jenis' = 'Remedial'));
    end if;
  end if;
  select coalesce(jsonb_agg(private.uj_perm_obj(p.data) order by p.data->>'Waktu' desc), '[]'::jsonb) into v_perm
    from (select data from public.uj_lembar where tab = 'PERM'
           and (v_peran <> 'Tutor' or (c->'boleh') ? (data->>'ID Mapel')) and (not v_pim or data->>'Tujuan' = v_peran)
           order by data->>'Waktu' desc limit 150) p;
  if v_peran = 'Admin' then
    h := h || jsonb_build_object('menungguAdmin', (select count(*) from public.uj_lembar where tab = 'PERM' and data->>'Status' = 'Menunggu Admin'),
                                 'siapDibuka', (select count(*) from public.uj_lembar where tab = 'PERM' and data->>'Status' = 'Disetujui'));
  end if;
  if v_pim then
    h := h || jsonb_build_object('menungguPutusan', (select count(*) from public.uj_lembar where tab = 'PERM' and data->>'Tujuan' = v_peran and data->>'Status' = 'Didisposisikan'));
  end if;
  h := h || jsonb_build_object('total', (h->>'menungguTutor')::int + (h->>'menungguAdmin')::int + (h->>'siapDibuka')::int + (h->>'menungguPutusan')::int);
  out := jsonb_build_object('peran', v_peran, 'aju', v_aju, 'perm', v_perm, 'pimpinan', null, 'sumber', 'supabase');
  if v_peran = 'Admin' then out := out || jsonb_build_object('pimpinan', (select data->'peta' from public.uj_lembar where tab = 'REF' and kunci = 'pimpinan')); end if;
  if v_peran in ('Admin', 'Kepala Sekolah', 'Superadmin') then
    select coalesce(jsonb_agg(private.uj_aju_obj(data) || jsonb_build_object(
             'jamMenunggu', floor(greatest(0, private.ms_kini() - coalesce(private.uj_ms_teks(data->>'Waktu'), private.ms_kini())) / 3600000.0)::int,
             'bolehPutus', (private.ms_kini() - coalesce(private.uj_ms_teks(data->>'Waktu'), private.ms_kini())) >= 48 * 3600000::bigint)
           order by data->>'Waktu'), '[]'::jsonb) into v_rem
      from public.uj_lembar where tab = 'AJU' and data->>'Jenis' = 'Remedial' and data->>'Status' = 'Menunggu Tutor';
    out := out || jsonb_build_object('remedial', v_rem);
    h := h || jsonb_build_object('remedialLewat', (select count(*) from jsonb_array_elements(v_rem) x where (x->>'bolehPutus')::boolean));
  end if;
  return out || jsonb_build_object('hitung', h);
end $$;


--
-- Name: uj_staf_terkunci(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_staf_terkunci(p_tanda text, p_id_mapel text) RETURNS jsonb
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


--
-- Name: uj_status(text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_status(p_tanda text, p_nama text, p_id_ujian text, p_id_mapel text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  t record; s public.uj_status; v_now bigint := private.ms_kini(); v_basi_u bigint; b jsonb; uj jsonb; d jsonb;
  v_tw int; v_st text; v_berl boolean; v_wm bigint; v_durasi int; v_fase text; v_akses jsonb := null; v_nanti jsonb := null;
  a jsonb; v_aju boolean; v_punya boolean; v_tombol text := ''; v_ada boolean; v_terkunci boolean; v_boleh boolean;
  v_tahan boolean; v_kkm numeric;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama or coalesce(p_id_ujian, '') = '' then
    return jsonb_build_object('lama', true, 'alasan', 'tanda');
  end if;
  select * into s from public.uj_status where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  if not found or s.data is null or s.bahan is null then return jsonb_build_object('lama', true, 'alasan', 'kosong'); end if;
  if s.id_mapel <> coalesce(p_id_mapel, '') then return jsonb_build_object('lama', true, 'alasan', 'mapel'); end if;
  if private.uj_usang(s) then return jsonb_build_object('lama', true, 'alasan', 'usang'); end if;
  select basi_ms into v_basi_u from public.uj_status where id_ujian = p_id_ujian and id_rombel = '*' and kunci_nama = '*';
  if s.basi_ms >= s.dibuat_ms or coalesce(v_basi_u, 0) >= s.dibuat_ms then return jsonb_build_object('lama', true, 'alasan', 'basi'); end if;

  b := s.bahan; d := s.data; uj := d->'uj';
  if uj is null or jsonb_typeof(uj) <> 'object' then return jsonb_build_object('lama', true, 'alasan', 'bentuk'); end if;
  select menit into v_tw from public.uj_tambah where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
  v_tw := coalesce(v_tw, (b->>'tambah')::int, 0);
  v_st := coalesce(b->>'st', '');
  v_berl := v_st = 'Berlangsung';
  v_wm := coalesce((b->>'wm')::bigint, 0);
  v_durasi := coalesce((b->>'durasi')::int, 0);
  -- sitting kedaluwarsa: Apps Script yang menutupnya (menulis nilai 0)
  if v_berl and v_wm > 0 and v_now > v_wm + (v_durasi + v_tw + 3) * 60000::bigint then
    perform private.ul_tutup_habis(p_id_ujian, t.id_rombel, t.kunci_nama, p_nama, p_id_mapel);
    select * into s from public.uj_status where id_ujian = p_id_ujian and id_rombel = t.id_rombel and kunci_nama = t.kunci_nama;
    b := s.bahan; d := s.data; uj := d->'uj';
    v_st := coalesce(b->>'st', ''); v_berl := v_st = 'Berlangsung';
  end if;
  v_fase := case when v_now < (b->>'mulaiMs')::bigint then 'belum' when v_now <= (b->>'masukSampaiMs')::bigint then 'masuk' else 'tutup' end;
  -- akses personal: terbuka = yang TERAKHIR berlaku sekarang; mendatang = yang PERTAMA belum mulai
  for a in select x from jsonb_array_elements(coalesce(b->'akses', '[]'::jsonb)) x loop
    if v_now >= (a->>'mulaiMs')::bigint and v_now <= (a->>'selesaiMs')::bigint then v_akses := a; end if;
  end loop;
  if v_akses is null then
    for a in select x from jsonb_array_elements(coalesce(b->'akses', '[]'::jsonb)) x loop
      if (a->>'mulaiMs')::bigint > v_now and v_nanti is null then v_nanti := a; end if;
    end loop;
  end if;
  v_aju := coalesce((b->>'ajuTerbuka')::boolean, false);
  v_punya := v_akses is not null or v_nanti is not null;
  v_ada := coalesce((b->>'hasilAda')::boolean, false);
  v_terkunci := coalesce((b->>'terkunci')::boolean, false);
  v_tahan := coalesce((b->>'tertahan')::boolean, false);
  v_kkm := coalesce((b->>'kkm')::numeric, 0);
  if not v_aju and not v_punya and not v_berl then
    if v_ada and b->>'persen' is not null and (b->>'persen')::numeric < v_kkm then
      v_tombol := case when coalesce((b->>'pernahSusulan')::boolean, false) then 'remedial_susulan' else 'remedial' end;
    elsif not v_ada and v_fase = 'tutup' then v_tombol := 'susulan';
    end if;
  end if;
  if v_tahan and v_tombol like 'remedial%' then v_tombol := ''; end if;
  -- v1.141.1: remedial sudah ditentukan tutor (Rencana Remedial) -> tombol ajukan remedial disembunyikan
  if coalesce((b->>'rencana')::boolean, false) and v_tombol like 'remedial%' then v_tombol := ''; end if;
  v_boleh := coalesce(b->>'mode', '') <> 'Kertas' and not v_terkunci and (v_berl or v_akses is not null
    or (not v_ada and v_st = '' and v_fase = 'masuk') or (not v_ada and v_st = 'Menunggu' and v_fase = 'masuk'));

  uj := uj || jsonb_build_object(
    'fase', v_fase, 'bolehMulai', v_boleh, 'berlangsung', v_berl, 'terkunci', v_terkunci, 'sekarangMs', v_now,
    'perluToken', coalesce(b->>'slot', '') <> '' and not v_berl and v_akses is null, 'tambahMenit', v_tw, 'tombol', v_tombol,
    'akses', case when v_akses is null then 'null'::jsonb else v_akses end,
    'aksesNanti', case when v_nanti is null then 'null'::jsonb else v_nanti end);
  d := d || jsonb_build_object('uj', uj, 'selesai', (not v_berl) and v_ada and not v_boleh, 'aktif', true, 'sumber', 'supabase');
  return d;
end;
$$;


--
-- Name: uj_status_basi(text[], text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_status_basi(p_kunci text[], p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_now bigint := private.ms_kini(); k text; v_u text; v_r text; v_n text;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  foreach k in array coalesce(p_kunci, array[]::text[]) loop
    v_u := split_part(k, '|', 1); v_r := split_part(k, '|', 2); v_n := substr(k, length(v_u) + length(v_r) + 3);
    if v_u = '' or v_r = '' or v_n = '' then continue; end if;
    insert into public.uj_status (id_ujian, id_rombel, kunci_nama, basi_ms) values (v_u, v_r, v_n, v_now)
    on conflict (id_ujian, id_rombel, kunci_nama) do update set basi_ms = excluded.basi_ms;
  end loop;
  return 1;
end;
$$;


--
-- Name: uj_status_buka(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_status_buka(p_kunci text, p_rahasia text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_u text; v_r text; v_n text; v_now bigint := private.ms_kini(); s public.uj_status;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  v_u := split_part(p_kunci, '|', 1); v_r := split_part(p_kunci, '|', 2); v_n := substr(p_kunci, length(v_u) + length(v_r) + 3);
  select * into s from public.uj_status where id_ujian = v_u and id_rombel = v_r and kunci_nama = v_n for update;
  if not found or s.bahan is null or private.uj_cek(s, s.id_mapel) <> '' then return false; end if;
  update public.uj_status
     set bahan = bahan || jsonb_build_object('terkunci', false, 'percobaan', 0),
         -- Spreadsheet sudah ditulis Apps Script: hitungan yang mulai sebelum ini tidak boleh menimpa
         cermin_ms = case when lokal_ms <= cermin_ms then v_now else cermin_ms end,
         lokal_ms = case when lokal_ms <= cermin_ms then v_now else lokal_ms end
   where id_ujian = v_u and id_rombel = v_r and kunci_nama = v_n;
  return true;
end;
$$;


--
-- Name: uj_status_set(jsonb, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_status_set(p_baris jsonb, p_ms bigint, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.uj_status as s (id_ujian, id_rombel, kunci_nama, id_mapel, data, bahan, dibuat_ms)
  select e->>'u', e->>'r', e->>'k', coalesce(e->>'m', ''), e->'data', private.ul_timpa(e->>'u', e->>'r', e->>'k', e->'bahan'), p_ms
    from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) e
   where coalesce(e->>'u', '') <> '' and coalesce(e->>'k', '') <> ''
  on conflict (id_ujian, id_rombel, kunci_nama) do update
    set id_mapel = excluded.id_mapel, data = excluded.data, bahan = excluded.bahan, dibuat_ms = excluded.dibuat_ms
    where s.lokal_ms <= s.cermin_ms and s.cermin_ms < excluded.dibuat_ms;
  get diagnostics n = row_count;
  delete from public.uj_status where greatest(dibuat_ms, basi_ms) < private.ms_kini() - 3 * 86400000::bigint;
  delete from public.uj_paket p where not exists (select 1 from public.uj_status s where s.id_ujian = p.id_ujian and s.id_rombel = p.id_rombel and s.kunci_nama = p.kunci_nama);
  return n;
end $$;


--
-- Name: uj_tinjau(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_tinjau(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.pw_staf; g record; j jsonb; m jsonb; v_mapel jsonb; v_masa jsonb;
  o jsonb; v_menunggu jsonb := '[]'; v_riwayat jsonb := '[]'; v_berat boolean; v_putus record; v_nama text; v_nilai numeric;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = v_id;
  if not found then return jsonb_build_object('lama', true); end if;
  if not st.kelola then return jsonb_build_object('galat', 'Masa ujian dikelola Admin, Superadmin, Kepala Sekolah, atau Koordinator Kurikulum.'); end if;
  select data->'peta' into v_mapel from public.uj_lembar where tab = 'REF' and kunci = 'mapel';
  select data->'peta' into v_masa from public.uj_lembar where tab = 'REF' and kunci = 'masa';
  if v_mapel is null then return jsonb_build_object('lama', true); end if;
  for g in select id_ujian, id_rombel, kunci_nama from public.pw_log group by 1, 2, 3
           having bool_or(jenis = 'Pelanggaran berat - perlu ditinjau') loop
    select data into j from public.uj_lembar where tab = 'JDW' and kunci = g.id_ujian;
    if j is null then continue; end if;
    m := coalesce(v_mapel->(j->>'idMapel'), '{}');
    v_berat := private.pw_berat_aktif(g.id_ujian, g.id_rombel, g.kunci_nama);
    select coalesce((select nama from public.uj_hasil where id_ujian = g.id_ujian and id_rombel = g.id_rombel and kunci_nama = g.kunci_nama limit 1),
                    (select nama from public.uj_sesi where id_ujian = g.id_ujian and id_rombel = g.id_rombel and kunci_nama = g.kunci_nama limit 1), g.kunci_nama) into v_nama;
    select max(persen) into v_nilai from public.uj_hasil where id_ujian = g.id_ujian and id_rombel = g.id_rombel and kunci_nama = g.kunci_nama;
    select waktu, jenis, detail, oleh into v_putus from public.pw_log where id_ujian = g.id_ujian and id_rombel = g.id_rombel and kunci_nama = g.kunci_nama
      and jenis like 'Keputusan pimpinan%' order by waktu desc limit 1;
    o := jsonb_build_object('idUjian', g.id_ujian, 'idRombel', g.id_rombel, 'nama', v_nama, 'mapel', coalesce(m->>'namaMapel', j->>'idMapel'),
      'rombel', coalesce(m->>'namaRombel', g.id_rombel), 'masa', coalesce(v_masa->>(j->>'masa'), ''), 'jenis', j->>'jenis', 'tanggal', j->>'tanggal', 'jam', j->>'jam',
      'durasi', (j->>'durasi')::int, 'nilai', v_nilai,
      'log', (select coalesce(jsonb_agg(jsonb_build_object('waktu', waktu, 'jenis', jenis, 'detail', detail, 'oleh', oleh) order by waktu), '[]') from public.pw_log
              where id_ujian = g.id_ujian and id_rombel = g.id_rombel and kunci_nama = g.kunci_nama),
      'menunggu', v_berat,
      'keputusan', case when v_putus.jenis is null then 'null'::jsonb else jsonb_build_object('jenis', v_putus.jenis, 'detail', v_putus.detail, 'oleh', v_putus.oleh, 'waktu', v_putus.waktu) end);
    if v_berat then v_menunggu := v_menunggu || jsonb_build_array(o); else v_riwayat := v_riwayat || jsonb_build_array(o); end if;
  end loop;
  return jsonb_build_object(
    'menunggu', (select coalesce(jsonb_agg(x order by (x->>'tanggal') || (x->>'jam') desc), '[]') from jsonb_array_elements(v_menunggu) x),
    'riwayat', (select coalesce(jsonb_agg(x order by (x->>'tanggal') || (x->>'jam') desc), '[]') from (select x from jsonb_array_elements(v_riwayat) x
                order by (x->>'tanggal') || (x->>'jam') desc limit 50) s),
    'bisaPutus', st.peran in ('Admin', 'Superadmin', 'Kepala Sekolah'), 'sumber', 'supabase');
end $$;


--
-- Name: uj_tinjau_putus(text, text, text, text, text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_tinjau_putus(p_tanda text, p_id_ujian text, p_id_rombel text, p_nama text, p_keputusan text, p_catatan text, p_d jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); st public.pw_staf; v_k text := private.norm_nama(p_nama); j jsonb; v_a text; v_teks text;
  v_mulai bigint; v_selesai bigint; ab jsonb := null; v_waktu text := private.uj_wkt(); v_jenis text;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into st from public.pw_staf where id_staf = v_id;
  if not found then return jsonb_build_object('lama', true); end if;
  if not st.kelola then return jsonb_build_object('galat', 'Masa ujian dikelola Admin, Superadmin, Kepala Sekolah, atau Koordinator Kurikulum.'); end if;
  if st.peran not in ('Admin', 'Superadmin', 'Kepala Sekolah') then return jsonb_build_object('galat', 'Keputusan pelanggaran berat diambil Kepala Sekolah atau Admin.'); end if;
  v_a := left(btrim(regexp_replace(coalesce(p_catatan, ''), '\s+', ' ', 'g')), 200);
  if length(v_a) < 5 then return jsonb_build_object('galat', 'Tulis alasan (minimal 5 huruf). Alasan dicatat di berita acara.'); end if;
  select data into j from public.uj_lembar where tab = 'JDW' and kunci = p_id_ujian;
  if j is null then return jsonb_build_object('lama', true); end if;
  perform pg_advisory_xact_lock(hashtext('uj_tinjau|' || p_id_ujian || '|' || p_id_rombel || '|' || v_k));
  if not private.pw_berat_aktif(p_id_ujian, p_id_rombel, v_k) then return jsonb_build_object('galat', 'Kasus ini sudah diputuskan.'); end if;
  if p_keputusan = 'susulan' then
    begin
      v_mulai := (extract(epoch from ((private.uj_tgl(p_d->>'tanggal') || ' ' || private.uj_jam(p_d->>'jam'))::timestamp at time zone 'Asia/Jakarta')) * 1000)::bigint;
    exception when others then v_mulai := null; end;
    if v_mulai is null or v_mulai < private.ms_kini() - 60000 then return jsonb_build_object('galat', 'Isi tanggal dan jam susulan yang akan datang.'); end if;
    v_selesai := v_mulai + ((j->>'durasi')::int + 30) * 60000::bigint;
  elsif p_keputusan not in ('batal', 'tetap') then return jsonb_build_object('galat', 'Pilih keputusan.');
  end if;
  if p_keputusan in ('batal', 'susulan') then
    update public.uj_hasil set nilai = 0, persen = 0, jenis = 'Dibatalkan', diubah_ms = private.ms_kini(), sumber = 'supabase'
      where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k;
  end if;
  if p_keputusan = 'susulan' then
    ab := private.uj_akses_buka(p_id_ujian, p_id_rombel, p_nama, 'Susulan', v_mulai, v_selesai, '', st.nama);
    update public.uj_sesi set terkunci = false, percobaan = 0, diubah_ms = private.ms_kini(), sumber = 'supabase'
      where id_ujian = p_id_ujian and id_rombel = p_id_rombel and kunci_nama = v_k;
    v_teks := 'susulan ' || private.uj_teks_waktu(v_mulai);
  elsif p_keputusan = 'batal' then v_teks := 'nilai dibatalkan';
  else v_teks := 'nilai tetap'; end if;
  v_jenis := 'Keputusan pimpinan: ' || v_teks;
  update public.uj_status u set bahan = private.ul_timpa(u.id_ujian, u.id_rombel, u.kunci_nama, u.bahan),
    data = case when p_keputusan = 'tetap' then u.data else jsonb_set(jsonb_set(u.data, '{uj,nilai}', 'null'), '{uj,lulus}', 'false') end
   where u.id_ujian = p_id_ujian and u.id_rombel = p_id_rombel and u.kunci_nama = v_k and u.bahan is not null;
  perform private.pw_log_tulis(p_id_ujian, p_id_rombel, v_k, v_waktu, v_jenis, v_a, st.nama);
  insert into public.bl_antrean (jenis, data) values ('ujian_staf', jsonb_build_object('aksi', 'lembar',
    'upd', jsonb_build_object('AKSES', case when ab is null then '[]'::jsonb else jsonb_build_array(ab->'baru') end, 'CABUT', coalesce(ab->'cabut', '[]'::jsonb)),
    'tinjau', jsonb_build_object('idUjian', p_id_ujian, 'idRombel', p_id_rombel, 'nama', p_nama, 'keputusan', p_keputusan, 'alasan', v_a, 'jenisLog', v_jenis, 'waktu', v_waktu, 'oleh', st.nama),
    'catat', jsonb_build_object('peran', st.peran, 'id', v_id, 'nama', st.nama, 'aksi', 'Keputusan pelanggaran berat ujian',
      'detail', p_nama || ' (ujian ' || p_id_ujian || '): ' || v_teks || ' - ' || v_a)));
  return jsonb_build_object('sukses', true, 'keputusan', v_teks, 'sumber', 'supabase');
end $$;


--
-- Name: uj_token_set(jsonb, boolean, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.uj_token_set(p_token jsonb, p_penuh boolean, p_rahasia text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_penuh then delete from public.uj_token where true; end if;
  insert into public.uj_token (slot, token) select key, coalesce(value #>> '{}', '') from jsonb_each(coalesce(p_token, '{}'::jsonb))
  on conflict (slot) do update set token = excluded.token;
  return 1;
end;
$$;


--
-- Name: ul_kode_set(text, jsonb, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ul_kode_set(p_rahasia text, p_baris jsonb, p_penuh boolean DEFAULT true) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if exists (select 1 from public.bl_antrean q where q.selesai is null and q.jenis = 'ujian_staf' and q.data->>'aksi' = 'kode') then return -1; end if;
  insert into public.uj_kode as k (id_rombel, nama, kunci_nama, kode, diubah_ms)
  select e->>'r', e->>'nama', private.norm_nama(e->>'nama'), upper(btrim(coalesce(e->>'kode', ''))), private.ms_kini()
    from jsonb_array_elements(coalesce(p_baris, '[]')) e where coalesce(e->>'r', '') <> '' and coalesce(e->>'nama', '') <> ''
  on conflict (id_rombel, nama) do update set kode = excluded.kode, kunci_nama = excluded.kunci_nama, diubah_ms = excluded.diubah_ms where k.kode is distinct from excluded.kode;
  get diagnostics n = row_count;
  if p_penuh then
    delete from public.uj_kode k where not exists (select 1 from jsonb_array_elements(coalesce(p_baris, '[]')) e where e->>'r' = k.id_rombel and e->>'nama' = k.nama);
  end if;
  return n;
end $$;


--
-- Name: ul_lembar_set(text, text, jsonb, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ul_lembar_set(p_rahasia text, p_tab text, p_baris jsonb, p_penuh boolean DEFAULT true) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_now bigint := private.ms_kini(); n int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if p_tab in ('AJU', 'PERM', 'SSM', 'SANKSI') and exists (select 1 from public.bl_antrean q where q.selesai is null and q.jenis = 'ujian_staf') then return -1; end if;
  insert into public.uj_lembar as l (tab, kunci, data, diubah_ms, sumber)
  select p_tab, e->>'_k', e - '_k', v_now, 'sheet' from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) e where coalesce(e->>'_k', '') <> ''
  on conflict (tab, kunci) do update set data = excluded.data, diubah_ms = v_now, sumber = 'sheet' where l.data is distinct from excluded.data;
  get diagnostics n = row_count;
  if p_penuh then
    delete from public.uj_lembar l where l.tab = p_tab
      and not exists (select 1 from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) e where e->>'_k' = l.kunci);
  end if;
  return n;
end $$;


--
-- Name: ul_salin(text, jsonb, jsonb, jsonb, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ul_salin(p_rahasia text, p_siswa jsonb, p_sesi jsonb, p_hasil jsonb, p_akses jsonb) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_now bigint := private.ms_kini(); n int := 0; e jsonb; x jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  -- siswa yang hasil/aksesnya diganti utuh (kunci: u, r, k)
  for e in select * from jsonb_array_elements(coalesce(p_siswa, '[]'::jsonb)) loop
    delete from public.uj_hasil h where h.id_ujian = e->>'u' and h.id_rombel = e->>'r' and h.kunci_nama = e->>'k' and h.sumber = 'sheet' and not private.ul_tunda(e->>'u', e->>'r')
      and not exists (select 1 from jsonb_array_elements(coalesce(p_hasil, '[]'::jsonb)) y
                       where y->>'u' = h.id_ujian and y->>'r' = h.id_rombel and y->>'k' = h.kunci_nama and (y->>'ronde')::int = h.ronde);
    delete from public.uj_akses a where a.id_ujian = e->>'u' and a.id_rombel = e->>'r' and a.kunci_nama = e->>'k' and not private.ul_tunda(e->>'u', e->>'r')
      and not exists (select 1 from jsonb_array_elements(coalesce(p_akses, '[]'::jsonb)) y where y->>'id' = a.id);
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p_sesi, '[]'::jsonb)) loop
    -- jangan menimpa sesi yang aksi Supabase-nya belum tercermin di sheet (antrean belum selesai)
    if exists (select 1 from public.bl_antrean q where q.selesai is null and q.jenis in ('ujian_mulai', 'ujian_kirim', 'ujian_lapor', 'ujian_pw')
                and q.data->>'idUjian' = x->>'u' and q.data->>'idRombel' = x->>'r' and private.norm_nama(q.data->>'nama') = x->>'k') then continue; end if;
    insert into public.uj_sesi (id_ujian, id_rombel, kunci_nama, nama, status, percobaan, terkunci, nilai, wm, ws, diubah_ms, sumber)
    values (x->>'u', x->>'r', x->>'k', coalesce(x->>'nama', ''), coalesce(x->>'status', ''), coalesce(nullif(x->>'percobaan', '')::int, 0),
      coalesce((x->>'terkunci')::boolean, false), nullif(x->>'nilai', '')::numeric, coalesce(nullif(x->>'wm', '')::bigint, 0),
      coalesce(nullif(x->>'ws', '')::bigint, 0), v_now, 'sheet')
    on conflict (id_ujian, id_rombel, kunci_nama) do update set nama = excluded.nama, status = excluded.status, percobaan = excluded.percobaan,
      terkunci = excluded.terkunci, nilai = excluded.nilai, wm = excluded.wm, ws = excluded.ws, diubah_ms = v_now, sumber = 'sheet';
    n := n + 1;
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p_hasil, '[]'::jsonb)) loop
    if private.ul_tunda(x->>'u', x->>'r') then continue; end if;
    insert into public.uj_hasil as h (id_ujian, id_rombel, kunci_nama, ronde, nama, jenis, nilai, maks, persen, benar, total, waktu, sumber, diubah_ms)
    values (x->>'u', x->>'r', x->>'k', coalesce(nullif(x->>'ronde', '')::int, 0), coalesce(x->>'nama', ''), coalesce(x->>'jenis', ''),
      nullif(x->>'nilai', '')::numeric, nullif(x->>'maks', '')::numeric, nullif(x->>'persen', '')::numeric,
      nullif(x->>'benar', '')::int, nullif(x->>'total', '')::int, coalesce(x->>'waktu', ''), 'sheet', v_now)
    on conflict (id_ujian, id_rombel, kunci_nama, ronde) do update set nama = excluded.nama, jenis = excluded.jenis, nilai = excluded.nilai,
      maks = excluded.maks, persen = excluded.persen, benar = excluded.benar, total = excluded.total, waktu = excluded.waktu,
      sumber = 'sheet', diubah_ms = v_now;
    n := n + 1;
  end loop;
  for x in select * from jsonb_array_elements(coalesce(p_akses, '[]'::jsonb)) loop
    if private.ul_tunda(x->>'u', x->>'r') then continue; end if;
    insert into public.uj_akses (id, id_ujian, id_rombel, kunci_nama, nama, jenis, mulai, selesai, mulai_ms, selesai_ms, status, id_permohonan, dibuka_oleh, waktu_dibuka, ronde, diubah_ms)
    values (x->>'id', x->>'u', x->>'r', x->>'k', coalesce(x->>'nama', ''), coalesce(x->>'jenis', ''), coalesce(x->>'mulai', ''), coalesce(x->>'selesai', ''),
      coalesce(nullif(x->>'mulaiMs', '')::bigint, 0), coalesce(nullif(x->>'selesaiMs', '')::bigint, 0), coalesce(x->>'status', ''),
      coalesce(x->>'idPermohonan', ''), coalesce(x->>'dibukaOleh', ''), coalesce(x->>'waktuDibuka', ''), coalesce(x->>'ronde', ''), v_now)
    on conflict (id) do update set id_ujian = excluded.id_ujian, id_rombel = excluded.id_rombel, kunci_nama = excluded.kunci_nama, nama = excluded.nama,
      jenis = excluded.jenis, mulai = excluded.mulai, selesai = excluded.selesai, mulai_ms = excluded.mulai_ms, selesai_ms = excluded.selesai_ms,
      status = excluded.status, id_permohonan = excluded.id_permohonan, dibuka_oleh = excluded.dibuka_oleh, waktu_dibuka = excluded.waktu_dibuka,
      ronde = excluded.ronde, diubah_ms = v_now;
    n := n + 1;
  end loop;
  return n;
end $$;


--
-- Name: ult_baca(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ult_baca(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare n jsonb; v_hari text := to_char(now() at time zone 'Asia/Jakarta', 'YYYY-MM-DD'); v_staf text; v_kn text; v_rb text; v_out jsonb;
begin
  select nilai into n from public.app_info where kunci = 'ult';
  if n is null or n ->> 'tanggal' <> v_hari then return jsonb_build_object('lama', true); end if;
  v_staf := private.tanda_staf(p_tanda);
  if v_staf is not null then
    select coalesce(jsonb_agg(jsonb_build_object('idWb', x ->> 'idWb', 'nama', x ->> 'nama', 'rombel', x ->> 'rombel', 'usia', (x ->> 'usia')::int,
             'bisaUcap', coalesce(x ->> 'ruang', '') <> '') order by o), '[]'::jsonb) into v_out
      from jsonb_array_elements(n -> 'daftar') with ordinality t(x, o);
    return jsonb_build_object('tanggal', v_hari, 'daftar', v_out, 'sumber', 'supabase');
  end if;
  select kunci_nama, id_rombel into v_kn, v_rb from private.tanda_v2(p_tanda);
  if v_kn is null or coalesce(v_rb, '') = '' then return jsonb_build_object('lama', true); end if;
  select coalesce(jsonb_agg(jsonb_build_object('idWb', x ->> 'idWb', 'nama', x ->> 'nama', 'rombel', x ->> 'rombel',
           'sekelas', s.sekelas, 'sendiri', s.sendiri, 'bisaUcap', coalesce(x ->> 'ruang', '') <> '' and not s.sendiri) order by o), '[]'::jsonb) into v_out
    from jsonb_array_elements(n -> 'daftar') with ordinality t(x, o)
    cross join lateral (select (x ->> 'ruang') = v_rb as sekelas,
                               (x ->> 'ruang') = v_rb and (private.norm_nama(x ->> 'namaEl') = v_kn or private.norm_nama(x ->> 'nama') = v_kn) as sendiri) s;
  return jsonb_build_object('tanggal', v_hari, 'daftar', v_out, 'sumber', 'supabase');
end; $$;


--
-- Name: wb_bayangan_set(text, jsonb, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.wb_bayangan_set(p_rahasia text, p_wb jsonb, p_bio jsonb) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare e jsonb; galat jsonb := '[]'; n_wb int := 0; n_bio int := 0; ids text[]; bids text[]; ada int;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if jsonb_typeof(p_wb) <> 'array' or jsonb_typeof(p_bio) <> 'array' then raise exception 'p_wb / p_bio harus array'; end if;
  if private.wb_utama() then return jsonb_build_object('wb', 0, 'bio', 0, 'galat', '[]'::jsonb, 'utama', true); end if;
  perform pg_advisory_xact_lock(hashtext('wb_tulis'));
  perform set_config('wb.oleh', 'Sheet (bayangan)', true);
  select array_agg(x ->> 'id') into ids from jsonb_array_elements(p_wb) x where coalesce(x ->> 'id', '') <> '';
  select count(*) into ada from public.wb;
  if ada > 10 and coalesce(array_length(ids, 1), 0) < ada / 2 then
    raise exception 'kiriman hanya % baris, Supabase % baris: ditolak', coalesce(array_length(ids, 1), 0), ada;
  end if;
  delete from public.wb where id <> all (coalesce(ids, '{}'));
  for e in select * from jsonb_array_elements(p_wb) loop
    begin
      insert into public.wb as w (id, nisn, nik, nama, jk, tempat_lahir, tgl_lahir, id_rombel, no_hp, email, status, keterangan, diubah_oleh)
      values (e ->> 'id', coalesce(e ->> 'nisn', ''), coalesce(e ->> 'nik', ''), btrim(coalesce(e ->> 'nama', '')), coalesce(e ->> 'jk', ''),
        coalesce(e ->> 'tempat', ''), nullif(e ->> 'tgl', '')::date, coalesce(e ->> 'rombel', ''), coalesce(e ->> 'hp', ''),
        coalesce(e ->> 'email', ''), coalesce(nullif(e ->> 'status', ''), 'Aktif'), coalesce(e ->> 'ket', ''), 'Sheet (bayangan)')
      on conflict (id) do update set nisn = excluded.nisn, nik = excluded.nik, nama = excluded.nama, jk = excluded.jk,
        tempat_lahir = excluded.tempat_lahir, tgl_lahir = excluded.tgl_lahir, id_rombel = excluded.id_rombel, no_hp = excluded.no_hp,
        email = excluded.email, status = excluded.status, keterangan = excluded.keterangan,
        versi = w.versi + 1, diubah = now(), diubah_oleh = excluded.diubah_oleh
      where (w.nisn, w.nik, w.nama, w.jk, w.tempat_lahir, w.tgl_lahir, w.id_rombel, w.no_hp, w.email, w.status, w.keterangan)
        is distinct from (excluded.nisn, excluded.nik, excluded.nama, excluded.jk, excluded.tempat_lahir, excluded.tgl_lahir,
          excluded.id_rombel, excluded.no_hp, excluded.email, excluded.status, excluded.keterangan);
      n_wb := n_wb + 1;
    exception when others then
      galat := galat || jsonb_build_object('tabel', 'wb', 'id', e ->> 'id', 'nama', e ->> 'nama', 'galat', sqlerrm);
    end;
  end loop;
  select array_agg(x ->> 'id') into bids from jsonb_array_elements(p_bio) x where coalesce(x ->> 'id', '') <> '';
  delete from public.wb_biodata where id_wb <> all (coalesce(bids, '{}'));
  for e in select * from jsonb_array_elements(p_bio) loop
    begin
      insert into public.wb_biodata as b (id_wb, nama, agama, alamat, rt, rw, dusun, kelurahan, kecamatan, kode_pos, hp, anak_ke, sekolah_asal,
        nama_ayah, pekerjaan_ayah, nama_ibu, pekerjaan_ibu, nama_wali, pekerjaan_wali, diperbarui)
      select e ->> 'id', coalesce(r.nama, ''), coalesce(r.agama, ''), coalesce(r.alamat, ''), coalesce(r.rt, ''), coalesce(r.rw, ''),
        coalesce(r.dusun, ''), coalesce(r.kelurahan, ''), coalesce(r.kecamatan, ''), coalesce(r.kode_pos, ''), coalesce(r.hp, ''),
        coalesce(r.anak_ke, ''), coalesce(r.sekolah_asal, ''), coalesce(r.nama_ayah, ''), coalesce(r.pekerjaan_ayah, ''),
        coalesce(r.nama_ibu, ''), coalesce(r.pekerjaan_ibu, ''), coalesce(r.nama_wali, ''), coalesce(r.pekerjaan_wali, ''), coalesce(r.diperbarui, '')
      from jsonb_to_record(e) as r (nama text, agama text, alamat text, rt text, rw text, dusun text, kelurahan text, kecamatan text, kode_pos text,
        hp text, anak_ke text, sekolah_asal text, nama_ayah text, pekerjaan_ayah text, nama_ibu text, pekerjaan_ibu text, nama_wali text,
        pekerjaan_wali text, diperbarui text)
      on conflict (id_wb) do update set nama = excluded.nama, agama = excluded.agama, alamat = excluded.alamat, rt = excluded.rt, rw = excluded.rw,
        dusun = excluded.dusun, kelurahan = excluded.kelurahan, kecamatan = excluded.kecamatan, kode_pos = excluded.kode_pos, hp = excluded.hp,
        anak_ke = excluded.anak_ke, sekolah_asal = excluded.sekolah_asal, nama_ayah = excluded.nama_ayah, pekerjaan_ayah = excluded.pekerjaan_ayah,
        nama_ibu = excluded.nama_ibu, pekerjaan_ibu = excluded.pekerjaan_ibu, nama_wali = excluded.nama_wali, pekerjaan_wali = excluded.pekerjaan_wali,
        diperbarui = excluded.diperbarui, diubah = now()
      where (to_jsonb(b) - 'diubah') is distinct from (to_jsonb(excluded) - 'diubah');
      n_bio := n_bio + 1;
    exception when others then
      galat := galat || jsonb_build_object('tabel', 'wb_biodata', 'id', e ->> 'id', 'nama', e ->> 'nama', 'galat', sqlerrm);
    end;
  end loop;
  return jsonb_build_object('wb', n_wb, 'bio', n_bio, 'galat', galat,
    'jumlah', (select count(*) from public.wb), 'jumlahBio', (select count(*) from public.wb_biodata));
end $$;


--
-- Name: wb_paritas_catat(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.wb_paritas_catat(p_rahasia text, p_isi jsonb) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v bigint;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.wb_paritas (jumlah_sheet, jumlah_sb, cocok, selisih, contoh, galat)
  values (coalesce((p_isi ->> 'jumlahSheet')::int, 0), coalesce((p_isi ->> 'jumlahSb')::int, 0), coalesce((p_isi ->> 'cocok')::int, 0),
    coalesce((p_isi ->> 'selisih')::int, 0), coalesce(p_isi -> 'contoh', '[]'), coalesce(p_isi -> 'galat', '[]'))
  returning id into v;
  delete from public.wb_paritas where waktu < now() - interval '90 days';
  return v;
end $$;


--
-- Name: wb_semua(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.wb_semua(p_rahasia text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object(
    'sumber', case when private.wb_utama() then 'supabase' else 'sheet' end,
    'wb', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'nisn', nisn, 'nik', nik, 'nama', nama, 'jk', jk, 'tempat', tempat_lahir,
      'tgl', coalesce(to_char(tgl_lahir, 'YYYY-MM-DD'), ''), 'rombel', id_rombel, 'hp', no_hp, 'email', email, 'status', status, 'ket', keterangan,
      'versi', versi) order by nama, id) from public.wb), '[]'),
    'bio', coalesce((select jsonb_agg((to_jsonb(b) - 'id_wb' - 'diubah') || jsonb_build_object('id', b.id_wb) order by b.id_wb) from public.wb_biodata b), '[]'));
end $$;


--
-- Name: wb_sumber(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.wb_sumber(p_rahasia text) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return case when private.wb_utama() then 'supabase' else 'sheet' end;
end $$;


--
-- Name: wb_tulis(text, text, jsonb, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.wb_tulis(p_rahasia text, p_oleh text, p_item jsonb, p_utuh boolean DEFAULT false) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare
  op jsonb; hasil jsonb := '[]'; r jsonb; v_id text; isi jsonb; w public.wb; k text; ada boolean; ganda record;
  kolom constant text[] := array['nisn', 'nik', 'nama', 'jk', 'tempat', 'tgl', 'rombel', 'hp', 'email', 'status', 'ket'];
  kbio constant text[] := array['nama', 'agama', 'alamat', 'rt', 'rw', 'dusun', 'kelurahan', 'kecamatan', 'kode_pos', 'hp', 'anak_ke',
    'sekolah_asal', 'nama_ayah', 'pekerjaan_ayah', 'nama_ibu', 'pekerjaan_ibu', 'nama_wali', 'pekerjaan_wali', 'diperbarui'];
  v_state text; v_con text; v_msg text; kosong boolean; lama jsonb; b jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if jsonb_typeof(p_item) <> 'array' then raise exception 'p_item harus array'; end if;
  perform pg_advisory_xact_lock(hashtext('wb_tulis'));
  perform set_config('wb.oleh', left(coalesce(nullif(p_oleh, ''), 'Sistem'), 120), true);
  for op in select * from jsonb_array_elements(p_item) loop
    v_id := nullif(btrim(coalesce(op ->> 'id', op ->> 'simpan', '')), '');
    begin
      if op ->> 'aksi' = 'simpan' then
        isi := coalesce(op -> 'isi', '{}');
        kosong := coalesce((op ->> 'kosongSaja')::boolean, false);
        if isi ? 'nama' then isi := isi || jsonb_build_object('nama', regexp_replace(btrim(isi ->> 'nama'), '\s+', ' ', 'g')); end if;
        if isi ? 'nisn' then isi := isi || jsonb_build_object('nisn', regexp_replace(coalesce(isi ->> 'nisn', ''), '\D', '', 'g')); end if;
        if isi ? 'nik' then isi := isi || jsonb_build_object('nik', regexp_replace(coalesce(isi ->> 'nik', ''), '\D', '', 'g')); end if;
        if isi ? 'jk' then isi := isi || jsonb_build_object('jk', upper(left(btrim(coalesce(isi ->> 'jk', '')), 1))); end if;
        if isi ? 'status' and coalesce(isi ->> 'status', '') = '' then isi := isi - 'status'; end if;
        select * into w from public.wb where id = v_id for update;
        ada := found;
        if ada and op ? 'versi' and (op ->> 'versi')::int <> w.versi then
          raise exception 'Data % sudah diubah orang lain. Muat ulang lalu ulangi.', v_id using errcode = 'P0002';
        end if;
        if ada then
          lama := jsonb_build_object('nisn', w.nisn, 'nik', w.nik, 'nama', w.nama, 'jk', w.jk, 'tempat', w.tempat_lahir,
            'tgl', coalesce(to_char(w.tgl_lahir, 'YYYY-MM-DD'), ''), 'rombel', w.id_rombel, 'hp', w.no_hp, 'email', w.email, 'status', w.status, 'ket', w.keterangan);
          if kosong then
            foreach k in array kolom loop
              if isi ? k and coalesce(lama ->> k, '') <> '' then isi := isi - k; end if;
            end loop;
          end if;
          isi := lama || (isi - (select coalesce(array_agg(x), '{}') from jsonb_object_keys(isi) x where x <> all (kolom)));
        else
          if v_id is null then v_id := 'WB-' || upper(substr(md5(gen_random_uuid()::text), 1, 8)); end if;
          isi := jsonb_build_object('status', 'Aktif') || isi;
        end if;
        if not coalesce((op ->> 'paksa')::boolean, false) and coalesce(isi ->> 'tgl', '') <> ''
           and (not ada or regexp_replace(lower(isi ->> 'nama'), '[^a-z]', '', 'g') <> w.kunci_nama or (isi ->> 'tgl') <> coalesce(to_char(w.tgl_lahir, 'YYYY-MM-DD'), '')) then
          select id, nama into ganda from public.wb x
           where x.id <> v_id and x.kunci_nama = regexp_replace(lower(isi ->> 'nama'), '[^a-z]', '', 'g') and x.tgl_lahir = (isi ->> 'tgl')::date limit 1;
          if found then
            raise exception 'GANDA|%|%', ganda.id, ganda.nama using errcode = 'P0003';
          end if;
        end if;
        if ada then
          update public.wb set nisn = coalesce(isi ->> 'nisn', ''), nik = coalesce(isi ->> 'nik', ''), nama = coalesce(isi ->> 'nama', ''),
            jk = coalesce(isi ->> 'jk', ''), tempat_lahir = coalesce(isi ->> 'tempat', ''), tgl_lahir = nullif(isi ->> 'tgl', '')::date,
            id_rombel = coalesce(isi ->> 'rombel', ''), no_hp = coalesce(isi ->> 'hp', ''), email = coalesce(isi ->> 'email', ''),
            status = coalesce(isi ->> 'status', 'Aktif'), keterangan = left(coalesce(isi ->> 'ket', ''), 1000),
            versi = versi + 1, diubah = now(), diubah_oleh = current_setting('wb.oleh', true)
          where id = v_id
            and (nisn, nik, nama, jk, tempat_lahir, tgl_lahir, id_rombel, no_hp, email, status, keterangan) is distinct from
                (coalesce(isi ->> 'nisn', ''), coalesce(isi ->> 'nik', ''), coalesce(isi ->> 'nama', ''), coalesce(isi ->> 'jk', ''),
                 coalesce(isi ->> 'tempat', ''), nullif(isi ->> 'tgl', '')::date, coalesce(isi ->> 'rombel', ''), coalesce(isi ->> 'hp', ''),
                 coalesce(isi ->> 'email', ''), coalesce(isi ->> 'status', 'Aktif'), left(coalesce(isi ->> 'ket', ''), 1000));
        else
          insert into public.wb (id, nisn, nik, nama, jk, tempat_lahir, tgl_lahir, id_rombel, no_hp, email, status, keterangan, diubah_oleh)
          values (v_id, coalesce(isi ->> 'nisn', ''), coalesce(isi ->> 'nik', ''), coalesce(isi ->> 'nama', ''), coalesce(isi ->> 'jk', ''),
            coalesce(isi ->> 'tempat', ''), nullif(isi ->> 'tgl', '')::date, coalesce(isi ->> 'rombel', ''), coalesce(isi ->> 'hp', ''),
            coalesce(isi ->> 'email', ''), coalesce(isi ->> 'status', 'Aktif'), left(coalesce(isi ->> 'ket', ''), 1000), current_setting('wb.oleh', true));
        end if;
        r := jsonb_build_object('ok', true, 'id', v_id, 'baru', not ada);

      elsif op ->> 'aksi' = 'status' then
        update public.wb set status = op ->> 'status', versi = versi + 1, diubah = now(), diubah_oleh = current_setting('wb.oleh', true)
         where id = v_id and status is distinct from op ->> 'status';
        if not found and not exists (select 1 from public.wb where id = v_id) then raise exception 'Data % tidak ditemukan.', v_id using errcode = 'P0002'; end if;
        r := jsonb_build_object('ok', true, 'id', v_id);

      elsif op ->> 'aksi' = 'hapus' then
        delete from public.wb where id = v_id;
        r := jsonb_build_object('ok', true, 'id', v_id);

      elsif op ->> 'aksi' = 'bio' then
        if not exists (select 1 from public.wb where id = v_id) then raise exception 'Data % tidak ditemukan.', v_id using errcode = 'P0002'; end if;
        isi := coalesce(op -> 'isi', '{}');
        select to_jsonb(x) - 'id_wb' - 'diubah' into lama from public.wb_biodata x where id_wb = v_id;
        lama := coalesce(lama, '{}');
        b := '{}';
        foreach k in array kbio loop
          if isi ? k and not (coalesce((op ->> 'kosongSaja')::boolean, false) and coalesce(lama ->> k, '') <> '') then
            b := b || jsonb_build_object(k, btrim(coalesce(isi ->> k, '')));
          else
            b := b || jsonb_build_object(k, coalesce(lama ->> k, ''));
          end if;
        end loop;
        insert into public.wb_biodata as x (id_wb, nama, agama, alamat, rt, rw, dusun, kelurahan, kecamatan, kode_pos, hp, anak_ke, sekolah_asal,
          nama_ayah, pekerjaan_ayah, nama_ibu, pekerjaan_ibu, nama_wali, pekerjaan_wali, diperbarui)
        select v_id, q.nama, q.agama, q.alamat, q.rt, q.rw, q.dusun, q.kelurahan, q.kecamatan, q.kode_pos, q.hp, q.anak_ke, q.sekolah_asal,
          q.nama_ayah, q.pekerjaan_ayah, q.nama_ibu, q.pekerjaan_ibu, q.nama_wali, q.pekerjaan_wali, q.diperbarui
        from jsonb_populate_record(null::public.wb_biodata, b) q
        on conflict (id_wb) do update set nama = excluded.nama, agama = excluded.agama, alamat = excluded.alamat, rt = excluded.rt, rw = excluded.rw,
          dusun = excluded.dusun, kelurahan = excluded.kelurahan, kecamatan = excluded.kecamatan, kode_pos = excluded.kode_pos, hp = excluded.hp,
          anak_ke = excluded.anak_ke, sekolah_asal = excluded.sekolah_asal, nama_ayah = excluded.nama_ayah, pekerjaan_ayah = excluded.pekerjaan_ayah,
          nama_ibu = excluded.nama_ibu, pekerjaan_ibu = excluded.pekerjaan_ibu, nama_wali = excluded.nama_wali, pekerjaan_wali = excluded.pekerjaan_wali,
          diperbarui = excluded.diperbarui, diubah = now()
        where (to_jsonb(x) - 'diubah') is distinct from (to_jsonb(excluded) - 'diubah');
        r := jsonb_build_object('ok', true, 'id', v_id);

      elsif op ->> 'aksi' = 'gabung' then
        if v_id is null or not exists (select 1 from public.wb where id = v_id) then raise exception 'Data % tidak ditemukan.', v_id using errcode = 'P0002'; end if;
        delete from public.wb where id in (select jsonb_array_elements_text(coalesce(op -> 'hapus', '[]'))) and id <> v_id;
        isi := coalesce(op -> 'isi', '{}');
        update public.wb set nisn = coalesce(isi ->> 'nisn', nisn), nik = coalesce(isi ->> 'nik', nik), nama = coalesce(isi ->> 'nama', nama),
          jk = coalesce(isi ->> 'jk', jk), tempat_lahir = coalesce(isi ->> 'tempat', tempat_lahir),
          tgl_lahir = case when isi ? 'tgl' then nullif(isi ->> 'tgl', '')::date else tgl_lahir end,
          id_rombel = coalesce(isi ->> 'rombel', id_rombel), no_hp = coalesce(isi ->> 'hp', no_hp), email = coalesce(isi ->> 'email', email),
          status = coalesce(nullif(isi ->> 'status', ''), status), keterangan = left(coalesce(isi ->> 'ket', keterangan), 1000),
          versi = versi + 1, diubah = now(), diubah_oleh = current_setting('wb.oleh', true)
        where id = v_id;
        if jsonb_typeof(op -> 'bio') = 'object' then
          b := '{}';
          foreach k in array kbio loop b := b || jsonb_build_object(k, btrim(coalesce(op -> 'bio' ->> k, ''))); end loop;
          insert into public.wb_biodata as x (id_wb, nama, agama, alamat, rt, rw, dusun, kelurahan, kecamatan, kode_pos, hp, anak_ke, sekolah_asal,
            nama_ayah, pekerjaan_ayah, nama_ibu, pekerjaan_ibu, nama_wali, pekerjaan_wali, diperbarui)
          select v_id, q.nama, q.agama, q.alamat, q.rt, q.rw, q.dusun, q.kelurahan, q.kecamatan, q.kode_pos, q.hp, q.anak_ke, q.sekolah_asal,
            q.nama_ayah, q.pekerjaan_ayah, q.nama_ibu, q.pekerjaan_ibu, q.nama_wali, q.pekerjaan_wali, q.diperbarui
          from jsonb_populate_record(null::public.wb_biodata, b) q
          on conflict (id_wb) do update set nama = excluded.nama, agama = excluded.agama, alamat = excluded.alamat, rt = excluded.rt, rw = excluded.rw,
            dusun = excluded.dusun, kelurahan = excluded.kelurahan, kecamatan = excluded.kecamatan, kode_pos = excluded.kode_pos, hp = excluded.hp,
            anak_ke = excluded.anak_ke, sekolah_asal = excluded.sekolah_asal, nama_ayah = excluded.nama_ayah, pekerjaan_ayah = excluded.pekerjaan_ayah,
            nama_ibu = excluded.nama_ibu, pekerjaan_ibu = excluded.pekerjaan_ibu, nama_wali = excluded.nama_wali, pekerjaan_wali = excluded.pekerjaan_wali,
            diperbarui = excluded.diperbarui, diubah = now();
        end if;
        r := jsonb_build_object('ok', true, 'id', v_id);
      else
        raise exception 'aksi tidak dikenal: %', op ->> 'aksi' using errcode = 'P0001';
      end if;
    exception when others then
      get stacked diagnostics v_state = returned_sqlstate, v_con = constraint_name, v_msg = message_text;
      if p_utuh then raise; end if;
      if v_state = 'P0003' then
        r := jsonb_build_object('ok', false, 'id', v_id, 'ganda', split_part(v_msg, '|', 2),
          'galat', 'Sudah ada ' || split_part(v_msg, '|', 3) || ' (' || split_part(v_msg, '|', 2) || ') dengan nama dan tanggal lahir yang sama.');
      else
        r := jsonb_build_object('ok', false, 'id', v_id, 'galat', private.wb_pesan(v_state, v_con, v_msg, coalesce(op -> 'isi', '{}')));
      end if;
    end;
    hasil := hasil || jsonb_build_array(r);
  end loop;
  return hasil;
end $$;


--
-- Name: antrean_bangun; Type: TABLE; Schema: private; Owner: -
--

CREATE TABLE private.antrean_bangun (
    id integer NOT NULL,
    ms bigint DEFAULT 0 NOT NULL,
    CONSTRAINT antrean_bangun_id_check CHECK ((id = 1))
);


--
-- Name: ind_tulis; Type: TABLE; Schema: private; Owner: -
--

CREATE TABLE private.ind_tulis (
    kunci text NOT NULL,
    ms bigint NOT NULL
);


--
-- Name: induk_sidik; Type: TABLE; Schema: private; Owner: -
--

CREATE TABLE private.induk_sidik (
    tabel text NOT NULL,
    sidik text NOT NULL,
    jumlah integer NOT NULL,
    ms bigint NOT NULL
);


--
-- Name: keu_ker; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_ker (
    id text NOT NULL,
    tagihan text NOT NULL,
    wb text DEFAULT ''::text NOT NULL,
    jumlah numeric,
    alasan text DEFAULT ''::text NOT NULL,
    dicatat_oleh text DEFAULT ''::text NOT NULL,
    dicatat_pada text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_ker_jumlah_check CHECK ((jumlah >= (0)::numeric))
);


--
-- Name: keu_tag; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_tag (
    id text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    kategori text DEFAULT ''::text NOT NULL,
    jumlah numeric,
    sasaran text DEFAULT ''::text NOT NULL,
    nilai_sasaran text DEFAULT ''::text NOT NULL,
    jatuh_tempo text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    tahun text DEFAULT ''::text NOT NULL,
    aktif boolean DEFAULT false NOT NULL,
    dibuat_oleh text DEFAULT ''::text NOT NULL,
    dibuat_pada text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_tag_jumlah_check CHECK ((jumlah >= (0)::numeric)),
    CONSTRAINT keu_tag_sasaran_check CHECK ((sasaran = ANY (ARRAY[''::text, 'Semua'::text, 'Program'::text, 'Rombel'::text, 'Siswa'::text])))
);


--
-- Name: keu_tag_kecuali; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_tag_kecuali (
    id_tagihan text NOT NULL,
    id_wb text NOT NULL
);


--
-- Name: keu_trx; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_trx (
    id text NOT NULL,
    tanggal text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    kategori text DEFAULT ''::text NOT NULL,
    wb text DEFAULT ''::text NOT NULL,
    uraian text DEFAULT ''::text NOT NULL,
    jumlah numeric,
    sumber text DEFAULT ''::text NOT NULL,
    pihak text DEFAULT ''::text NOT NULL,
    bukti text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    diputus_oleh text DEFAULT ''::text NOT NULL,
    tgl_putus text DEFAULT ''::text NOT NULL,
    catatan_putus text DEFAULT ''::text NOT NULL,
    tahun text DEFAULT ''::text NOT NULL,
    dicatat_oleh text DEFAULT ''::text NOT NULL,
    dicatat_pada text DEFAULT ''::text NOT NULL,
    tagihan text DEFAULT ''::text NOT NULL,
    akun text DEFAULT ''::text NOT NULL,
    akun_tujuan text DEFAULT ''::text NOT NULL,
    dpp numeric,
    ppn numeric,
    tarif_ppn numeric,
    pph_jenis text DEFAULT ''::text NOT NULL,
    tarif_pph numeric,
    pph numeric,
    induk text DEFAULT ''::text NOT NULL,
    disetor text DEFAULT ''::text NOT NULL,
    ntpn text DEFAULT ''::text NOT NULL,
    pengguna text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_trx_jenis_check CHECK ((jenis = ANY (ARRAY[''::text, 'Pemasukan'::text, 'Pengeluaran'::text, 'Mutasi'::text]))),
    CONSTRAINT keu_trx_jumlah_check CHECK ((jumlah >= (0)::numeric)),
    CONSTRAINT keu_trx_status_check CHECK ((status = ANY (ARRAY[''::text, 'Menunggu'::text, 'Disetujui'::text, 'Ditolak'::text, 'Dibatalkan'::text])))
);


--
-- Name: rombel; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.rombel (
    id text NOT NULL,
    nama text NOT NULL,
    program text,
    tingkat text DEFAULT ''::text NOT NULL,
    tutor text,
    aktif boolean DEFAULT true NOT NULL,
    CONSTRAINT rombel_id_check CHECK ((btrim(id) <> ''::text)),
    CONSTRAINT rombel_nama_check CHECK ((btrim(nama) <> ''::text))
);


--
-- Name: wb; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.wb (
    id text NOT NULL,
    nisn text DEFAULT ''::text NOT NULL,
    nik text DEFAULT ''::text NOT NULL,
    nama text NOT NULL,
    kunci_nama text GENERATED ALWAYS AS (regexp_replace(lower(nama), '[^a-z]'::text, ''::text, 'g'::text)) STORED,
    jk text DEFAULT ''::text NOT NULL,
    tempat_lahir text DEFAULT ''::text NOT NULL,
    tgl_lahir date,
    id_rombel text DEFAULT ''::text NOT NULL,
    no_hp text DEFAULT ''::text NOT NULL,
    email text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'Aktif'::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    versi integer DEFAULT 1 NOT NULL,
    dibuat timestamp with time zone DEFAULT now() NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL,
    diubah_oleh text DEFAULT ''::text NOT NULL,
    CONSTRAINT wb_id_check CHECK ((id ~ '^WB-[A-Za-z0-9]{4,32}$'::text)),
    CONSTRAINT wb_jk_check CHECK ((jk = ANY (ARRAY[''::text, 'L'::text, 'P'::text]))),
    CONSTRAINT wb_nama_check CHECK ((btrim(nama) <> ''::text)),
    CONSTRAINT wb_nik_check CHECK (((nik = ''::text) OR (nik ~ '^\d{16}$'::text))),
    CONSTRAINT wb_nisn_check CHECK (((nisn = ''::text) OR (nisn ~ '^\d{10}$'::text))),
    CONSTRAINT wb_status_check CHECK ((status = ANY (ARRAY['Aktif'::text, 'Calon'::text, 'Nonaktif'::text, 'Lulus'::text, 'Keluar'::text])))
);


--
-- Name: keu_rinci; Type: VIEW; Schema: private; Owner: -
--

CREATE VIEW private.keu_rinci AS
 WITH w AS (
         SELECT w_1.id,
            COALESCE(w_1.id_rombel, ''::text) AS id_rombel,
            COALESCE(r.program, ''::text) AS program,
            (COALESCE(btrim(w_1.status), ''::text) = ANY (ARRAY[''::text, 'Aktif'::text])) AS aktif,
            (COALESCE(btrim(w_1.status), ''::text) = 'Calon'::text) AS calon
           FROM (public.wb w_1
             LEFT JOIN public.rombel r ON ((r.id = w_1.id_rombel)))
        ), t AS (
         SELECT keu_tag.id,
            COALESCE(keu_tag.jumlah, (0)::numeric) AS jumlah,
            COALESCE(NULLIF(keu_tag.sasaran, ''::text), 'Semua'::text) AS sasaran,
            COALESCE(keu_tag.nilai_sasaran, ''::text) AS nilai_sasaran,
            COALESCE(keu_tag.aktif, false) AS aktif
           FROM public.keu_tag
          WHERE (COALESCE(keu_tag.id, ''::text) <> ''::text)
        ), b AS (
         SELECT keu_trx.tagihan,
            COALESCE(keu_trx.wb, ''::text) AS wb,
            sum(keu_trx.jumlah) AS dib
           FROM public.keu_trx
          WHERE ((COALESCE(keu_trx.tagihan, ''::text) <> ''::text) AND (keu_trx.status = 'Disetujui'::text) AND (keu_trx.jenis = 'Pemasukan'::text))
          GROUP BY keu_trx.tagihan, COALESCE(keu_trx.wb, ''::text)
        ), k AS (
         SELECT COALESCE(keu_ker.tagihan, ''::text) AS tagihan,
            COALESCE(keu_ker.wb, ''::text) AS wb,
            sum(COALESCE(keu_ker.jumlah, (0)::numeric)) AS ker
           FROM public.keu_ker
          GROUP BY COALESCE(keu_ker.tagihan, ''::text), COALESCE(keu_ker.wb, ''::text)
        )
 SELECT t.id AS id_tagihan,
    w.id AS id_wb,
    t.jumlah AS tagihan,
    COALESCE(b.dib, (0)::numeric) AS dibayar,
    COALESCE(k.ker, (0)::numeric) AS keringanan,
    GREATEST((0)::numeric, ((t.jumlah - COALESCE(b.dib, (0)::numeric)) - COALESCE(k.ker, (0)::numeric))) AS sisa,
    t.aktif
   FROM (((t
     JOIN w ON (
        CASE
            WHEN (EXISTS ( SELECT 1
               FROM public.keu_tag_kecuali x
              WHERE ((x.id_tagihan = t.id) AND (x.id_wb = w.id)))) THEN false
            WHEN (NOT (w.aktif OR (w.calon AND (t.sasaran = 'Siswa'::text)))) THEN false
            WHEN (t.sasaran = 'Program'::text) THEN (w.program = t.nilai_sasaran)
            WHEN (t.sasaran = 'Rombel'::text) THEN (w.id_rombel = t.nilai_sasaran)
            WHEN (t.sasaran = 'Siswa'::text) THEN (POSITION((((','::text || w.id) || ','::text)) IN (((','::text || regexp_replace(t.nilai_sasaran, '\s+'::text, ''::text, 'g'::text)) || ','::text))) > 0)
            ELSE true
        END))
     LEFT JOIN b ON (((b.tagihan = t.id) AND (b.wb = w.id))))
     LEFT JOIN k ON (((k.tagihan = t.id) AND (k.wb = w.id))));


--
-- Name: konfig; Type: TABLE; Schema: private; Owner: -
--

CREATE TABLE private.konfig (
    kunci text NOT NULL,
    nilai text NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: masuk_gagal; Type: TABLE; Schema: private; Owner: -
--

CREATE TABLE private.masuk_gagal (
    kunci text NOT NULL,
    n integer DEFAULT 0 NOT NULL,
    sampai timestamp with time zone NOT NULL
);


--
-- Name: siswa_kred; Type: TABLE; Schema: private; Owner: -
--

CREATE TABLE private.siswa_kred (
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    nama text NOT NULL,
    tgl_hash text DEFAULT ''::text NOT NULL,
    pin_hash text DEFAULT ''::text NOT NULL,
    pin_garam text DEFAULT ''::text NOT NULL
);


--
-- Name: staf_kred; Type: TABLE; Schema: private; Owner: -
--

CREATE TABLE private.staf_kred (
    id text NOT NULL,
    kunci_nama text NOT NULL,
    kode_hash text DEFAULT ''::text NOT NULL
);


--
-- Name: tanda_cabut; Type: TABLE; Schema: private; Owner: -
--

CREATE TABLE private.tanda_cabut (
    h text NOT NULL,
    sampai bigint NOT NULL
);


--
-- Name: abs_wb_daftar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.abs_wb_daftar (
    id_pengguna text NOT NULL,
    kunci text NOT NULL,
    tanggal text NOT NULL,
    data jsonb NOT NULL,
    sim jsonb DEFAULT '{}'::jsonb NOT NULL,
    oleh text,
    peran text,
    dibuat_ms bigint NOT NULL
);


--
-- Name: ah_hadir; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ah_hadir (
    tanggal text NOT NULL,
    id_wb text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    datang text DEFAULT ''::text NOT NULL,
    pulang text DEFAULT ''::text NOT NULL,
    ket text DEFAULT ''::text NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: ah_konteks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ah_konteks (
    id integer DEFAULT 1 NOT NULL,
    isi jsonb NOT NULL,
    sidik text DEFAULT ''::text NOT NULL,
    ms bigint DEFAULT 0 NOT NULL,
    CONSTRAINT ah_konteks_id_check CHECK ((id = 1))
);


--
-- Name: ah_uid; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ah_uid (
    uid text NOT NULL,
    hasil jsonb NOT NULL,
    ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: app_info; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.app_info (
    kunci text NOT NULL,
    nilai jsonb NOT NULL,
    ms bigint NOT NULL
);


--
-- Name: bdn_lingkup; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bdn_lingkup (
    id_pengguna text NOT NULL,
    nama text,
    peran text,
    mapel jsonb DEFAULT '[]'::jsonb NOT NULL,
    ms bigint NOT NULL
);


--
-- Name: bl_absensi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_absensi (
    id_mapel text NOT NULL,
    smt integer NOT NULL,
    n integer NOT NULL,
    kunci_nama text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'Hadir'::text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    asal text DEFAULT 'sheet'::text NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: bl_antrean; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_antrean (
    id bigint NOT NULL,
    jenis text NOT NULL,
    data jsonb NOT NULL,
    dibuat timestamp with time zone DEFAULT now() NOT NULL,
    diambil timestamp with time zone,
    selesai timestamp with time zone,
    percobaan integer DEFAULT 0 NOT NULL,
    galat text,
    mati timestamp with time zone,
    dilapor timestamp with time zone
);


--
-- Name: bl_antrean_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.bl_antrean_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: bl_antrean_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.bl_antrean_id_seq OWNED BY public.bl_antrean.id;


--
-- Name: bl_baca; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_baca (
    id_rombel text NOT NULL,
    id_materi text NOT NULL,
    kunci_nama text NOT NULL,
    id_mapel text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    pertama text DEFAULT ''::text NOT NULL,
    terakhir text DEFAULT ''::text NOT NULL,
    jumlah integer DEFAULT 1 NOT NULL
);


--
-- Name: bl_baca_antre; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_baca_antre (
    id_rombel text NOT NULL,
    id_materi text NOT NULL,
    kunci_nama text NOT NULL,
    id_mapel text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    pertama text NOT NULL,
    terakhir text NOT NULL,
    jumlah integer DEFAULT 1 NOT NULL
);


--
-- Name: bl_buka; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_buka (
    id text NOT NULL,
    waktu text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama text NOT NULL,
    kunci_nama text NOT NULL,
    id_mapel text NOT NULL,
    smt integer NOT NULL,
    n integer NOT NULL,
    sesi text NOT NULL,
    alasan text DEFAULT ''::text NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    berlaku_ms bigint NOT NULL,
    dicabut text DEFAULT ''::text NOT NULL,
    asal text DEFAULT 'sheet'::text NOT NULL,
    dibuat timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: bl_draf; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_draf (
    id_rombel text NOT NULL,
    id_materi text NOT NULL,
    kunci_nama text NOT NULL,
    id_mapel text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    teks text DEFAULT ''::text NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: bl_izin; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_izin (
    id_pengguna text NOT NULL,
    id_mapel text NOT NULL,
    nilai boolean DEFAULT false NOT NULL,
    saring text[]
);


--
-- Name: bl_jawaban; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_jawaban (
    id_materi text NOT NULL,
    nama text NOT NULL,
    kunci_nama text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    id_mapel text DEFAULT ''::text NOT NULL,
    nama_mapel text DEFAULT ''::text NOT NULL,
    judul text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    jawaban text DEFAULT ''::text NOT NULL,
    nilai text DEFAULT ''::text NOT NULL,
    waktu_kirim timestamp with time zone,
    komentar text DEFAULT ''::text NOT NULL,
    penilai text DEFAULT ''::text NOT NULL,
    waktu_dinilai text DEFAULT ''::text NOT NULL,
    asal text DEFAULT 'sheet'::text NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL,
    nilai_sb timestamp with time zone
);


--
-- Name: bl_mapel; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_mapel (
    id_mapel text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama_mapel text DEFAULT ''::text NOT NULL,
    aktif boolean DEFAULT false NOT NULL
);


--
-- Name: bl_sesi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_sesi (
    smt integer NOT NULL,
    n integer NOT NULL,
    nama text NOT NULL,
    mulai_ms bigint NOT NULL,
    selesai_ms bigint NOT NULL,
    mulai_iso text NOT NULL,
    selesai_iso text NOT NULL,
    wajib_absen boolean DEFAULT false NOT NULL
);


--
-- Name: bl_sesi_tutup; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_sesi_tutup (
    id_mapel text NOT NULL,
    smt integer NOT NULL,
    n integer NOT NULL
);


--
-- Name: bl_siswa; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_siswa (
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    nama text NOT NULL
);


--
-- Name: bl_tahan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.bl_tahan (
    id_mapel text NOT NULL,
    kunci_nama text NOT NULL,
    id_materi text NOT NULL
);


--
-- Name: br_dasbor; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.br_dasbor (
    id text NOT NULL,
    tanggal text NOT NULL,
    data jsonb NOT NULL,
    dibuat_ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: br_menu; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.br_menu (
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    jenis text NOT NULL,
    data jsonb NOT NULL,
    ms bigint NOT NULL,
    CONSTRAINT br_menu_jenis_check CHECK ((jenis = ANY (ARRAY['kalender'::text, 'kelayakan'::text, 'pencapaian'::text, 'kisi'::text, 'kartu'::text])))
);


--
-- Name: br_menu_kotor; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.br_menu_kotor (
    jenis text NOT NULL,
    ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: br_profil; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.br_profil (
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    data jsonb NOT NULL,
    sidik text DEFAULT ''::text NOT NULL,
    diubah_ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: br_siswa; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.br_siswa (
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    data jsonb NOT NULL,
    tanggal text NOT NULL,
    dibuat_ms bigint NOT NULL,
    sesi jsonb,
    basi_ms bigint DEFAULT 0 NOT NULL,
    basi_sesi_ms bigint DEFAULT 0 NOT NULL,
    sesi_ms bigint
);


--
-- Name: br_staf; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.br_staf (
    id_pengguna text NOT NULL,
    peran text DEFAULT ''::text NOT NULL,
    data jsonb NOT NULL,
    tanggal text NOT NULL,
    dibuat_ms bigint NOT NULL
);


--
-- Name: buka_massal; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.buka_massal (
    id_mapel text NOT NULL,
    sesi text NOT NULL,
    dari_ms bigint NOT NULL,
    sampai_ms bigint NOT NULL
);


--
-- Name: buka_siswa; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.buka_siswa (
    id_mapel text NOT NULL,
    kunci_nama text NOT NULL,
    sesi text NOT NULL,
    berlaku_ms bigint NOT NULL
);


--
-- Name: buku_sumber; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.buku_sumber (
    id bigint NOT NULL,
    id_mapel text NOT NULL,
    judul text NOT NULL,
    url text NOT NULL,
    ket text DEFAULT ''::text NOT NULL,
    tutor_saja boolean DEFAULT false NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: buku_sumber_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.buku_sumber ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.buku_sumber_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: enroll_mapel; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.enroll_mapel (
    id text NOT NULL,
    rombel text NOT NULL,
    mapel text NOT NULL,
    tutor text,
    aktif boolean DEFAULT true NOT NULL,
    dicatat text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'Disetujui'::text NOT NULL,
    diajukan text DEFAULT ''::text NOT NULL,
    CONSTRAINT enroll_mapel_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ind_sinkron; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ind_sinkron (
    tabel text NOT NULL,
    ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: ind_tampil; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ind_tampil (
    kunci text NOT NULL,
    isi jsonb NOT NULL,
    sidik text DEFAULT ''::text NOT NULL,
    ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: induk2_paritas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.induk2_paritas (
    id bigint NOT NULL,
    waktu timestamp with time zone DEFAULT now() NOT NULL,
    jumlah_sheet integer DEFAULT 0 NOT NULL,
    jumlah_sb integer DEFAULT 0 NOT NULL,
    cocok integer DEFAULT 0 NOT NULL,
    selisih integer DEFAULT 0 NOT NULL,
    contoh jsonb DEFAULT '[]'::jsonb NOT NULL
);


--
-- Name: induk2_paritas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.induk2_paritas ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.induk2_paritas_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: induk2_riwayat; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.induk2_riwayat (
    id bigint NOT NULL,
    waktu timestamp with time zone DEFAULT now() NOT NULL,
    tabel text NOT NULL,
    kunci text NOT NULL,
    aksi text NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    lama jsonb,
    baru jsonb
);


--
-- Name: induk2_riwayat_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.induk2_riwayat ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.induk2_riwayat_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: izin_peran; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.izin_peran (
    id text NOT NULL,
    peran text NOT NULL,
    fitur text NOT NULL,
    tingkat text NOT NULL,
    diubah_oleh text DEFAULT ''::text NOT NULL,
    diubah_pada text DEFAULT ''::text NOT NULL,
    CONSTRAINT izin_peran_fitur_check CHECK ((btrim(fitur) <> ''::text)),
    CONSTRAINT izin_peran_kunci CHECK ((id = ((lower(peran) || '|'::text) || lower(fitur)))),
    CONSTRAINT izin_peran_peran_check CHECK (((btrim(peran) <> ''::text) AND (lower(peran) <> 'admin'::text))),
    CONSTRAINT izin_peran_tingkat_check CHECK ((tingkat = ANY (ARRAY['tidak'::text, 'lihat'::text, 'ubah'::text])))
);


--
-- Name: keu_akun; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_akun (
    kunci_nama text NOT NULL,
    id_rombel text NOT NULL,
    id_wb text NOT NULL
);


--
-- Name: keu_antrean; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_antrean (
    id text NOT NULL,
    jenis text NOT NULL,
    id_tagihan text DEFAULT ''::text NOT NULL,
    id_wb text DEFAULT ''::text NOT NULL,
    jumlah numeric DEFAULT 0 NOT NULL,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    oleh_id text,
    ms bigint NOT NULL,
    status text DEFAULT 'antre'::text NOT NULL,
    ms_selesai bigint,
    galat text,
    termuat boolean DEFAULT false NOT NULL,
    kunci text,
    balasan jsonb
);


--
-- Name: keu_aqr; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_aqr (
    id_wb text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    qr_aktif boolean DEFAULT false NOT NULL,
    cara text DEFAULT ''::text NOT NULL,
    id_transaksi text DEFAULT ''::text NOT NULL,
    diaktifkan_oleh text DEFAULT ''::text NOT NULL,
    diaktifkan_pada text DEFAULT ''::text NOT NULL,
    laporan_fo text DEFAULT ''::text NOT NULL,
    laporan_oleh text DEFAULT ''::text NOT NULL,
    laporan_pada text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_aqr_id_wb_check CHECK ((btrim(id_wb) <> ''::text))
);


--
-- Name: keu_aqr_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_aqr_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_bs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_bs (
    id text NOT NULL,
    kunci text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    id_wb text DEFAULT ''::text NOT NULL,
    id_tagihan text DEFAULT ''::text NOT NULL,
    jumlah numeric,
    waktu text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_bs_jenis_check CHECK ((btrim(jenis) <> ''::text)),
    CONSTRAINT keu_bs_kunci CHECK ((id = ((jenis || '|'::text) ||
CASE
    WHEN (kunci <> ''::text) THEN kunci
    ELSE id_wb
END)))
);


--
-- Name: keu_bs_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_bs_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_dis; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_dis (
    id text NOT NULL,
    masa text DEFAULT ''::text NOT NULL,
    wb text DEFAULT ''::text NOT NULL,
    nama_wb text DEFAULT ''::text NOT NULL,
    alasan text DEFAULT ''::text NOT NULL,
    diberi_oleh text DEFAULT ''::text NOT NULL,
    diberi_pada text DEFAULT ''::text NOT NULL,
    aktif boolean DEFAULT false NOT NULL,
    urut bigint
);


--
-- Name: keu_dis_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_dis_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_gw; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_gw (
    invoice text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    ref text DEFAULT ''::text NOT NULL,
    id_wb text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    uraian text DEFAULT ''::text NOT NULL,
    jumlah numeric,
    status text DEFAULT ''::text NOT NULL,
    url text DEFAULT ''::text NOT NULL,
    kadaluarsa text DEFAULT ''::text NOT NULL,
    kanal text DEFAULT ''::text NOT NULL,
    dibayar_pada text DEFAULT ''::text NOT NULL,
    id_transaksi text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    penyedia text DEFAULT ''::text NOT NULL,
    dibuat_oleh text DEFAULT ''::text NOT NULL,
    pokok numeric,
    biaya_admin numeric,
    metode text DEFAULT ''::text NOT NULL,
    info_bayar text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_gw_biaya_admin_check CHECK ((biaya_admin >= (0)::numeric)),
    CONSTRAINT keu_gw_invoice_check CHECK ((btrim(invoice) <> ''::text)),
    CONSTRAINT keu_gw_jumlah_check CHECK ((jumlah >= (0)::numeric)),
    CONSTRAINT keu_gw_pokok_check CHECK ((pokok >= (0)::numeric))
);


--
-- Name: keu_gw_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_gw_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_hon; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_hon (
    id text NOT NULL,
    bulan text DEFAULT ''::text NOT NULL,
    tutor text DEFAULT ''::text NOT NULL,
    jumlah_hadir numeric,
    honor_per_hadir text DEFAULT ''::text NOT NULL,
    total numeric,
    status text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    dibuat_oleh text DEFAULT ''::text NOT NULL,
    dibuat_pada text DEFAULT ''::text NOT NULL,
    urut bigint
);


--
-- Name: keu_hon_bayar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_hon_bayar (
    id text NOT NULL,
    rekap text DEFAULT ''::text NOT NULL,
    tanggal text DEFAULT ''::text NOT NULL,
    jumlah numeric,
    metode text DEFAULT ''::text NOT NULL,
    rekening text DEFAULT ''::text NOT NULL,
    bukti text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    id_transaksi text DEFAULT ''::text NOT NULL,
    dibayar_oleh text DEFAULT ''::text NOT NULL,
    dicatat_pada text DEFAULT ''::text NOT NULL,
    sumber text DEFAULT ''::text NOT NULL,
    dibatalkan text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_hon_bayar_jumlah_check CHECK ((jumlah >= (0)::numeric))
);


--
-- Name: keu_hon_bayar_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_hon_bayar_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_hon_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_hon_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_kat; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_kat (
    kode text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_kat_jenis_check CHECK ((jenis = ANY (ARRAY[''::text, 'Pemasukan'::text, 'Pengeluaran'::text, 'Mutasi'::text]))),
    CONSTRAINT keu_kat_kode_check CHECK ((btrim(kode) <> ''::text))
);


--
-- Name: keu_kat_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_kat_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_ker_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_ker_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_keringanan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_keringanan (
    urut integer NOT NULL,
    id text,
    id_tagihan text,
    id_wb text,
    jumlah numeric NOT NULL
);


--
-- Name: keu_kw; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_kw (
    nomor text NOT NULL,
    id_transaksi text DEFAULT ''::text NOT NULL,
    kode text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    jumlah numeric,
    dibuat_pada text DEFAULT ''::text NOT NULL,
    cetak_oleh text DEFAULT ''::text NOT NULL,
    jabatan text DEFAULT ''::text NOT NULL,
    cetak_pada text DEFAULT ''::text NOT NULL,
    jumlah_cetak numeric,
    penerbit text DEFAULT ''::text NOT NULL,
    jabatan_penerbit text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_kw_nomor_check CHECK ((btrim(nomor) <> ''::text))
);


--
-- Name: keu_kw_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_kw_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_nomor; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_nomor (
    awalan text NOT NULL,
    terakhir integer DEFAULT 0 NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: keu_paritas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_paritas (
    id bigint NOT NULL,
    ms bigint NOT NULL,
    tanggal text,
    pasang integer,
    cocok integer,
    selisih integer,
    contoh jsonb
);


--
-- Name: keu_paritas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_paritas_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_paritas_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.keu_paritas_id_seq OWNED BY public.keu_paritas.id;


--
-- Name: keu_sinkron; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_sinkron (
    tabel text NOT NULL,
    sidik text,
    jumlah integer,
    ms bigint
);


--
-- Name: keu_slip; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_slip (
    nomor text NOT NULL,
    id_rekap text DEFAULT ''::text NOT NULL,
    kode text DEFAULT ''::text NOT NULL,
    tutor text DEFAULT ''::text NOT NULL,
    bulan text DEFAULT ''::text NOT NULL,
    bersih numeric,
    bendahara text DEFAULT ''::text NOT NULL,
    diterbitkan_pada text DEFAULT ''::text NOT NULL,
    cetak_oleh text DEFAULT ''::text NOT NULL,
    cetak_pada text DEFAULT ''::text NOT NULL,
    keperluan text DEFAULT ''::text NOT NULL,
    jumlah_cetak numeric,
    urut bigint,
    CONSTRAINT keu_slip_nomor_check CHECK ((btrim(nomor) <> ''::text))
);


--
-- Name: keu_slip_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_slip_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_tag_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_tag_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_tagihan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_tagihan (
    id text NOT NULL,
    nama text,
    kategori text,
    jumlah numeric NOT NULL,
    sasaran text NOT NULL,
    nilai_sasaran text DEFAULT ''::text NOT NULL,
    jatuh_tempo text,
    keterangan text,
    tahun text,
    aktif boolean NOT NULL,
    dibuat_oleh text,
    kecuali text DEFAULT ''::text NOT NULL
);


--
-- Name: keu_tampil; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_tampil (
    kunci text NOT NULL,
    isi jsonb NOT NULL,
    ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: keu_tf; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_tf (
    id text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    tagihan text DEFAULT ''::text NOT NULL,
    id_wb text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    jumlah numeric,
    rekening text DEFAULT ''::text NOT NULL,
    bukti text DEFAULT ''::text NOT NULL,
    catatan_siswa text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    diproses_oleh text DEFAULT ''::text NOT NULL,
    diproses_pada text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    id_transaksi text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_tf_jumlah_check CHECK ((jumlah >= (0)::numeric)),
    CONSTRAINT keu_tf_status_check CHECK ((status = ANY (ARRAY[''::text, 'Menunggu'::text, 'Diterima'::text, 'Ditolak'::text])))
);


--
-- Name: keu_tf_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_tf_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_transaksi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_transaksi (
    id text NOT NULL,
    tanggal text,
    jenis text,
    kategori text,
    id_wb text,
    uraian text,
    jumlah numeric NOT NULL,
    status text,
    id_tagihan text,
    dicatat_oleh text,
    akun text,
    akun_tujuan text,
    id_pengguna text,
    data jsonb
);


--
-- Name: keu_trx_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_trx_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_va; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_va (
    id text NOT NULL,
    dibuat_pada text DEFAULT ''::text NOT NULL,
    kategori text DEFAULT ''::text NOT NULL,
    pembayar text DEFAULT ''::text NOT NULL,
    id_wb text DEFAULT ''::text NOT NULL,
    hp text DEFAULT ''::text NOT NULL,
    pokok numeric,
    keterangan text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    id_tagihan text DEFAULT ''::text NOT NULL,
    invoice text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    id_transaksi text DEFAULT ''::text NOT NULL,
    dibayar_pada text DEFAULT ''::text NOT NULL,
    dibuat_oleh text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT keu_va_pokok_check CHECK ((pokok >= (0)::numeric))
);


--
-- Name: keu_va_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.keu_va_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: keu_wb; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.keu_wb (
    id text NOT NULL,
    nisn text,
    nama text,
    id_rombel text,
    nama_rombel text,
    program text,
    aktif boolean NOT NULL,
    calon boolean NOT NULL
);


--
-- Name: khd_harian; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.khd_harian (
    id text NOT NULL,
    urut bigint,
    tanggal text DEFAULT ''::text NOT NULL,
    warga_belajar text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    jam_datang text DEFAULT ''::text NOT NULL,
    jam_pulang text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    dicatat_oleh text DEFAULT ''::text NOT NULL,
    diubah_pada text DEFAULT ''::text NOT NULL,
    CONSTRAINT khd_harian_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: khd_harian_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.khd_harian_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: khd_kode; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.khd_kode (
    id text NOT NULL,
    urut bigint,
    kode text DEFAULT ''::text NOT NULL,
    tutor text DEFAULT ''::text NOT NULL,
    nama_tutor text DEFAULT ''::text NOT NULL,
    tanggal text DEFAULT ''::text NOT NULL,
    berlaku_sampai text DEFAULT ''::text NOT NULL,
    dibuat_oleh text DEFAULT ''::text NOT NULL,
    dibuat_pada text DEFAULT ''::text NOT NULL,
    dipakai_oleh text DEFAULT ''::text NOT NULL,
    dipakai_pada text DEFAULT ''::text NOT NULL,
    sesi text DEFAULT ''::text NOT NULL,
    CONSTRAINT khd_kode_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: khd_kode_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.khd_kode_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: khd_ks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.khd_ks (
    id text NOT NULL,
    urut bigint,
    tanggal text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    jam text DEFAULT ''::text NOT NULL,
    pengguna text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    lat text DEFAULT ''::text NOT NULL,
    lng text DEFAULT ''::text NOT NULL,
    akurasi text DEFAULT ''::text NOT NULL,
    jarak text DEFAULT ''::text NOT NULL,
    foto text DEFAULT ''::text NOT NULL,
    cek_ai text DEFAULT ''::text NOT NULL,
    tgl_mulai text DEFAULT ''::text NOT NULL,
    tgl_selesai text DEFAULT ''::text NOT NULL,
    tujuan text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    diputus_oleh text DEFAULT ''::text NOT NULL,
    diputus_pada text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    dicatat_pada text DEFAULT ''::text NOT NULL,
    CONSTRAINT khd_ks_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: khd_ks_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.khd_ks_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: khd_presensi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.khd_presensi (
    id text NOT NULL,
    urut bigint,
    jadwal text DEFAULT ''::text NOT NULL,
    warga_belajar text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    jam text DEFAULT ''::text NOT NULL,
    dicatat_oleh text DEFAULT ''::text NOT NULL,
    lampiran text DEFAULT ''::text NOT NULL,
    CONSTRAINT khd_presensi_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: khd_presensi_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.khd_presensi_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: khd_sesi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.khd_sesi (
    id text NOT NULL,
    urut bigint,
    tanggal text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    mapel text DEFAULT ''::text NOT NULL,
    tutor text DEFAULT ''::text NOT NULL,
    kegiatan text DEFAULT ''::text NOT NULL,
    jenis_asesmen text DEFAULT ''::text NOT NULL,
    materi text DEFAULT ''::text NOT NULL,
    tahun_pelajaran text DEFAULT ''::text NOT NULL,
    semester text DEFAULT ''::text NOT NULL,
    dicatat_oleh text DEFAULT ''::text NOT NULL,
    dicatat_pada text DEFAULT ''::text NOT NULL,
    jadwal text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    jam_hadir text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    lampiran text DEFAULT ''::text NOT NULL,
    unit text DEFAULT ''::text NOT NULL,
    CONSTRAINT khd_sesi_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: khd_sesi_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.khd_sesi_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: km_pengampu; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.km_pengampu (
    id_mapel text NOT NULL,
    ids text[] DEFAULT '{}'::text[] NOT NULL,
    nama text[] DEFAULT '{}'::text[] NOT NULL
);


--
-- Name: km_soal; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.km_soal (
    id_soal text NOT NULL,
    id_ujian text NOT NULL,
    id_mapel text NOT NULL,
    urut integer DEFAULT 0 NOT NULL,
    pertanyaan text DEFAULT ''::text NOT NULL,
    opsi jsonb DEFAULT '{}'::jsonb NOT NULL,
    kunci text DEFAULT ''::text NOT NULL,
    poin integer DEFAULT 100 NOT NULL
);


--
-- Name: lg_aktivitas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lg_aktivitas (
    id bigint NOT NULL,
    waktu timestamp without time zone NOT NULL,
    peran text DEFAULT ''::text NOT NULL,
    kelas text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    nama_norm text GENERATED ALWAYS AS (btrim(regexp_replace(lower(nama), '\s+'::text, ' '::text, 'g'::text))) STORED,
    aksi text DEFAULT ''::text NOT NULL,
    detail text DEFAULT ''::text NOT NULL,
    hasil text DEFAULT 'OK'::text NOT NULL,
    impor boolean DEFAULT false NOT NULL
);


--
-- Name: lg_aktivitas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.lg_aktivitas_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: lg_aktivitas_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.lg_aktivitas_id_seq OWNED BY public.lg_aktivitas.id;


--
-- Name: lg_galat; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lg_galat (
    id bigint NOT NULL,
    waktu timestamp without time zone NOT NULL,
    sumber text DEFAULT ''::text NOT NULL,
    fungsi text DEFAULT ''::text NOT NULL,
    pesan text DEFAULT ''::text NOT NULL,
    detail text DEFAULT ''::text NOT NULL,
    versi text DEFAULT ''::text NOT NULL,
    pengguna text DEFAULT ''::text NOT NULL,
    impor boolean DEFAULT false NOT NULL
);


--
-- Name: lg_galat_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.lg_galat_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: lg_galat_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.lg_galat_id_seq OWNED BY public.lg_galat.id;


--
-- Name: lokasi_siswa; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.lokasi_siswa (
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    lat double precision NOT NULL,
    lng double precision NOT NULL,
    akurasi real,
    platform text DEFAULT ''::text NOT NULL,
    ms bigint NOT NULL
);


--
-- Name: m_rombel; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.m_rombel (
    id text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    wali text DEFAULT ''::text NOT NULL,
    aktif boolean DEFAULT true NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: m_wb; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.m_wb (
    id text NOT NULL,
    nisn text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    kunci_nama text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama_rombel text DEFAULT ''::text NOT NULL,
    program text DEFAULT ''::text NOT NULL,
    aktif boolean DEFAULT false NOT NULL,
    calon boolean DEFAULT false NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: mapel; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mapel (
    kode text NOT NULL,
    nama text NOT NULL,
    kelompok text DEFAULT ''::text NOT NULL,
    jenjang text DEFAULT ''::text NOT NULL,
    CONSTRAINT mapel_kode_check CHECK ((btrim(kode) <> ''::text)),
    CONSTRAINT mapel_nama_check CHECK ((btrim(nama) <> ''::text))
);


--
-- Name: materi_snapshot; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.materi_snapshot (
    id_mapel text NOT NULL,
    versi bigint NOT NULL,
    berlaku_sampai timestamp with time zone NOT NULL,
    data jsonb NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL,
    klaim timestamp with time zone,
    CONSTRAINT materi_snapshot_id_mapel_check CHECK (((char_length(id_mapel) >= 1) AND (char_length(id_mapel) <= 100)))
);


--
-- Name: mitra; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mitra (
    id text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    hp text DEFAULT ''::text NOT NULL,
    email text DEFAULT ''::text NOT NULL,
    nik text DEFAULT ''::text NOT NULL,
    alamat text DEFAULT ''::text NOT NULL,
    pekerjaan text DEFAULT ''::text NOT NULL,
    info text DEFAULT ''::text NOT NULL,
    ktp text DEFAULT ''::text NOT NULL,
    foto text DEFAULT ''::text NOT NULL,
    ttd text DEFAULT ''::text NOT NULL,
    bank text DEFAULT ''::text NOT NULL,
    nomor text DEFAULT ''::text NOT NULL,
    atas_nama text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    salt text DEFAULT ''::text NOT NULL,
    pin text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    diproses_oleh text DEFAULT ''::text NOT NULL,
    diproses_pada text DEFAULT ''::text NOT NULL,
    terakhir_masuk text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    sandi_awal text DEFAULT ''::text NOT NULL,
    id_penawaran text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT mitra_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: mitra_tawar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mitra_tawar (
    id text NOT NULL,
    nomor text DEFAULT ''::text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    jenis_lembaga text DEFAULT ''::text NOT NULL,
    nama_lembaga text DEFAULT ''::text NOT NULL,
    legalitas text DEFAULT ''::text NOT NULL,
    alamat text DEFAULT ''::text NOT NULL,
    pimpinan text DEFAULT ''::text NOT NULL,
    jabatan text DEFAULT ''::text NOT NULL,
    email text DEFAULT ''::text NOT NULL,
    hp text DEFAULT ''::text NOT NULL,
    masa text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    skema text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    berkas text DEFAULT ''::text NOT NULL,
    dibuat_oleh text DEFAULT ''::text NOT NULL,
    peran text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    mou_sah text DEFAULT ''::text NOT NULL,
    tanggal_sah text DEFAULT ''::text NOT NULL,
    cara_setuju text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT mitra_tawar_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: mitra_tawar_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mitra_tawar_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: mitra_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.mitra_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: nilai; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.nilai (
    id text NOT NULL,
    urut bigint,
    tanggal text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    mapel text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    wb text DEFAULT ''::text NOT NULL,
    nilai text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    tutor text DEFAULT ''::text NOT NULL,
    tahun text DEFAULT ''::text NOT NULL,
    semester text DEFAULT ''::text NOT NULL,
    dicatat_oleh text DEFAULT ''::text NOT NULL,
    CONSTRAINT nilai_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: nilai_dispensasi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.nilai_dispensasi (
    id text NOT NULL,
    urut bigint,
    wb text DEFAULT ''::text NOT NULL,
    nama_wb text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    mapel text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    tahun text DEFAULT ''::text NOT NULL,
    semester text DEFAULT ''::text NOT NULL,
    alasan text DEFAULT ''::text NOT NULL,
    diberi_oleh text DEFAULT ''::text NOT NULL,
    diberi_pada text DEFAULT ''::text NOT NULL,
    aktif boolean DEFAULT false NOT NULL,
    CONSTRAINT nilai_dispensasi_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: nilai_dispensasi_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.nilai_dispensasi_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: nilai_kenaikan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.nilai_kenaikan (
    id text NOT NULL,
    urut bigint,
    tahun text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    id_wb text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    keputusan text DEFAULT ''::text NOT NULL,
    diubah_oleh text DEFAULT ''::text NOT NULL,
    diubah_pada text DEFAULT ''::text NOT NULL,
    CONSTRAINT nilai_kenaikan_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: nilai_kenaikan_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.nilai_kenaikan_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: nilai_remedial; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.nilai_remedial (
    id text NOT NULL,
    urut bigint,
    rencana text DEFAULT ''::text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    tahun text DEFAULT ''::text NOT NULL,
    semester text DEFAULT ''::text NOT NULL,
    masa text DEFAULT ''::text NOT NULL,
    nama_masa text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    id_ujian text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    nama_rombel text DEFAULT ''::text NOT NULL,
    mapel text DEFAULT ''::text NOT NULL,
    nama_mapel text DEFAULT ''::text NOT NULL,
    nama_siswa text DEFAULT ''::text NOT NULL,
    wb text DEFAULT ''::text NOT NULL,
    unit text DEFAULT ''::text NOT NULL,
    nama_unit text DEFAULT ''::text NOT NULL,
    nilai text DEFAULT ''::text NOT NULL,
    kkm text DEFAULT ''::text NOT NULL,
    bentuk text DEFAULT ''::text NOT NULL,
    judul text DEFAULT ''::text NOT NULL,
    instruksi text DEFAULT ''::text NOT NULL,
    cara text DEFAULT ''::text NOT NULL,
    tanggal text DEFAULT ''::text NOT NULL,
    jam text DEFAULT ''::text NOT NULL,
    lokasi text DEFAULT ''::text NOT NULL,
    akses_mulai text DEFAULT ''::text NOT NULL,
    akses_selesai text DEFAULT ''::text NOT NULL,
    tutor text DEFAULT ''::text NOT NULL,
    id_tutor text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    diubah_pada text DEFAULT ''::text NOT NULL,
    catatan_status text DEFAULT ''::text NOT NULL,
    CONSTRAINT nilai_remedial_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: nilai_remedial_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.nilai_remedial_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: nilai_unit; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.nilai_unit (
    id text NOT NULL,
    urut bigint,
    batch text DEFAULT ''::text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    tahun text DEFAULT ''::text NOT NULL,
    semester text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    nama_rombel text DEFAULT ''::text NOT NULL,
    mapel text DEFAULT ''::text NOT NULL,
    nama_mapel text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    unit text DEFAULT ''::text NOT NULL,
    nama_unit text DEFAULT ''::text NOT NULL,
    wb text DEFAULT ''::text NOT NULL,
    nama_wb text DEFAULT ''::text NOT NULL,
    nilai text DEFAULT ''::text NOT NULL,
    nilai_lama text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    diisi_oleh text DEFAULT ''::text NOT NULL,
    id_pengisi text DEFAULT ''::text NOT NULL,
    bukti text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    pengampu text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    diputus_oleh text DEFAULT ''::text NOT NULL,
    diputus_pada text DEFAULT ''::text NOT NULL,
    catatan_putusan text DEFAULT ''::text NOT NULL,
    CONSTRAINT nilai_unit_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: nilai_unit_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.nilai_unit_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: nilai_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.nilai_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: nl_sinkron; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.nl_sinkron (
    tabel text NOT NULL,
    ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: nl_tampil; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.nl_tampil (
    kunci text NOT NULL,
    isi jsonb NOT NULL,
    sidik text DEFAULT ''::text NOT NULL,
    ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: nt_bc; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.nt_bc (
    id text NOT NULL,
    waktu text,
    waktu_ms bigint NOT NULL,
    berlaku_ms bigint NOT NULL,
    judul text,
    isi text,
    oleh text,
    sasaran jsonb DEFAULT '{}'::jsonb NOT NULL
);


--
-- Name: nt_event; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.nt_event (
    id text NOT NULL,
    ms bigint NOT NULL,
    waktu text,
    jenis text NOT NULL,
    sasaran text NOT NULL,
    hanya_staf boolean DEFAULT false NOT NULL,
    judul text,
    isi text,
    aksi text,
    siswa text[] DEFAULT '{}'::text[] NOT NULL,
    tutor text[] DEFAULT '{}'::text[] NOT NULL,
    staf text[] DEFAULT '{}'::text[] NOT NULL
);


--
-- Name: nt_perangkat; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.nt_perangkat (
    kunci_hash text NOT NULL,
    jenis text NOT NULL,
    id_pengguna text DEFAULT ''::text NOT NULL,
    id_wb text DEFAULT ''::text NOT NULL,
    id_tutor text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    peran text DEFAULT ''::text NOT NULL,
    jenis_ok text[] DEFAULT '{}'::text[] NOT NULL,
    jenis_aktif text[] DEFAULT '{}'::text[] NOT NULL,
    pin jsonb,
    tanggal text NOT NULL,
    dibuat_ms bigint NOT NULL,
    pin_kunci text DEFAULT ''::text NOT NULL
);


--
-- Name: ops_harian; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ops_harian (
    hari date NOT NULL,
    sumber text NOT NULL,
    fn text NOT NULL,
    kode text DEFAULT ''::text NOT NULL,
    versi text DEFAULT ''::text NOT NULL,
    pf text DEFAULT ''::text NOT NULL,
    n integer DEFAULT 0 NOT NULL,
    total_ms bigint DEFAULT 0 NOT NULL,
    maks_ms integer DEFAULT 0 NOT NULL,
    lambat integer DEFAULT 0 NOT NULL
);


--
-- Name: pdm; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pdm (
    id text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    tanggal_lahir text DEFAULT ''::text NOT NULL,
    email text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama_rombel text DEFAULT ''::text NOT NULL,
    nisn text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    diputus_oleh text DEFAULT ''::text NOT NULL,
    diputus_pada text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    id_wb text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT pdm_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: pdm_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.pdm_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: penanda; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.penanda (
    jenis text NOT NULL,
    ms bigint DEFAULT 0 NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT penanda_jenis_check CHECK ((jenis = ANY (ARRAY['chat'::text, 'nv'::text, 'bc'::text, 'np'::text, 'rf'::text, 'dv'::text])))
);


--
-- Name: pend_rombel; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pend_rombel (
    id_rombel text NOT NULL,
    nama_rombel text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    diperbarui text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT pend_rombel_id_rombel_check CHECK ((btrim(id_rombel) <> ''::text))
);


--
-- Name: pend_rombel_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.pend_rombel_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: pengaturan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pengaturan (
    id text NOT NULL,
    nama_lembaga text DEFAULT ''::text NOT NULL,
    npsn text DEFAULT ''::text NOT NULL,
    alamat text DEFAULT ''::text NOT NULL,
    kepala_pkbm text DEFAULT ''::text NOT NULL,
    tahun_pelajaran text DEFAULT ''::text NOT NULL,
    semester text DEFAULT ''::text NOT NULL,
    logo text DEFAULT ''::text NOT NULL,
    honor_per_hadir integer,
    kode_buka text DEFAULT ''::text NOT NULL,
    jam_buka text DEFAULT ''::text NOT NULL,
    jam_tutup text DEFAULT ''::text NOT NULL,
    absensi_aktif boolean DEFAULT true NOT NULL,
    nama_yayasan text DEFAULT ''::text NOT NULL,
    kop_kwitansi text DEFAULT ''::text NOT NULL,
    logo_kop text DEFAULT ''::text NOT NULL,
    no_wa text DEFAULT ''::text NOT NULL,
    CONSTRAINT pengaturan_honor_per_hadir_check CHECK ((honor_per_hadir >= 0)),
    CONSTRAINT pengaturan_id_check CHECK ((btrim(id) <> ''::text)),
    CONSTRAINT pengaturan_jam_buka_check CHECK (((jam_buka = ''::text) OR (jam_buka ~ '^([01]\d|2[0-3]):[0-5]\d$'::text))),
    CONSTRAINT pengaturan_jam_tutup_check CHECK (((jam_tutup = ''::text) OR (jam_tutup ~ '^([01]\d|2[0-3]):[0-5]\d$'::text))),
    CONSTRAINT pengaturan_semester_check CHECK ((semester = ANY (ARRAY[''::text, 'Ganjil'::text, 'Genap'::text]))),
    CONSTRAINT pengaturan_tahun_pelajaran_check CHECK (((tahun_pelajaran = ''::text) OR (tahun_pelajaran ~ '^\d{4}/\d{4}$'::text)))
);


--
-- Name: pengguna; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pengguna (
    id text NOT NULL,
    nama text NOT NULL,
    peran text DEFAULT ''::text NOT NULL,
    kode_hash text DEFAULT ''::text NOT NULL,
    kontak text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'Aktif'::text NOT NULL,
    dibuat text DEFAULT ''::text NOT NULL,
    CONSTRAINT pengguna_id_check CHECK ((btrim(id) <> ''::text)),
    CONSTRAINT pengguna_kode_hash_check CHECK (((kode_hash = ''::text) OR (kode_hash ~ '^[0-9a-f]{64}$'::text))),
    CONSTRAINT pengguna_nama_check CHECK ((btrim(nama) <> ''::text)),
    CONSTRAINT pengguna_status_check CHECK ((status = ANY (ARRAY[''::text, 'Aktif'::text, 'Nonaktif'::text])))
);


--
-- Name: peran; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.peran (
    id text NOT NULL,
    nama text NOT NULL,
    dasar text NOT NULL,
    deskripsi text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'Aktif'::text NOT NULL,
    diubah_oleh text DEFAULT ''::text NOT NULL,
    diubah_pada text DEFAULT ''::text NOT NULL,
    cakupan text DEFAULT ''::text NOT NULL,
    CONSTRAINT peran_bukan_bawaan CHECK ((lower(nama) <> ALL (private.peran_bawaan_kecil()))),
    CONSTRAINT peran_cakupan_check CHECK ((cakupan = ANY (ARRAY[''::text, 'semua'::text]))),
    CONSTRAINT peran_dasar_check CHECK ((dasar = ANY (private.peran_bawaan()))),
    CONSTRAINT peran_kunci CHECK ((id = lower(nama))),
    CONSTRAINT peran_nama_check CHECK ((btrim(nama) <> ''::text)),
    CONSTRAINT peran_status_check CHECK ((status = ANY (ARRAY[''::text, 'Aktif'::text, 'Nonaktif'::text])))
);


--
-- Name: profil_akun; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.profil_akun (
    kunci text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    email text DEFAULT ''::text NOT NULL,
    hp text DEFAULT ''::text NOT NULL,
    foto text DEFAULT ''::text NOT NULL,
    diperbarui text DEFAULT ''::text NOT NULL,
    tenggat_email text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT profil_akun_kunci_check CHECK ((btrim(kunci) <> ''::text))
);


--
-- Name: profil_akun_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.profil_akun_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: program; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.program (
    kode text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    setara text DEFAULT ''::text NOT NULL,
    CONSTRAINT program_kode_check CHECK ((btrim(kode) <> ''::text))
);


--
-- Name: pw_ba; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pw_ba (
    slot text NOT NULL,
    ruang text NOT NULL,
    waktu text NOT NULL,
    id_pengawas text DEFAULT ''::text NOT NULL,
    pengawas text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    ttd text DEFAULT ''::text NOT NULL
);


--
-- Name: pw_hadir; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pw_hadir (
    slot text NOT NULL,
    id_pengawas text NOT NULL,
    jam text DEFAULT ''::text NOT NULL,
    ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: pw_kerangka; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pw_kerangka (
    masa text NOT NULL,
    data jsonb NOT NULL,
    ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: pw_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pw_log (
    kunci text NOT NULL,
    id_ujian text NOT NULL,
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    waktu text NOT NULL,
    jenis text NOT NULL,
    detail text DEFAULT ''::text NOT NULL,
    oleh text DEFAULT ''::text NOT NULL
);


--
-- Name: pw_meta; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pw_meta (
    k text NOT NULL,
    ms bigint NOT NULL
);


--
-- Name: pw_penugasan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pw_penugasan (
    masa text NOT NULL,
    slot text NOT NULL,
    rombel text NOT NULL,
    ruang text DEFAULT ''::text NOT NULL,
    id_pengawas text DEFAULT ''::text NOT NULL,
    nama_pengawas text DEFAULT ''::text NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    diubah text DEFAULT ''::text NOT NULL
);


--
-- Name: pw_staf; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.pw_staf (
    id_staf text NOT NULL,
    kelola boolean DEFAULT false NOT NULL,
    pimpinan boolean DEFAULT false NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    peran text DEFAULT ''::text NOT NULL,
    label text DEFAULT ''::text NOT NULL
);


--
-- Name: ref_daftar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ref_daftar (
    id text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    promotor_kunci text DEFAULT ''::text NOT NULL,
    promotor_nama text DEFAULT ''::text NOT NULL,
    promotor_peran text DEFAULT ''::text NOT NULL,
    promotor_info text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    nik text DEFAULT ''::text NOT NULL,
    program text DEFAULT ''::text NOT NULL,
    hp text DEFAULT ''::text NOT NULL,
    data text DEFAULT ''::text NOT NULL,
    berkas text DEFAULT ''::text NOT NULL,
    status_berkas text DEFAULT ''::text NOT NULL,
    catatan_berkas text DEFAULT ''::text NOT NULL,
    verif_berkas_oleh text DEFAULT ''::text NOT NULL,
    verif_berkas_pada text DEFAULT ''::text NOT NULL,
    metode_bayar text DEFAULT ''::text NOT NULL,
    bukti_bayar text DEFAULT ''::text NOT NULL,
    status_bayar text DEFAULT ''::text NOT NULL,
    catatan_bayar text DEFAULT ''::text NOT NULL,
    verif_bayar_oleh text DEFAULT ''::text NOT NULL,
    verif_bayar_pada text DEFAULT ''::text NOT NULL,
    jumlah_bayar text DEFAULT ''::text NOT NULL,
    id_wb text DEFAULT ''::text NOT NULL,
    cashback text DEFAULT ''::text NOT NULL,
    order_gateway text DEFAULT ''::text NOT NULL,
    diperbarui text DEFAULT ''::text NOT NULL,
    id_transaksi text DEFAULT ''::text NOT NULL,
    id_trx_kembali text DEFAULT ''::text NOT NULL,
    sumber text DEFAULT ''::text NOT NULL,
    kode_promotor text DEFAULT ''::text NOT NULL,
    kode_status text DEFAULT ''::text NOT NULL,
    email text DEFAULT ''::text NOT NULL,
    kelas_tujuan text DEFAULT ''::text NOT NULL,
    tahap text DEFAULT ''::text NOT NULL,
    biaya_daftar text DEFAULT ''::text NOT NULL,
    biaya_pendidikan text DEFAULT ''::text NOT NULL,
    wajib_pendidikan text DEFAULT ''::text NOT NULL,
    jadwal_pendidikan text DEFAULT ''::text NOT NULL,
    catatan_promotor text DEFAULT ''::text NOT NULL,
    ttd_promotor text DEFAULT ''::text NOT NULL,
    ditinjau_pada text DEFAULT ''::text NOT NULL,
    putusan_oleh text DEFAULT ''::text NOT NULL,
    putusan_pada text DEFAULT ''::text NOT NULL,
    catatan_putusan text DEFAULT ''::text NOT NULL,
    id_tag_daftar text DEFAULT ''::text NOT NULL,
    id_tag_pendidikan text DEFAULT ''::text NOT NULL,
    konfirmasi text DEFAULT ''::text NOT NULL,
    dokumen text DEFAULT ''::text NOT NULL,
    saldo_dikredit text DEFAULT ''::text NOT NULL,
    kelas_awal text DEFAULT ''::text NOT NULL,
    alasan_kelas text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT ref_daftar_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ref_daftar_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ref_daftar_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ref_kode; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ref_kode (
    kode text NOT NULL,
    promotor_kunci text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    peran text DEFAULT ''::text NOT NULL,
    dibuat text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT ref_kode_kode_check CHECK ((btrim(kode) <> ''::text))
);


--
-- Name: ref_kode_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ref_kode_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ref_notif; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ref_notif (
    id text NOT NULL,
    waktu_ms text DEFAULT ''::text NOT NULL,
    kunci text DEFAULT ''::text NOT NULL,
    judul text DEFAULT ''::text NOT NULL,
    pesan text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT ref_notif_id_check CHECK ((btrim(id) <> ''::text)),
    CONSTRAINT ref_notif_kunci CHECK ((id = ((waktu_ms || '|'::text) || kunci)))
);


--
-- Name: ref_notif_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ref_notif_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ref_promotor; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ref_promotor (
    kunci text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    peran text DEFAULT ''::text NOT NULL,
    metode text DEFAULT ''::text NOT NULL,
    bank text DEFAULT ''::text NOT NULL,
    nomor text DEFAULT ''::text NOT NULL,
    atas_nama text DEFAULT ''::text NOT NULL,
    hp text DEFAULT ''::text NOT NULL,
    diperbarui text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT ref_promotor_kunci_check CHECK ((btrim(kunci) <> ''::text))
);


--
-- Name: ref_promotor_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ref_promotor_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ref_saldo; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ref_saldo (
    id text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    promotor_kunci text DEFAULT ''::text NOT NULL,
    promotor_nama text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    jumlah text DEFAULT ''::text NOT NULL,
    ref text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT ref_saldo_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ref_saldo_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ref_saldo_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ref_tarik; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ref_tarik (
    id text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    promotor_kunci text DEFAULT ''::text NOT NULL,
    promotor_nama text DEFAULT ''::text NOT NULL,
    promotor_peran text DEFAULT ''::text NOT NULL,
    jumlah text DEFAULT ''::text NOT NULL,
    rekening text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    diproses_oleh text DEFAULT ''::text NOT NULL,
    diproses_pada text DEFAULT ''::text NOT NULL,
    bukti text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    id_transaksi text DEFAULT ''::text NOT NULL,
    disetujui_oleh text DEFAULT ''::text NOT NULL,
    disetujui_pada text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT ref_tarik_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ref_tarik_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ref_tarik_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: rf_aturan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.rf_aturan (
    k text NOT NULL,
    v jsonb NOT NULL,
    diubah_ms bigint,
    oleh text
);


--
-- Name: rf_daftar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.rf_daftar (
    id text NOT NULL,
    promotor_kunci text NOT NULL,
    promotor_nama text,
    nama text,
    program text,
    paket text,
    id_wb text,
    tag_daftar text,
    tag_didik text,
    biaya_daftar numeric DEFAULT 0 NOT NULL,
    biaya_didik numeric DEFAULT 0 NOT NULL,
    bawaan_didik numeric DEFAULT 0 NOT NULL,
    wajib boolean DEFAULT false NOT NULL,
    lama_daftar boolean DEFAULT false NOT NULL,
    lama_didik boolean DEFAULT false NOT NULL,
    lapor_daftar numeric DEFAULT 0 NOT NULL,
    lapor_didik numeric DEFAULT 0 NOT NULL,
    dibuat_ms bigint,
    diubah_ms bigint
);


--
-- Name: rf_kredit; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.rf_kredit (
    id text DEFAULT ('RFK-'::text || upper(substr(md5(((random())::text || (clock_timestamp())::text)), 1, 12))) NOT NULL,
    id_daftar text NOT NULL,
    promotor_kunci text NOT NULL,
    promotor_nama text,
    komponen text NOT NULL,
    jumlah numeric NOT NULL,
    dasar numeric DEFAULT 0 NOT NULL,
    keterangan text,
    ms bigint DEFAULT private.ms_kini() NOT NULL,
    status text DEFAULT 'antre'::text NOT NULL,
    ms_selesai bigint,
    CONSTRAINT rf_kredit_jumlah_check CHECK ((jumlah > (0)::numeric)),
    CONSTRAINT rf_kredit_komponen_check CHECK ((komponen = ANY (ARRAY['cashback'::text, 'selisih_daftar'::text, 'persen_didik'::text, 'selisih_didik'::text])))
);


--
-- Name: riwayat_siswa; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.riwayat_siswa (
    id_mapel text NOT NULL,
    kunci_nama text NOT NULL,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    dihitung_ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: ruang_belajar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ruang_belajar (
    kode text NOT NULL,
    nama text NOT NULL,
    unit text NOT NULL,
    kapasitas integer,
    keterangan text DEFAULT ''::text NOT NULL,
    aktif boolean DEFAULT true NOT NULL,
    CONSTRAINT ruang_belajar_kapasitas_check CHECK ((kapasitas >= 0)),
    CONSTRAINT ruang_belajar_kode_check CHECK ((btrim(kode) <> ''::text)),
    CONSTRAINT ruang_belajar_nama_check CHECK ((btrim(nama) <> ''::text))
);


--
-- Name: ruang_hadir; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ruang_hadir (
    ruang text NOT NULL,
    nama text NOT NULL,
    peran text DEFAULT 'Siswa'::text NOT NULL,
    ms bigint NOT NULL
);


--
-- Name: ruang_pesan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ruang_pesan (
    id bigint NOT NULL,
    ruang text NOT NULL,
    nama text NOT NULL,
    pesan text NOT NULL,
    ms bigint NOT NULL,
    peran text DEFAULT 'Siswa'::text NOT NULL
);


--
-- Name: ruang_pesan_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.ruang_pesan ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.ruang_pesan_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: si_gambar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.si_gambar (
    id text NOT NULL,
    id_mapel text NOT NULL,
    data bytea NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: si_hasil; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.si_hasil (
    id_rombel text NOT NULL,
    id_materi text NOT NULL,
    kunci_nama text NOT NULL,
    id_mapel text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    versi integer DEFAULT 0 NOT NULL,
    maju integer DEFAULT 0 NOT NULL,
    keadaan jsonb DEFAULT '{}'::jsonb NOT NULL,
    mulai timestamp with time zone DEFAULT now() NOT NULL,
    selesai timestamp with time zone,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: si_sakelar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.si_sakelar (
    id_mapel text NOT NULL,
    aktif boolean DEFAULT false NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: siswa; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.siswa (
    id text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    tanggal_lahir text DEFAULT ''::text NOT NULL,
    kode_akses text DEFAULT ''::text NOT NULL,
    kontak text DEFAULT ''::text NOT NULL,
    terdaftar text DEFAULT ''::text NOT NULL,
    nisn text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT siswa_id_check CHECK ((btrim(id) <> ''::text)),
    CONSTRAINT siswa_kunci CHECK ((id = lower(((id_rombel || '|'::text) || nama))))
);


--
-- Name: siswa_nonaktif; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.siswa_nonaktif (
    id text NOT NULL,
    dinonaktifkan text DEFAULT ''::text NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    tanggal_lahir text DEFAULT ''::text NOT NULL,
    kode_akses text DEFAULT ''::text NOT NULL,
    kontak text DEFAULT ''::text NOT NULL,
    terdaftar text DEFAULT ''::text NOT NULL,
    nisn text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT siswa_nonaktif_id_check CHECK ((btrim(id) <> ''::text)),
    CONSTRAINT siswa_nonaktif_kunci CHECK ((id = ((((dinonaktifkan || '|'::text) || id_rombel) || '|'::text) || nama)))
);


--
-- Name: siswa_nonaktif_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.siswa_nonaktif_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: siswa_pin; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.siswa_pin (
    kunci text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    tanggal_lahir text DEFAULT ''::text NOT NULL,
    hash text DEFAULT ''::text NOT NULL,
    garam text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    tenggat text DEFAULT ''::text NOT NULL,
    dibuat text DEFAULT ''::text NOT NULL,
    diubah text DEFAULT ''::text NOT NULL,
    reset_oleh text DEFAULT ''::text NOT NULL,
    reset_waktu text DEFAULT ''::text NOT NULL,
    urut bigint,
    CONSTRAINT siswa_pin_kunci_check CHECK ((btrim(kunci) <> ''::text))
);


--
-- Name: siswa_pin_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.siswa_pin_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: siswa_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.siswa_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: srt_agenda; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.srt_agenda (
    id bigint NOT NULL,
    register text NOT NULL,
    tanggal date NOT NULL,
    tahun integer NOT NULL,
    jenis text NOT NULL,
    kode_jenis text NOT NULL,
    bagian text NOT NULL,
    kode_bagian text NOT NULL,
    urut integer,
    nomor text NOT NULL,
    perihal text DEFAULT ''::text NOT NULL,
    tujuan text DEFAULT ''::text NOT NULL,
    sumber text DEFAULT 'manual'::text NOT NULL,
    ref text,
    dibuat_oleh text DEFAULT ''::text NOT NULL,
    dibuat timestamp with time zone DEFAULT now() NOT NULL,
    batal boolean DEFAULT false NOT NULL,
    batal_oleh text DEFAULT ''::text NOT NULL,
    batal_pada timestamp with time zone,
    batal_alasan text DEFAULT ''::text NOT NULL,
    CONSTRAINT srt_agenda_register_check CHECK ((register = ANY (ARRAY['YSA'::text, 'PKBM-TH'::text])))
);


--
-- Name: srt_agenda_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.srt_agenda_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: srt_agenda_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.srt_agenda_id_seq OWNED BY public.srt_agenda.id;


--
-- Name: srt_kode; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.srt_kode (
    kelompok text NOT NULL,
    nama text NOT NULL,
    kode text NOT NULL,
    aktif boolean DEFAULT true NOT NULL,
    urut integer DEFAULT 0 NOT NULL,
    diubah_oleh text DEFAULT ''::text NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT srt_kode_kelompok_check CHECK ((kelompok = ANY (ARRAY['jenis'::text, 'bagian'::text])))
);


--
-- Name: staf_profil; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.staf_profil (
    id_staf text NOT NULL,
    jenis text NOT NULL,
    data jsonb DEFAULT '{}'::jsonb NOT NULL,
    ms bigint NOT NULL,
    CONSTRAINT staf_profil_jenis_check CHECK ((jenis = ANY (ARRAY['utama'::text, 'akun'::text])))
);


--
-- Name: staf_simpan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.staf_simpan (
    fn text NOT NULL,
    kunci text NOT NULL,
    data jsonb NOT NULL,
    ms bigint NOT NULL
);


--
-- Name: ta_konfig; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ta_konfig (
    id integer DEFAULT 1 NOT NULL,
    data jsonb NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ta_konfig_id_check CHECK ((id = 1))
);


--
-- Name: tugas_tambahan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tugas_tambahan (
    id text NOT NULL,
    id_pengguna text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    tugas text NOT NULL,
    aktif boolean DEFAULT true NOT NULL,
    diubah_oleh text DEFAULT ''::text NOT NULL,
    diubah_pada text DEFAULT ''::text NOT NULL,
    CONSTRAINT tugas_tambahan_kunci CHECK ((id = ((id_pengguna || '|'::text) || tugas))),
    CONSTRAINT tugas_tambahan_tugas_check CHECK ((tugas = 'Tutor'::text))
);


--
-- Name: tutor; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.tutor (
    id text NOT NULL,
    nik text DEFAULT ''::text NOT NULL,
    nama text NOT NULL,
    email text DEFAULT ''::text NOT NULL,
    hp text DEFAULT ''::text NOT NULL,
    aktif boolean DEFAULT true NOT NULL,
    metode text DEFAULT ''::text NOT NULL,
    ewallet text DEFAULT ''::text NOT NULL,
    no_ewallet text DEFAULT ''::text NOT NULL,
    bank text DEFAULT ''::text NOT NULL,
    rekening text DEFAULT ''::text NOT NULL,
    pribadi boolean DEFAULT true NOT NULL,
    atas_nama text DEFAULT ''::text NOT NULL,
    CONSTRAINT tutor_id_check CHECK ((btrim(id) <> ''::text)),
    CONSTRAINT tutor_nama_check CHECK ((btrim(nama) <> ''::text))
);


--
-- Name: uj_akses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_akses (
    id text NOT NULL,
    id_ujian text NOT NULL,
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    mulai text DEFAULT ''::text NOT NULL,
    selesai text DEFAULT ''::text NOT NULL,
    mulai_ms bigint DEFAULT 0 NOT NULL,
    selesai_ms bigint DEFAULT 0 NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    id_permohonan text DEFAULT ''::text NOT NULL,
    dibuka_oleh text DEFAULT ''::text NOT NULL,
    waktu_dibuka text DEFAULT ''::text NOT NULL,
    ronde text DEFAULT ''::text NOT NULL,
    diubah_ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: uj_detak; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_detak (
    id_ujian text NOT NULL,
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    terakhir_ms bigint NOT NULL
);


--
-- Name: uj_hasil; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_hasil (
    id_ujian text NOT NULL,
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    ronde integer DEFAULT 0 NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    id_mapel text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    nilai numeric,
    maks numeric,
    persen numeric,
    benar integer,
    total integer,
    waktu text DEFAULT ''::text NOT NULL,
    waktu_ms bigint DEFAULT 0 NOT NULL,
    jawaban jsonb,
    berat boolean DEFAULT false NOT NULL,
    sumber text DEFAULT ''::text NOT NULL,
    diubah_ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: uj_kode; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_kode (
    id_rombel text NOT NULL,
    nama text NOT NULL,
    kunci_nama text NOT NULL,
    kode text DEFAULT ''::text NOT NULL,
    diubah_ms bigint DEFAULT 0 NOT NULL
);


--
-- Name: uj_lembar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_lembar (
    tab text NOT NULL,
    kunci text NOT NULL,
    data jsonb NOT NULL,
    diubah_ms bigint DEFAULT 0 NOT NULL,
    sumber text DEFAULT 'sheet'::text NOT NULL
);


--
-- Name: uj_paket; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_paket (
    id_ujian text NOT NULL,
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    ronde integer NOT NULL,
    soal jsonb NOT NULL,
    kunci jsonb NOT NULL,
    sidik text DEFAULT ''::text NOT NULL
);


--
-- Name: uj_perangkat; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_perangkat (
    id_ujian text NOT NULL,
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    sidik text NOT NULL,
    model text DEFAULT ''::text NOT NULL
);


--
-- Name: uj_sesi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_sesi (
    id_ujian text NOT NULL,
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    percobaan integer DEFAULT 0 NOT NULL,
    terkunci boolean DEFAULT false NOT NULL,
    nilai numeric,
    wm bigint DEFAULT 0 NOT NULL,
    ws bigint DEFAULT 0 NOT NULL,
    diubah_ms bigint DEFAULT 0 NOT NULL,
    sumber text DEFAULT ''::text NOT NULL
);


--
-- Name: uj_tambah; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_tambah (
    id_ujian text NOT NULL,
    id_rombel text NOT NULL,
    kunci_nama text NOT NULL,
    menit integer DEFAULT 0 NOT NULL
);


--
-- Name: uj_token; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.uj_token (
    slot text NOT NULL,
    token text DEFAULT ''::text NOT NULL
);


--
-- Name: ujd_aju; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujd_aju (
    id text NOT NULL,
    urut bigint,
    waktu text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    id_mapel text DEFAULT ''::text NOT NULL,
    semester text DEFAULT ''::text NOT NULL,
    jenis_ujian text DEFAULT ''::text NOT NULL,
    id_ujian text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama_siswa text DEFAULT ''::text NOT NULL,
    alasan text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    tutor text DEFAULT ''::text NOT NULL,
    waktu_tutor text DEFAULT ''::text NOT NULL,
    catatan_tutor text DEFAULT ''::text NOT NULL,
    id_permohonan text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujd_aju_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujd_aju_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujd_aju_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujd_akses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujd_akses (
    id text NOT NULL,
    urut bigint,
    id_ujian text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama_siswa text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    mulai text DEFAULT ''::text NOT NULL,
    selesai text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    id_permohonan text DEFAULT ''::text NOT NULL,
    dibuka_oleh text DEFAULT ''::text NOT NULL,
    waktu_dibuka text DEFAULT ''::text NOT NULL,
    ronde text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujd_akses_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujd_akses_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujd_akses_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujd_hasil; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujd_hasil (
    id text NOT NULL,
    urut bigint,
    id_ujian text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama_siswa text DEFAULT ''::text NOT NULL,
    ronde text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    nilai text DEFAULT ''::text NOT NULL,
    maks text DEFAULT ''::text NOT NULL,
    persen text DEFAULT ''::text NOT NULL,
    benar text DEFAULT ''::text NOT NULL,
    total text DEFAULT ''::text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujd_hasil_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujd_hasil_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujd_hasil_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujd_jadwal; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujd_jadwal (
    id text NOT NULL,
    urut bigint,
    id_mapel text DEFAULT ''::text NOT NULL,
    semester text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    id_ujian text DEFAULT ''::text NOT NULL,
    tanggal text DEFAULT ''::text NOT NULL,
    jam_mulai text DEFAULT ''::text NOT NULL,
    durasi_menit text DEFAULT ''::text NOT NULL,
    kkm text DEFAULT ''::text NOT NULL,
    jumlah_soal text DEFAULT ''::text NOT NULL,
    mudah text DEFAULT ''::text NOT NULL,
    sedang text DEFAULT ''::text NOT NULL,
    sulit text DEFAULT ''::text NOT NULL,
    dibuat_oleh text DEFAULT ''::text NOT NULL,
    dibuat_pada text DEFAULT ''::text NOT NULL,
    diubah_oleh text DEFAULT ''::text NOT NULL,
    diubah_pada text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    mode text DEFAULT ''::text NOT NULL,
    terpusat text DEFAULT ''::text NOT NULL,
    judul text DEFAULT ''::text NOT NULL,
    masa text DEFAULT ''::text NOT NULL,
    cakupan text DEFAULT ''::text NOT NULL,
    slot text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujd_jadwal_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujd_jadwal_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujd_jadwal_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujd_perm; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujd_perm (
    id text NOT NULL,
    urut bigint,
    waktu text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    id_mapel text DEFAULT ''::text NOT NULL,
    semester text DEFAULT ''::text NOT NULL,
    jenis_ujian text DEFAULT ''::text NOT NULL,
    id_ujian text DEFAULT ''::text NOT NULL,
    diajukan_oleh text DEFAULT ''::text NOT NULL,
    siswa text DEFAULT ''::text NOT NULL,
    alasan text DEFAULT ''::text NOT NULL,
    usulan_tanggal text DEFAULT ''::text NOT NULL,
    usulan_jam text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    tujuan text DEFAULT ''::text NOT NULL,
    waktu_disposisi text DEFAULT ''::text NOT NULL,
    putusan text DEFAULT ''::text NOT NULL,
    pemutus text DEFAULT ''::text NOT NULL,
    waktu_putusan text DEFAULT ''::text NOT NULL,
    catatan_putusan text DEFAULT ''::text NOT NULL,
    akses_mulai text DEFAULT ''::text NOT NULL,
    akses_selesai text DEFAULT ''::text NOT NULL,
    dibuka_oleh text DEFAULT ''::text NOT NULL,
    waktu_dibuka text DEFAULT ''::text NOT NULL,
    catatan_admin text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujd_perm_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujd_perm_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujd_perm_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujm_ba; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujm_ba (
    id text NOT NULL,
    urut bigint,
    masa text DEFAULT ''::text NOT NULL,
    slot text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    id_pengawas text DEFAULT ''::text NOT NULL,
    nama_pengawas text DEFAULT ''::text NOT NULL,
    waktu text DEFAULT ''::text NOT NULL,
    terdaftar text DEFAULT ''::text NOT NULL,
    hadir text DEFAULT ''::text NOT NULL,
    tidak_hadir text DEFAULT ''::text NOT NULL,
    pelanggaran text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    ttd text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujm_ba_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujm_ba_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujm_ba_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujm_langgar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujm_langgar (
    id text NOT NULL,
    urut bigint,
    waktu text DEFAULT ''::text NOT NULL,
    id_ujian text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama_siswa text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    detail text DEFAULT ''::text NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujm_langgar_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujm_langgar_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujm_langgar_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujm_masa; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujm_masa (
    id text NOT NULL,
    urut bigint,
    nama text DEFAULT ''::text NOT NULL,
    jenis text DEFAULT ''::text NOT NULL,
    semester text DEFAULT ''::text NOT NULL,
    dari text DEFAULT ''::text NOT NULL,
    sampai text DEFAULT ''::text NOT NULL,
    peserta text DEFAULT ''::text NOT NULL,
    cakupan text DEFAULT ''::text NOT NULL,
    kkm text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    dibuat_oleh text DEFAULT ''::text NOT NULL,
    dibuat_pada text DEFAULT ''::text NOT NULL,
    ditetapkan_oleh text DEFAULT ''::text NOT NULL,
    ditetapkan_pada text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    syarat_bayar text DEFAULT ''::text NOT NULL,
    kategori_bayar text DEFAULT ''::text NOT NULL,
    id_tagihan text DEFAULT ''::text NOT NULL,
    mode text DEFAULT ''::text NOT NULL,
    pisah_unit text DEFAULT ''::text NOT NULL,
    tempat text DEFAULT ''::text NOT NULL,
    unit_tempat text DEFAULT ''::text NOT NULL,
    sesi_nonaktif text DEFAULT ''::text NOT NULL,
    perangkat text DEFAULT ''::text NOT NULL,
    lokasi text DEFAULT ''::text NOT NULL,
    nilai_terbuka text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujm_masa_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujm_masa_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujm_masa_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujm_pengawas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujm_pengawas (
    id text NOT NULL,
    urut bigint,
    masa text DEFAULT ''::text NOT NULL,
    slot text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    ruang text DEFAULT ''::text NOT NULL,
    id_pengawas text DEFAULT ''::text NOT NULL,
    nama_pengawas text DEFAULT ''::text NOT NULL,
    diubah_oleh text DEFAULT ''::text NOT NULL,
    diubah_pada text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujm_pengawas_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujm_pengawas_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujm_pengawas_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujm_percobaan; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujm_percobaan (
    id text NOT NULL,
    urut bigint,
    id_ujian text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama_siswa text DEFAULT ''::text NOT NULL,
    status text DEFAULT ''::text NOT NULL,
    percobaan_pindah_tab text DEFAULT ''::text NOT NULL,
    terkunci boolean DEFAULT false NOT NULL,
    nilai_total text DEFAULT ''::text NOT NULL,
    waktu_mulai text DEFAULT ''::text NOT NULL,
    waktu_selesai text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujm_percobaan_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujm_percobaan_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujm_percobaan_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujm_slot; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujm_slot (
    id text NOT NULL,
    urut bigint,
    masa text DEFAULT ''::text NOT NULL,
    tanggal text DEFAULT ''::text NOT NULL,
    jam text DEFAULT ''::text NOT NULL,
    durasi text DEFAULT ''::text NOT NULL,
    kode_mapel text DEFAULT ''::text NOT NULL,
    nama_mapel text DEFAULT ''::text NOT NULL,
    jumlah_soal text DEFAULT ''::text NOT NULL,
    mudah text DEFAULT ''::text NOT NULL,
    sedang text DEFAULT ''::text NOT NULL,
    sulit text DEFAULT ''::text NOT NULL,
    catatan text DEFAULT ''::text NOT NULL,
    token text DEFAULT ''::text NOT NULL,
    rombel text DEFAULT ''::text NOT NULL,
    mode text DEFAULT ''::text NOT NULL,
    tutup text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujm_slot_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujm_slot_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujm_slot_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujm_soal; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujm_soal (
    id text NOT NULL,
    urut bigint,
    id_ujian text DEFAULT ''::text NOT NULL,
    pertanyaan text DEFAULT ''::text NOT NULL,
    opsi_a text DEFAULT ''::text NOT NULL,
    opsi_b text DEFAULT ''::text NOT NULL,
    opsi_c text DEFAULT ''::text NOT NULL,
    opsi_d text DEFAULT ''::text NOT NULL,
    opsi_e text DEFAULT ''::text NOT NULL,
    kunci_jawaban text DEFAULT ''::text NOT NULL,
    poin text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujm_soal_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujm_soal_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujm_soal_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujm_tambah; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujm_tambah (
    id text NOT NULL,
    urut bigint,
    waktu text DEFAULT ''::text NOT NULL,
    id_ujian text DEFAULT ''::text NOT NULL,
    id_rombel text DEFAULT ''::text NOT NULL,
    nama_siswa text DEFAULT ''::text NOT NULL,
    menit text DEFAULT ''::text NOT NULL,
    alasan text DEFAULT ''::text NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujm_tambah_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujm_tambah_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujm_tambah_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: ujm_unit; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ujm_unit (
    id text NOT NULL,
    urut bigint,
    id_ujian text DEFAULT ''::text NOT NULL,
    masa text DEFAULT ''::text NOT NULL,
    slot text DEFAULT ''::text NOT NULL,
    unit text DEFAULT ''::text NOT NULL,
    tanggal text DEFAULT ''::text NOT NULL,
    jam text DEFAULT ''::text NOT NULL,
    durasi text DEFAULT ''::text NOT NULL,
    mode text DEFAULT ''::text NOT NULL,
    dibuat_oleh text DEFAULT ''::text NOT NULL,
    dibuat_pada text DEFAULT ''::text NOT NULL,
    CONSTRAINT ujm_unit_id_check CHECK ((btrim(id) <> ''::text))
);


--
-- Name: ujm_unit_urut_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.ujm_unit_urut_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- Name: unit_belajar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.unit_belajar (
    id text NOT NULL,
    nama text NOT NULL,
    alamat text DEFAULT ''::text NOT NULL,
    keterangan text DEFAULT ''::text NOT NULL,
    aktif boolean DEFAULT true NOT NULL,
    diubah_oleh text DEFAULT ''::text NOT NULL,
    diubah_pada text DEFAULT ''::text NOT NULL,
    koordinator text DEFAULT ''::text NOT NULL,
    utama boolean DEFAULT false NOT NULL,
    CONSTRAINT unit_belajar_id_check CHECK ((btrim(id) <> ''::text)),
    CONSTRAINT unit_belajar_nama_check CHECK ((btrim(nama) <> ''::text))
);


--
-- Name: wb_biodata; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.wb_biodata (
    id_wb text NOT NULL,
    nama text DEFAULT ''::text NOT NULL,
    agama text DEFAULT ''::text NOT NULL,
    alamat text DEFAULT ''::text NOT NULL,
    rt text DEFAULT ''::text NOT NULL,
    rw text DEFAULT ''::text NOT NULL,
    dusun text DEFAULT ''::text NOT NULL,
    kelurahan text DEFAULT ''::text NOT NULL,
    kecamatan text DEFAULT ''::text NOT NULL,
    kode_pos text DEFAULT ''::text NOT NULL,
    hp text DEFAULT ''::text NOT NULL,
    anak_ke text DEFAULT ''::text NOT NULL,
    sekolah_asal text DEFAULT ''::text NOT NULL,
    nama_ayah text DEFAULT ''::text NOT NULL,
    pekerjaan_ayah text DEFAULT ''::text NOT NULL,
    nama_ibu text DEFAULT ''::text NOT NULL,
    pekerjaan_ibu text DEFAULT ''::text NOT NULL,
    nama_wali text DEFAULT ''::text NOT NULL,
    pekerjaan_wali text DEFAULT ''::text NOT NULL,
    diperbarui text DEFAULT ''::text NOT NULL,
    diubah timestamp with time zone DEFAULT now() NOT NULL
);


--
-- Name: wb_paritas; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.wb_paritas (
    id bigint NOT NULL,
    waktu timestamp with time zone DEFAULT now() NOT NULL,
    jumlah_sheet integer DEFAULT 0 NOT NULL,
    jumlah_sb integer DEFAULT 0 NOT NULL,
    cocok integer DEFAULT 0 NOT NULL,
    selisih integer DEFAULT 0 NOT NULL,
    contoh jsonb DEFAULT '[]'::jsonb NOT NULL,
    galat jsonb DEFAULT '[]'::jsonb NOT NULL
);


--
-- Name: wb_paritas_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.wb_paritas ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.wb_paritas_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: wb_riwayat; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.wb_riwayat (
    id bigint NOT NULL,
    waktu timestamp with time zone DEFAULT now() NOT NULL,
    id_wb text NOT NULL,
    tabel text NOT NULL,
    aksi text NOT NULL,
    oleh text DEFAULT ''::text NOT NULL,
    lama jsonb,
    baru jsonb
);


--
-- Name: wb_riwayat_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.wb_riwayat ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.wb_riwayat_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- Name: bl_antrean id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_antrean ALTER COLUMN id SET DEFAULT nextval('public.bl_antrean_id_seq'::regclass);


--
-- Name: keu_paritas id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_paritas ALTER COLUMN id SET DEFAULT nextval('public.keu_paritas_id_seq'::regclass);


--
-- Name: lg_aktivitas id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lg_aktivitas ALTER COLUMN id SET DEFAULT nextval('public.lg_aktivitas_id_seq'::regclass);


--
-- Name: lg_galat id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lg_galat ALTER COLUMN id SET DEFAULT nextval('public.lg_galat_id_seq'::regclass);


--
-- Name: srt_agenda id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.srt_agenda ALTER COLUMN id SET DEFAULT nextval('public.srt_agenda_id_seq'::regclass);


--
-- Name: antrean_bangun antrean_bangun_pkey; Type: CONSTRAINT; Schema: private; Owner: -
--

ALTER TABLE ONLY private.antrean_bangun
    ADD CONSTRAINT antrean_bangun_pkey PRIMARY KEY (id);


--
-- Name: ind_tulis ind_tulis_pkey; Type: CONSTRAINT; Schema: private; Owner: -
--

ALTER TABLE ONLY private.ind_tulis
    ADD CONSTRAINT ind_tulis_pkey PRIMARY KEY (kunci);


--
-- Name: induk_sidik induk_sidik_pkey; Type: CONSTRAINT; Schema: private; Owner: -
--

ALTER TABLE ONLY private.induk_sidik
    ADD CONSTRAINT induk_sidik_pkey PRIMARY KEY (tabel);


--
-- Name: konfig konfig_pkey; Type: CONSTRAINT; Schema: private; Owner: -
--

ALTER TABLE ONLY private.konfig
    ADD CONSTRAINT konfig_pkey PRIMARY KEY (kunci);


--
-- Name: masuk_gagal masuk_gagal_pkey; Type: CONSTRAINT; Schema: private; Owner: -
--

ALTER TABLE ONLY private.masuk_gagal
    ADD CONSTRAINT masuk_gagal_pkey PRIMARY KEY (kunci);


--
-- Name: siswa_kred siswa_kred_pkey; Type: CONSTRAINT; Schema: private; Owner: -
--

ALTER TABLE ONLY private.siswa_kred
    ADD CONSTRAINT siswa_kred_pkey PRIMARY KEY (id_rombel, kunci_nama);


--
-- Name: staf_kred staf_kred_pkey; Type: CONSTRAINT; Schema: private; Owner: -
--

ALTER TABLE ONLY private.staf_kred
    ADD CONSTRAINT staf_kred_pkey PRIMARY KEY (id);


--
-- Name: tanda_cabut tanda_cabut_pkey; Type: CONSTRAINT; Schema: private; Owner: -
--

ALTER TABLE ONLY private.tanda_cabut
    ADD CONSTRAINT tanda_cabut_pkey PRIMARY KEY (h);


--
-- Name: abs_wb_catat abs_wb_catat_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.abs_wb_catat
    ADD CONSTRAINT abs_wb_catat_pkey PRIMARY KEY (uid);


--
-- Name: abs_wb_daftar abs_wb_daftar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.abs_wb_daftar
    ADD CONSTRAINT abs_wb_daftar_pkey PRIMARY KEY (id_pengguna, kunci);


--
-- Name: ah_hadir ah_hadir_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ah_hadir
    ADD CONSTRAINT ah_hadir_pkey PRIMARY KEY (tanggal, id_wb);


--
-- Name: ah_konteks ah_konteks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ah_konteks
    ADD CONSTRAINT ah_konteks_pkey PRIMARY KEY (id);


--
-- Name: ah_uid ah_uid_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ah_uid
    ADD CONSTRAINT ah_uid_pkey PRIMARY KEY (uid);


--
-- Name: app_info app_info_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_info
    ADD CONSTRAINT app_info_pkey PRIMARY KEY (kunci);


--
-- Name: bdn_lingkup bdn_lingkup_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bdn_lingkup
    ADD CONSTRAINT bdn_lingkup_pkey PRIMARY KEY (id_pengguna);


--
-- Name: bl_absensi bl_absensi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_absensi
    ADD CONSTRAINT bl_absensi_pkey PRIMARY KEY (id_mapel, smt, n, kunci_nama);


--
-- Name: bl_antrean bl_antrean_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_antrean
    ADD CONSTRAINT bl_antrean_pkey PRIMARY KEY (id);


--
-- Name: bl_baca_antre bl_baca_antre_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_baca_antre
    ADD CONSTRAINT bl_baca_antre_pkey PRIMARY KEY (id_rombel, id_materi, kunci_nama);


--
-- Name: bl_baca bl_baca_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_baca
    ADD CONSTRAINT bl_baca_pkey PRIMARY KEY (id_rombel, id_materi, kunci_nama);


--
-- Name: bl_buka bl_buka_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_buka
    ADD CONSTRAINT bl_buka_pkey PRIMARY KEY (id);


--
-- Name: bl_draf bl_draf_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_draf
    ADD CONSTRAINT bl_draf_pkey PRIMARY KEY (id_rombel, id_materi, kunci_nama);


--
-- Name: bl_izin bl_izin_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_izin
    ADD CONSTRAINT bl_izin_pkey PRIMARY KEY (id_pengguna, id_mapel);


--
-- Name: bl_jawaban bl_jawaban_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_jawaban
    ADD CONSTRAINT bl_jawaban_pkey PRIMARY KEY (id_materi, nama);


--
-- Name: bl_mapel bl_mapel_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_mapel
    ADD CONSTRAINT bl_mapel_pkey PRIMARY KEY (id_mapel);


--
-- Name: bl_materi bl_materi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_materi
    ADD CONSTRAINT bl_materi_pkey PRIMARY KEY (id_materi);


--
-- Name: bl_sesi bl_sesi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_sesi
    ADD CONSTRAINT bl_sesi_pkey PRIMARY KEY (smt, n);


--
-- Name: bl_sesi_tutup bl_sesi_tutup_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_sesi_tutup
    ADD CONSTRAINT bl_sesi_tutup_pkey PRIMARY KEY (id_mapel, smt, n);


--
-- Name: bl_siswa bl_siswa_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_siswa
    ADD CONSTRAINT bl_siswa_pkey PRIMARY KEY (id_rombel, kunci_nama);


--
-- Name: bl_staf bl_staf_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_staf
    ADD CONSTRAINT bl_staf_pkey PRIMARY KEY (id_pengguna);


--
-- Name: bl_tahan bl_tahan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.bl_tahan
    ADD CONSTRAINT bl_tahan_pkey PRIMARY KEY (id_mapel, kunci_nama, id_materi);


--
-- Name: br_dasbor br_dasbor_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.br_dasbor
    ADD CONSTRAINT br_dasbor_pkey PRIMARY KEY (id);


--
-- Name: br_menu_kotor br_menu_kotor_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.br_menu_kotor
    ADD CONSTRAINT br_menu_kotor_pkey PRIMARY KEY (jenis);


--
-- Name: br_menu br_menu_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.br_menu
    ADD CONSTRAINT br_menu_pkey PRIMARY KEY (id_rombel, kunci_nama, jenis);


--
-- Name: br_profil br_profil_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.br_profil
    ADD CONSTRAINT br_profil_pkey PRIMARY KEY (id_rombel, kunci_nama);


--
-- Name: br_siswa br_siswa_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.br_siswa
    ADD CONSTRAINT br_siswa_pkey PRIMARY KEY (id_rombel, kunci_nama);


--
-- Name: br_staf br_staf_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.br_staf
    ADD CONSTRAINT br_staf_pkey PRIMARY KEY (id_pengguna);


--
-- Name: buku_sumber buku_sumber_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.buku_sumber
    ADD CONSTRAINT buku_sumber_pkey PRIMARY KEY (id);


--
-- Name: enroll_mapel enroll_mapel_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.enroll_mapel
    ADD CONSTRAINT enroll_mapel_pkey PRIMARY KEY (id);


--
-- Name: ind_sinkron ind_sinkron_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ind_sinkron
    ADD CONSTRAINT ind_sinkron_pkey PRIMARY KEY (tabel);


--
-- Name: ind_tampil ind_tampil_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ind_tampil
    ADD CONSTRAINT ind_tampil_pkey PRIMARY KEY (kunci);


--
-- Name: induk2_paritas induk2_paritas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.induk2_paritas
    ADD CONSTRAINT induk2_paritas_pkey PRIMARY KEY (id);


--
-- Name: induk2_riwayat induk2_riwayat_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.induk2_riwayat
    ADD CONSTRAINT induk2_riwayat_pkey PRIMARY KEY (id);


--
-- Name: izin_peran izin_peran_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.izin_peran
    ADD CONSTRAINT izin_peran_pkey PRIMARY KEY (id);


--
-- Name: keu_akun keu_akun_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_akun
    ADD CONSTRAINT keu_akun_pkey PRIMARY KEY (kunci_nama, id_rombel);


--
-- Name: keu_antrean keu_antrean_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_antrean
    ADD CONSTRAINT keu_antrean_pkey PRIMARY KEY (id);


--
-- Name: keu_aqr keu_aqr_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_aqr
    ADD CONSTRAINT keu_aqr_pkey PRIMARY KEY (id_wb);


--
-- Name: keu_bs keu_bs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_bs
    ADD CONSTRAINT keu_bs_pkey PRIMARY KEY (id);


--
-- Name: keu_dis keu_dis_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_dis
    ADD CONSTRAINT keu_dis_pkey PRIMARY KEY (id);


--
-- Name: keu_gw keu_gw_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_gw
    ADD CONSTRAINT keu_gw_pkey PRIMARY KEY (invoice);


--
-- Name: keu_hon_bayar keu_hon_bayar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_hon_bayar
    ADD CONSTRAINT keu_hon_bayar_pkey PRIMARY KEY (id);


--
-- Name: keu_hon keu_hon_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_hon
    ADD CONSTRAINT keu_hon_pkey PRIMARY KEY (id);


--
-- Name: keu_kat keu_kat_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_kat
    ADD CONSTRAINT keu_kat_pkey PRIMARY KEY (kode);


--
-- Name: keu_ker keu_ker_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_ker
    ADD CONSTRAINT keu_ker_pkey PRIMARY KEY (id);


--
-- Name: keu_keringanan keu_keringanan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_keringanan
    ADD CONSTRAINT keu_keringanan_pkey PRIMARY KEY (urut);


--
-- Name: keu_kw keu_kw_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_kw
    ADD CONSTRAINT keu_kw_pkey PRIMARY KEY (nomor);


--
-- Name: keu_nomor keu_nomor_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_nomor
    ADD CONSTRAINT keu_nomor_pkey PRIMARY KEY (awalan);


--
-- Name: keu_paritas keu_paritas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_paritas
    ADD CONSTRAINT keu_paritas_pkey PRIMARY KEY (id);


--
-- Name: keu_sinkron keu_sinkron_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_sinkron
    ADD CONSTRAINT keu_sinkron_pkey PRIMARY KEY (tabel);


--
-- Name: keu_slip keu_slip_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_slip
    ADD CONSTRAINT keu_slip_pkey PRIMARY KEY (nomor);


--
-- Name: keu_tag_kecuali keu_tag_kecuali_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_tag_kecuali
    ADD CONSTRAINT keu_tag_kecuali_pkey PRIMARY KEY (id_tagihan, id_wb);


--
-- Name: keu_tag keu_tag_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_tag
    ADD CONSTRAINT keu_tag_pkey PRIMARY KEY (id);


--
-- Name: keu_tagihan keu_tagihan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_tagihan
    ADD CONSTRAINT keu_tagihan_pkey PRIMARY KEY (id);


--
-- Name: keu_tampil keu_tampil_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_tampil
    ADD CONSTRAINT keu_tampil_pkey PRIMARY KEY (kunci);


--
-- Name: keu_tf keu_tf_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_tf
    ADD CONSTRAINT keu_tf_pkey PRIMARY KEY (id);


--
-- Name: keu_transaksi keu_transaksi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_transaksi
    ADD CONSTRAINT keu_transaksi_pkey PRIMARY KEY (id);


--
-- Name: keu_trx keu_trx_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_trx
    ADD CONSTRAINT keu_trx_pkey PRIMARY KEY (id);


--
-- Name: keu_va keu_va_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_va
    ADD CONSTRAINT keu_va_pkey PRIMARY KEY (id);


--
-- Name: keu_wb keu_wb_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_wb
    ADD CONSTRAINT keu_wb_pkey PRIMARY KEY (id);


--
-- Name: khd_harian khd_harian_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.khd_harian
    ADD CONSTRAINT khd_harian_pkey PRIMARY KEY (id);


--
-- Name: khd_kode khd_kode_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.khd_kode
    ADD CONSTRAINT khd_kode_pkey PRIMARY KEY (id);


--
-- Name: khd_ks khd_ks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.khd_ks
    ADD CONSTRAINT khd_ks_pkey PRIMARY KEY (id);


--
-- Name: khd_presensi khd_presensi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.khd_presensi
    ADD CONSTRAINT khd_presensi_pkey PRIMARY KEY (id);


--
-- Name: khd_sesi khd_sesi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.khd_sesi
    ADD CONSTRAINT khd_sesi_pkey PRIMARY KEY (id);


--
-- Name: km_materi km_materi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.km_materi
    ADD CONSTRAINT km_materi_pkey PRIMARY KEY (id_materi);


--
-- Name: km_pengampu km_pengampu_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.km_pengampu
    ADD CONSTRAINT km_pengampu_pkey PRIMARY KEY (id_mapel);


--
-- Name: km_soal km_soal_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.km_soal
    ADD CONSTRAINT km_soal_pkey PRIMARY KEY (id_soal);


--
-- Name: lg_aktivitas lg_aktivitas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lg_aktivitas
    ADD CONSTRAINT lg_aktivitas_pkey PRIMARY KEY (id);


--
-- Name: lg_galat lg_galat_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lg_galat
    ADD CONSTRAINT lg_galat_pkey PRIMARY KEY (id);


--
-- Name: lokasi_siswa lokasi_siswa_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.lokasi_siswa
    ADD CONSTRAINT lokasi_siswa_pkey PRIMARY KEY (id_rombel, kunci_nama);


--
-- Name: m_rombel m_rombel_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.m_rombel
    ADD CONSTRAINT m_rombel_pkey PRIMARY KEY (id);


--
-- Name: m_staf m_staf_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.m_staf
    ADD CONSTRAINT m_staf_pkey PRIMARY KEY (id);


--
-- Name: m_wb m_wb_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.m_wb
    ADD CONSTRAINT m_wb_pkey PRIMARY KEY (id);


--
-- Name: mapel mapel_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mapel
    ADD CONSTRAINT mapel_pkey PRIMARY KEY (kode);


--
-- Name: materi_snapshot materi_snapshot_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.materi_snapshot
    ADD CONSTRAINT materi_snapshot_pkey PRIMARY KEY (id_mapel);


--
-- Name: mitra mitra_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mitra
    ADD CONSTRAINT mitra_pkey PRIMARY KEY (id);


--
-- Name: mitra_tawar mitra_tawar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mitra_tawar
    ADD CONSTRAINT mitra_tawar_pkey PRIMARY KEY (id);


--
-- Name: nilai_dispensasi nilai_dispensasi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.nilai_dispensasi
    ADD CONSTRAINT nilai_dispensasi_pkey PRIMARY KEY (id);


--
-- Name: nilai_kenaikan nilai_kenaikan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.nilai_kenaikan
    ADD CONSTRAINT nilai_kenaikan_pkey PRIMARY KEY (id);


--
-- Name: nilai nilai_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.nilai
    ADD CONSTRAINT nilai_pkey PRIMARY KEY (id);


--
-- Name: nilai_remedial nilai_remedial_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.nilai_remedial
    ADD CONSTRAINT nilai_remedial_pkey PRIMARY KEY (id);


--
-- Name: nilai_unit nilai_unit_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.nilai_unit
    ADD CONSTRAINT nilai_unit_pkey PRIMARY KEY (id);


--
-- Name: nl_sinkron nl_sinkron_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.nl_sinkron
    ADD CONSTRAINT nl_sinkron_pkey PRIMARY KEY (tabel);


--
-- Name: nl_tampil nl_tampil_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.nl_tampil
    ADD CONSTRAINT nl_tampil_pkey PRIMARY KEY (kunci);


--
-- Name: nt_bc nt_bc_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.nt_bc
    ADD CONSTRAINT nt_bc_pkey PRIMARY KEY (id);


--
-- Name: nt_event nt_event_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.nt_event
    ADD CONSTRAINT nt_event_pkey PRIMARY KEY (id);


--
-- Name: nt_perangkat nt_perangkat_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.nt_perangkat
    ADD CONSTRAINT nt_perangkat_pkey PRIMARY KEY (kunci_hash);


--
-- Name: ops_harian ops_harian_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ops_harian
    ADD CONSTRAINT ops_harian_pkey PRIMARY KEY (hari, sumber, fn, kode, versi, pf);


--
-- Name: pdm pdm_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pdm
    ADD CONSTRAINT pdm_pkey PRIMARY KEY (id);


--
-- Name: penanda penanda_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.penanda
    ADD CONSTRAINT penanda_pkey PRIMARY KEY (jenis);


--
-- Name: pend_rombel pend_rombel_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pend_rombel
    ADD CONSTRAINT pend_rombel_pkey PRIMARY KEY (id_rombel);


--
-- Name: pengaturan pengaturan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pengaturan
    ADD CONSTRAINT pengaturan_pkey PRIMARY KEY (id);


--
-- Name: pengguna pengguna_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pengguna
    ADD CONSTRAINT pengguna_pkey PRIMARY KEY (id);


--
-- Name: peran peran_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.peran
    ADD CONSTRAINT peran_pkey PRIMARY KEY (id);


--
-- Name: profil_akun profil_akun_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profil_akun
    ADD CONSTRAINT profil_akun_pkey PRIMARY KEY (kunci);


--
-- Name: program program_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.program
    ADD CONSTRAINT program_pkey PRIMARY KEY (kode);


--
-- Name: pw_ba pw_ba_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pw_ba
    ADD CONSTRAINT pw_ba_pkey PRIMARY KEY (slot, ruang);


--
-- Name: pw_hadir pw_hadir_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pw_hadir
    ADD CONSTRAINT pw_hadir_pkey PRIMARY KEY (slot, id_pengawas);


--
-- Name: pw_kerangka pw_kerangka_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pw_kerangka
    ADD CONSTRAINT pw_kerangka_pkey PRIMARY KEY (masa);


--
-- Name: pw_log pw_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pw_log
    ADD CONSTRAINT pw_log_pkey PRIMARY KEY (kunci);


--
-- Name: pw_meta pw_meta_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pw_meta
    ADD CONSTRAINT pw_meta_pkey PRIMARY KEY (k);


--
-- Name: pw_penugasan pw_penugasan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pw_penugasan
    ADD CONSTRAINT pw_penugasan_pkey PRIMARY KEY (masa, slot, rombel);


--
-- Name: pw_ruang pw_ruang_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pw_ruang
    ADD CONSTRAINT pw_ruang_pkey PRIMARY KEY (slot, ruang);


--
-- Name: pw_staf pw_staf_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.pw_staf
    ADD CONSTRAINT pw_staf_pkey PRIMARY KEY (id_staf);


--
-- Name: ref_daftar ref_daftar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ref_daftar
    ADD CONSTRAINT ref_daftar_pkey PRIMARY KEY (id);


--
-- Name: ref_kode ref_kode_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ref_kode
    ADD CONSTRAINT ref_kode_pkey PRIMARY KEY (kode);


--
-- Name: ref_notif ref_notif_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ref_notif
    ADD CONSTRAINT ref_notif_pkey PRIMARY KEY (id);


--
-- Name: ref_promotor ref_promotor_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ref_promotor
    ADD CONSTRAINT ref_promotor_pkey PRIMARY KEY (kunci);


--
-- Name: ref_saldo ref_saldo_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ref_saldo
    ADD CONSTRAINT ref_saldo_pkey PRIMARY KEY (id);


--
-- Name: ref_tarik ref_tarik_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ref_tarik
    ADD CONSTRAINT ref_tarik_pkey PRIMARY KEY (id);


--
-- Name: rf_aturan rf_aturan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rf_aturan
    ADD CONSTRAINT rf_aturan_pkey PRIMARY KEY (k);


--
-- Name: rf_daftar rf_daftar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rf_daftar
    ADD CONSTRAINT rf_daftar_pkey PRIMARY KEY (id);


--
-- Name: rf_kredit rf_kredit_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rf_kredit
    ADD CONSTRAINT rf_kredit_pkey PRIMARY KEY (id);


--
-- Name: riwayat_siswa riwayat_siswa_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.riwayat_siswa
    ADD CONSTRAINT riwayat_siswa_pkey PRIMARY KEY (id_mapel, kunci_nama);


--
-- Name: rombel rombel_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rombel
    ADD CONSTRAINT rombel_pkey PRIMARY KEY (id);


--
-- Name: ruang_belajar ruang_belajar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ruang_belajar
    ADD CONSTRAINT ruang_belajar_pkey PRIMARY KEY (kode);


--
-- Name: ruang_hadir ruang_hadir_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ruang_hadir
    ADD CONSTRAINT ruang_hadir_pkey PRIMARY KEY (ruang, nama);


--
-- Name: ruang_pesan ruang_pesan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ruang_pesan
    ADD CONSTRAINT ruang_pesan_pkey PRIMARY KEY (id);


--
-- Name: si_gambar si_gambar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.si_gambar
    ADD CONSTRAINT si_gambar_pkey PRIMARY KEY (id);


--
-- Name: si_hasil si_hasil_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.si_hasil
    ADD CONSTRAINT si_hasil_pkey PRIMARY KEY (id_rombel, id_materi, kunci_nama);


--
-- Name: si_sakelar si_sakelar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.si_sakelar
    ADD CONSTRAINT si_sakelar_pkey PRIMARY KEY (id_mapel);


--
-- Name: si_sesi si_sesi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.si_sesi
    ADD CONSTRAINT si_sesi_pkey PRIMARY KEY (id_materi);


--
-- Name: siswa_nonaktif siswa_nonaktif_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.siswa_nonaktif
    ADD CONSTRAINT siswa_nonaktif_pkey PRIMARY KEY (id);


--
-- Name: siswa_pin siswa_pin_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.siswa_pin
    ADD CONSTRAINT siswa_pin_pkey PRIMARY KEY (kunci);


--
-- Name: siswa siswa_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.siswa
    ADD CONSTRAINT siswa_pkey PRIMARY KEY (id);


--
-- Name: srt_agenda srt_agenda_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.srt_agenda
    ADD CONSTRAINT srt_agenda_pkey PRIMARY KEY (id);


--
-- Name: srt_kode srt_kode_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.srt_kode
    ADD CONSTRAINT srt_kode_pkey PRIMARY KEY (kelompok, nama);


--
-- Name: staf_profil staf_profil_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.staf_profil
    ADD CONSTRAINT staf_profil_pkey PRIMARY KEY (id_staf, jenis);


--
-- Name: staf_simpan staf_simpan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.staf_simpan
    ADD CONSTRAINT staf_simpan_pkey PRIMARY KEY (fn, kunci);


--
-- Name: ta_konfig ta_konfig_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ta_konfig
    ADD CONSTRAINT ta_konfig_pkey PRIMARY KEY (id);


--
-- Name: ta_sesi ta_sesi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ta_sesi
    ADD CONSTRAINT ta_sesi_pkey PRIMARY KEY (smt, n);


--
-- Name: tugas_tambahan tugas_tambahan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tugas_tambahan
    ADD CONSTRAINT tugas_tambahan_pkey PRIMARY KEY (id);


--
-- Name: tutor tutor_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tutor
    ADD CONSTRAINT tutor_pkey PRIMARY KEY (id);


--
-- Name: uj_akses uj_akses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_akses
    ADD CONSTRAINT uj_akses_pkey PRIMARY KEY (id);


--
-- Name: uj_detak uj_detak_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_detak
    ADD CONSTRAINT uj_detak_pkey PRIMARY KEY (id_ujian, id_rombel, kunci_nama);


--
-- Name: uj_hasil uj_hasil_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_hasil
    ADD CONSTRAINT uj_hasil_pkey PRIMARY KEY (id_ujian, id_rombel, kunci_nama, ronde);


--
-- Name: uj_kode uj_kode_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_kode
    ADD CONSTRAINT uj_kode_pkey PRIMARY KEY (id_rombel, nama);


--
-- Name: uj_lembar uj_lembar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_lembar
    ADD CONSTRAINT uj_lembar_pkey PRIMARY KEY (tab, kunci);


--
-- Name: uj_paket uj_paket_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_paket
    ADD CONSTRAINT uj_paket_pkey PRIMARY KEY (id_ujian, id_rombel, kunci_nama, ronde);


--
-- Name: uj_perangkat uj_perangkat_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_perangkat
    ADD CONSTRAINT uj_perangkat_pkey PRIMARY KEY (id_ujian, id_rombel, kunci_nama);


--
-- Name: uj_sesi uj_sesi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_sesi
    ADD CONSTRAINT uj_sesi_pkey PRIMARY KEY (id_ujian, id_rombel, kunci_nama);


--
-- Name: uj_status uj_status_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_status
    ADD CONSTRAINT uj_status_pkey PRIMARY KEY (id_ujian, id_rombel, kunci_nama);


--
-- Name: uj_tambah uj_tambah_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_tambah
    ADD CONSTRAINT uj_tambah_pkey PRIMARY KEY (id_ujian, id_rombel, kunci_nama);


--
-- Name: uj_token uj_token_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.uj_token
    ADD CONSTRAINT uj_token_pkey PRIMARY KEY (slot);


--
-- Name: ujd_aju ujd_aju_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujd_aju
    ADD CONSTRAINT ujd_aju_pkey PRIMARY KEY (id);


--
-- Name: ujd_akses ujd_akses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujd_akses
    ADD CONSTRAINT ujd_akses_pkey PRIMARY KEY (id);


--
-- Name: ujd_hasil ujd_hasil_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujd_hasil
    ADD CONSTRAINT ujd_hasil_pkey PRIMARY KEY (id);


--
-- Name: ujd_jadwal ujd_jadwal_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujd_jadwal
    ADD CONSTRAINT ujd_jadwal_pkey PRIMARY KEY (id);


--
-- Name: ujd_perm ujd_perm_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujd_perm
    ADD CONSTRAINT ujd_perm_pkey PRIMARY KEY (id);


--
-- Name: ujm_ba ujm_ba_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujm_ba
    ADD CONSTRAINT ujm_ba_pkey PRIMARY KEY (id);


--
-- Name: ujm_langgar ujm_langgar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujm_langgar
    ADD CONSTRAINT ujm_langgar_pkey PRIMARY KEY (id);


--
-- Name: ujm_masa ujm_masa_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujm_masa
    ADD CONSTRAINT ujm_masa_pkey PRIMARY KEY (id);


--
-- Name: ujm_pengawas ujm_pengawas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujm_pengawas
    ADD CONSTRAINT ujm_pengawas_pkey PRIMARY KEY (id);


--
-- Name: ujm_percobaan ujm_percobaan_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujm_percobaan
    ADD CONSTRAINT ujm_percobaan_pkey PRIMARY KEY (id);


--
-- Name: ujm_slot ujm_slot_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujm_slot
    ADD CONSTRAINT ujm_slot_pkey PRIMARY KEY (id);


--
-- Name: ujm_soal ujm_soal_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujm_soal
    ADD CONSTRAINT ujm_soal_pkey PRIMARY KEY (id);


--
-- Name: ujm_tambah ujm_tambah_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujm_tambah
    ADD CONSTRAINT ujm_tambah_pkey PRIMARY KEY (id);


--
-- Name: ujm_unit ujm_unit_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ujm_unit
    ADD CONSTRAINT ujm_unit_pkey PRIMARY KEY (id);


--
-- Name: unit_belajar unit_belajar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.unit_belajar
    ADD CONSTRAINT unit_belajar_pkey PRIMARY KEY (id);


--
-- Name: wb_biodata wb_biodata_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wb_biodata
    ADD CONSTRAINT wb_biodata_pkey PRIMARY KEY (id_wb);


--
-- Name: wb_paritas wb_paritas_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wb_paritas
    ADD CONSTRAINT wb_paritas_pkey PRIMARY KEY (id);


--
-- Name: wb wb_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wb
    ADD CONSTRAINT wb_pkey PRIMARY KEY (id);


--
-- Name: wb_riwayat wb_riwayat_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wb_riwayat
    ADD CONSTRAINT wb_riwayat_pkey PRIMARY KEY (id);


--
-- Name: siswa_kred_nama; Type: INDEX; Schema: private; Owner: -
--

CREATE INDEX siswa_kred_nama ON private.siswa_kred USING btree (kunci_nama);


--
-- Name: staf_kred_nama; Type: INDEX; Schema: private; Owner: -
--

CREATE INDEX staf_kred_nama ON private.staf_kred USING btree (kunci_nama);


--
-- Name: abs_wb_catat_kelas; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX abs_wb_catat_kelas ON public.abs_wb_catat USING btree (tanggal, id_rombel, kode_mapel, unit, id_wb, dibuat_ms DESC);


--
-- Name: bl_antrean_siap; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX bl_antrean_siap ON public.bl_antrean USING btree (id) WHERE ((selesai IS NULL) AND (mati IS NULL));


--
-- Name: bl_antrean_tunggu; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX bl_antrean_tunggu ON public.bl_antrean USING btree (id) WHERE (selesai IS NULL);


--
-- Name: bl_buka_mapel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX bl_buka_mapel ON public.bl_buka USING btree (id_mapel);


--
-- Name: bl_jawaban_diskusi_mapel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX bl_jawaban_diskusi_mapel ON public.bl_jawaban USING btree (id_mapel) WHERE (jenis = 'Diskusi'::text);


--
-- Name: bl_jawaban_siswa; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX bl_jawaban_siswa ON public.bl_jawaban USING btree (id_mapel, kunci_nama);


--
-- Name: buka_massal_cari; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX buka_massal_cari ON public.buka_massal USING btree (id_mapel);


--
-- Name: buka_siswa_cari; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX buka_siswa_cari ON public.buka_siswa USING btree (id_mapel, kunci_nama);


--
-- Name: buku_sumber_mapel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX buku_sumber_mapel ON public.buku_sumber USING btree (id_mapel);


--
-- Name: enroll_mapel_aktif_unik; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX enroll_mapel_aktif_unik ON public.enroll_mapel USING btree (rombel, mapel) WHERE (aktif AND (status = 'Disetujui'::text));


--
-- Name: enroll_mapel_tutor; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX enroll_mapel_tutor ON public.enroll_mapel USING btree (tutor);


--
-- Name: induk2_riwayat_kunci; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX induk2_riwayat_kunci ON public.induk2_riwayat USING btree (tabel, kunci, waktu DESC);


--
-- Name: keu_antrean_kunci; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX keu_antrean_kunci ON public.keu_antrean USING btree (kunci) WHERE (kunci IS NOT NULL);


--
-- Name: keu_antrean_status; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX keu_antrean_status ON public.keu_antrean USING btree (status, ms);


--
-- Name: keu_hon_bayar_rekap; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX keu_hon_bayar_rekap ON public.keu_hon_bayar USING btree (rekap);


--
-- Name: keu_ker_tagihan; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX keu_ker_tagihan ON public.keu_ker USING btree (tagihan);


--
-- Name: keu_kw_id_transaksi; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX keu_kw_id_transaksi ON public.keu_kw USING btree (id_transaksi) WHERE (id_transaksi <> ''::text);


--
-- Name: keu_kw_kode; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX keu_kw_kode ON public.keu_kw USING btree (kode) WHERE (kode <> ''::text);


--
-- Name: keu_slip_id_rekap; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX keu_slip_id_rekap ON public.keu_slip USING btree (id_rekap) WHERE (id_rekap <> ''::text);


--
-- Name: keu_slip_kode; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX keu_slip_kode ON public.keu_slip USING btree (kode) WHERE (kode <> ''::text);


--
-- Name: keu_tf_menunggu; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX keu_tf_menunggu ON public.keu_tf USING btree (id_wb, tagihan) WHERE ((status = 'Menunggu'::text) AND (id_wb <> ''::text) AND (tagihan <> ''::text));


--
-- Name: keu_transaksi_tag_wb; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX keu_transaksi_tag_wb ON public.keu_transaksi USING btree (id_tagihan, id_wb);


--
-- Name: keu_transaksi_wb; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX keu_transaksi_wb ON public.keu_transaksi USING btree (id_wb);


--
-- Name: keu_trx_tagihan; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX keu_trx_tagihan ON public.keu_trx USING btree (tagihan) WHERE (tagihan <> ''::text);


--
-- Name: khd_harian_tanggal; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX khd_harian_tanggal ON public.khd_harian USING btree (tanggal, warga_belajar);


--
-- Name: khd_presensi_jadwal; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX khd_presensi_jadwal ON public.khd_presensi USING btree (jadwal);


--
-- Name: khd_sesi_tanggal; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX khd_sesi_tanggal ON public.khd_sesi USING btree (tanggal);


--
-- Name: km_materi_mapel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX km_materi_mapel ON public.km_materi USING btree (id_mapel, urut);


--
-- Name: km_soal_ujian; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX km_soal_ujian ON public.km_soal USING btree (id_ujian, urut);


--
-- Name: lg_aktivitas_nama_ix; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lg_aktivitas_nama_ix ON public.lg_aktivitas USING btree (nama_norm, waktu DESC);


--
-- Name: lg_aktivitas_waktu_ix; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lg_aktivitas_waktu_ix ON public.lg_aktivitas USING btree (waktu DESC);


--
-- Name: lg_galat_waktu_ix; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX lg_galat_waktu_ix ON public.lg_galat USING btree (waktu DESC);


--
-- Name: m_wb_rombel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX m_wb_rombel ON public.m_wb USING btree (id_rombel);


--
-- Name: nilai_rombel_mapel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX nilai_rombel_mapel ON public.nilai USING btree (rombel, mapel);


--
-- Name: nilai_wb; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX nilai_wb ON public.nilai USING btree (wb);


--
-- Name: nt_event_ms; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX nt_event_ms ON public.nt_event USING btree (ms DESC);


--
-- Name: nt_perangkat_pin_kunci; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX nt_perangkat_pin_kunci ON public.nt_perangkat USING btree (pin_kunci) WHERE (pin_kunci <> ''::text);


--
-- Name: pengaturan_satu; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX pengaturan_satu ON public.pengaturan USING btree ((true));


--
-- Name: pengguna_nama_aktif; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX pengguna_nama_aktif ON public.pengguna USING btree (private.norm_nama(nama)) WHERE (status <> 'Nonaktif'::text);


--
-- Name: pw_log_siswa; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX pw_log_siswa ON public.pw_log USING btree (id_ujian, id_rombel, kunci_nama);


--
-- Name: pw_ruang_masa; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX pw_ruang_masa ON public.pw_ruang USING btree (masa);


--
-- Name: pw_ruang_pengawas; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX pw_ruang_pengawas ON public.pw_ruang USING btree (id_pengawas);


--
-- Name: rf_kredit_antre; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX rf_kredit_antre ON public.rf_kredit USING btree (status) WHERE (status = 'antre'::text);


--
-- Name: rf_kredit_daftar; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX rf_kredit_daftar ON public.rf_kredit USING btree (id_daftar);


--
-- Name: rf_kredit_sekali; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX rf_kredit_sekali ON public.rf_kredit USING btree (id_daftar, komponen) WHERE (komponen = ANY (ARRAY['cashback'::text, 'selisih_daftar'::text]));


--
-- Name: ruang_belajar_unit; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ruang_belajar_unit ON public.ruang_belajar USING btree (unit);


--
-- Name: ruang_pesan_ruang_ms; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ruang_pesan_ruang_ms ON public.ruang_pesan USING btree (ruang, ms);


--
-- Name: si_sesi_mapel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX si_sesi_mapel ON public.si_sesi USING btree (id_mapel);


--
-- Name: srt_agenda_ref_uk; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX srt_agenda_ref_uk ON public.srt_agenda USING btree (ref) WHERE (ref IS NOT NULL);


--
-- Name: srt_agenda_tahun_ix; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX srt_agenda_tahun_ix ON public.srt_agenda USING btree (register, tahun);


--
-- Name: srt_agenda_urut_uk; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX srt_agenda_urut_uk ON public.srt_agenda USING btree (register, tahun, kode_jenis, urut) WHERE (urut IS NOT NULL);


--
-- Name: srt_kode_kode_uk; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX srt_kode_kode_uk ON public.srt_kode USING btree (kelompok, upper(kode));


--
-- Name: tugas_tambahan_pengguna; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX tugas_tambahan_pengguna ON public.tugas_tambahan USING btree (id_pengguna);


--
-- Name: uj_akses_siswa; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX uj_akses_siswa ON public.uj_akses USING btree (id_ujian, id_rombel, kunci_nama);


--
-- Name: uj_kode_kode; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX uj_kode_kode ON public.uj_kode USING btree (kode);


--
-- Name: ujd_akses_ujian; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ujd_akses_ujian ON public.ujd_akses USING btree (id_ujian);


--
-- Name: ujd_hasil_ujian; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ujd_hasil_ujian ON public.ujd_hasil USING btree (id_ujian);


--
-- Name: ujm_percobaan_ujian; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ujm_percobaan_ujian ON public.ujm_percobaan USING btree (id_ujian);


--
-- Name: ujm_slot_masa; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ujm_slot_masa ON public.ujm_slot USING btree (masa);


--
-- Name: unit_belajar_utama; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX unit_belajar_utama ON public.unit_belajar USING btree ((true)) WHERE utama;


--
-- Name: wb_nama_tgl; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX wb_nama_tgl ON public.wb USING btree (kunci_nama, tgl_lahir);


--
-- Name: wb_nik_unik; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX wb_nik_unik ON public.wb USING btree (nik) WHERE (nik <> ''::text);


--
-- Name: wb_nisn_unik; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX wb_nisn_unik ON public.wb USING btree (nisn) WHERE (nisn <> ''::text);


--
-- Name: wb_riwayat_wb; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX wb_riwayat_wb ON public.wb_riwayat USING btree (id_wb, waktu DESC);


--
-- Name: wb_rombel; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX wb_rombel ON public.wb USING btree (id_rombel);


--
-- Name: bl_antrean bl_antrean_bangun; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER bl_antrean_bangun AFTER INSERT ON public.bl_antrean FOR EACH STATEMENT EXECUTE FUNCTION private.antrean_bangunkan();


--
-- Name: bl_antrean bl_antrean_uj_cermin; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER bl_antrean_uj_cermin AFTER UPDATE OF selesai ON public.bl_antrean FOR EACH ROW EXECUTE FUNCTION private.uj_cermin();


--
-- Name: bl_antrean bl_antrean_ul; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER bl_antrean_ul AFTER INSERT ON public.bl_antrean FOR EACH ROW WHEN ((new.jenis = ANY (ARRAY['ujian_mulai'::text, 'ujian_kirim'::text, 'ujian_lapor'::text, 'ujian_pw'::text]))) EXECUTE FUNCTION private.ul_dari_antrean();


--
-- Name: bl_baca_antre bl_baca_ikut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER bl_baca_ikut AFTER INSERT OR UPDATE ON public.bl_baca_antre FOR EACH ROW EXECUTE FUNCTION private.bl_baca_ikut();


--
-- Name: enroll_mapel enroll_mapel_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER enroll_mapel_jejak AFTER INSERT OR DELETE OR UPDATE ON public.enroll_mapel FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: izin_peran izin_peran_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER izin_peran_jejak AFTER INSERT OR DELETE OR UPDATE ON public.izin_peran FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: keu_antrean keu_antrean_kunci_isi; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_antrean_kunci_isi BEFORE INSERT ON public.keu_antrean FOR EACH ROW EXECUTE FUNCTION private.keu_antrean_kunci_isi();


--
-- Name: keu_aqr keu_aqr_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_aqr_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_aqr FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id_wb');


--
-- Name: keu_aqr keu_aqr_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_aqr_urut BEFORE INSERT OR UPDATE ON public.keu_aqr FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_bs keu_bs_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_bs_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_bs FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: keu_bs keu_bs_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_bs_urut BEFORE INSERT OR UPDATE ON public.keu_bs FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_dis keu_dis_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_dis_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_dis FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: keu_dis keu_dis_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_dis_urut BEFORE INSERT OR UPDATE ON public.keu_dis FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_gw keu_gw_jaga; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_gw_jaga BEFORE UPDATE ON public.keu_gw FOR EACH ROW EXECUTE FUNCTION private.keu_gw_jaga();


--
-- Name: keu_gw keu_gw_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_gw_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_gw FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('invoice');


--
-- Name: keu_gw keu_gw_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_gw_urut BEFORE INSERT OR UPDATE ON public.keu_gw FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_hon_bayar keu_hon_bayar_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_hon_bayar_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_hon_bayar FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: keu_hon_bayar keu_hon_bayar_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_hon_bayar_urut BEFORE INSERT OR UPDATE ON public.keu_hon_bayar FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_hon keu_hon_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_hon_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_hon FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: keu_hon keu_hon_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_hon_urut BEFORE INSERT OR UPDATE ON public.keu_hon FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_kat keu_kat_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_kat_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_kat FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('kode');


--
-- Name: keu_kat keu_kat_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_kat_urut BEFORE INSERT OR UPDATE ON public.keu_kat FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_ker keu_ker_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_ker_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_ker FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: keu_ker keu_ker_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_ker_urut BEFORE INSERT OR UPDATE ON public.keu_ker FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_kw keu_kw_jaga; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_kw_jaga BEFORE UPDATE ON public.keu_kw FOR EACH ROW EXECUTE FUNCTION private.keu_nomor_jaga();


--
-- Name: keu_kw keu_kw_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_kw_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_kw FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('nomor');


--
-- Name: keu_kw keu_kw_nomor; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_kw_nomor AFTER INSERT OR UPDATE OF nomor ON public.keu_kw FOR EACH ROW EXECUTE FUNCTION private.keu_nomor_catat();


--
-- Name: keu_kw keu_kw_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_kw_urut BEFORE INSERT OR UPDATE ON public.keu_kw FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_slip keu_slip_jaga; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_slip_jaga BEFORE UPDATE ON public.keu_slip FOR EACH ROW EXECUTE FUNCTION private.keu_nomor_jaga();


--
-- Name: keu_slip keu_slip_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_slip_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_slip FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('nomor');


--
-- Name: keu_slip keu_slip_nomor; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_slip_nomor AFTER INSERT OR UPDATE OF nomor ON public.keu_slip FOR EACH ROW EXECUTE FUNCTION private.keu_nomor_catat();


--
-- Name: keu_slip keu_slip_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_slip_urut BEFORE INSERT OR UPDATE ON public.keu_slip FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_tag keu_tag_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tag_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_tag FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: keu_tag keu_tag_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tag_urut BEFORE INSERT OR UPDATE ON public.keu_tag FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: izin_peran keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.izin_peran FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor_staf');


--
-- Name: keu_aqr keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_aqr FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_bs keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_bs FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_dis keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_dis FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_gw keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_gw FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_hon keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_hon FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_hon_bayar keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_hon_bayar FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_kat keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_kat FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_ker keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_ker FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_kw keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_kw FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_slip keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_slip FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_tag keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_tag FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_tag_kecuali keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_tag_kecuali FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_tf keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_tf FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_trx keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_trx FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_va keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.keu_va FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: pengguna keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.pengguna FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor_staf');


--
-- Name: peran keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.peran FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor_staf');


--
-- Name: ref_daftar keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.ref_daftar FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: rombel keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.rombel FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: wb keu_tandai; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tandai AFTER INSERT OR DELETE OR UPDATE ON public.wb FOR EACH ROW EXECUTE FUNCTION private.keu_tandai('kotor');


--
-- Name: keu_tf keu_tf_jaga; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tf_jaga BEFORE UPDATE ON public.keu_tf FOR EACH ROW EXECUTE FUNCTION private.keu_tf_jaga();


--
-- Name: keu_tf keu_tf_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tf_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_tf FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: keu_tf keu_tf_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_tf_urut BEFORE INSERT OR UPDATE ON public.keu_tf FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_trx keu_trx_jaga; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_trx_jaga BEFORE DELETE OR UPDATE ON public.keu_trx FOR EACH ROW EXECUTE FUNCTION private.keu_trx_jaga();


--
-- Name: keu_trx keu_trx_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_trx_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_trx FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: keu_trx keu_trx_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_trx_urut BEFORE INSERT OR UPDATE ON public.keu_trx FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_va keu_va_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_va_jejak AFTER INSERT OR DELETE OR UPDATE ON public.keu_va FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: keu_va keu_va_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER keu_va_urut BEFORE INSERT OR UPDATE ON public.keu_va FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: khd_harian khd_harian_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER khd_harian_jejak AFTER INSERT OR DELETE OR UPDATE ON public.khd_harian FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: khd_harian khd_harian_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER khd_harian_urut BEFORE INSERT OR UPDATE ON public.khd_harian FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: khd_kode khd_kode_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER khd_kode_jejak AFTER INSERT OR DELETE OR UPDATE ON public.khd_kode FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: khd_kode khd_kode_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER khd_kode_urut BEFORE INSERT OR UPDATE ON public.khd_kode FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: khd_ks khd_ks_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER khd_ks_jejak AFTER INSERT OR DELETE OR UPDATE ON public.khd_ks FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: khd_ks khd_ks_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER khd_ks_urut BEFORE INSERT OR UPDATE ON public.khd_ks FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: khd_presensi khd_presensi_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER khd_presensi_jejak AFTER INSERT OR DELETE OR UPDATE ON public.khd_presensi FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: khd_presensi khd_presensi_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER khd_presensi_urut BEFORE INSERT OR UPDATE ON public.khd_presensi FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: khd_sesi khd_sesi_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER khd_sesi_jejak AFTER INSERT OR DELETE OR UPDATE ON public.khd_sesi FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: khd_sesi khd_sesi_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER khd_sesi_urut BEFORE INSERT OR UPDATE ON public.khd_sesi FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: mapel mapel_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER mapel_jejak AFTER INSERT OR DELETE OR UPDATE ON public.mapel FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('kode');


--
-- Name: mitra mitra_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER mitra_jejak AFTER INSERT OR DELETE OR UPDATE ON public.mitra FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: mitra_tawar mitra_tawar_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER mitra_tawar_jejak AFTER INSERT OR DELETE OR UPDATE ON public.mitra_tawar FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: mitra_tawar mitra_tawar_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER mitra_tawar_urut BEFORE INSERT OR UPDATE ON public.mitra_tawar FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: mitra mitra_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER mitra_urut BEFORE INSERT OR UPDATE ON public.mitra FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: nilai_dispensasi nilai_dispensasi_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER nilai_dispensasi_jejak AFTER INSERT OR DELETE OR UPDATE ON public.nilai_dispensasi FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: nilai_dispensasi nilai_dispensasi_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER nilai_dispensasi_urut BEFORE INSERT OR UPDATE ON public.nilai_dispensasi FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: nilai nilai_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER nilai_jejak AFTER INSERT OR DELETE OR UPDATE ON public.nilai FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: nilai_kenaikan nilai_kenaikan_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER nilai_kenaikan_jejak AFTER INSERT OR DELETE OR UPDATE ON public.nilai_kenaikan FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: nilai_kenaikan nilai_kenaikan_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER nilai_kenaikan_urut BEFORE INSERT OR UPDATE ON public.nilai_kenaikan FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: nilai_remedial nilai_remedial_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER nilai_remedial_jejak AFTER INSERT OR DELETE OR UPDATE ON public.nilai_remedial FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: nilai_remedial nilai_remedial_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER nilai_remedial_urut BEFORE INSERT OR UPDATE ON public.nilai_remedial FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: nilai_unit nilai_unit_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER nilai_unit_jejak AFTER INSERT OR DELETE OR UPDATE ON public.nilai_unit FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: nilai_unit nilai_unit_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER nilai_unit_urut BEFORE INSERT OR UPDATE ON public.nilai_unit FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: nilai nilai_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER nilai_urut BEFORE INSERT OR UPDATE ON public.nilai FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: pdm pdm_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pdm_jejak AFTER INSERT OR DELETE OR UPDATE ON public.pdm FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: pdm pdm_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pdm_urut BEFORE INSERT OR UPDATE ON public.pdm FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: pend_rombel pend_rombel_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pend_rombel_jejak AFTER INSERT OR DELETE OR UPDATE ON public.pend_rombel FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id_rombel');


--
-- Name: pend_rombel pend_rombel_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pend_rombel_urut BEFORE INSERT OR UPDATE ON public.pend_rombel FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: pengaturan pengaturan_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pengaturan_jejak AFTER INSERT OR DELETE OR UPDATE ON public.pengaturan FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: pengguna pengguna_admin_jaga; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pengguna_admin_jaga AFTER DELETE OR UPDATE ON public.pengguna FOR EACH ROW EXECUTE FUNCTION private.pengguna_admin_jaga();


--
-- Name: pengguna pengguna_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER pengguna_jejak AFTER INSERT OR DELETE OR UPDATE ON public.pengguna FOR EACH ROW EXECUTE FUNCTION private.pengguna_jejak();


--
-- Name: peran peran_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER peran_jejak AFTER INSERT OR DELETE OR UPDATE ON public.peran FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: profil_akun profil_akun_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER profil_akun_jejak AFTER INSERT OR DELETE OR UPDATE ON public.profil_akun FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('kunci');


--
-- Name: profil_akun profil_akun_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER profil_akun_urut BEFORE INSERT OR UPDATE ON public.profil_akun FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: program program_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER program_jejak AFTER INSERT OR DELETE OR UPDATE ON public.program FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('kode');


--
-- Name: ref_daftar ref_daftar_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_daftar_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ref_daftar FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ref_daftar ref_daftar_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_daftar_urut BEFORE INSERT OR UPDATE ON public.ref_daftar FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ref_kode ref_kode_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_kode_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ref_kode FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('kode');


--
-- Name: ref_kode ref_kode_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_kode_urut BEFORE INSERT OR UPDATE ON public.ref_kode FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ref_notif ref_notif_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_notif_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ref_notif FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ref_notif ref_notif_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_notif_urut BEFORE INSERT OR UPDATE ON public.ref_notif FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ref_promotor ref_promotor_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_promotor_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ref_promotor FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('kunci');


--
-- Name: ref_promotor ref_promotor_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_promotor_urut BEFORE INSERT OR UPDATE ON public.ref_promotor FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ref_saldo ref_saldo_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_saldo_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ref_saldo FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ref_saldo ref_saldo_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_saldo_urut BEFORE INSERT OR UPDATE ON public.ref_saldo FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ref_tarik ref_tarik_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_tarik_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ref_tarik FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ref_tarik ref_tarik_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ref_tarik_urut BEFORE INSERT OR UPDATE ON public.ref_tarik FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: keu_ker rf_setelah_ker; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER rf_setelah_ker AFTER INSERT OR DELETE OR UPDATE ON public.keu_ker FOR EACH STATEMENT EXECUTE FUNCTION private.rf_pemicu_keu();


--
-- Name: keu_trx rf_setelah_trx; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER rf_setelah_trx AFTER INSERT OR DELETE OR UPDATE ON public.keu_trx FOR EACH STATEMENT EXECUTE FUNCTION private.rf_pemicu_keu();


--
-- Name: rombel rombel_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER rombel_jejak AFTER INSERT OR DELETE OR UPDATE ON public.rombel FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ruang_belajar ruang_belajar_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ruang_belajar_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ruang_belajar FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('kode');


--
-- Name: siswa siswa_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER siswa_jejak AFTER INSERT OR DELETE OR UPDATE ON public.siswa FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: siswa_nonaktif siswa_nonaktif_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER siswa_nonaktif_jejak AFTER INSERT OR DELETE OR UPDATE ON public.siswa_nonaktif FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: siswa_nonaktif siswa_nonaktif_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER siswa_nonaktif_urut BEFORE INSERT OR UPDATE ON public.siswa_nonaktif FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: siswa_pin siswa_pin_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER siswa_pin_jejak AFTER INSERT OR DELETE OR UPDATE ON public.siswa_pin FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('kunci');


--
-- Name: siswa_pin siswa_pin_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER siswa_pin_urut BEFORE INSERT OR UPDATE ON public.siswa_pin FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: siswa siswa_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER siswa_urut BEFORE INSERT OR UPDATE ON public.siswa FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: tugas_tambahan tugas_tambahan_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tugas_tambahan_jejak AFTER INSERT OR DELETE OR UPDATE ON public.tugas_tambahan FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: tutor tutor_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tutor_jejak AFTER INSERT OR DELETE OR UPDATE ON public.tutor FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: uj_akses uj_akses_ke_status; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER uj_akses_ke_status AFTER INSERT OR DELETE OR UPDATE ON public.uj_akses FOR EACH ROW EXECUTE FUNCTION private.ul_ke_status_akses();


--
-- Name: uj_hasil uj_hasil_ke_status; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER uj_hasil_ke_status AFTER INSERT OR UPDATE ON public.uj_hasil FOR EACH ROW EXECUTE FUNCTION private.ul_ke_status();


--
-- Name: uj_sesi uj_sesi_ke_status; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER uj_sesi_ke_status AFTER INSERT OR UPDATE ON public.uj_sesi FOR EACH ROW EXECUTE FUNCTION private.ul_ke_status();


--
-- Name: ujd_aju ujd_aju_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujd_aju_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujd_aju FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujd_aju ujd_aju_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujd_aju_urut BEFORE INSERT OR UPDATE ON public.ujd_aju FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujd_akses ujd_akses_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujd_akses_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujd_akses FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujd_akses ujd_akses_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujd_akses_urut BEFORE INSERT OR UPDATE ON public.ujd_akses FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujd_hasil ujd_hasil_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujd_hasil_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujd_hasil FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujd_hasil ujd_hasil_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujd_hasil_urut BEFORE INSERT OR UPDATE ON public.ujd_hasil FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujd_jadwal ujd_jadwal_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujd_jadwal_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujd_jadwal FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujd_jadwal ujd_jadwal_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujd_jadwal_urut BEFORE INSERT OR UPDATE ON public.ujd_jadwal FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujd_perm ujd_perm_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujd_perm_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujd_perm FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujd_perm ujd_perm_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujd_perm_urut BEFORE INSERT OR UPDATE ON public.ujd_perm FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujm_ba ujm_ba_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_ba_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujm_ba FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujm_ba ujm_ba_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_ba_urut BEFORE INSERT OR UPDATE ON public.ujm_ba FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujm_langgar ujm_langgar_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_langgar_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujm_langgar FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujm_langgar ujm_langgar_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_langgar_urut BEFORE INSERT OR UPDATE ON public.ujm_langgar FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujm_masa ujm_masa_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_masa_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujm_masa FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujm_masa ujm_masa_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_masa_urut BEFORE INSERT OR UPDATE ON public.ujm_masa FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujm_pengawas ujm_pengawas_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_pengawas_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujm_pengawas FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujm_pengawas ujm_pengawas_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_pengawas_urut BEFORE INSERT OR UPDATE ON public.ujm_pengawas FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujm_percobaan ujm_percobaan_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_percobaan_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujm_percobaan FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujm_percobaan ujm_percobaan_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_percobaan_urut BEFORE INSERT OR UPDATE ON public.ujm_percobaan FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujm_slot ujm_slot_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_slot_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujm_slot FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujm_slot ujm_slot_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_slot_urut BEFORE INSERT OR UPDATE ON public.ujm_slot FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujm_soal ujm_soal_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_soal_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujm_soal FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujm_soal ujm_soal_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_soal_urut BEFORE INSERT OR UPDATE ON public.ujm_soal FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujm_tambah ujm_tambah_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_tambah_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujm_tambah FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujm_tambah ujm_tambah_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_tambah_urut BEFORE INSERT OR UPDATE ON public.ujm_tambah FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: ujm_unit ujm_unit_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_unit_jejak AFTER INSERT OR DELETE OR UPDATE ON public.ujm_unit FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: ujm_unit ujm_unit_urut; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER ujm_unit_urut BEFORE INSERT OR UPDATE ON public.ujm_unit FOR EACH ROW EXECUTE FUNCTION private.keu_urut();


--
-- Name: unit_belajar unit_belajar_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER unit_belajar_jejak AFTER INSERT OR DELETE OR UPDATE ON public.unit_belajar FOR EACH ROW EXECUTE FUNCTION private.induk2_jejak('id');


--
-- Name: wb_biodata wb_biodata_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER wb_biodata_jejak AFTER INSERT OR DELETE OR UPDATE ON public.wb_biodata FOR EACH ROW EXECUTE FUNCTION private.wb_jejak();


--
-- Name: wb wb_jejak; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER wb_jejak AFTER INSERT OR DELETE OR UPDATE ON public.wb FOR EACH ROW EXECUTE FUNCTION private.wb_jejak();


--
-- Name: enroll_mapel enroll_mapel_mapel_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.enroll_mapel
    ADD CONSTRAINT enroll_mapel_mapel_fkey FOREIGN KEY (mapel) REFERENCES public.mapel(kode) ON UPDATE CASCADE;


--
-- Name: enroll_mapel enroll_mapel_rombel_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.enroll_mapel
    ADD CONSTRAINT enroll_mapel_rombel_fkey FOREIGN KEY (rombel) REFERENCES public.rombel(id) ON UPDATE CASCADE;


--
-- Name: enroll_mapel enroll_mapel_tutor_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.enroll_mapel
    ADD CONSTRAINT enroll_mapel_tutor_fkey FOREIGN KEY (tutor) REFERENCES public.tutor(id) ON UPDATE CASCADE;


--
-- Name: keu_ker keu_ker_tagihan_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.keu_ker
    ADD CONSTRAINT keu_ker_tagihan_fkey FOREIGN KEY (tagihan) REFERENCES public.keu_tag(id) ON UPDATE CASCADE;


--
-- Name: rf_kredit rf_kredit_id_daftar_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rf_kredit
    ADD CONSTRAINT rf_kredit_id_daftar_fkey FOREIGN KEY (id_daftar) REFERENCES public.rf_daftar(id);


--
-- Name: rombel rombel_program_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rombel
    ADD CONSTRAINT rombel_program_fkey FOREIGN KEY (program) REFERENCES public.program(kode) ON UPDATE CASCADE;


--
-- Name: rombel rombel_tutor_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.rombel
    ADD CONSTRAINT rombel_tutor_fkey FOREIGN KEY (tutor) REFERENCES public.tutor(id) ON UPDATE CASCADE;


--
-- Name: ruang_belajar ruang_belajar_unit_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ruang_belajar
    ADD CONSTRAINT ruang_belajar_unit_fkey FOREIGN KEY (unit) REFERENCES public.unit_belajar(id) ON UPDATE CASCADE;


--
-- Name: tugas_tambahan tugas_tambahan_id_pengguna_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.tugas_tambahan
    ADD CONSTRAINT tugas_tambahan_id_pengguna_fkey FOREIGN KEY (id_pengguna) REFERENCES public.pengguna(id) ON UPDATE CASCADE;


--
-- Name: wb_biodata wb_biodata_id_wb_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wb_biodata
    ADD CONSTRAINT wb_biodata_id_wb_fkey FOREIGN KEY (id_wb) REFERENCES public.wb(id) ON UPDATE CASCADE ON DELETE CASCADE;


--
-- Name: konfig; Type: ROW SECURITY; Schema: private; Owner: -
--

ALTER TABLE private.konfig ENABLE ROW LEVEL SECURITY;

--
-- Name: abs_wb_catat; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.abs_wb_catat ENABLE ROW LEVEL SECURITY;

--
-- Name: abs_wb_daftar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.abs_wb_daftar ENABLE ROW LEVEL SECURITY;

--
-- Name: ah_hadir; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ah_hadir ENABLE ROW LEVEL SECURITY;

--
-- Name: ah_konteks; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ah_konteks ENABLE ROW LEVEL SECURITY;

--
-- Name: ah_uid; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ah_uid ENABLE ROW LEVEL SECURITY;

--
-- Name: app_info; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.app_info ENABLE ROW LEVEL SECURITY;

--
-- Name: bdn_lingkup; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bdn_lingkup ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_absensi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_absensi ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_antrean; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_antrean ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_baca; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_baca ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_baca_antre; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_baca_antre ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_buka; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_buka ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_draf; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_draf ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_izin; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_izin ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_jawaban; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_jawaban ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_mapel; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_mapel ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_materi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_materi ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_sesi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_sesi ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_sesi_tutup; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_sesi_tutup ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_siswa; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_siswa ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_staf; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_staf ENABLE ROW LEVEL SECURITY;

--
-- Name: bl_tahan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.bl_tahan ENABLE ROW LEVEL SECURITY;

--
-- Name: br_dasbor; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.br_dasbor ENABLE ROW LEVEL SECURITY;

--
-- Name: br_menu; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.br_menu ENABLE ROW LEVEL SECURITY;

--
-- Name: br_menu_kotor; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.br_menu_kotor ENABLE ROW LEVEL SECURITY;

--
-- Name: br_profil; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.br_profil ENABLE ROW LEVEL SECURITY;

--
-- Name: br_siswa; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.br_siswa ENABLE ROW LEVEL SECURITY;

--
-- Name: br_staf; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.br_staf ENABLE ROW LEVEL SECURITY;

--
-- Name: buka_massal; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.buka_massal ENABLE ROW LEVEL SECURITY;

--
-- Name: buka_siswa; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.buka_siswa ENABLE ROW LEVEL SECURITY;

--
-- Name: buku_sumber; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.buku_sumber ENABLE ROW LEVEL SECURITY;

--
-- Name: enroll_mapel; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.enroll_mapel ENABLE ROW LEVEL SECURITY;

--
-- Name: ind_sinkron; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ind_sinkron ENABLE ROW LEVEL SECURITY;

--
-- Name: ind_tampil; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ind_tampil ENABLE ROW LEVEL SECURITY;

--
-- Name: induk2_paritas; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.induk2_paritas ENABLE ROW LEVEL SECURITY;

--
-- Name: induk2_riwayat; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.induk2_riwayat ENABLE ROW LEVEL SECURITY;

--
-- Name: izin_peran; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.izin_peran ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_akun; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_akun ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_antrean; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_antrean ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_aqr; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_aqr ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_bs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_bs ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_dis; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_dis ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_gw; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_gw ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_hon; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_hon ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_hon_bayar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_hon_bayar ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_kat; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_kat ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_ker; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_ker ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_keringanan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_keringanan ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_kw; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_kw ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_nomor; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_nomor ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_paritas; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_paritas ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_sinkron; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_sinkron ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_slip; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_slip ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_tag; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_tag ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_tag_kecuali; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_tag_kecuali ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_tagihan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_tagihan ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_tampil; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_tampil ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_tf; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_tf ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_transaksi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_transaksi ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_trx; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_trx ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_va; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_va ENABLE ROW LEVEL SECURITY;

--
-- Name: keu_wb; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.keu_wb ENABLE ROW LEVEL SECURITY;

--
-- Name: khd_harian; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.khd_harian ENABLE ROW LEVEL SECURITY;

--
-- Name: khd_kode; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.khd_kode ENABLE ROW LEVEL SECURITY;

--
-- Name: khd_ks; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.khd_ks ENABLE ROW LEVEL SECURITY;

--
-- Name: khd_presensi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.khd_presensi ENABLE ROW LEVEL SECURITY;

--
-- Name: khd_sesi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.khd_sesi ENABLE ROW LEVEL SECURITY;

--
-- Name: km_materi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.km_materi ENABLE ROW LEVEL SECURITY;

--
-- Name: km_pengampu; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.km_pengampu ENABLE ROW LEVEL SECURITY;

--
-- Name: km_soal; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.km_soal ENABLE ROW LEVEL SECURITY;

--
-- Name: lg_aktivitas; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.lg_aktivitas ENABLE ROW LEVEL SECURITY;

--
-- Name: lg_galat; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.lg_galat ENABLE ROW LEVEL SECURITY;

--
-- Name: lokasi_siswa; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.lokasi_siswa ENABLE ROW LEVEL SECURITY;

--
-- Name: m_rombel; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.m_rombel ENABLE ROW LEVEL SECURITY;

--
-- Name: m_staf; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.m_staf ENABLE ROW LEVEL SECURITY;

--
-- Name: m_wb; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.m_wb ENABLE ROW LEVEL SECURITY;

--
-- Name: mapel; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.mapel ENABLE ROW LEVEL SECURITY;

--
-- Name: materi_snapshot; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.materi_snapshot ENABLE ROW LEVEL SECURITY;

--
-- Name: mitra; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.mitra ENABLE ROW LEVEL SECURITY;

--
-- Name: mitra_tawar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.mitra_tawar ENABLE ROW LEVEL SECURITY;

--
-- Name: nilai; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.nilai ENABLE ROW LEVEL SECURITY;

--
-- Name: nilai_dispensasi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.nilai_dispensasi ENABLE ROW LEVEL SECURITY;

--
-- Name: nilai_kenaikan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.nilai_kenaikan ENABLE ROW LEVEL SECURITY;

--
-- Name: nilai_remedial; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.nilai_remedial ENABLE ROW LEVEL SECURITY;

--
-- Name: nilai_unit; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.nilai_unit ENABLE ROW LEVEL SECURITY;

--
-- Name: nl_sinkron; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.nl_sinkron ENABLE ROW LEVEL SECURITY;

--
-- Name: nl_tampil; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.nl_tampil ENABLE ROW LEVEL SECURITY;

--
-- Name: nt_bc; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.nt_bc ENABLE ROW LEVEL SECURITY;

--
-- Name: nt_event; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.nt_event ENABLE ROW LEVEL SECURITY;

--
-- Name: nt_perangkat; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.nt_perangkat ENABLE ROW LEVEL SECURITY;

--
-- Name: ops_harian; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ops_harian ENABLE ROW LEVEL SECURITY;

--
-- Name: pdm; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pdm ENABLE ROW LEVEL SECURITY;

--
-- Name: penanda; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.penanda ENABLE ROW LEVEL SECURITY;

--
-- Name: pend_rombel; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pend_rombel ENABLE ROW LEVEL SECURITY;

--
-- Name: pengaturan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pengaturan ENABLE ROW LEVEL SECURITY;

--
-- Name: pengguna; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pengguna ENABLE ROW LEVEL SECURITY;

--
-- Name: peran; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.peran ENABLE ROW LEVEL SECURITY;

--
-- Name: profil_akun; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.profil_akun ENABLE ROW LEVEL SECURITY;

--
-- Name: program; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.program ENABLE ROW LEVEL SECURITY;

--
-- Name: pw_ba; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pw_ba ENABLE ROW LEVEL SECURITY;

--
-- Name: pw_hadir; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pw_hadir ENABLE ROW LEVEL SECURITY;

--
-- Name: pw_kerangka; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pw_kerangka ENABLE ROW LEVEL SECURITY;

--
-- Name: pw_log; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pw_log ENABLE ROW LEVEL SECURITY;

--
-- Name: pw_meta; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pw_meta ENABLE ROW LEVEL SECURITY;

--
-- Name: pw_penugasan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pw_penugasan ENABLE ROW LEVEL SECURITY;

--
-- Name: pw_ruang; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pw_ruang ENABLE ROW LEVEL SECURITY;

--
-- Name: pw_staf; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.pw_staf ENABLE ROW LEVEL SECURITY;

--
-- Name: ref_daftar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ref_daftar ENABLE ROW LEVEL SECURITY;

--
-- Name: ref_kode; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ref_kode ENABLE ROW LEVEL SECURITY;

--
-- Name: ref_notif; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ref_notif ENABLE ROW LEVEL SECURITY;

--
-- Name: ref_promotor; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ref_promotor ENABLE ROW LEVEL SECURITY;

--
-- Name: ref_saldo; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ref_saldo ENABLE ROW LEVEL SECURITY;

--
-- Name: ref_tarik; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ref_tarik ENABLE ROW LEVEL SECURITY;

--
-- Name: rf_aturan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.rf_aturan ENABLE ROW LEVEL SECURITY;

--
-- Name: rf_daftar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.rf_daftar ENABLE ROW LEVEL SECURITY;

--
-- Name: rf_kredit; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.rf_kredit ENABLE ROW LEVEL SECURITY;

--
-- Name: riwayat_siswa; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.riwayat_siswa ENABLE ROW LEVEL SECURITY;

--
-- Name: rombel; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.rombel ENABLE ROW LEVEL SECURITY;

--
-- Name: ruang_belajar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ruang_belajar ENABLE ROW LEVEL SECURITY;

--
-- Name: ruang_hadir; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ruang_hadir ENABLE ROW LEVEL SECURITY;

--
-- Name: ruang_pesan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ruang_pesan ENABLE ROW LEVEL SECURITY;

--
-- Name: si_gambar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.si_gambar ENABLE ROW LEVEL SECURITY;

--
-- Name: si_hasil; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.si_hasil ENABLE ROW LEVEL SECURITY;

--
-- Name: si_sakelar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.si_sakelar ENABLE ROW LEVEL SECURITY;

--
-- Name: si_sesi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.si_sesi ENABLE ROW LEVEL SECURITY;

--
-- Name: siswa; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.siswa ENABLE ROW LEVEL SECURITY;

--
-- Name: siswa_nonaktif; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.siswa_nonaktif ENABLE ROW LEVEL SECURITY;

--
-- Name: siswa_pin; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.siswa_pin ENABLE ROW LEVEL SECURITY;

--
-- Name: srt_agenda; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.srt_agenda ENABLE ROW LEVEL SECURITY;

--
-- Name: srt_kode; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.srt_kode ENABLE ROW LEVEL SECURITY;

--
-- Name: staf_profil; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.staf_profil ENABLE ROW LEVEL SECURITY;

--
-- Name: staf_simpan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.staf_simpan ENABLE ROW LEVEL SECURITY;

--
-- Name: ta_konfig; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ta_konfig ENABLE ROW LEVEL SECURITY;

--
-- Name: ta_sesi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ta_sesi ENABLE ROW LEVEL SECURITY;

--
-- Name: tugas_tambahan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.tugas_tambahan ENABLE ROW LEVEL SECURITY;

--
-- Name: tutor; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.tutor ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_akses; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_akses ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_detak; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_detak ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_hasil; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_hasil ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_kode; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_kode ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_lembar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_lembar ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_paket; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_paket ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_perangkat; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_perangkat ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_sesi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_sesi ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_status; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_status ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_tambah; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_tambah ENABLE ROW LEVEL SECURITY;

--
-- Name: uj_token; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.uj_token ENABLE ROW LEVEL SECURITY;

--
-- Name: ujd_aju; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujd_aju ENABLE ROW LEVEL SECURITY;

--
-- Name: ujd_akses; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujd_akses ENABLE ROW LEVEL SECURITY;

--
-- Name: ujd_hasil; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujd_hasil ENABLE ROW LEVEL SECURITY;

--
-- Name: ujd_jadwal; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujd_jadwal ENABLE ROW LEVEL SECURITY;

--
-- Name: ujd_perm; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujd_perm ENABLE ROW LEVEL SECURITY;

--
-- Name: ujm_ba; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujm_ba ENABLE ROW LEVEL SECURITY;

--
-- Name: ujm_langgar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujm_langgar ENABLE ROW LEVEL SECURITY;

--
-- Name: ujm_masa; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujm_masa ENABLE ROW LEVEL SECURITY;

--
-- Name: ujm_pengawas; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujm_pengawas ENABLE ROW LEVEL SECURITY;

--
-- Name: ujm_percobaan; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujm_percobaan ENABLE ROW LEVEL SECURITY;

--
-- Name: ujm_slot; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujm_slot ENABLE ROW LEVEL SECURITY;

--
-- Name: ujm_soal; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujm_soal ENABLE ROW LEVEL SECURITY;

--
-- Name: ujm_tambah; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujm_tambah ENABLE ROW LEVEL SECURITY;

--
-- Name: ujm_unit; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ujm_unit ENABLE ROW LEVEL SECURITY;

--
-- Name: unit_belajar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.unit_belajar ENABLE ROW LEVEL SECURITY;

--
-- Name: wb; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.wb ENABLE ROW LEVEL SECURITY;

--
-- Name: wb_biodata; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.wb_biodata ENABLE ROW LEVEL SECURITY;

--
-- Name: wb_paritas; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.wb_paritas ENABLE ROW LEVEL SECURITY;

--
-- Name: wb_riwayat; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.wb_riwayat ENABLE ROW LEVEL SECURITY;

--
-- PostgreSQL database dump complete
--

-- v1.200.0 (rancangan/31_salinan_realtime.sql)
create or replace function private.salinan_kotor(p_jenis text) returns bigint
  language sql stable security definer set search_path to ''
as $$ select coalesce((select ms from public.br_menu_kotor where jenis = p_jenis), 0) $$;
revoke all on function private.salinan_kotor(text) from public;
revoke all on function private.staf_lihat_siswa(text, text, text) from public;
revoke all on function private.bl_buka_riwayat_staf(text, text) from public;
revoke all on function private.uj_kode_daftar_staf(text, text, text) from public;

create or replace function public.salinan_tandai(p_rahasia text, p_jenis text[] default '{}', p_siswa text[] default '{}', p_sesi text[] default '{}',
  p_teks text[] default '{}', p_beranda boolean default false, p_identitas boolean default false, p_semua boolean default false, p_tugas text[] default '{}')
returns jsonb language plpgsql security definer set search_path to ''
as $$
declare kini bigint := private.ms_kini(); v_teks text[] := coalesce(p_teks, '{}'); v_rombel text[]; v_nama text[]; v_ada boolean;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  -- menu siswa & layar masa disimpan dengan waktu SELESAI hitung: beri jarak 30 detik untuk hitungan yang sedang berjalan
  insert into public.br_menu_kotor (jenis, ms)
  select distinct j, kini + case when j in ('kalender', 'kisi', 'kartu', 'kelayakan', 'pencapaian', 'stafProfil', 'masaStaf') then 30000 else 0 end
    from unnest(coalesce(p_jenis, '{}')) j where coalesce(j, '') <> ''
  on conflict (jenis) do update set ms = excluded.ms;

  if coalesce(array_length(p_siswa, 1), 0) > 0 then
    update public.br_siswa set basi_ms = kini where kunci_nama = any(p_siswa);
  end if;
  if coalesce(array_length(p_sesi, 1), 0) > 0 then
    update public.br_siswa set basi_ms = kini, basi_sesi_ms = kini where kunci_nama = any(p_sesi);
  end if;

  if p_beranda or p_identitas then
    select coalesce(array_agg(distinct r), '{}') into v_rombel from (
      -- rombel e-learning (ROM-...) dan rombel Data Induk (ID acak) memakai ID yang berbeda; dihubungkan lewat nama siswanya
      select id r from public.m_rombel where id = any(v_teks)
      union select id from public.rombel where id = any(v_teks)
      union select id_rombel from public.bl_mapel where id_mapel = any(v_teks)
      union select m.id_rombel from public.bl_materi x join public.bl_mapel m on m.id_mapel = x.id_mapel where x.id_materi = any(v_teks)
      union select rombel from public.enroll_mapel where id = any(v_teks)) z where coalesce(r, '') <> '';
    -- nama lama (salinan login) dan nama baru (tabel utama) sama-sama ditandai
    select coalesce(array_agg(distinct k), '{}') into v_nama from (
      select private.norm_nama(nama) k from public.wb where id = any(v_teks) or id_rombel = any(v_rombel)
      union select kunci_nama from public.m_wb where id = any(v_teks) or id_rombel = any(v_rombel)) z where coalesce(k, '') <> '';
    v_ada := coalesce(array_length(v_rombel, 1), 0) > 0 or coalesce(array_length(v_nama, 1), 0) > 0;
    if v_ada then
      update public.br_siswa set basi_ms = kini, basi_sesi_ms = case when p_identitas then kini else basi_sesi_ms end
       where id_rombel = any(v_rombel) or kunci_nama = any(v_nama);
    elsif p_semua then
      insert into public.br_menu_kotor (jenis, ms) select j, kini from unnest(case when p_identitas then array['beranda', 'sesi'] else array['beranda'] end) j
      on conflict (jenis) do update set ms = excluded.ms;
    end if;
  end if;

  if coalesce(array_length(p_tugas, 1), 0) > 0 then
    insert into public.bl_antrean (jenis, data) values ('segar', jsonb_build_object('d', to_jsonb(p_tugas)));
  end if;
  return jsonb_build_object('siswa', case when p_identitas then to_jsonb(coalesce(v_nama[1:60], '{}'::text[])) else '[]'::jsonb end);
end $$;
revoke all on function public.salinan_tandai(text, text[], text[], text[], text[], boolean, boolean, boolean, text[]) from public;
grant execute on function public.salinan_tandai(text, text[], text[], text[], text[], boolean, boolean, boolean, text[]) to anon;
