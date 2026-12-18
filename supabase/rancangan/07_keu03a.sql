-- Rancangan 03a: keuangan inti di Supabase (mesin induk2, IndukDua.gs).
-- Lima tabel: keu_kat (KATEGORI KEUANGAN), keu_tag (TAGIHAN), keu_ker (KERINGANAN TAGIHAN), keu_tf (TAGIHAN TRANSFER),
-- keu_trx (TRANSAKSI). Nama sengaja berbeda dari cermin K1 (keu_tagihan, keu_transaksi, ...) yang tetap berjalan.
-- Kolom angka (jumlah, pajak) numeric NULL = sel kosong. urut = urutan baris di Sheet (tetap saat baris diubah).
-- Aturan: transaksi tidak bisa dihapus; status akhir (Dibatalkan/Ditolak, transfer Diterima/Ditolak) tidak bisa diubah lagi.

create function private.keu_urut() returns trigger
  language plpgsql set search_path to ''
as $$
begin
  if tg_op = 'UPDATE' then new.urut := old.urut;
  else new.urut := coalesce(new.urut, nextval(format('public.%I', tg_table_name || '_urut_seq')::regclass)); end if;
  return new;
end $$;

create table public.keu_kat (
  kode text primary key check (btrim(kode) <> ''),
  nama text not null default '',
  jenis text not null default '' check (jenis in ('', 'Pemasukan', 'Pengeluaran', 'Mutasi')),
  urut bigint
);

create table public.keu_tag (
  id text primary key,
  nama text not null default '',
  kategori text not null default '',
  jumlah numeric check (jumlah >= 0),
  sasaran text not null default '' check (sasaran in ('', 'Semua', 'Program', 'Rombel', 'Siswa')),
  nilai_sasaran text not null default '',
  jatuh_tempo text not null default '',
  keterangan text not null default '',
  tahun text not null default '',
  aktif boolean not null default false,
  dibuat_oleh text not null default '',
  dibuat_pada text not null default '',
  urut bigint
);

create table public.keu_ker (
  id text primary key,
  tagihan text not null references public.keu_tag (id) on update cascade,
  wb text not null default '',
  jumlah numeric check (jumlah >= 0),
  alasan text not null default '',
  dicatat_oleh text not null default '',
  dicatat_pada text not null default '',
  urut bigint
);
create index keu_ker_tagihan on public.keu_ker (tagihan);

create table public.keu_tf (
  id text primary key,
  waktu text not null default '',
  tagihan text not null default '',
  id_wb text not null default '',
  nama text not null default '',
  jumlah numeric check (jumlah >= 0),
  rekening text not null default '',
  bukti text not null default '',
  catatan_siswa text not null default '',
  status text not null default '' check (status in ('', 'Menunggu', 'Diterima', 'Ditolak')),
  diproses_oleh text not null default '',
  diproses_pada text not null default '',
  catatan text not null default '',
  id_transaksi text not null default '',
  urut bigint
);

create table public.keu_trx (
  id text primary key,
  tanggal text not null default '',
  jenis text not null default '' check (jenis in ('', 'Pemasukan', 'Pengeluaran', 'Mutasi')),
  kategori text not null default '',
  wb text not null default '',
  uraian text not null default '',
  jumlah numeric check (jumlah >= 0),
  sumber text not null default '',
  pihak text not null default '',
  bukti text not null default '',
  status text not null default '' check (status in ('', 'Menunggu', 'Disetujui', 'Ditolak', 'Dibatalkan')),
  diputus_oleh text not null default '',
  tgl_putus text not null default '',
  catatan_putus text not null default '',
  tahun text not null default '',
  dicatat_oleh text not null default '',
  dicatat_pada text not null default '',
  tagihan text not null default '',
  akun text not null default '',
  akun_tujuan text not null default '',
  dpp numeric,
  ppn numeric,
  tarif_ppn numeric,
  pph_jenis text not null default '',
  tarif_pph numeric,
  pph numeric,
  induk text not null default '',
  disetor text not null default '',
  ntpn text not null default '',
  pengguna text not null default '',
  urut bigint
);
create index keu_trx_tagihan on public.keu_trx (tagihan) where tagihan <> '';

create sequence public.keu_kat_urut_seq;
create sequence public.keu_tag_urut_seq;
create sequence public.keu_ker_urut_seq;
create sequence public.keu_tf_urut_seq;
create sequence public.keu_trx_urut_seq;
revoke all on sequence public.keu_kat_urut_seq, public.keu_tag_urut_seq, public.keu_ker_urut_seq, public.keu_tf_urut_seq,
  public.keu_trx_urut_seq from anon, authenticated;

