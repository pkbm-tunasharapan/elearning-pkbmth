-- Rancangan 03b: keuangan lanjutan di Supabase (mesin induk2, IndukDua.gs). Lanjutan 07_keu03a.sql.
-- Sembilan tabel: keu_hon (REKAP HONOR), keu_hon_bayar (PEMBAYARAN HONOR), keu_slip (SLIP HONOR), keu_kw (KWITANSI),
-- keu_va (VA CUSTOM), keu_gw (GATEWAY ORDER), keu_aqr (AKTIVASI QR), keu_bs (BIAYA STANDAR, kunci turunan),
-- keu_dis (DISPENSASI BAYAR UJIAN).
-- Nomor kwitansi/slip: keu_nomor (awalan -> nomor terakhir) dinaikkan pemicu dan TIDAK ikut terarsip, sehingga nomor
-- per tahun tidak mulai lagi dari 1 setelah arsip semester. Nomor yang sudah dipakai transaksi/rekap lain ditolak
-- (dua petugas mencetak bersamaan -> yang kedua ditolak utuh dan cukup mencetak lagi).
-- Pesanan gateway yang sudah Lunas tidak bisa berubah status / ID transaksinya (catat ganda ditolak utuh).

create table public.keu_hon (
  id text primary key,
  bulan text not null default '',
  tutor text not null default '',
  jumlah_hadir numeric,
  honor_per_hadir text not null default '',
  total numeric,
  status text not null default '',
  catatan text not null default '',
  dibuat_oleh text not null default '',
  dibuat_pada text not null default '',
  urut bigint
);

create table public.keu_hon_bayar (
  id text primary key,
  rekap text not null default '',
  tanggal text not null default '',
  jumlah numeric check (jumlah >= 0),
  metode text not null default '',
  rekening text not null default '',
  bukti text not null default '',
  catatan text not null default '',
  id_transaksi text not null default '',
  dibayar_oleh text not null default '',
  dicatat_pada text not null default '',
  sumber text not null default '',
  dibatalkan text not null default '',
  urut bigint
);
create index keu_hon_bayar_rekap on public.keu_hon_bayar (rekap);

create table public.keu_slip (
  nomor text primary key check (btrim(nomor) <> ''),
  id_rekap text not null default '',
  kode text not null default '',
  tutor text not null default '',
  bulan text not null default '',
  bersih numeric,
  bendahara text not null default '',
  diterbitkan_pada text not null default '',
  cetak_oleh text not null default '',
  cetak_pada text not null default '',
  keperluan text not null default '',
  jumlah_cetak numeric,
  urut bigint
);
create unique index keu_slip_id_rekap on public.keu_slip (id_rekap) where id_rekap <> '';
create unique index keu_slip_kode on public.keu_slip (kode) where kode <> '';

create table public.keu_kw (
  nomor text primary key check (btrim(nomor) <> ''),
  id_transaksi text not null default '',
  kode text not null default '',
  jenis text not null default '',
  jumlah numeric,
  dibuat_pada text not null default '',
  cetak_oleh text not null default '',
  jabatan text not null default '',
  cetak_pada text not null default '',
  jumlah_cetak numeric,
  penerbit text not null default '',
  jabatan_penerbit text not null default '',
  urut bigint
);
create unique index keu_kw_id_transaksi on public.keu_kw (id_transaksi) where id_transaksi <> '';
create unique index keu_kw_kode on public.keu_kw (kode) where kode <> '';

create table public.keu_va (
  id text primary key,
  dibuat_pada text not null default '',
  kategori text not null default '',
  pembayar text not null default '',
  id_wb text not null default '',
  hp text not null default '',
  pokok numeric check (pokok >= 0),
  keterangan text not null default '',
  catatan text not null default '',
  id_tagihan text not null default '',
  invoice text not null default '',
  status text not null default '',
  id_transaksi text not null default '',
  dibayar_pada text not null default '',
  dibuat_oleh text not null default '',
  urut bigint
);

