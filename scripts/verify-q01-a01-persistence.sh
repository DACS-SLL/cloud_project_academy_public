#!/usr/bin/env bash
set -Eeuo pipefail

# Q01/A01 - Persistencia real de ciclo, grupo, cupo, curso y docente.
# Solo contra una base PostgreSQL local descartable con B01/B02 aplicadas.
# Uso:
#   Q01_DB_URL=postgresql://postgres@localhost:55432/q01test \
#   Q01_EXPECTED_DB=q01test Q01_ALLOW_DISPOSABLE=1 \
#     bash scripts/verify-q01-a01-persistence.sh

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

# Preflight: exige migraciones B01/B02 aplicadas antes de borrar o escribir.
if [[ "$(psql_q01 -Atc "select to_regclass('auth.users') is not null and to_regprocedure('auth.uid()') is not null and to_regprocedure('public.group_capacity(uuid)') is not null")" != "t" ]]; then
  echo "ERROR: faltan migraciones B01/B02 o el esquema auth local." >&2
  exit 2
fi

cleanup() {
  psql_q01 >/dev/null <<'SQL'
delete from public.teacher_assignments
where id = 'f0100000-0000-4000-8000-000000000140';

delete from public.memberships
where academy_id = 'f0100000-0000-4000-8000-000000000100';

delete from public.groups
where id = 'f0100000-0000-4000-8000-000000000120';

delete from public.subjects
where id = 'f0100000-0000-4000-8000-000000000130';

delete from public.cycles
where id = 'f0100000-0000-4000-8000-000000000110';

delete from public.academies
where id = 'f0100000-0000-4000-8000-000000000100';

delete from auth.users
where id in (
  'f0100000-0000-4000-8000-000000000001',
  'f0100000-0000-4000-8000-000000000002'
);
SQL
}

cleanup_on_exit() {
  local status=$?
  if ! cleanup; then
    echo "WARN: falló la limpieza de fixtures A01." >&2
    status=1
  fi
  exit "$status"
}
trap cleanup_on_exit EXIT

if ! cleanup; then
  echo "ERROR: no se pudo limpiar fixtures previos de A01; se aborta sin escribir." >&2
  exit 1
fi

# Fase 1: crear y COMMIT de ciclo, grupo, curso, docente y asignación.
psql_q01 <<'SQL'
begin;

insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password,
  email_confirmed_at, created_at, updated_at,
  raw_app_meta_data, raw_user_meta_data,
  confirmation_token, recovery_token, email_change_token_new, email_change
) values
  (
    '00000000-0000-0000-0000-000000000000',
    'f0100000-0000-4000-8000-000000000001',
    'authenticated', 'authenticated', 'q01.a01.admin@test.local', 'x',
    now(), now(), now(),
    '{"provider":"email","providers":["email"]}',
    '{"full_name":"Admin Q01 A01"}',
    '', '', '', ''
  ),
  (
    '00000000-0000-0000-0000-000000000000',
    'f0100000-0000-4000-8000-000000000002',
    'authenticated', 'authenticated', 'q01.a01.teacher@test.local', 'x',
    now(), now(), now(),
    '{"provider":"email","providers":["email"]}',
    '{"full_name":"Docente Q01 A01"}',
    '', '', '', ''
  );

insert into public.academies (id, name)
values ('f0100000-0000-4000-8000-000000000100', 'Q01 A01 persistencia');

insert into public.memberships (academy_id, user_id, role) values
  ('f0100000-0000-4000-8000-000000000100', 'f0100000-0000-4000-8000-000000000001', 'admin'),
  ('f0100000-0000-4000-8000-000000000100', 'f0100000-0000-4000-8000-000000000002', 'teacher');

insert into public.cycles (
  id, academy_id, name, start_date, end_date, grade,
  warning_absences, review_absences, late_counts_as_absence
) values (
  'f0100000-0000-4000-8000-000000000110',
  'f0100000-0000-4000-8000-000000000100',
  'Ciclo Q01 A01',
  '2026-11-01',
  '2027-01-31',
  '5.º secundaria',
  10, 15, true
);

