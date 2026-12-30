-- 33 (v1.202.0): tanda st1 (berlaku 7 hari) milik staf yang sudah nonaktif tidak lagi diterima. Tanda st2 sudah diperiksa di private.sesi.
-- Staf yang belum tersalin ke m_staf tetap diterima seperti sebelumnya. Tidak mengubah data; aman sebelum atau sesudah aplikasi.

create or replace function private.tanda_staf(p_tanda text) RETURNS text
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