alter table public.keu_kat enable row level security;
alter table public.keu_tag enable row level security;
alter table public.keu_ker enable row level security;
alter table public.keu_tf enable row level security;
alter table public.keu_trx enable row level security;
revoke all on public.keu_kat, public.keu_tag, public.keu_ker, public.keu_tf, public.keu_trx from anon, authenticated;

create trigger keu_kat_urut before insert or update on public.keu_kat for each row execute function private.keu_urut();
create trigger keu_tag_urut before insert or update on public.keu_tag for each row execute function private.keu_urut();
create trigger keu_ker_urut before insert or update on public.keu_ker for each row execute function private.keu_urut();
create trigger keu_tf_urut before insert or update on public.keu_tf for each row execute function private.keu_urut();
create trigger keu_trx_urut before insert or update on public.keu_trx for each row execute function private.keu_urut();

-- Penjaga: transaksi tidak dihapus; status akhir tidak berubah lagi (dua petugas memutus pengajuan yang sama -> yang kedua ditolak).
create function private.keu_trx_jaga() returns trigger
  language plpgsql set search_path to ''
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Transaksi tidak bisa dihapus; batalkan saja.' using errcode = 'P0001';
  end if;
  if old.status in ('Dibatalkan', 'Ditolak') and new.status is distinct from old.status then
    raise exception 'Transaksi % sudah %.', old.id, old.status using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger keu_trx_jaga before update or delete on public.keu_trx for each row execute function private.keu_trx_jaga();

create function private.keu_tf_jaga() returns trigger
  language plpgsql set search_path to ''
as $$
begin
  if old.status in ('Diterima', 'Ditolak') and new.status is distinct from old.status then
    raise exception 'Pengajuan transfer % sudah %.', old.id, old.status using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger keu_tf_jaga before update on public.keu_tf for each row execute function private.keu_tf_jaga();
-- Satu pengajuan Menunggu per siswa per tagihan (kiriman ganda bersamaan -> yang kedua ditolak utuh). Migrasi rancangan03a_keu_tf_menunggu.
create unique index keu_tf_menunggu on public.keu_tf (id_wb, tagihan) where status = 'Menunggu' and id_wb <> '' and tagihan <> '';

create trigger keu_kat_jejak after insert or update or delete on public.keu_kat for each row execute function private.induk2_jejak('kode');
create trigger keu_tag_jejak after insert or update or delete on public.keu_tag for each row execute function private.induk2_jejak('id');
create trigger keu_ker_jejak after insert or update or delete on public.keu_ker for each row execute function private.induk2_jejak('id');
create trigger keu_tf_jejak after insert or update or delete on public.keu_tf for each row execute function private.induk2_jejak('id');
create trigger keu_trx_jejak after insert or update or delete on public.keu_trx for each row execute function private.induk2_jejak('id');

create or replace function private.induk2_tabel(p text, out tabel text, out kunci text)
  language sql immutable set search_path to ''
as $$
  select x.t, x.k from (values ('program', 'program', 'kode'), ('tutor', 'tutor', 'id'), ('mapel', 'mapel', 'kode'),
    ('rombel', 'rombel', 'id'), ('enroll', 'enroll_mapel', 'id'),
    ('unit', 'unit_belajar', 'id'), ('ruang', 'ruang_belajar', 'kode'), ('pengaturan', 'pengaturan', 'id'),
    ('pengguna', 'pengguna', 'id'), ('peran', 'peran', 'id'), ('izin', 'izin_peran', 'id'), ('tugas', 'tugas_tambahan', 'id'),
    ('kat', 'keu_kat', 'kode'), ('tag', 'keu_tag', 'id'), ('ker', 'keu_ker', 'id'), ('tf', 'keu_tf', 'id'), ('trx', 'keu_trx', 'id')) x(n, t, k) where x.n = p
$$;

create or replace function private.induk2_urut() returns text[]
  language sql immutable set search_path to ''
as $$ select array['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas',
  'kat', 'tag', 'ker', 'tf', 'trx'] $$;

create or replace function private.induk2_pesan(p_state text, p_constraint text, p_pesan text) returns text
  language sql immutable set search_path to ''
