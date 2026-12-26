-- v1.191.0: Buku Sumber. Satu tabel dan lima fungsi baru; tidak ada tabel atau fungsi lama yang berubah.
-- Buku acuan (judul + tautan) per mapel per rombel, supaya siswa bisa membaca bukunya secara utuh. Hak ubah memakai aturan yang
-- sama dengan Sesi Interaktif (private.si_hak): penyusun materi atau tutor pengampu mapel itu.
create table public.buku_sumber (
  id bigint generated always as identity primary key, id_mapel text not null, judul text not null, url text not null, ket text not null default '',
  tutor_saja boolean not null default false, oleh text not null default '', diubah timestamptz not null default now());
create index buku_sumber_mapel on public.buku_sumber (id_mapel);
alter table public.buku_sumber enable row level security;
revoke all on table public.buku_sumber from public, anon, authenticated;

-- Staf: mapel aktif yang boleh dibukanya beserta bukunya. rujukan = judul buku yang paling sering disebut materinya.
-- p_id_mapel null = semua mapel.
create or replace function public.bs_staf_daftar(p_tanda text, p_id_mapel text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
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

-- p_id null = buku baru.
create or replace function public.bs_staf_simpan(p_tanda text, p_id_mapel text, p_id bigint, p_judul text, p_url text, p_ket text, p_tutor_saja boolean) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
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
end $$;

create or replace function public.bs_staf_hapus(p_tanda text, p_id_mapel text, p_id bigint) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel);
begin
  if h is null or not (h ->> 'ubah')::boolean then return jsonb_build_object('sukses', false, 'pesan', 'Hanya tutor pengampu dan penyusun materi yang dapat mengubah buku sumber mapel ini.'); end if;
  delete from public.buku_sumber where id = p_id and id_mapel = p_id_mapel;
  return jsonb_build_object('sukses', true);
end $$;

-- Unggah templat: tiap baris disimpan lewat bs_staf_simpan (hak dan isian diperiksa di sana). Buku yang tautannya, atau kalau tidak ada
-- judulnya, sama dengan yang tersimpan diperbarui; selain itu ditambahkan. Tidak ada yang dihapus.
create or replace function public.bs_staf_unggah(p_tanda text, p_isi jsonb) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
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

-- Siswa: buku mapel di rombelnya sendiri, tanpa yang bertanda khusus tutor.
create or replace function public.bs_siswa(p_tanda text, p_nama text, p_id_mapel text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare t record;
begin
  select * into t from private.tanda_v2(p_tanda);
  if t.kunci_nama is null or private.norm_nama(p_nama) <> t.kunci_nama then return jsonb_build_object('lama', true, 'alasan', 'tanda'); end if;
  return jsonb_build_object('buku', coalesce((
    select jsonb_agg(jsonb_build_object('judul', b.judul, 'url', b.url, 'ket', b.ket) order by b.id)
      from public.buku_sumber b join public.bl_mapel m on m.id_mapel = b.id_mapel and m.aktif and m.id_rombel = t.id_rombel
     where b.id_mapel = p_id_mapel and not b.tutor_saja), '[]'::jsonb));
end $$;

do $$
declare f text;
begin
  foreach f in array array['bs_staf_daftar(text,text)', 'bs_staf_simpan(text,text,bigint,text,text,text,boolean)', 'bs_staf_hapus(text,text,bigint)', 'bs_staf_unggah(text,jsonb)', 'bs_siswa(text,text,text)'] loop
    execute 'revoke all on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to anon, authenticated';
  end loop;
end $$;