insert into public.groups (
  id, academy_id, cycle_id, name, shift, capacity
) values (
  'f0100000-0000-4000-8000-000000000120',
  'f0100000-0000-4000-8000-000000000100',
  'f0100000-0000-4000-8000-000000000110',
  'Grupo Q01 A01',
  'morning',
  2
);

insert into public.subjects (id, academy_id, name)
values (
  'f0100000-0000-4000-8000-000000000130',
  'f0100000-0000-4000-8000-000000000100',
  'Curso Q01 A01'
);

insert into public.teacher_assignments (
  id, academy_id, teacher_id, group_id, subject_id
) values (
  'f0100000-0000-4000-8000-000000000140',
  'f0100000-0000-4000-8000-000000000100',
  'f0100000-0000-4000-8000-000000000002',
  'f0100000-0000-4000-8000-000000000120',
  'f0100000-0000-4000-8000-000000000130'
);

commit;
SQL

# Fase 2: una segunda conexión comprueba la persistencia y el cupo.
psql_q01 <<'SQL'
begin;

set local role authenticated;
select set_config(
  'request.jwt.claims',
  '{"sub":"f0100000-0000-4000-8000-000000000001","role":"authenticated"}',
  true
);

do $$
declare
  v_count integer;
  v_capacity integer;
  v_occupied integer;
  v_available integer;
begin
  select count(*)::integer
    into v_count
  from public.cycles
  where id = 'f0100000-0000-4000-8000-000000000110'
    and academy_id = 'f0100000-0000-4000-8000-000000000100'
    and name = 'Ciclo Q01 A01'
    and start_date = '2026-11-01'
    and end_date = '2027-01-31';
  if v_count <> 1 then
    raise exception 'A01: el ciclo no persistió';
  end if;

  select count(*)::integer
    into v_count
  from public.groups
  where id = 'f0100000-0000-4000-8000-000000000120'
    and academy_id = 'f0100000-0000-4000-8000-000000000100'
    and cycle_id = 'f0100000-0000-4000-8000-000000000110'
    and name = 'Grupo Q01 A01'
    and shift = 'morning'
    and capacity = 2;
  if v_count <> 1 then
    raise exception 'A01: el grupo o su cupo no persistió';
  end if;

  select count(*)::integer
    into v_count
  from public.subjects
  where id = 'f0100000-0000-4000-8000-000000000130'
    and academy_id = 'f0100000-0000-4000-8000-000000000100'
    and name = 'Curso Q01 A01';
  if v_count <> 1 then
    raise exception 'A01: el curso no persistió';
  end if;

  select count(*)::integer
    into v_count
  from public.teacher_assignments
  where id = 'f0100000-0000-4000-8000-000000000140'
    and academy_id = 'f0100000-0000-4000-8000-000000000100'
    and teacher_id = 'f0100000-0000-4000-8000-000000000002'
    and group_id = 'f0100000-0000-4000-8000-000000000120'
    and subject_id = 'f0100000-0000-4000-8000-000000000130';
  if v_count <> 1 then
    raise exception 'A01: la asignación docente no persistió';
  end if;

  select count(*)::integer
    into v_count
  from public.memberships
  where academy_id = 'f0100000-0000-4000-8000-000000000100'
    and user_id = 'f0100000-0000-4000-8000-000000000002'
    and role = 'teacher';
  if v_count <> 1 then
    raise exception 'A01: la membresía docente no persistió';
  end if;

  select capacity, occupied, available
    into v_capacity, v_occupied, v_available
  from public.group_capacity('f0100000-0000-4000-8000-000000000120');

  if v_capacity <> 2 or v_occupied <> 0 or v_available <> 2 then
    raise exception 'A01: group_capacity incorrecto: capacidad=%, ocupados=%, disponibles=%',
      v_capacity, v_occupied, v_available;
  end if;

  raise notice 'A01 OK: ciclo, grupo, cupo, curso y docente persisten; capacidad=2, ocupados=0, disponibles=2';
end;
$$;

rollback;
SQL

echo "A01 OK: persistencia verificada desde una segunda conexión."
