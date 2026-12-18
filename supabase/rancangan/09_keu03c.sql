-- Rancangan 03c: pensiun K1/K2/K3 keuangan (docs/rancangan/03c-pensiun-k1-k2-k3.md). Lanjutan 08_keu03b.sql.
-- Langkah 1 (migrasi rancangan03c_keu): cocok dengan Apps Script lama maupun baru.
--   K1: rumus sisa (private.keu_rinci) dan kredit referral (private.rf_hitung) membaca tabel utama (wb + rombel, keu_tag,
--       keu_trx, keu_ker) + keu_tag_kecuali; keu_cermin_set tidak berbuat apa-apa lagi.
--   K2: penanda basi dari pemicu database ('kotor' = data keuangan / siswa / rombel, 'kotor_staf' = pengguna / peran / izin).
--   K3: keu_tulis / keu_trx_tulis memeriksa sisa, transfer, kategori, siswa, transaksi dari tabel utama; hak, akun kas &
--       pihak staf tetap dari keu_tampil dengan syarat salinan lebih baru dari perubahan pengguna/peran/izin terakhir.
-- Langkah 2 (migrasi rancangan03c_keu_hapus, setelah Apps Script baru terunggah): hapus tabel cermin, keu_cermin_set, keu_sidik.

-- ---------- K1: pengecualian tagihan (bpKecualiPasang_ Apps Script) ----------
create table public.keu_tag_kecuali (
  id_tagihan text not null,
  id_wb text not null,
  primary key (id_tagihan, id_wb)
);
alter table public.keu_tag_kecuali enable row level security;
revoke all on table public.keu_tag_kecuali from anon, authenticated;

-- p_baris: [[id_tagihan, id_wb], ...] = daftar lengkap. Hanya baris yang berubah yang ditulis.
create or replace function public.keu_kecuali_set(p_baris jsonb, p_rahasia text)
returns jsonb language plpgsql security definer set search_path to '' as $$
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

-- ---------- K1: rumus sisa dari tabel utama ----------
-- Sama dengan keuWbSemua_ + keuKena_ + keuRinci_ (Apps Script); diuji harian oleh keu_paritas_cek.
create or replace view private.keu_rinci as
  with w as (
    select w.id, coalesce(w.id_rombel, '') as id_rombel, coalesce(r.program, '') as program,
           coalesce(btrim(w.status), '') in ('', 'Aktif') as aktif, coalesce(btrim(w.status), '') = 'Calon' as calon
      from public.wb w left join public.rombel r on r.id = w.id_rombel
  ), t as (
    select id, coalesce(jumlah, 0) as jumlah, coalesce(nullif(sasaran, ''), 'Semua') as sasaran, coalesce(nilai_sasaran, '') as nilai_sasaran,
           coalesce(aktif, false) as aktif
      from public.keu_tag where coalesce(id, '') <> ''
  ), b as (
    select tagihan, coalesce(wb, '') as wb, sum(jumlah) as dib from public.keu_trx
     where coalesce(tagihan, '') <> '' and status = 'Disetujui' and jenis = 'Pemasukan' group by 1, 2
  ), k as (
    select coalesce(tagihan, '') as tagihan, coalesce(wb, '') as wb, sum(coalesce(jumlah, 0)) as ker from public.keu_ker group by 1, 2
  )
  select t.id as id_tagihan, w.id as id_wb, t.jumlah as tagihan, coalesce(b.dib, 0::numeric) as dibayar, coalesce(k.ker, 0::numeric) as keringanan,
         greatest(0::numeric, t.jumlah - coalesce(b.dib, 0::numeric) - coalesce(k.ker, 0::numeric)) as sisa, t.aktif
    from t join w on (case
      when exists (select 1 from public.keu_tag_kecuali x where x.id_tagihan = t.id and x.id_wb = w.id) then false
      when not (w.aktif or (w.calon and t.sasaran = 'Siswa')) then false
      when t.sasaran = 'Program' then w.program = t.nilai_sasaran
      when t.sasaran = 'Rombel' then w.id_rombel = t.nilai_sasaran
      when t.sasaran = 'Siswa' then position(',' || w.id || ',' in ',' || regexp_replace(t.nilai_sasaran, '\s+', '', 'g') || ',') > 0
      else true end)
    left join b on b.tagihan = t.id and b.wb = w.id
    left join k on k.tagihan = t.id and k.wb = w.id;

drop function private.keu_kena(public.keu_tagihan, public.keu_wb);

-- ---------- K1: kredit referral dari tabel utama, dihitung saat transaksi / keringanan tersimpan ----------
create or replace function private.rf_hitung(p_id text)
returns integer language plpgsql security definer set search_path to '' as $function$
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

  -- pendaftaran lunas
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

  -- biaya pendidikan (bertahap)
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
end $function$;

drop trigger rf_setelah_keu on public.keu_sinkron;
create trigger rf_setelah_trx after insert or update or delete on public.keu_trx for each statement execute function private.rf_pemicu_keu();
create trigger rf_setelah_ker after insert or update or delete on public.keu_ker for each statement execute function private.rf_pemicu_keu();

