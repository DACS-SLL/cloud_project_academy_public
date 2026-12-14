#!/usr/bin/env bash
set -Eeuo pipefail

# Q01 - Concurrencia acotada de cupos y pagos.
# Solo contra una base PostgreSQL local descartable con B01/B02/B03 aplicadas.
# Uso:
#   Q01_DB_URL=postgresql://postgres@localhost:55432/q01test \
#     bash scripts/verify-q01-concurrency.sh

DB_URL="${Q01_DB_URL:-}"
if [[ -z "$DB_URL" ]]; then
  echo "ERROR: define Q01_DB_URL apuntando a una base local descartable." >&2
  exit 2
fi

case "$DB_URL" in
  postgresql://*|postgres://*) ;;
  *)
    echo "ERROR: Q01_DB_URL debe usar un esquema postgresql:// o postgres://." >&2
    exit 2
    ;;
esac

# Los scripts no necesitan parámetros de consulta. Se rechazan todos para
# evitar variantes codificadas de host/hostaddr u otras opciones de libpq.
if [[ "$DB_URL" == *\?* ]]; then
  echo "ERROR: Q01_DB_URL no puede incluir parámetros de consulta (?)." >&2
  exit 2
fi

if [[ -n "${PGHOSTADDR:-}" ]]; then
  echo "ERROR: PGHOSTADDR no debe estar definido; la prueba exige conexión local por URL." >&2
  exit 2
fi

if [[ -n "${PGSERVICE:-}" || -n "${PGSERVICEFILE:-}" ]]; then
  echo "ERROR: PGSERVICE y PGSERVICEFILE no deben estar definidos; pueden desviar el host efectivo." >&2
  exit 2
fi

authority="${DB_URL#*://}"
authority="${authority%%[/?#]*}"
if [[ "$authority" == *@* ]]; then
  authority="${authority##*@}"
fi
if [[ "$authority" == \[*\]* ]]; then
  host="${authority#\[}"
  host="${host%%\]*}"
else
  host="${authority%%:*}"
fi

case "$host" in
  localhost|127.0.0.1|::1) ;;
  *)
    echo "ERROR: Q01_DB_URL debe apuntar al host local (localhost, 127.0.0.1 o ::1); host detectado: ${host:-<vacío>}." >&2
    exit 2
    ;;
esac

if [[ "${Q01_ALLOW_DISPOSABLE:-}" != "1" ]]; then
  echo "ERROR: define Q01_ALLOW_DISPOSABLE=1 para confirmar que la base es descartable." >&2
  exit 2
fi

EXPECTED_DB="${Q01_EXPECTED_DB:-}"
if [[ -z "$EXPECTED_DB" ]]; then
  echo "ERROR: define Q01_EXPECTED_DB con el nombre exacto de la base descartable." >&2
  exit 2
fi

if ! command -v psql >/dev/null 2>&1; then
  echo "ERROR: psql no está disponible en el PATH." >&2
  exit 2
fi