create table public.keu_gw (
  invoice text primary key check (btrim(invoice) <> ''),
  waktu text not null default '',
  jenis text not null default '',
  ref text not null default '',
  id_wb text not null default '',
  nama text not null default '',
  uraian text not null default '',
  jumlah numeric check (jumlah >= 0),
  status text not null default '',
  url text not null default '',
  kadaluarsa text not null default '',
  kanal text not null default '',
  dibayar_pada text not null default '',
  id_transaksi text not null default '',
  catatan text not null default '',
  penyedia text not null default '',
  dibuat_oleh text not null default '',
  pokok numeric check (pokok >= 0),
  biaya_admin numeric check (biaya_admin >= 0),
  metode text not null default '',
  info_bayar text not null default '',
  urut bigint
);

create table public.keu_aqr (
  id_wb text primary key check (btrim(id_wb) <> ''),
  nama text not null default '',
  qr_aktif boolean not null default false,
  cara text not null default '',
  id_transaksi text not null default '',
  diaktifkan_oleh text not null default '',
  diaktifkan_pada text not null default '',
  laporan_fo text not null default '',
  laporan_oleh text not null default '',
  laporan_pada text not null default '',
  urut bigint
);

-- Kunci turunan: JENIS|KUNCI (jenis UJIAN) atau JENIS|ID WB (LAMA/DAF/DIK, kolom KUNCI kosong).
create table public.keu_bs (
  id text primary key,
  kunci text not null default '',
  jenis text not null default '' check (btrim(jenis) <> ''),
  id_wb text not null default '',
  id_tagihan text not null default '',
  jumlah numeric,
  waktu text not null default '',
  keterangan text not null default '',
  urut bigint,
  constraint keu_bs_kunci check (id = jenis || '|' || case when kunci <> '' then kunci else id_wb end)
);

create table public.keu_dis (
  id text primary key,
  masa text not null default '',
  wb text not null default '',
  nama_wb text not null default '',
  alasan text not null default '',
  diberi_oleh text not null default '',
  diberi_pada text not null default '',
  aktif boolean not null default false,
  urut bigint
);

create sequence public.keu_hon_urut_seq;
create sequence public.keu_hon_bayar_urut_seq;
create sequence public.keu_slip_urut_seq;
create sequence public.keu_kw_urut_seq;
create sequence public.keu_va_urut_seq;
create sequence public.keu_gw_urut_seq;
create sequence public.keu_aqr_urut_seq;
create sequence public.keu_bs_urut_seq;
create sequence public.keu_dis_urut_seq;
revoke all on sequence public.keu_hon_urut_seq, public.keu_hon_bayar_urut_seq, public.keu_slip_urut_seq, public.keu_kw_urut_seq,
  public.keu_va_urut_seq, public.keu_gw_urut_seq, public.keu_aqr_urut_seq, public.keu_bs_urut_seq, public.keu_dis_urut_seq from anon, authenticated;

-- Nomor terakhir per awalan ("KW-M/2026", "KW-K/2026", "SH/2026"). Tidak ikut terarsip.
create table public.keu_nomor (
  awalan text primary key,
  terakhir integer not null default 0,
  diubah timestamptz not null default now()
);

alter table public.keu_hon enable row level security;
alter table public.keu_hon_bayar enable row level security;
alter table public.keu_slip enable row level security;
alter table public.keu_kw enable row level security;
alter table public.keu_va enable row level security;
alter table public.keu_gw enable row level security;
alter table public.keu_aqr enable row level security;
alter table public.keu_bs enable row level security;
alter table public.keu_dis enable row level security;
alter table public.keu_nomor enable row level security;
revoke all on public.keu_hon, public.keu_hon_bayar, public.keu_slip, public.keu_kw, public.keu_va, public.keu_gw, public.keu_aqr,
  public.keu_bs, public.keu_dis, public.keu_nomor from anon, authenticated;