-- Cermin tidak diisi lagi (Apps Script lama masih memanggilnya sampai versi baru terunggah). Dihapus di langkah 2.
create or replace function public.keu_cermin_set(p_tabel text, p_baris jsonb, p_sidik text, p_rahasia text)
returns jsonb language plpgsql security definer set search_path to '' as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object('ok', true, 'n', 0, 'pensiun', true);
end $$;

-- ---------- K2: penanda basi dari database ----------
-- Per baris (hanya bila benar-benar ada yang berubah). tg_argv[0] = 'kotor' | 'kotor_staf'.
create or replace function private.keu_tandai()
returns trigger language plpgsql security definer set search_path to '' as $$
begin
  insert into public.keu_sinkron (tabel, sidik, jumlah, ms) values (tg_argv[0], '', 0, private.ms_kini())
  on conflict (tabel) do update set ms = greatest(public.keu_sinkron.ms, excluded.ms);
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['keu_kat', 'keu_tag', 'keu_ker', 'keu_tf', 'keu_trx', 'keu_hon', 'keu_hon_bayar', 'keu_slip', 'keu_kw', 'keu_va',
                           'keu_gw', 'keu_aqr', 'keu_bs', 'keu_dis', 'keu_tag_kecuali', 'wb', 'rombel'] loop
    execute format('create trigger keu_tandai after insert or update or delete on public.%I for each row execute function private.keu_tandai(%L)', t, 'kotor');
  end loop;
  foreach t in array array['pengguna', 'peran', 'izin_peran'] loop
    execute format('create trigger keu_tandai after insert or update or delete on public.%I for each row execute function private.keu_tandai(%L)', t, 'kotor_staf');
  end loop;
end $$;

-- Salinan tampilan segar: < 75 menit dan dibuat setelah perubahan data keuangan DAN pengguna/peran/izin terakhir.
create or replace function private.keu_segar()
returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((select t.ms > private.ms_kini() - 4500000
                      and t.ms >= coalesce((select max(k.ms) from public.keu_sinkron k where k.tabel in ('kotor', 'kotor_staf')), 0) + 5000
                     from public.keu_sinkron t where t.tabel = 'tampil'), false);
$$;
-- Hak staf (keu_tampil 'staf', 'konfig', 'konteks'.pihakStaf): cukup lebih baru dari perubahan pengguna/peran/izin terakhir.
create or replace function private.keu_staf_segar()
returns boolean language sql stable security definer set search_path to '' as $$
  select coalesce((select t.ms > private.ms_kini() - 4500000
                      and t.ms >= coalesce((select k.ms from public.keu_sinkron k where k.tabel = 'kotor_staf'), 0) + 5000
                     from public.keu_sinkron t where t.tabel = 'tampil'), false);
$$;

-- ---------- K3: pemeriksaan dari tabel utama ----------
-- Antrean yang belum masuk tabel utama (ID belum ada di keu_trx / keu_ker), 30 hari terakhir.
create or replace function private.keu_tertunda(p_tag text, p_wb text, p_jenis text[])
returns numeric language sql stable security definer set search_path to '' as $$
  select coalesce(sum(a.jumlah), 0) from public.keu_antrean a
   where a.id_tagihan = p_tag and a.id_wb = p_wb and a.jenis = any(p_jenis) and a.status <> 'gagal'
     and a.ms > private.ms_kini() - 30 * 86400000::bigint
     and not exists (select 1 from public.keu_trx x where x.id = a.id)
     and not exists (select 1 from public.keu_ker k where k.id = a.id);
$$;

create or replace function private.keu_tulis0(p_tanda text, p_jenis text, p_isi jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $function$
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
    if coalesce(p_isi ->> 'bukti', '') <> '' then return jsonb_build_object('lama', true); end if;   -- bukti ke Drive: Apps Script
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
end $function$;

create or replace function private.keu_trx_tulis0(p_tanda text, p_jenis text, p_isi jsonb)
returns jsonb language plpgsql security definer set search_path to '' as $function$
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
  if k is null or ko is null or not coalesce(k -> 'antreanJenis' ? p_jenis, false) then return jsonb_build_object('lama', true); end if;   -- Apps Script harus sudah mengenal jenis ini

  if p_jenis = 'trx' then
    if coalesce(p_isi ->> 'id', '') <> '' or coalesce(p_isi ->> 'bukti', '') <> ''
       or coalesce((p_isi -> 'ppn' ->> 'aktif')::boolean, false) or jsonb_typeof(p_isi -> 'pph') = 'object' then
      return jsonb_build_object('lama', true);   -- ubah, bukti (Drive) & pajak: Apps Script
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
end $function$;

-- ============================================================================
-- Langkah 2 (migrasi terpisah rancangan03c_keu_hapus, setelah Apps Script baru terunggah dan transaksi nyata terverifikasi):
-- drop function public.keu_cermin_set(text, jsonb, text, text);
-- drop function public.keu_sidik(text);
-- drop table public.keu_wb, public.keu_tagihan, public.keu_transaksi, public.keu_keringanan;
-- delete from public.keu_sinkron where tabel in ('wb', 'tagihan', 'transaksi', 'keringanan');
