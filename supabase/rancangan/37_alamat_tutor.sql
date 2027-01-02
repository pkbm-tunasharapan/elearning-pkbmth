-- v1.213.0: alamat tutor di Data Induk. Dipasang 2 Jan 2027 (migrasi alamat_tutor_37).
alter table public.tutor add column if not exists alamat text not null default '';
