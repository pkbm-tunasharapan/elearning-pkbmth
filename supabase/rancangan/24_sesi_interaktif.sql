-- v1.182.0: Sesi Interaktif (materi tujuh langkah). Semua tabel baru; sakelar tiap mapel awalnya MATI, jadi menerapkan
-- berkas ini tidak mengubah apa pun bagi siswa. Satu-satunya fungsi lama yang diganti: bl_jawaban_kirim (syarat 150 kata
-- + 3 tautan dilonggarkan HANYA bila materi interaktif sesi itu terbit, sakelarnya menyala, dan siswa sudah sampai langkah 7).
-- Isi sesi (draf/terbit) berbentuk jsonb; bentuknya diperiksa di aplikasi (lib/sesi/isi_sesi.dart) dan garis besarnya di sini.

create table public.si_sakelar (
  id_mapel text primary key, aktif boolean not null default false, oleh text not null default '', diubah timestamptz not null default now());
create table public.si_sesi (
  id_materi text primary key, id_mapel text not null, draf jsonb not null, terbit jsonb, ubah int not null default 1, versi int not null default 0,
  oleh text not null default '', diubah timestamptz not null default now(), penerbit text not null default '', waktu_terbit timestamptz);
create index si_sesi_mapel on public.si_sesi (id_mapel);
create table public.si_hasil (
  id_rombel text not null, id_materi text not null, kunci_nama text not null, id_mapel text not null, nama text not null default '',
  versi int not null default 0, maju int not null default 0, keadaan jsonb not null default '{}', mulai timestamptz not null default now(),
  selesai timestamptz, diubah timestamptz not null default now(), primary key (id_rombel, id_materi, kunci_nama));
alter table public.si_sakelar enable row level security;
alter table public.si_sesi enable row level security;
alter table public.si_hasil enable row level security;
revoke all on table public.si_sakelar, public.si_sesi, public.si_hasil from public, anon, authenticated;

-- Sesi terbit yang boleh dibuka siswa itu, atau null.
create or replace function private.si_untuk(p_rombel text, p_id_materi text) returns public.si_sesi
  language sql stable security definer set search_path to ''
as $$
  select x from public.si_sesi x
    join public.si_sakelar k on k.id_mapel = x.id_mapel and k.aktif
    join public.bl_mapel mp on mp.id_mapel = x.id_mapel and mp.aktif and mp.id_rombel = p_rombel
    join public.bl_materi m on m.id_materi = x.id_materi and m.id_mapel = x.id_mapel and m.jenis = 'Materi' and m.status = 'Aktif'
   where x.id_materi = p_id_materi and x.terbit is not null
$$;

-- Materi interaktif yang sesinya sama dengan sebuah diskusi, dan sudah dijalani siswa sampai langkah diskusi (7).
create or replace function private.si_diskusi_ringan(p_rombel text, p_kunci text, p_diskusi public.bl_materi) returns text
  language sql stable security definer set search_path to ''
as $$
  select m.id_materi from public.bl_materi m
    join public.si_hasil h on h.id_rombel = p_rombel and h.id_materi = m.id_materi and h.kunci_nama = p_kunci and h.maju >= 6
   where m.id_mapel = p_diskusi.id_mapel and m.smt = p_diskusi.smt and m.n = p_diskusi.n and m.jenis = 'Materi'
     and (private.si_untuk(p_rombel, m.id_materi)).id_materi is not null
   order by h.maju desc, m.id_materi limit 1
$$;

-- Pertanyaan interaktif yang sedang berlaku untuk sebuah diskusi ('' bila tidak ada).
create or replace function private.si_tanya(p_diskusi public.bl_materi) returns text
  language sql stable security definer set search_path to ''
as $$
  select coalesce((select x.terbit -> 'diskusi' ->> 'tanya' from public.bl_materi m
    join public.bl_mapel mp on mp.id_mapel = m.id_mapel
    cross join lateral private.si_untuk(mp.id_rombel, m.id_materi) x
   where m.id_mapel = p_diskusi.id_mapel and m.smt = p_diskusi.smt and m.n = p_diskusi.n and m.jenis = 'Materi' and x.id_materi is not null
   order by m.id_materi limit 1), '')
$$;

