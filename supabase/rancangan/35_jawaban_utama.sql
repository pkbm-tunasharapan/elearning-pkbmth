-- 35 (rancangan 07): bl_jawaban menjadi sumber utama tab Jawaban (jawaban siswa + nilai diskusi). Sakelar: 'jwb' di private.konfig induk2_sumber_tabel.
-- Berkas ini HANYA menambah fungsi dan membuat bl_sinkron melewati bl_jawaban selama sakelar menyala. Sakelarnya sendiri tidak diubah di sini,
-- jadi tidak ada perilaku yang berubah sesudah dijalankan. Tidak menghapus data.

-- Baca. Baris = [id_rombel, id_mapel, nama_mapel, id_materi, judul, jenis, nama, jawaban, nilai, waktu_ms, komentar, penilai, waktu_dinilai].
-- p_potong: panjang teks jawaban yang dikirim (null = utuh).
create or replace function public.jw_baca(p_rahasia text, p_mapel text default null, p_kunci text default null, p_potong integer default null) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return (select coalesce(jsonb_agg(jsonb_build_array(j.id_rombel, j.id_mapel, j.nama_mapel, j.id_materi, j.judul, j.jenis, j.nama,
              case when p_potong is null then j.jawaban else left(ltrim(j.jawaban), p_potong) end,
              j.nilai, case when j.waktu_kirim is null then 0 else round(extract(epoch from j.waktu_kirim) * 1000)::bigint end,
              j.komentar, j.penilai, j.waktu_dinilai) order by j.waktu_kirim nulls first, j.id_materi, j.nama), '[]')
          from public.bl_jawaban j
         where (p_mapel is null or j.id_mapel = p_mapel) and (p_kunci is null or j.kunci_nama = p_kunci));
end $$;

-- Tulis (satu transaksi). p_hapus = [{id,nama}]; p_tulis = [{id,nama,k, lalu HANYA kolom yang berubah: r,m,nm,jd,je,jw,nl,wm,ko,pe,wn}];
-- p_tahan = [{m,k,id}]: nilai ujian yang belum boleh dilihat siswa. Baris baru dibuat hanya bila ID mapel ikut dikirim.
create or replace function public.jw_ubah(p_rahasia text, p_tulis jsonb default '[]', p_hapus jsonb default '[]', p_tahan jsonb default '[]') returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare v_h int := 0; v_t int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  insert into public.bl_tahan (id_mapel, kunci_nama, id_materi)
  select e->>'m', e->>'k', e->>'id' from jsonb_array_elements(coalesce(p_tahan, '[]')) e on conflict do nothing;
  delete from public.bl_jawaban j using jsonb_array_elements(coalesce(p_hapus, '[]')) e where j.id_materi = e->>'id' and j.nama = e->>'nama';
  get diagnostics v_h = row_count;
  insert into public.bl_jawaban (id_materi, nama, kunci_nama, id_mapel, asal)
  select e->>'id', e->>'nama', e->>'k', e->>'m', 'supabase' from jsonb_array_elements(coalesce(p_tulis, '[]')) e
   where coalesce(e->>'id', '') <> '' and coalesce(e->>'nama', '') <> '' and coalesce(e->>'k', '') <> '' and coalesce(e->>'m', '') <> ''
  on conflict (id_materi, nama) do nothing;
  update public.bl_jawaban j set
      id_rombel = coalesce(e->>'r', j.id_rombel), id_mapel = coalesce(e->>'m', j.id_mapel), nama_mapel = coalesce(e->>'nm', j.nama_mapel),
      judul = coalesce(e->>'jd', j.judul), jenis = coalesce(e->>'je', j.jenis), jawaban = coalesce(e->>'jw', j.jawaban), nilai = coalesce(e->>'nl', j.nilai),
      waktu_kirim = case when not e ? 'wm' then j.waktu_kirim when (e->>'wm')::bigint > 0 then to_timestamp((e->>'wm')::bigint / 1000.0) end,
      komentar = coalesce(e->>'ko', j.komentar), penilai = coalesce(e->>'pe', j.penilai), waktu_dinilai = coalesce(e->>'wn', j.waktu_dinilai),
      nilai_sb = case when e ? 'nl' then now() else j.nilai_sb end, asal = 'supabase', diubah = now()
    from jsonb_array_elements(coalesce(p_tulis, '[]')) e where j.id_materi = e->>'id' and j.nama = e->>'nama';
  get diagnostics v_t = row_count;
  return jsonb_build_object('hapus', v_h, 'tulis', v_t);