create trigger keu_hon_urut before insert or update on public.keu_hon for each row execute function private.keu_urut();
create trigger keu_hon_bayar_urut before insert or update on public.keu_hon_bayar for each row execute function private.keu_urut();
create trigger keu_slip_urut before insert or update on public.keu_slip for each row execute function private.keu_urut();
create trigger keu_kw_urut before insert or update on public.keu_kw for each row execute function private.keu_urut();
create trigger keu_va_urut before insert or update on public.keu_va for each row execute function private.keu_urut();
create trigger keu_gw_urut before insert or update on public.keu_gw for each row execute function private.keu_urut();
create trigger keu_aqr_urut before insert or update on public.keu_aqr for each row execute function private.keu_urut();
create trigger keu_bs_urut before insert or update on public.keu_bs for each row execute function private.keu_urut();
create trigger keu_dis_urut before insert or update on public.keu_dis for each row execute function private.keu_urut();

-- Nomor kwitansi/slip: nomor yang sudah terbit untuk transaksi/rekap lain tidak bisa ditimpa (induk2_simpan = upsert).
create function private.keu_nomor_jaga() returns trigger
  language plpgsql set search_path to ''
as $$
declare v_lama text; v_baru text; v_jenis text;
begin
  if tg_table_name = 'keu_kw' then
    v_lama := old.id_transaksi; v_baru := new.id_transaksi; v_jenis := 'Kwitansi';
  else
    v_lama := old.id_rekap; v_baru := new.id_rekap; v_jenis := 'Slip honor';
  end if;
  if (v_lama <> '' and v_baru is distinct from v_lama) or (old.kode <> '' and new.kode is distinct from old.kode) then
    raise exception '% nomor % sudah dipakai. Cetak lagi untuk mendapat nomor baru.', v_jenis, old.nomor using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger keu_kw_jaga before update on public.keu_kw for each row execute function private.keu_nomor_jaga();
create trigger keu_slip_jaga before update on public.keu_slip for each row execute function private.keu_nomor_jaga();

create function private.keu_nomor_catat() returns trigger
  language plpgsql set search_path to ''
as $$
declare m text[];
begin
  m := regexp_match(new.nomor, '^(.+)/(\d{1,9})$');
  if m is not null then
    insert into public.keu_nomor (awalan, terakhir) values (m[1], m[2]::integer)
      on conflict (awalan) do update set terakhir = greatest(public.keu_nomor.terakhir, excluded.terakhir), diubah = now()
      where public.keu_nomor.terakhir < excluded.terakhir;
  end if;
  return null;
end $$;
create trigger keu_kw_nomor after insert or update of nomor on public.keu_kw for each row execute function private.keu_nomor_catat();
create trigger keu_slip_nomor after insert or update of nomor on public.keu_slip for each row execute function private.keu_nomor_catat();

-- Pesanan gateway Lunas: status dan ID transaksinya tetap (dua notifikasi bersamaan -> yang kedua ditolak utuh).
create function private.keu_gw_jaga() returns trigger
  language plpgsql set search_path to ''
as $$
begin
  if old.status = 'Lunas' and (new.status is distinct from old.status
      or (old.id_transaksi <> '' and new.id_transaksi is distinct from old.id_transaksi)) then
    raise exception 'Pesanan % sudah lunas.', old.invoice using errcode = 'P0001';
  end if;
  return new;
end $$;
create trigger keu_gw_jaga before update on public.keu_gw for each row execute function private.keu_gw_jaga();

create trigger keu_hon_jejak after insert or update or delete on public.keu_hon for each row execute function private.induk2_jejak('id');
create trigger keu_hon_bayar_jejak after insert or update or delete on public.keu_hon_bayar for each row execute function private.induk2_jejak('id');
create trigger keu_slip_jejak after insert or update or delete on public.keu_slip for each row execute function private.induk2_jejak('nomor');
create trigger keu_kw_jejak after insert or update or delete on public.keu_kw for each row execute function private.induk2_jejak('nomor');
create trigger keu_va_jejak after insert or update or delete on public.keu_va for each row execute function private.induk2_jejak('id');
create trigger keu_gw_jejak after insert or update or delete on public.keu_gw for each row execute function private.induk2_jejak('invoice');
create trigger keu_aqr_jejak after insert or update or delete on public.keu_aqr for each row execute function private.induk2_jejak('id_wb');
create trigger keu_bs_jejak after insert or update or delete on public.keu_bs for each row execute function private.induk2_jejak('id');
create trigger keu_dis_jejak after insert or update or delete on public.keu_dis for each row execute function private.induk2_jejak('id');

