-- 31 (v1.200.0): semua salinan ikut berubah begitu data disimpan.
-- Beranda siswa/staf, dasbor, sesi & profil siswa, dan lingkup "belum dinilai" dulu hanya dihitung berkala (10 menit - 2 jam) tanpa penanda basi.
-- salinan_tandai dipanggil Apps Script sekali di akhir setiap permintaan yang menulis:
--   p_jenis   : jenis salinan yang basi (br_menu_kotor)
--   p_siswa   : kunci nama siswa yang berandanya basi;  p_sesi: kunci nama siswa yang sesi/profilnya basi
--   p_teks    : ID yang disentuh (warga belajar, rombel, mapel, materi, enroll) -> dicari siswa mana yang terdampak
--   p_beranda / p_identitas : tulisan ini mengubah beranda / sesi siswa; p_semua: bila siswanya tidak ditemukan, tandai semua
--   p_tugas   : pekerjaan penyegaran di belakang layar (bl_antrean 'segar'; menyisipkan baris membangunkan waSbAntrean)
-- Beranda & dasbor yang basi tetap dikirim dengan basi:true (aplikasi menampilkannya dulu lalu mengambil yang baru);
-- sesi, profil, login, dan lingkup penilaian yang basi dijawab {lama:true} (langsung dibaca dari Apps Script).
-- Aman diterapkan sebelum aplikasi/Apps Script v1.200.0.

alter table public.br_siswa add column if not exists basi_ms bigint not null default 0;
alter table public.br_siswa add column if not exists basi_sesi_ms bigint not null default 0;
alter table public.br_siswa add column if not exists sesi_ms bigint;

create or replace function private.salinan_kotor(p_jenis text) returns bigint
  language sql stable security definer set search_path to ''
as $$ select coalesce((select ms from public.br_menu_kotor where jenis = p_jenis), 0) $$;
revoke all on function private.salinan_kotor(text) from public;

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


CREATE OR REPLACE FUNCTION public.br_set(p_baris jsonb, p_ms bigint, p_rahasia text) RETURNS integer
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

CREATE OR REPLACE FUNCTION public.br_beranda(p_tanda text, p_nama text) RETURNS jsonb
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

CREATE OR REPLACE FUNCTION public.br_sesi_pulih(p_tanda text, p_nama text) RETURNS jsonb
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

CREATE OR REPLACE FUNCTION public.siswa_masuk(p_nama text, p_sandi text) RETURNS jsonb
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

CREATE OR REPLACE FUNCTION public.br_profil_baca(p_tanda text, p_nama text) RETURNS jsonb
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

CREATE OR REPLACE FUNCTION public.br_staf_beranda(p_tanda text, p_peran text) RETURNS jsonb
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

CREATE OR REPLACE FUNCTION public.br_dasbor_baca(p_tanda text) RETURNS jsonb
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

CREATE OR REPLACE FUNCTION public.bdn_baca(p_tanda text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO ''
    AS $$
declare v_id text := private.tanda_staf(p_tanda); l public.bdn_lingkup; o jsonb;
begin
  if v_id is null then return jsonb_build_object('lama', true); end if;
  select * into l from public.bdn_lingkup where id_pengguna = v_id;
  if not found then return jsonb_build_object('lama', true); end if;
  if l.ms <= private.salinan_kotor('bdn') then return jsonb_build_object('lama', true, 'alasan', 'basi'); end if;
  with sc as (select * from jsonb_to_recordset(l.mapel) as sc(m text, nm text, rb text, nrb text, t jsonb, milik boolean, tp boolean)),
  g as (
    select j.id_mapel, max(sc.nm) nama_mapel, max(sc.rb) id_rombel, max(sc.nrb) nama_rombel, j.id_materi, coalesce(max(j.judul), '') judul,
           count(*) filter (where btrim(coalesce(j.nilai, '')) = '') belum, count(*) jawaban,
           coalesce(to_jsonb((array_agg(j.nama order by j.waktu_kirim nulls last) filter (where btrim(coalesce(j.nilai, '')) = ''))[1:12]), '[]'::jsonb) siswa,
           coalesce((extract(epoch from min(j.waktu_kirim) filter (where btrim(coalesce(j.nilai, '')) = '')) * 1000)::bigint, 0) terlama_ms,
           coalesce((extract(epoch from max(j.waktu_kirim) filter (where btrim(coalesce(j.nilai, '')) = '')) * 1000)::bigint, 0) terbaru_ms,
           coalesce(to_char(min(j.waktu_kirim) filter (where btrim(coalesce(j.nilai, '')) = '') at time zone 'Asia/Jakarta', 'YYYY-MM-DD HH24:MI:SS'), '') terlama,
           coalesce((array_agg(sc.t))[1], '[]'::jsonb) tutor, coalesce(bool_or(sc.milik), false) milik, coalesce(bool_or(sc.tp), false) tp
      from public.bl_jawaban j join sc on sc.m = j.id_mapel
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