readonly ACADEMY='f0200000-0000-4000-8000-000000000100'
readonly ADMIN='f0200000-0000-4000-8000-000000000001'
readonly CYCLE='f0200000-0000-4000-8000-000000000110'
readonly GROUP_CUPO='f0200000-0000-4000-8000-000000000120'
readonly GROUP_IDEM='f0200000-0000-4000-8000-000000000121'
readonly GROUP_OVER='f0200000-0000-4000-8000-000000000122'
readonly STUDENT_CUPO1='f0200000-0000-4000-8000-000000000160'
readonly STUDENT_CUPO2='f0200000-0000-4000-8000-000000000161'
readonly STUDENT_IDEM='f0200000-0000-4000-8000-000000000162'
readonly STUDENT_OVER='f0200000-0000-4000-8000-000000000163'
readonly ENROLL_CUPO1='f0200000-0000-4000-8000-000000000170'
readonly ENROLL_CUPO2='f0200000-0000-4000-8000-000000000171'
readonly ENROLL_IDEM='f0200000-0000-4000-8000-000000000172'
readonly ENROLL_OVER='f0200000-0000-4000-8000-000000000173'
readonly CHARGE_CUPO1='f0200000-0000-4000-8000-000000000180'
readonly CHARGE_CUPO2='f0200000-0000-4000-8000-000000000181'
readonly CHARGE_IDEM='f0200000-0000-4000-8000-000000000182'
readonly CHARGE_OVER='f0200000-0000-4000-8000-000000000183'
readonly PAYMENT_CUPO1='f0200000-0000-4000-8000-000000000190'
readonly PAYMENT_CUPO2='f0200000-0000-4000-8000-000000000191'
readonly PAYMENT_IDEM='f0200000-0000-4000-8000-000000000192'
readonly PAYMENT_OVER1='f0200000-0000-4000-8000-000000000193'
readonly PAYMENT_OVER2='f0200000-0000-4000-8000-000000000194'
readonly VOUCHER_CUPO1='f0200000-0000-4000-8000-0000000001a0'
readonly VOUCHER_CUPO2='f0200000-0000-4000-8000-0000000001a1'
readonly VOUCHER_IDEM='f0200000-0000-4000-8000-0000000001a2'
readonly VOUCHER_OVER1='f0200000-0000-4000-8000-0000000001a3'
readonly VOUCHER_OVER2='f0200000-0000-4000-8000-0000000001a4'

psql_q01() {
  psql "$DB_URL" -X -v ON_ERROR_STOP=1 "$@"
}

ACTUAL_DB="$(psql_q01 -Atc 'select current_database()')"
if [[ "$ACTUAL_DB" != "$EXPECTED_DB" ]]; then
  echo "ERROR: la base conectada es '$ACTUAL_DB' y Q01_EXPECTED_DB es '$EXPECTED_DB'." >&2
  exit 2
fi

if [[ "$(psql_q01 -Atc "select coalesce(inet_server_addr() in ('127.0.0.1'::inet, '::1'::inet), false)")" != "t" ]]; then
  echo "ERROR: el servidor conectado no informa una dirección loopback; se aborta antes de limpiar o escribir." >&2
  exit 2
fi

# Preflight: exige migraciones B01/B02/B03 antes de borrar o escribir.
if [[ "$(psql_q01 -Atc "select to_regclass('auth.users') is not null and to_regclass('storage.objects') is not null and to_regprocedure('public.register_payment(uuid,uuid,uuid,numeric,date,text,text,text)') is not null")" != "t" ]]; then
  echo "ERROR: faltan migraciones B01/B02/B03 o el esquema local requerido." >&2
  exit 2
fi

TEMP_DIR="$(mktemp -d)"
START_SECONDS=$SECONDS

cleanup() {
  psql_q01 >/dev/null <<'SQL'
delete from public.payments
where academy_id = 'f0200000-0000-4000-8000-000000000100';

delete from public.charges
where academy_id = 'f0200000-0000-4000-8000-000000000100';

delete from public.enrollments
where academy_id = 'f0200000-0000-4000-8000-000000000100';

delete from public.students
where academy_id = 'f0200000-0000-4000-8000-000000000100';

delete from public.groups
where academy_id = 'f0200000-0000-4000-8000-000000000100';

delete from public.cycles
where academy_id = 'f0200000-0000-4000-8000-000000000100';

delete from public.memberships
where academy_id = 'f0200000-0000-4000-8000-000000000100';

delete from public.academies
where id = 'f0200000-0000-4000-8000-000000000100';

delete from auth.users
where id = 'f0200000-0000-4000-8000-000000000001';

delete from storage.objects
where bucket_id = 'vouchers'
  and name like 'f0200000-0000-4000-8000-000000000100/%';
SQL
}

cleanup_on_exit() {
  local status=$?
  if ! cleanup; then
    echo "WARN: falló la limpieza de fixtures Q01." >&2
    status=1
  fi
  rm -rf "$TEMP_DIR"
  exit "$status"
}
trap cleanup_on_exit EXIT

if ! cleanup; then
  echo "ERROR: no se pudo limpiar fixtures previos de Q01; se aborta sin escribir." >&2
  exit 1
fi

