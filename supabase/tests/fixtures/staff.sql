-- B03 - Prueba reproducible de pagos, saldo, activación y anulación.
-- Todo ocurre en una transacción con ROLLBACK.
-- Ejecutar después de B01, B02 y B03:
--   psql "$SUPABASE_DB_URL" -f supabase/tests/b03_payments.sql
-- o pegar el contenido en el SQL Editor.

begin;

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at,
  raw_app_meta_data, raw_user_meta_data,
  confirmation_token, recovery_token, email_change_token_new, email_change
)
values
  ('00000000-0000-0000-0000-000000000000', 'd0000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'b03.admin.a@test.local', '$2a$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy', now(), now(), now(), '{"provider":"email","providers":["email"]}', '{"full_name":"Admin B03 A"}', '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', 'd0000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'b03.cashier.a@test.local', '$2a$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy', now(), now(), now(), '{"provider":"email","providers":["email"]}', '{"full_name":"Cashier B03 A"}', '', '', '', ''),
  ('00000000-0000-0000-0000-000000000000', 'd0000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'b03.teacher.a@test.local', '$2a$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy', now(), now(), now(), '{"provider":"email","providers":["email"]}', '{"full_name":"Teacher B03 A"}', '', '', '', '')
on conflict (id) do nothing;

insert into public.academies (id, name) values
  ('55555555-5555-4555-8555-555555555555', 'B03 Academia A')
on conflict (id) do nothing;

insert into public.memberships (academy_id, user_id, role) values
  ('55555555-5555-4555-8555-555555555555', 'd0000000-0000-4000-8000-000000000001', 'admin'),
  ('55555555-5555-4555-8555-555555555555', 'd0000000-0000-4000-8000-000000000002', 'cashier'),
  ('55555555-5555-4555-8555-555555555555', 'd0000000-0000-4000-8000-000000000003', 'teacher')
on conflict (academy_id, user_id) do nothing;

insert into public.cycles (
  id, academy_id, name, start_date, end_date, grade,
  warning_absences, review_absences, late_counts_as_absence
) values (
  '55555555-5555-4555-8555-0000000000c1',
  '55555555-5555-4555-8555-555555555555',
  'Ciclo B03', '2026-11-01', '2027-01-31', '5.º secundaria', 10, 15, true
)
on conflict (id) do nothing;

insert into public.groups (id, academy_id, cycle_id, name, shift, capacity) values
  ('55555555-5555-4555-8555-0000000000a1', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000c1', 'Grupo pago', 'morning', 1),
  ('55555555-5555-4555-8555-0000000000a2', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000c1', 'Grupo lleno pago', 'morning', 1),
  ('55555555-5555-4555-8555-0000000000a3', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000c1', 'Grupo excepción pago', 'afternoon', 1)
on conflict (id) do nothing;

insert into public.students (id, academy_id, full_name) values
  ('55555555-5555-4555-8555-0000000000e1', '55555555-5555-4555-8555-555555555555', 'Alumno pago uno'),
  ('55555555-5555-4555-8555-0000000000e2', '55555555-5555-4555-8555-555555555555', 'Alumno pago dos'),
  ('55555555-5555-4555-8555-0000000000e3', '55555555-5555-4555-8555-555555555555', 'Alumno pago tres'),
  ('55555555-5555-4555-8555-0000000000e4', '55555555-5555-4555-8555-555555555555', 'Alumno pago cuatro')
on conflict (id) do nothing;

insert into public.enrollments (
  id, academy_id, student_id, cycle_id, group_id, status,
  agreed_registration_price, agreed_monthly_price,
  exception_reason, exception_due_date, authorized_by, authorized_at
) values
  ('55555555-5555-4555-8555-0000000000f1', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000e1', '55555555-5555-4555-8555-0000000000c1', '55555555-5555-4555-8555-0000000000a1', 'pending', 200, 200, null, null, null, null),
  ('55555555-5555-4555-8555-0000000000f2', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000e2', '55555555-5555-4555-8555-0000000000c1', '55555555-5555-4555-8555-0000000000a2', 'active', 200, 200, null, null, null, null),
  ('55555555-5555-4555-8555-0000000000f3', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000e3', '55555555-5555-4555-8555-0000000000c1', '55555555-5555-4555-8555-0000000000a2', 'pending', 200, 200, null, null, null, null),
  ('55555555-5555-4555-8555-0000000000f4', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000e4', '55555555-5555-4555-8555-0000000000c1', '55555555-5555-4555-8555-0000000000a3', 'exception', 200, 200, 'Excepción B03', '2026-11-30', 'd0000000-0000-4000-8000-000000000001', now())
on conflict (id) do nothing;

insert into public.charges (id, academy_id, student_id, enrollment_id, type, amount, due_date) values
  ('55555555-5555-4555-8555-0000000000b1', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000e1', '55555555-5555-4555-8555-0000000000f1', 'registration', 200, '2026-11-10'),
  ('55555555-5555-4555-8555-0000000000b2', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000e2', '55555555-5555-4555-8555-0000000000f2', 'registration', 200, '2026-11-10'),
  ('55555555-5555-4555-8555-0000000000b3', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000e3', '55555555-5555-4555-8555-0000000000f3', 'registration', 200, '2026-11-10'),
  ('55555555-5555-4555-8555-0000000000b4', '55555555-5555-4555-8555-555555555555', '55555555-5555-4555-8555-0000000000e4', '55555555-5555-4555-8555-0000000000f4', 'registration', 200, '2026-11-10')
on conflict (id) do nothing;

-- Objetos privados ficticios para validar la obligatoriedad del voucher.
insert into storage.objects (
  id, bucket_id, name, owner, created_at, updated_at, metadata,
  is_delete_marker, is_versioned
) values
  (gen_random_uuid(), 'vouchers', '55555555-5555-4555-8555-555555555555/55555555-5555-4555-8555-0000000000d1/v.png', null, now(), now(), '{}'::jsonb, false, false),
  (gen_random_uuid(), 'vouchers', '55555555-5555-4555-8555-555555555555/55555555-5555-4555-8555-0000000000d2/v.png', null, now(), now(), '{}'::jsonb, false, false),
  (gen_random_uuid(), 'vouchers', '55555555-5555-4555-8555-555555555555/55555555-5555-4555-8555-0000000000d4/v.png', null, now(), now(), '{}'::jsonb, false, false),
  (gen_random_uuid(), 'vouchers', '55555555-5555-4555-8555-555555555555/55555555-5555-4555-8555-0000000000d5/v.png', null, now(), now(), '{}'::jsonb, false, false),
  (gen_random_uuid(), 'vouchers', '55555555-5555-4555-8555-555555555555/55555555-5555-4555-8555-0000000000d6/v.png', null, now(), now(), '{}'::jsonb, false, false),
  (gen_random_uuid(), 'vouchers', '55555555-5555-4555-8555-555555555555/55555555-5555-4555-8555-0000000000d7/v.png', null, now(), now(), '{}'::jsonb, false, false)
on conflict do nothing;
