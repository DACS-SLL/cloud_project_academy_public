# Q01 - Pruebas internas A01, A03, A10 y A13

**Fecha del reporte original:** 2026-11-24. Revisión independiente: 2026-12-14.

**Responsable original:** Fernando (backend/base de datos).

**Entorno:** PostgreSQL 18 local descartable, con esquema Supabase simulado (`auth`/`storage`) y las 18 migraciones B01–B06/B05 aplicadas desde cero.
**Alcance:** evidencia SQL de backend. La aceptación visual, los roles en navegador y la publicación HTTPS quedan a cargo de Juan y Yony.

## Resultado general

- 18 migraciones aplicadas desde cero: OK.
- 10 pruebas SQL B01–B06/B05: OK, todas con `ROLLBACK`.
- Persistencia A01 desde una segunda conexión: OK.
- Concurrencia acotada de cupos y pagos: OK.
- No se ejecutaron pruebas destructivas en el Supabase demo compartido.

## Matriz de casos

| Caso | Qué se comprobó | Prueba / comando | Resultado | Limitación |
|---|---|---|---|---|
| **A01** | Ciclo, grupo, cupo, curso y docente persisten tras `COMMIT` y se leen desde otra conexión. | `bash scripts/verify-q01-a01-persistence.sh` | OK. Capacidad=2, ocupados=0, disponibles=2. | No cubre la pantalla ni la recarga del navegador; eso queda para Juan. |
| **A03** | Excepción autorizada con motivo/fecha, persistencia de autor, cupo ocupado, deuda conservada, pago y anulación. | `b06_authorize_enrollment_exception.sql` + `b06_payment_exception_integration.sql` | OK. | No cubre capturas de interfaz ni Storage real; usa fixtures SQL. |
| **A03** | `exception_due_date` gobierna la deuda de inscripción; una excepción futura no genera alerta. | `b05_alerts_decisions.sql` | OK. | La validación visual de la fecha queda para Juan/F03. |
| **A10** | Sesión/grupo no asignado rechazado; asistencia duplicada rechazada sin filas parciales. | `b04_create_class_session.sql` + `b04_record_attendance.sql` | OK. | La evidencia desde la interfaz queda para Juan. |
| **A13** | Contacto persiste, no cierra el caso; deuda pagada sale de activos; pago anulado restaura deuda; faltas cierran por ciclo o decisión. | `b05_alerts_decisions.sql` | OK. Deuda vencida 120/320; sin alerta para excepción futura. | La aceptación visual del tablero/cierre queda para Juan y Daniel. |

## Pruebas ejecutadas

```bash
export Q01_DB_URL="postgresql://postgres@localhost:55432/q01test"
export Q01_EXPECTED_DB="q01test"
export Q01_ALLOW_DISPOSABLE=1

psql "$Q01_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/b01_rls.sql
psql "$Q01_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/b02_enrollment.sql
psql "$Q01_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/b03_payments.sql
psql "$Q01_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/b04_create_class_session.sql
psql "$Q01_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/b04_record_attendance.sql
psql "$Q01_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/b04_attendance_after_transfer.sql
psql "$Q01_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/b06_authorize_enrollment_exception.sql
psql "$Q01_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/b06_transfer_student.sql
psql "$Q01_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/b06_payment_exception_integration.sql
psql "$Q01_DB_URL" -v ON_ERROR_STOP=1 -f supabase/tests/b05_alerts_decisions.sql
bash scripts/verify-q01-a01-persistence.sh
bash scripts/verify-q01-concurrency.sh
```

`Q01_DB_URL` debe apuntar a una base local descartable. Los scripts validan el host, rechazan cualquier parámetro de consulta (`?`) y las variables `PGHOSTADDR`, `PGSERVICE` y `PGSERVICEFILE` definidas, exigen `Q01_EXPECTED_DB` igual a `current_database()` y requieren `Q01_ALLOW_DISPOSABLE=1`. También comprueban que `inet_server_addr()` sea loopback antes de limpiar o escribir. La limpieza se ejecuta después del preflight de esquema y reporta cualquier fallo; los conteos de resultados no dependen de `grep | wc`.

## Concurrencia acotada

Ejecutada contra PostgreSQL local con dos procesos `psql` independientes:

| Escenario | Resultado esperado | Resultado real |
|---|---|---|
| Última vacante, dos pagos concurrentes | Una activación y un `PAYMENT_GROUP_FULL`; ocupación 1 | OK |
| Mismo `p_payment_id` concurrente | Una sola fila de pago; una respuesta normal y una idempotente | OK |
| Sobrepago concurrente, 60 + 60 sobre cargo de 100 | Un pago confirmado, un `PAYMENT_OVERPAY`; saldo 40, nunca negativo | OK |

Duración observada: **3–5 s** aproximadamente. Límite: **2 clientes concurrentes, entorno local**. Esto no es una prueba de rendimiento, escalabilidad ni carga.

## Bloqueos y límites

- No hay `SUPABASE_DB_PASSWORD` para ejecutar estas pruebas SQL directamente en Supabase cloud.
- Docker no está disponible en este entorno; el script de concurrencia B06 existente no se ejecutó aquí. La concurrencia Q01 usa `psql` local.
- No se ejecutan pruebas destructivas en el demo compartido; A01/A03/A10/A13 se validaron en base local descartable.
- A01/A03/A10/A13 desde interfaz, roles, Storage y navegador quedan pendientes para Juan.
- Rendimiento, carga concurrente mayor, recuperación/restauración de respaldos y satisfacción de usuarios no se midieron en esta actividad; deben quedar documentados como trabajo posterior, no como resultados.

## Revisión independiente del 14 de diciembre

Se repitieron las 18 migraciones, diez pruebas SQL y A01 en PostgreSQL 18 dentro de un contenedor sin red externa y con `auth`/`storage` simulados. Esas comprobaciones pasaron. Sin embargo, el escenario concurrente de idempotencia falló contra las migraciones originales: un reintento devolvió `PAYMENT_OVERPAY` en vez de respuesta idempotente. Los resultados anteriores son reportes de ejecuciones previas y no garantizan ausencia de esta carrera.

La corrección B03 se prepara en una migración adicional `20261214090000_b03_recheck_idempotency_after_charge_lock.sql`: relee el pago después de esperar el bloqueo del cargo. Con esa corrección local, las diez pruebas SQL y tres ejecuciones de cupos/idempotencia/sobrepago pasaron. No aplicar ni afirmar esa corrección en cloud hasta recuperar Supabase y desplegarla mediante el procedimiento de migraciones.

También se reprodujo una conexión desviada por `PGSERVICE` pese a una URL localhost, dentro del contenedor sin red. Los scripts ahora rechazan servicios heredados y comprueban la dirección del servidor antes de cualquier limpieza. Pasaron 18 comprobaciones de rechazo de preflight (nueve por script), A01 y tres ejecuciones finales de concurrencia con la corrección B03 aplicada. La validación visual/HTTPS de A01/A03/A10/A13 sigue pendiente.