end $$;

-- Ganti nama/rombel siswa. Jawaban yang materinya sudah dijawab identitas tujuan tidak disentuh ('lewat').
create or replace function public.jw_pindah(p_rahasia text, p_kunci text, p_rombel text, p_nama text, p_kunci_baru text, p_rombel_baru text) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare v_n int := 0; v_l int := 0;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  if coalesce(p_kunci, '') = '' or coalesce(p_kunci_baru, '') = '' or coalesce(p_nama, '') = '' then raise exception 'identitas tidak lengkap'; end if;
  select count(*) into v_l from public.bl_jawaban j where j.kunci_nama = p_kunci and j.id_rombel = p_rombel
     and exists (select 1 from public.bl_jawaban x where x.id_materi = j.id_materi and x.nama = p_nama and x.nama <> j.nama);
  update public.bl_jawaban j set nama = p_nama, kunci_nama = p_kunci_baru, id_rombel = p_rombel_baru, asal = 'supabase', diubah = now()
   where j.kunci_nama = p_kunci and j.id_rombel = p_rombel
     and not exists (select 1 from public.bl_jawaban x where x.id_materi = j.id_materi and x.nama = p_nama and x.nama <> j.nama)
     and not exists (select 1 from public.bl_jawaban y where y.id_materi = j.id_materi and y.kunci_nama = p_kunci and y.id_rombel = p_rombel and y.nama < j.nama and j.nama <> p_nama);
  get diagnostics v_n = row_count;
  return jsonb_build_object('pindah', v_n, 'lewat', v_l);
end $$;

revoke all on function public.jw_baca(text, text, text, integer), public.jw_ubah(text, jsonb, jsonb, jsonb), public.jw_pindah(text, text, text, text, text, text) from public, authenticated;
grant execute on function public.jw_baca(text, text, text, integer), public.jw_ubah(text, jsonb, jsonb, jsonb), public.jw_pindah(text, text, text, text, text, text) to anon;

-- bl_sinkron: bila 'jwb' utama, bl_jawaban tidak lagi ditulis atau dibersihkan dari Sheet (daftar nilai tertahan tetap dihitung).
do $do$
declare
  v_fn regprocedure := 'public.bl_sinkron(jsonb,jsonb,boolean,bigint,text,jsonb)'::regprocedure;
  f text := pg_get_functiondef(v_fn);
  a1 text := '    insert into public.bl_jawaban as j (';
  a2 text := 'where e->>''id'' = j.id_materi and e->>''nama'' = j.nama);';
  a3 text := 'delete from public.bl_jawaban j where j.asal = ''sheet'' and j.diubah < to_timestamp(p_ms / 1000.0);';
  x text;
begin
  if f like '%induk2_utama(''jwb'')%' then return; end if;
  foreach x in array array[a1, a2, a3] loop
    if (length(f) - length(replace(f, x, ''))) / length(x) <> 1 then raise exception 'bl_sinkron: pola tidak ditemukan tepat sekali: %', x; end if;
  end loop;
  f := replace(f, a1, '    if not private.induk2_utama(''jwb'') then' || chr(10) || a1);
  f := replace(f, a2, a2 || chr(10) || '    end if;');
  f := replace(f, a3, 'delete from public.bl_jawaban j where j.asal = ''sheet'' and j.diubah < to_timestamp(p_ms / 1000.0) and not private.induk2_utama(''jwb'');');
  execute f;
end $do$;
