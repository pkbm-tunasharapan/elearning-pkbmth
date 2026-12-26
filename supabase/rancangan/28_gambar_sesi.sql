-- v1.192.0: gambar unggahan untuk Sesi Interaktif. Satu tabel dan dua fungsi baru; tidak ada yang lama berubah.
-- Gambar sudah dikecilkan di perangkat (sekitar 60 KB). Isi sesi hanya menyimpan rujukan "u:<id>", jadi gambar ikut alur
-- draf -> terbit, dan aplikasi versi lama cukup menampilkan sesi tanpa gambar.
-- Penjaga ruang (paket gratis 500 MB): unggahan ditolak bila gambar sudah 150 MB atau seluruh basis data 400 MB.

create table public.si_gambar (
  id text primary key, id_mapel text not null, data bytea not null, oleh text not null default '', diubah timestamptz not null default now());
alter table public.si_gambar enable row level security;
revoke all on table public.si_gambar from public, anon, authenticated;

create or replace function public.si_staf_gambar(p_tanda text, p_id_mapel text, p_b64 text) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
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

-- Dibaca siswa dan staf lewat GET supaya bisa disimpan peramban: id berasal dari isi gambar, jadi isinya tidak pernah berubah.
create or replace function public.si_gambar_baca(p_id text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare d bytea;
begin
  select data into d from public.si_gambar where id = p_id;
  if d is null then return jsonb_build_object('ada', false); end if;
  perform set_config('response.headers', '[{"Cache-Control": "public, max-age=31536000, immutable"}]', true);
  return jsonb_build_object('ada', true, 'b64', translate(encode(d, 'base64'), E'\n', ''));
end $$;

revoke all on function public.si_staf_gambar(text, text, text), public.si_gambar_baca(text) from public;
grant execute on function public.si_staf_gambar(text, text, text), public.si_gambar_baca(text) to anon, authenticated;
