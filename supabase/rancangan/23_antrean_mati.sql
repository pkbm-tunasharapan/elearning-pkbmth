-- v1.180.0: input nilai yang sudah mati (8 percobaan gagal) tidak lagi menahan salinan rekap/leger.
-- Sejak 22 Des 2026 dua butir nl_input mati membuat nl_staf_rekap selalu menjawab {lama:true}, sehingga semua rekap jatuh ke Apps Script.
-- Isi fungsi sama dengan 22_leger_salinan.sql, hanya ditambah syarat "a.mati is null". Butir mati tidak diubah.

-- p_q: {idRombel, basi?}. Hak = rombelRapor staf itu (Wali Kelas rombel, Kepala Sekolah, Admin), sama dengan nilAksesRapor_.
create or replace function public.nl_staf_leger(p_tanda text, p_q jsonb) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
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
revoke all on function public.nl_staf_leger(text, jsonb) from public;
grant execute on function public.nl_staf_leger(text, jsonb) to anon, authenticated;

create or replace function public.nl_staf_rekap(p_tanda text, p_q jsonb) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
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