# Fixtures: una vacante para dos pagos, un cargo para idempotencia y otro para sobrepago.
psql_q01 <<'SQL'
begin;

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at,
  raw_app_meta_data, raw_user_meta_data,
  confirmation_token, recovery_token, email_change_token_new, email_change
) values (
  '00000000-0000-0000-0000-000000000000',
  'f0200000-0000-4000-8000-000000000001',
  'authenticated', 'authenticated', 'q01.concurrency.admin@test.local', 'x',
  now(), now(), now(),
  '{"provider":"email","providers":["email"]}',
  '{"full_name":"Admin Q01 Concurrencia"}',
  '', '', '', ''
);

insert into public.academies (id, name)
values ('f0200000-0000-4000-8000-000000000100', 'Q01 concurrencia local');

insert into public.memberships (academy_id, user_id, role)
values ('f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000001', 'admin');

insert into public.cycles (
  id, academy_id, name, start_date, end_date, grade,
  warning_absences, review_absences, late_counts_as_absence
) values (
  'f0200000-0000-4000-8000-000000000110',
  'f0200000-0000-4000-8000-000000000100',
  'Ciclo Q01 concurrencia', '2026-11-01', '2027-01-31', '5.º secundaria', 10, 15, true
);

insert into public.groups (id, academy_id, cycle_id, name, shift, capacity) values
  ('f0200000-0000-4000-8000-000000000120', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000110', 'Q01 última vacante', 'morning', 1),
  ('f0200000-0000-4000-8000-000000000121', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000110', 'Q01 idempotencia', 'morning', 5),
  ('f0200000-0000-4000-8000-000000000122', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000110', 'Q01 sobrepago', 'morning', 5);

insert into public.students (id, academy_id, full_name) values
  ('f0200000-0000-4000-8000-000000000160', 'f0200000-0000-4000-8000-000000000100', 'Alumno Q01 cupo 1'),
  ('f0200000-0000-4000-8000-000000000161', 'f0200000-0000-4000-8000-000000000100', 'Alumno Q01 cupo 2'),
  ('f0200000-0000-4000-8000-000000000162', 'f0200000-0000-4000-8000-000000000100', 'Alumno Q01 idempotencia'),
  ('f0200000-0000-4000-8000-000000000163', 'f0200000-0000-4000-8000-000000000100', 'Alumno Q01 sobrepago');

insert into public.enrollments (
  id, academy_id, student_id, cycle_id, group_id, status,
  agreed_registration_price, agreed_monthly_price, created_by
) values
  ('f0200000-0000-4000-8000-000000000170', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000160', 'f0200000-0000-4000-8000-000000000110', 'f0200000-0000-4000-8000-000000000120', 'pending', 100, 50, 'f0200000-0000-4000-8000-000000000001'),
  ('f0200000-0000-4000-8000-000000000171', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000161', 'f0200000-0000-4000-8000-000000000110', 'f0200000-0000-4000-8000-000000000120', 'pending', 100, 50, 'f0200000-0000-4000-8000-000000000001'),
  ('f0200000-0000-4000-8000-000000000172', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000162', 'f0200000-0000-4000-8000-000000000110', 'f0200000-0000-4000-8000-000000000121', 'pending', 100, 50, 'f0200000-0000-4000-8000-000000000001'),
  ('f0200000-0000-4000-8000-000000000173', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000163', 'f0200000-0000-4000-8000-000000000110', 'f0200000-0000-4000-8000-000000000122', 'pending', 100, 50, 'f0200000-0000-4000-8000-000000000001');

insert into public.charges (
  id, academy_id, student_id, enrollment_id, type, amount, due_date
) values
  ('f0200000-0000-4000-8000-000000000180', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000160', 'f0200000-0000-4000-8000-000000000170', 'registration', 100, '2026-12-31'),
  ('f0200000-0000-4000-8000-000000000181', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000161', 'f0200000-0000-4000-8000-000000000171', 'registration', 100, '2026-12-31'),
  ('f0200000-0000-4000-8000-000000000182', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000162', 'f0200000-0000-4000-8000-000000000172', 'registration', 100, '2026-12-31'),
  ('f0200000-0000-4000-8000-000000000183', 'f0200000-0000-4000-8000-000000000100', 'f0200000-0000-4000-8000-000000000163', 'f0200000-0000-4000-8000-000000000173', 'registration', 100, '2026-12-31');

insert into storage.objects (
  id, bucket_id, name, owner, created_at, updated_at, metadata,
  is_delete_marker, is_versioned
) values
  ('f0200000-0000-4000-8000-0000000001a0', 'vouchers', 'f0200000-0000-4000-8000-000000000100/f0200000-0000-4000-8000-000000000190/v.png', null, now(), now(), '{}'::jsonb, false, false),
  ('f0200000-0000-4000-8000-0000000001a1', 'vouchers', 'f0200000-0000-4000-8000-000000000100/f0200000-0000-4000-8000-000000000191/v.png', null, now(), now(), '{}'::jsonb, false, false),
  ('f0200000-0000-4000-8000-0000000001a2', 'vouchers', 'f0200000-0000-4000-8000-000000000100/f0200000-0000-4000-8000-000000000192/v.png', null, now(), now(), '{}'::jsonb, false, false),
  ('f0200000-0000-4000-8000-0000000001a3', 'vouchers', 'f0200000-0000-4000-8000-000000000100/f0200000-0000-4000-8000-000000000193/v.png', null, now(), now(), '{}'::jsonb, false, false),
  ('f0200000-0000-4000-8000-0000000001a4', 'vouchers', 'f0200000-0000-4000-8000-000000000100/f0200000-0000-4000-8000-000000000194/v.png', null, now(), now(), '{}'::jsonb, false, false);

commit;
SQL

run_payment() {
  local payment_id="$1"
  local enrollment_id="$2"
  local charge_id="$3"
  local amount="$4"
  local reference="$5"
  local voucher_path="$6"
  local output="$7"

  psql "$DB_URL" -X -v ON_ERROR_STOP=1 \
    -v admin_id="$ADMIN" \
    -v payment_id="$payment_id" \
    -v enrollment_id="$enrollment_id" \
    -v charge_id="$charge_id" \
    -v amount="$amount" \
    -v reference="$reference" \
    -v voucher_path="$voucher_path" >"$output" 2>&1 <<'SQL'
begin;
set local role authenticated;
select set_config(
  'request.jwt.claims',
  json_build_object('sub', :'admin_id', 'role', 'authenticated')::text,
  true
);
select set_config('q01.payment_id', :'payment_id', true);
select set_config('q01.enrollment_id', :'enrollment_id', true);
select set_config('q01.charge_id', :'charge_id', true);
select set_config('q01.amount', :'amount', true);
select set_config('q01.reference', :'reference', true);
select set_config('q01.voucher_path', :'voucher_path', true);
do $$
declare
  v_result record;
  v_sqlstate text;
  v_hint text;
begin
  select * into v_result
  from public.register_payment(
    current_setting('q01.payment_id')::uuid,
    current_setting('q01.enrollment_id')::uuid,
    current_setting('q01.charge_id')::uuid,
    current_setting('q01.amount')::numeric,
    current_date,
    'bank_transfer',
    current_setting('q01.reference'),
    current_setting('q01.voucher_path')
  );
  raise notice 'Q01_RESULT=SUCCESS idempotent=%',
    case when v_result.idempotent then 'true' else 'false' end;
exception when others then
  get stacked diagnostics v_sqlstate = returned_sqlstate, v_hint = pg_exception_hint;
  if v_sqlstate = '23514' and v_hint in ('PAYMENT_GROUP_FULL', 'PAYMENT_OVERPAY') then
    raise notice 'Q01_RESULT=%', v_hint;
  else
    raise;
  end if;
end;
$$;
commit;
SQL
}

wait_pair() {
  local pid1="$1" pid2="$2"
  local status1=0 status2=0
  if wait "$pid1"; then status1=0; else status1=$?; fi
  if wait "$pid2"; then status2=0; else status2=$?; fi
  if (( status1 != 0 || status2 != 0 )); then
    echo "ERROR: una conexión psql terminó con estado $status1/$status2" >&2
    return 1
  fi
}

count_matches() {
  local pattern="$1"
  shift
  awk -v pattern="$pattern" 'index($0, pattern) { count++ } END { print count + 0 }' "$@"
}

# 1. Dos pagos concurrentes por la última vacante.
run_payment "$PAYMENT_CUPO1" "$ENROLL_CUPO1" "$CHARGE_CUPO1" 100 "Q01-CUPO-1" "$ACADEMY/$PAYMENT_CUPO1/v.png" "$TEMP_DIR/cupo1.log" & pid1=$!
run_payment "$PAYMENT_CUPO2" "$ENROLL_CUPO2" "$CHARGE_CUPO2" 100 "Q01-CUPO-2" "$ACADEMY/$PAYMENT_CUPO2/v.png" "$TEMP_DIR/cupo2.log" & pid2=$!
wait_pair "$pid1" "$pid2" || { cat "$TEMP_DIR"/cupo*.log >&2; exit 1; }

successes=$(count_matches 'Q01_RESULT=SUCCESS' "$TEMP_DIR"/cupo*.log)
fulls=$(count_matches 'Q01_RESULT=PAYMENT_GROUP_FULL' "$TEMP_DIR"/cupo*.log)
if (( successes != 1 || fulls != 1 )); then
  cat "$TEMP_DIR"/cupo*.log >&2
  echo "ERROR: cupo concurrente: esperaba 1 SUCCESS y 1 PAYMENT_GROUP_FULL; obtuve $successes/$fulls" >&2
  exit 1
fi

psql_q01 <<'SQL'
do $$
declare
  v_occupied integer;
  v_active integer;
  v_pending integer;
  v_payments integer;
  v_sync integer;
begin
  select count(*)::integer into v_occupied
  from public.enrollments
  where group_id = 'f0200000-0000-4000-8000-000000000120'
    and status in ('active', 'exception');

  select count(*)::integer into v_active
  from public.enrollments
  where id in (
    'f0200000-0000-4000-8000-000000000170',
    'f0200000-0000-4000-8000-000000000171'
  )
    and status = 'active';

  select count(*)::integer into v_pending
  from public.enrollments
  where id in (
    'f0200000-0000-4000-8000-000000000170',
    'f0200000-0000-4000-8000-000000000171'
  )
    and status = 'pending';

  select count(*)::integer into v_payments
  from public.payments p
  join public.charges c on c.id = p.charge_id
  where c.enrollment_id in (
    'f0200000-0000-4000-8000-000000000170',
    'f0200000-0000-4000-8000-000000000171'
  )
    and p.status = 'confirmed';

  select count(*)::integer into v_sync
  from public.enrollments e
  join public.students s on s.id = e.student_id
  where e.status = 'active'
    and e.group_id = 'f0200000-0000-4000-8000-000000000120'
    and s.group_id = 'f0200000-0000-4000-8000-000000000120';

  if v_occupied <> 1 or v_active <> 1 or v_pending <> 1 or v_payments <> 1 or v_sync <> 1 then
    raise exception 'Q01 cupo: ocupados=%, activos=%, pendientes=%, pagos=%, sincronizados=%',
      v_occupied, v_active, v_pending, v_payments, v_sync;
  end if;

  raise notice 'Q01 cupo OK: 1 activación, 1 PAYMENT_GROUP_FULL, ocupación 1';
end;
$$;
SQL

# 2. Idempotencia concurrente con el mismo p_payment_id.
run_payment "$PAYMENT_IDEM" "$ENROLL_IDEM" "$CHARGE_IDEM" 100 "Q01-IDEM-1" "$ACADEMY/$PAYMENT_IDEM/v.png" "$TEMP_DIR/idem1.log" & pid1=$!
run_payment "$PAYMENT_IDEM" "$ENROLL_IDEM" "$CHARGE_IDEM" 100 "Q01-IDEM-1" "$ACADEMY/$PAYMENT_IDEM/v.png" "$TEMP_DIR/idem2.log" & pid2=$!
wait_pair "$pid1" "$pid2" || { cat "$TEMP_DIR"/idem*.log >&2; exit 1; }

idem_successes=$(count_matches 'Q01_RESULT=SUCCESS' "$TEMP_DIR"/idem*.log)
idem_true=$(count_matches 'Q01_RESULT=SUCCESS idempotent=true' "$TEMP_DIR"/idem*.log)
idem_false=$(count_matches 'Q01_RESULT=SUCCESS idempotent=false' "$TEMP_DIR"/idem*.log)
if (( idem_successes != 2 || idem_true != 1 || idem_false != 1 )); then
  cat "$TEMP_DIR"/idem*.log >&2
  echo "ERROR: idempotencia: esperaba 2 SUCCESS con un true y un false; obtuve $idem_successes, true=$idem_true, false=$idem_false" >&2
  exit 1
fi

psql_q01 <<'SQL'
do $$
declare
  v_payments integer;
  v_paid numeric;
  v_status public.enrollment_status;
begin
  select count(*)::integer, coalesce(sum(p.amount), 0)
    into v_payments, v_paid
  from public.payments p
  join public.charges c on c.id = p.charge_id
  where c.enrollment_id = 'f0200000-0000-4000-8000-000000000172'
    and p.status = 'confirmed';

  select status into v_status
  from public.enrollments
  where id = 'f0200000-0000-4000-8000-000000000172';

  if v_payments <> 1 or v_paid <> 100 or v_status <> 'active' then
    raise exception 'Q01 idempotencia: pagos=%, pagado=%, estado=%', v_payments, v_paid, v_status;
  end if;

  raise notice 'Q01 idempotencia OK: 1 pago, 1 respuesta no idempotente y 1 idempotente';
end;
$$;
SQL

# 3. Sobrepago concurrente sobre el mismo cargo.
run_payment "$PAYMENT_OVER1" "$ENROLL_OVER" "$CHARGE_OVER" 60 "Q01-OVER-1" "$ACADEMY/$PAYMENT_OVER1/v.png" "$TEMP_DIR/over1.log" & pid1=$!
run_payment "$PAYMENT_OVER2" "$ENROLL_OVER" "$CHARGE_OVER" 60 "Q01-OVER-2" "$ACADEMY/$PAYMENT_OVER2/v.png" "$TEMP_DIR/over2.log" & pid2=$!
wait_pair "$pid1" "$pid2" || { cat "$TEMP_DIR"/over*.log >&2; exit 1; }

over_successes=$(count_matches 'Q01_RESULT=SUCCESS' "$TEMP_DIR"/over*.log)
over_fails=$(count_matches 'Q01_RESULT=PAYMENT_OVERPAY' "$TEMP_DIR"/over*.log)
if (( over_successes != 1 || over_fails != 1 )); then
  cat "$TEMP_DIR"/over*.log >&2
  echo "ERROR: sobrepago: esperaba 1 SUCCESS y 1 PAYMENT_OVERPAY; obtuve $over_successes/$over_fails" >&2
  exit 1
fi

psql_q01 <<'SQL'
do $$
declare
  v_payments integer;
  v_paid numeric;
  v_balance numeric;
  v_status public.enrollment_status;
begin
  select count(*)::integer, coalesce(sum(p.amount), 0)
    into v_payments, v_paid
  from public.payments p
  join public.charges c on c.id = p.charge_id
  where c.enrollment_id = 'f0200000-0000-4000-8000-000000000173'
    and p.status = 'confirmed';

  select c.amount - coalesce(sum(p.amount) filter (where p.status = 'confirmed'), 0),
         e.status
    into v_balance, v_status
  from public.charges c
  join public.enrollments e on e.id = c.enrollment_id
  left join public.payments p on p.charge_id = c.id
  where c.enrollment_id = 'f0200000-0000-4000-8000-000000000173'
  group by c.amount, e.status;

  if v_payments <> 1 or v_paid <> 60 or v_balance <> 40 or v_status <> 'pending' then
    raise exception 'Q01 sobrepago: pagos=%, pagado=%, saldo=%, estado=%',
      v_payments, v_paid, v_balance, v_status;
  end if;

  raise notice 'Q01 sobrepago OK: 1 pago de 60, saldo 40, 1 PAYMENT_OVERPAY';
end;
$$;
SQL

echo "OK Q01 concurrencia: cupo, idempotencia y sobrepago verificados."
echo "Duración: $((SECONDS - START_SECONDS))s. Límite: 2 clientes locales; no es una prueba de carga."