-- Hak staf atas satu mapel. ubah = penyusun materi atau tutor pengampu; atur = penyusun materi saja (sakelar).
create or replace function private.si_hak(p_tanda text, p_id_mapel text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare v_id text := private.tanda_staf(p_tanda); st public.m_staf; v_atur boolean;
begin
  if v_id is null then return null; end if;
  select * into st from public.m_staf where id = v_id and aktif;
  if st.id is null or not exists (select 1 from public.bl_izin where id_pengguna = v_id and id_mapel = p_id_mapel) then return null; end if;
  v_atur := st.peran in ('Admin', 'Kepala Sekolah', 'Koordinator Kurikulum');
  return jsonb_build_object('nama', st.nama, 'atur', v_atur,
    'ubah', v_atur or (st.peran <> 'Dinas Pendidikan' and exists (select 1 from public.km_pengampu p where p.id_mapel = p_id_mapel and v_id = any(p.ids))));
end $$;

-- Garis besar isi: ketujuh bagian ada dan ukurannya wajar. '' bila sah.
create or replace function private.si_periksa(p_isi jsonb) returns text
  language plpgsql immutable set search_path to ''
as $$
declare b text;
begin
  if jsonb_typeof(p_isi) is distinct from 'object' then return 'Isi sesi tidak terbaca.'; end if;
  if octet_length(p_isi::text) > 60000 then return 'Isi sesi terlalu panjang.'; end if;
  foreach b in array array['masalah', 'tebak', 'jelajah', 'coba', 'putus', 'simpul', 'diskusi'] loop
    if jsonb_typeof(p_isi -> b) is distinct from 'object' then return 'Bagian "' || b || '" belum ada.'; end if;
  end loop;
  return '';
end $$;

-- ---------- siswa ----------
create or replace function public.si_baca(p_tanda text, p_nama text, p_id_materi text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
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

-- Kemajuan tidak pernah mundur: kiriman terlambat dari perangkat lain yang tertinggal diabaikan.
create or replace function public.si_simpan(p_tanda text, p_nama text, p_id_materi text, p_versi int, p_maju int, p_keadaan jsonb, p_selesai boolean) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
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

-- Dipanggil layar diskusi: apakah syaratnya ringan, dan pertanyaan yang memakai jejak siswa.
create or replace function public.si_diskusi(p_tanda text, p_nama text, p_id_materi text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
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

-- ---------- staf ----------
create or replace function public.si_staf_daftar(p_tanda text, p_id_mapel text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel);
begin
  if h is null then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  return jsonb_build_object('aktif', coalesce((select aktif from public.si_sakelar where id_mapel = p_id_mapel), false), 'atur', h -> 'atur', 'ubah', h -> 'ubah',
    'sesi', coalesce((select jsonb_object_agg(id_materi, case when terbit is null then 'Draf' when terbit <> draf then 'Ada perubahan' else 'Terbit' end)
                        from public.si_sesi where id_mapel = p_id_mapel), '{}'::jsonb),
    'tanya', coalesce((select jsonb_object_agg(q.id_materi, q.t) from (select m.id_materi, private.si_tanya(m) t from public.bl_materi m
                         where m.id_mapel = p_id_mapel and m.jenis = 'Diskusi') q where q.t <> ''), '{}'::jsonb));
end $$;

create or replace function public.si_staf_baca(p_tanda text, p_id_mapel text, p_id_materi text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel); x public.si_sesi;
begin
  if h is null then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  select * into x from public.si_sesi where id_materi = p_id_materi and id_mapel = p_id_mapel;
  return jsonb_build_object('ada', x.id_materi is not null, 'draf', x.draf, 'terbit', x.terbit, 'ubahKe', coalesce(x.ubah, 0), 'versi', coalesce(x.versi, 0),
    'oleh', coalesce(x.oleh, ''), 'penerbit', coalesce(x.penerbit, ''), 'atur', h -> 'atur', 'ubah', h -> 'ubah',
    'aktif', coalesce((select aktif from public.si_sakelar where id_mapel = p_id_mapel), false));
end $$;

-- p_ubah_ke = nomor perubahan yang sedang dibuka penyunting; ditolak bila sudah didahului orang lain.
create or replace function public.si_staf_simpan(p_tanda text, p_id_mapel text, p_id_materi text, p_isi jsonb, p_ubah_ke int) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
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

-- Terbit = salin draf yang SUDAH dilihat penyunting (p_ubah_ke) menjadi isi untuk siswa. Tarik = siswa kembali ke materi biasa.
create or replace function public.si_staf_terbit(p_tanda text, p_id_mapel text, p_id_materi text, p_terbit boolean, p_ubah_ke int) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel); v int;
begin
  if h is null or not (h ->> 'ubah')::boolean then return jsonb_build_object('sukses', false, 'pesan', 'Hanya tutor pengampu dan penyusun materi yang dapat menerbitkan sesi ini.'); end if;
  update public.si_sesi set terbit = case when p_terbit then draf end, versi = case when p_terbit and terbit is distinct from draf then versi + 1 else versi end,
      penerbit = h ->> 'nama', waktu_terbit = now()
   where id_materi = p_id_materi and id_mapel = p_id_mapel and ubah = p_ubah_ke returning versi into v;
  if v is null then return jsonb_build_object('sukses', false, 'usang', true, 'pesan', 'Sesi ini baru saja diubah orang lain. Muat ulang dan periksa dulu isinya.'); end if;
  return jsonb_build_object('sukses', true, 'versi', v);
end $$;

create or replace function public.si_staf_sakelar(p_tanda text, p_id_mapel text, p_aktif boolean) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare h jsonb := private.si_hak(p_tanda, p_id_mapel);
begin
  if h is null or not (h ->> 'atur')::boolean then return jsonb_build_object('sukses', false, 'pesan', 'Hanya Admin, Kepala Sekolah, dan Koordinator Kurikulum yang dapat mengubah sakelar ini.'); end if;
  insert into public.si_sakelar (id_mapel, aktif, oleh) values (p_id_mapel, coalesce(p_aktif, false), h ->> 'nama')
  on conflict (id_mapel) do update set aktif = excluded.aktif, oleh = excluded.oleh, diubah = now();
  return jsonb_build_object('sukses', true, 'aktif', coalesce(p_aktif, false));
end $$;

create or replace function public.si_staf_hasil(p_tanda text, p_id_mapel text, p_id_materi text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if private.si_hak(p_tanda, p_id_mapel) is null then return jsonb_build_object('lama', true, 'alasan', 'izin'); end if;
  return jsonb_build_object('isi', (select coalesce(terbit, draf) from public.si_sesi where id_materi = p_id_materi and id_mapel = p_id_mapel),
    'siswa', coalesce((select jsonb_agg(jsonb_build_object('nama', s.nama, 'mulai', h.kunci_nama is not null, 'maju', coalesce(h.maju, 0), 'selesai', h.selesai is not null,
        'keadaan', coalesce(h.keadaan, '{}'::jsonb), 'waktu', coalesce(to_char(h.diubah at time zone 'Asia/Jakarta', 'DD-MM-YYYY HH24:MI'), '')) order by s.nama)
      from (select distinct on (w.kunci_nama) w.* from public.bl_siswa w join public.bl_mapel mp on mp.id_rombel = w.id_rombel and mp.id_mapel = p_id_mapel where btrim(w.nama) <> '') s
      left join public.si_hasil h on h.id_rombel = s.id_rombel and h.kunci_nama = s.kunci_nama and h.id_materi = p_id_materi), '[]'::jsonb));
end $$;

-- Untuk penilai AI di Apps Script: tanggapan siswa Sesi Interaktif dinilai terhadap pertanyaan yang memang mereka jawab.
create or replace function public.si_tanya_diskusi(p_id_materi text, p_rahasia text) returns text
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select private.si_tanya(m) from public.bl_materi m where m.id_materi = p_id_materi and m.jenis = 'Diskusi'), '');
end $$;

do $$
declare f text;
begin
  foreach f in array array['si_tanya_diskusi(text,text)', 'si_baca(text,text,text)', 'si_simpan(text,text,text,int,int,jsonb,boolean)', 'si_diskusi(text,text,text)', 'si_staf_daftar(text,text)',
    'si_staf_baca(text,text,text)', 'si_staf_simpan(text,text,text,jsonb,int)', 'si_staf_terbit(text,text,text,boolean,int)', 'si_staf_sakelar(text,text,boolean)', 'si_staf_hasil(text,text,text)'] loop
    execute 'revoke all on function public.' || f || ' from public';
    execute 'grant execute on function public.' || f || ' to anon, authenticated';
  end loop;
  foreach f in array array['si_untuk(text,text)', 'si_tanya(public.bl_materi)', 'si_diskusi_ringan(text,text,public.bl_materi)', 'si_hak(text,text)', 'si_periksa(jsonb)'] loop
    execute 'revoke all on function private.' || f || ' from public';
  end loop;
end $$;

-- ---------- syarat diskusi ----------
-- Diganti di tempat atas definisi yang berlaku, supaya bagian lain bl_jawaban_kirim tidak berubah sedikit pun.
do $$
declare d text := pg_get_functiondef('public.bl_jawaban_kirim(text,text,text,text,text)'::regprocedure); a text := '  g := private.nd_alasan(p_jawaban);'; b text;
begin
  b := a || E'\n  -- v1.182.0: sesudah Sesi Interaktif, cukup 50 kata dan tautan tidak wajib'
         || E'\n  if g <> '''' and private.si_diskusi_ringan(t.id_rombel, t.kunci_nama, m) is not null then'
         || E'\n    g := case when (private.nd_hitung(p_jawaban)).kata >= 50 then '''' else ''Tanggapan belum memenuhi syarat: baru '' || (private.nd_hitung(p_jawaban)).kata || '' kata, minimal 50 kata.'' end;'
         || E'\n  end if;';
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 or position('si_diskusi_ringan' in d) > 0 then raise exception 'bl_jawaban_kirim berbeda dari yang diperkirakan'; end if;
  execute replace(d, a, b);
end $$;
