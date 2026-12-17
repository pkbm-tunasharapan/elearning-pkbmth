-- Rancangan 01 Tahap 2 (balik arah): Data Induk warga belajar ditulis ke Supabase lebih dulu.
-- Sakelar private.konfig 'wb_sumber' = 'supabase' | (lainnya = 'sheet'). Selama 'sheet': tidak ada yang berubah.
-- Saat 'supabase': Apps Script menulis lewat wb_tulis dan membaca lewat wb_semua; Sheet menjadi salinan.

create function private.wb_utama() returns boolean
  language sql stable security definer set search_path to ''
as $$ select coalesce((select nilai from private.konfig where kunci = 'wb_sumber'), '') = 'supabase' $$;

create function public.wb_sumber(p_rahasia text) returns text
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return case when private.wb_utama() then 'supabase' else 'sheet' end;
end $$;

-- Pesan galat yang bisa dibaca admin
create function private.wb_pesan(p_state text, p_constraint text, p_pesan text, p_isi jsonb) returns text
  language plpgsql stable security definer set search_path to ''
as $$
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

-- Tulis Data Induk. p_item: array operasi, masing-masing diterapkan sendiri-sendiri (galat satu tidak membatalkan
-- yang lain), kecuali p_utuh = true (semua atau tidak sama sekali). Hasil: array {ok, id, galat?, ganda?}.
--   {aksi:'simpan', id?, isi:{nisn,nik,nama,jk,tempat,tgl,rombel,hp,email,status,ket}, kosongSaja?, paksa?, versi?}
--   {aksi:'status', id, status}
--   {aksi:'hapus', id}
--   {aksi:'bio', id, isi:{agama, alamat, ...}, kosongSaja?}
--   {aksi:'gabung', simpan:id, hapus:[id], isi:{...}, bio:{...}}   (hapus dulu, lalu lengkapi yang dipertahankan)
create function public.wb_tulis(p_rahasia text, p_oleh text, p_item jsonb, p_utuh boolean default false) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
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
        -- normalisasi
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
          if kosong then   -- hanya kolom yang masih kosong
            foreach k in array kolom loop
              if isi ? k and coalesce(lama ->> k, '') <> '' then isi := isi - k; end if;
            end loop;
          end if;
          isi := lama || (isi - (select coalesce(array_agg(x), '{}') from jsonb_object_keys(isi) x where x <> all (kolom)));
        else
          if v_id is null then v_id := 'WB-' || upper(substr(md5(gen_random_uuid()::text), 1, 8)); end if;
          isi := jsonb_build_object('status', 'Aktif') || isi;
        end if;
        -- nama + tanggal lahir sama dengan warga belajar lain -> butuh penegasan (paksa)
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

-- wb_semua ikut melaporkan sumber (satu permintaan untuk pembaca Apps Script)
create or replace function public.wb_semua(p_rahasia text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return jsonb_build_object(
    'sumber', case when private.wb_utama() then 'supabase' else 'sheet' end,
    'wb', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'nisn', nisn, 'nik', nik, 'nama', nama, 'jk', jk, 'tempat', tempat_lahir,
      'tgl', coalesce(to_char(tgl_lahir, 'YYYY-MM-DD'), ''), 'rombel', id_rombel, 'hp', no_hp, 'email', email, 'status', status, 'ket', keterangan,
      'versi', versi) order by nama, id) from public.wb), '[]'),
    'bio', coalesce((select jsonb_agg((to_jsonb(b) - 'id_wb' - 'diubah') || jsonb_build_object('id', b.id_wb) order by b.id_wb) from public.wb_biodata b), '[]'));
end $$;

-- Bayangan (Sheet -> Supabase) berhenti saat Supabase sudah utama: Sheet tidak boleh menimpa Supabase.
do $$
declare d text;
begin
  select pg_get_functiondef('public.wb_bayangan_set(text,jsonb,jsonb)'::regprocedure) into d;
  if position('perform pg_advisory_xact_lock(hashtext(''wb_tulis''));' in d) = 0 then raise exception 'pola wb_bayangan_set tidak ditemukan'; end if;
  d := replace(d, 'perform pg_advisory_xact_lock(hashtext(''wb_tulis''));',
    'if private.wb_utama() then return jsonb_build_object(''wb'', 0, ''bio'', 0, ''galat'', ''[]''::jsonb, ''utama'', true); end if;
  perform pg_advisory_xact_lock(hashtext(''wb_tulis''));');
  execute d;
  -- layar Data Induk (aplikasi): untuk tabel wb saat Supabase utama, simpan/nonaktif lewat Apps Script (-> wb_tulis)
  select pg_get_functiondef('public.ind_staf_simpan(text,text,jsonb)'::regprocedure) into d;
  if position('s := private.ind_staf(p_tanda);' in d) = 0 then raise exception 'pola ind_staf_simpan tidak ditemukan'; end if;
  d := replace(d, 's := private.ind_staf(p_tanda);', 's := private.ind_staf(p_tanda);
  if p_tabel = ''wb'' and private.wb_utama() then return lama; end if;');
  execute d;
  select pg_get_functiondef('public.ind_staf_nonaktif(text,text,text)'::regprocedure) into d;
  if position('s := private.ind_staf(p_tanda);' in d) = 0 then raise exception 'pola ind_staf_nonaktif tidak ditemukan'; end if;
  d := replace(d, 's := private.ind_staf(p_tanda);', 's := private.ind_staf(p_tanda);
  if p_tabel = ''wb'' and private.wb_utama() then return lama; end if;');
  execute d;
end $$;

revoke execute on function public.wb_tulis(text, text, jsonb, boolean), public.wb_sumber(text) from public;
grant execute on function public.wb_tulis(text, text, jsonb, boolean), public.wb_sumber(text) to anon, authenticated;
revoke execute on function private.wb_utama(), private.wb_pesan(text, text, text, jsonb) from public;