as $$
  select case
    when p_state = '23503' and p_pesan like 'update or delete on table%' then 'Data masih dipakai di tabel lain; nonaktifkan saja.'
    when p_state = '23503' and p_constraint like 'keu_ker%' then 'Tagihan tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%program%' then 'Program tidak ditemukan.'
    when p_state = '23503' and p_constraint like 'tugas_tambahan%' then 'Pengguna tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%tutor%' then 'Tutor tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%rombel%' then 'Rombel tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%mapel%' then 'Mapel tidak ditemukan.'
    when p_state = '23503' and p_constraint like '%unit%' then 'Unit belajar tidak ditemukan.'
    when p_state = '23505' and p_constraint = 'keu_tf_menunggu' then 'Pembayaran untuk tagihan ini sudah dikonfirmasi dan sedang menunggu pemeriksaan bendahara. Tagihan dapat dibuka lagi setelah pemeriksaan selesai.'
    when p_state = '23505' and p_constraint = 'enroll_mapel_aktif_unik' then 'Mapel ini sudah aktif di rombel tersebut.'
    when p_state = '23505' and p_constraint = 'unit_belajar_utama' then 'Hanya boleh satu unit utama.'
    when p_state = '23505' and p_constraint = 'pengaturan_satu' then 'Pengaturan lembaga hanya satu baris.'
    when p_state = '23505' and p_constraint = 'pengguna_nama_aktif' then 'Sudah ada pengguna aktif dengan nama yang sama. Beri pembeda (mis. tambah inisial).'
    when p_state = '23505' then 'Kode/ID sudah dipakai.'
    when p_state = '23514' and p_constraint like 'keu_%_jumlah_check' then 'Jumlah tidak boleh negatif.'
    when p_state = '23514' and p_constraint like 'keu_%_jenis_check' then 'Jenis tidak sah (Pemasukan, Pengeluaran, atau Mutasi).'
    when p_state = '23514' and p_constraint like 'keu_%_status_check' then 'Status tidak sah.'
    when p_state = '23514' and p_constraint like 'keu_tag_sasaran%' then 'Sasaran harus Semua, Program, Rombel, atau Siswa.'
    when p_state = '23514' and p_constraint like '%semester%' then 'Semester harus Ganjil atau Genap.'
    when p_state = '23514' and p_constraint like '%tahun_pelajaran%' then 'Tahun pelajaran harus seperti 2026/2027.'
    when p_state = '23514' and p_constraint like '%jam_%' then 'Jam harus seperti 09:00.'
    when p_state = '23514' and p_constraint like '%kode_hash%' then 'Kode akses hanya boleh disimpan sebagai hash.'
    when p_state = '23514' and p_constraint like 'pengguna_status%' then 'Status harus Aktif atau Nonaktif.'
    when p_state = '23514' and p_constraint = 'peran_bukan_bawaan' then 'Nama itu sudah dipakai peran bawaan.'
    when p_state = '23514' and p_constraint like 'peran_dasar%' then 'Pilih peran dasar.'
    when p_state = '23514' and p_constraint like 'izin_peran_peran%' then 'Peran Admin selalu penuh dan tidak dapat diubah.'
    when p_state = '23514' and p_constraint like 'izin_peran_tingkat%' then 'Tingkat izin harus tidak, lihat, atau ubah.'
    when p_state = '23514' and p_constraint like '%_kunci' then 'Kunci data tidak sesuai isinya (' || p_constraint || ').'
    when p_state = '23514' then 'Isian wajib kosong atau tidak sah (' || coalesce(p_constraint, '') || ').'
    when p_state = '23502' then 'Isian wajib kosong.'
    when p_state = '22P02' then 'Isian angka tidak sah.'
    else p_pesan end
$$;

-- p_jenis: hanya jenis ini (Apps Script memuat data induk dan keuangan terpisah). NULL = semua.
drop function public.induk2_semua(text);
create function public.induk2_semua(p_rahasia text, p_jenis text[] default null) returns jsonb
  language plpgsql stable security definer set search_path to ''
as $$
declare hasil jsonb; n text; t record; v jsonb;
begin
  if not private.rahasia_sah(p_rahasia) then raise exception 'tidak diizinkan' using errcode = '42501'; end if;
  hasil := jsonb_build_object('sumber', case when private.induk2_utama() then 'supabase' else 'sheet' end,
    'utama', to_jsonb(private.induk2_utama_daftar()));
  foreach n in array private.induk2_urut() loop
    if p_jenis is not null and not (n = any (p_jenis)) then continue; end if;
    select * into t from private.induk2_tabel(n);
    execute format('select coalesce(jsonb_agg(to_jsonb(x) order by %s), ''[]'') from public.%I x',
      case when n = 'pengguna' then 'x.dibuat, x.id' when t.tabel like 'keu\_%' then 'x.urut, x.' || t.kunci else 'x.' || t.kunci end, t.tabel) into v;
    hasil := hasil || jsonb_build_object(n, v);
  end loop;
  return hasil;
end $$;
revoke all on function public.induk2_semua(text, text[]) from public;
grant execute on function public.induk2_semua(text, text[]) to anon, authenticated;
