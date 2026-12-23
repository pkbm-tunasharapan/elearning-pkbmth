-- v1.169.0: AGENDA SURAT (Yayasan & Lembaga). Supabase utama; Sheet "AGENDA SURAT" salinan cadangan.
-- Nomor: NNN/KODEJENIS[-KODEBAGIAN]/REGISTER/ROMAWI-BULAN/TAHUN; NNN berurut per register + tahun + jenis.
create table if not exists public.srt_agenda (
  id bigserial primary key,
  register text not null check (register in ('YSA', 'PKBM-TH')),
  tanggal date not null,
  tahun int not null,
  jenis text not null,
  kode_jenis text not null,
  bagian text not null,
  kode_bagian text not null,
  urut int,                       -- null = nomor lama di luar urutan (mis. Surat Keterangan aplikasi sebelum agenda)
  nomor text not null,
  perihal text not null default '',
  tujuan text not null default '',
  sumber text not null default 'manual',   -- manual | impor | aplikasi | lama-aplikasi
  ref text,                       -- kunci surat buatan aplikasi (cetak ulang memakai nomor yang sama)
  dibuat_oleh text not null default '',
  dibuat timestamptz not null default now()
);
create unique index if not exists srt_agenda_urut_uk on public.srt_agenda (register, tahun, kode_jenis, urut) where urut is not null;
create unique index if not exists srt_agenda_ref_uk on public.srt_agenda (ref) where ref is not null;
create index if not exists srt_agenda_tahun_ix on public.srt_agenda (register, tahun);
alter table public.srt_agenda enable row level security;
revoke all on public.srt_agenda from anon, authenticated;
revoke all on sequence public.srt_agenda_id_seq from anon, authenticated;

create or replace function private.srt_romawi(b int) returns text language sql immutable set search_path to '' as $$
  select (array['I','II','III','IV','V','VI','VII','VIII','IX','X','XI','XII'])[b]
$$;

-- Tambah surat: nomor berikutnya dihitung di dalam kunci (aman dari dua admin bersamaan).
-- p: {register, tanggal 'YYYY-MM-DD', jenis, kode_jenis, bagian, kode_bagian, perihal, tujuan, sumber?, ref?, oleh}
-- ref terisi & sudah ada -> baris lama dikembalikan (cetak ulang).
create or replace function public.srt_agenda_tambah(p_rahasia text, p jsonb) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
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

-- v1.169.0+: p.nomor terisi = NOMOR KHUSUS (format sendiri, mis. 433.3.3.1/SKet/PKBM-TH/VI/2026): dicek tidak kembar,
-- disimpan dengan urut null sehingga urutan otomatis tidak bergeser (lihat migrasi agenda_surat_nomor_khusus).
-- Impor baris apa adanya (nomor & urut dari berkas lama). Baris dengan nomor sama + register sama dilewati.
create or replace function public.srt_agenda_impor(p_rahasia text, p jsonb) returns int
  language plpgsql security definer set search_path to ''
as $$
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

create or replace function public.srt_agenda_daftar(p_rahasia text, p_register text, p_tahun int) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return coalesce((select jsonb_agg(to_jsonb(a) order by a.tanggal, a.kode_jenis, a.urut nulls first, a.id)
    from public.srt_agenda a where a.register = p_register and a.tahun = p_tahun), '[]'::jsonb);
end $$;

-- Ubah perihal/tujuan (nomor, tanggal & jenis tidak bisa diubah agar urutan tetap sah).
create or replace function public.srt_agenda_ubah(p_rahasia text, p_id bigint, p_perihal text, p_tujuan text) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
declare hasil public.srt_agenda;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  update public.srt_agenda set perihal = coalesce(p_perihal, perihal), tujuan = coalesce(p_tujuan, tujuan) where id = p_id returning * into hasil;
  return to_jsonb(hasil);
end $$;

revoke all on function public.srt_agenda_tambah(text, jsonb), public.srt_agenda_impor(text, jsonb),
  public.srt_agenda_daftar(text, text, int), public.srt_agenda_ubah(text, bigint, text, text) from public;
grant execute on function public.srt_agenda_tambah(text, jsonb), public.srt_agenda_impor(text, jsonb),
  public.srt_agenda_daftar(text, text, int), public.srt_agenda_ubah(text, bigint, text, text) to anon;

-- v1.171.0 (migrasi agenda_surat_dokumen): jenis Berita Acara (BA) + nomor dokumen cetak per rujukan (cetak ulang = nomor sama).
insert into public.srt_kode (kelompok, nama, kode, aktif, urut, diubah_oleh, diubah)
values ('jenis', 'Berita Acara', 'BA', true, 14, 'Sistem', now()) on conflict do nothing;
create or replace function public.srt_agenda_ref(p_rahasia text, p_ref text) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  return (select to_jsonb(a) from public.srt_agenda a where a.ref = p_ref and coalesce(p_ref, '') <> '');
end $$;
revoke all on function public.srt_agenda_ref(text, text) from public;
grant execute on function public.srt_agenda_ref(text, text) to anon;

-- v1.172.0 (migrasi agenda_surat_transkrip): jenis Transkrip Nilai (TN); SKL memakai Surat Keterangan (SKet).
insert into public.srt_kode (kelompok, nama, kode, aktif, urut, diubah_oleh, diubah)
values ('jenis', 'Transkrip Nilai', 'TN', true, 15, 'Sistem', now()) on conflict do nothing;

-- v1.173.0 (migrasi agenda_surat_batal): Admin membatalkan nomor. Nomor & urut tetap (tidak dipakai ulang); ref dilepas (+ '#batal-id').
alter table public.srt_agenda add column batal boolean not null default false, add column batal_oleh text not null default '',
  add column batal_pada timestamptz, add column batal_alasan text not null default '';
create or replace function public.srt_agenda_batal(p_rahasia text, p_id bigint, p_alasan text, p_oleh text) returns jsonb
  language plpgsql security definer set search_path to ''
as $$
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
revoke all on function public.srt_agenda_batal(text, bigint, text, text) from public;
grant execute on function public.srt_agenda_batal(text, bigint, text, text) to anon;