create or replace function private.induk2_tabel(p text, out tabel text, out kunci text)
  language sql immutable set search_path to ''
as $$
  select x.t, x.k from (values ('program', 'program', 'kode'), ('tutor', 'tutor', 'id'), ('mapel', 'mapel', 'kode'),
    ('rombel', 'rombel', 'id'), ('enroll', 'enroll_mapel', 'id'),
    ('unit', 'unit_belajar', 'id'), ('ruang', 'ruang_belajar', 'kode'), ('pengaturan', 'pengaturan', 'id'),
    ('pengguna', 'pengguna', 'id'), ('peran', 'peran', 'id'), ('izin', 'izin_peran', 'id'), ('tugas', 'tugas_tambahan', 'id'),
    ('kat', 'keu_kat', 'kode'), ('tag', 'keu_tag', 'id'), ('ker', 'keu_ker', 'id'), ('tf', 'keu_tf', 'id'), ('trx', 'keu_trx', 'id'),
    ('hon', 'keu_hon', 'id'), ('hbyr', 'keu_hon_bayar', 'id'), ('slip', 'keu_slip', 'nomor'), ('kw', 'keu_kw', 'nomor'),
    ('va', 'keu_va', 'id'), ('gw', 'keu_gw', 'invoice'), ('aqr', 'keu_aqr', 'id_wb'), ('bs', 'keu_bs', 'id'), ('dis', 'keu_dis', 'id')) x(n, t, k)
  where x.n = p
$$;

create or replace function private.induk2_urut() returns text[]
  language sql immutable set search_path to ''
as $$ select array['program', 'tutor', 'mapel', 'rombel', 'enroll', 'unit', 'ruang', 'pengaturan', 'pengguna', 'peran', 'izin', 'tugas',
  'kat', 'tag', 'ker', 'tf', 'trx', 'hon', 'hbyr', 'slip', 'kw', 'va', 'gw', 'aqr', 'bs', 'dis'] $$;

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
    when p_state = '23505' and p_constraint = 'keu_kw_id_transaksi' then 'Kwitansi untuk transaksi ini sudah terbit. Cetak lagi.'
    when p_state = '23505' and p_constraint = 'keu_slip_id_rekap' then 'Slip untuk rekap honor ini sudah terbit. Unduh lagi.'
    when p_state = '23505' and p_constraint in ('keu_kw_kode', 'keu_slip_kode') then 'Kode verifikasi kembar. Cetak lagi.'
    when p_state = '23505' and p_constraint = 'enroll_mapel_aktif_unik' then 'Mapel ini sudah aktif di rombel tersebut.'
    when p_state = '23505' and p_constraint = 'unit_belajar_utama' then 'Hanya boleh satu unit utama.'
    when p_state = '23505' and p_constraint = 'pengaturan_satu' then 'Pengaturan lembaga hanya satu baris.'
    when p_state = '23505' and p_constraint = 'pengguna_nama_aktif' then 'Sudah ada pengguna aktif dengan nama yang sama. Beri pembeda (mis. tambah inisial).'
    when p_state = '23505' then 'Kode/ID sudah dipakai.'
    when p_state = '23514' and p_constraint like 'keu_%_jumlah_check' then 'Jumlah tidak boleh negatif.'
    when p_state = '23514' and p_constraint like 'keu_%_pokok_check' then 'Jumlah tidak boleh negatif.'
    when p_state = '23514' and p_constraint like 'keu_%_biaya_admin_check' then 'Biaya admin tidak boleh negatif.'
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

-- Tambahan 03b: '_nomor' = {awalan: nomor terakhir} bila kwitansi/slip ikut diminta (Apps Script memakainya untuk nomor baru).
create or replace function public.induk2_semua(p_rahasia text, p_jenis text[] default null) returns jsonb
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
  if p_jenis is null or 'kw' = any (p_jenis) or 'slip' = any (p_jenis) then
    hasil := hasil || jsonb_build_object('_nomor', (select coalesce(jsonb_object_agg(awalan, terakhir), '{}') from public.keu_nomor));
  end if;
  return hasil;
end $$;
