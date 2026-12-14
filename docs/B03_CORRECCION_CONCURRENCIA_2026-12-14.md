# Corrección de reintentos concurrentes de pago

Fecha: 14 de diciembre de 2026. Estado: validado en PostgreSQL local aislado; aplicación cloud pendiente de recuperar el proyecto Supabase.

## Fallo reproducido

La prueba de idempotencia del conjunto de pruebas Q01, falló contra las 18 migraciones existentes: una llamada devolvió `SUCCESS idempotent=false` y la otra `PAYMENT_OVERPAY` para el mismo `p_payment_id`. No hubo un segundo pago confirmado. El resultado contradice la expectativa de dos respuestas exitosas, una de ellas idempotente.

`register_payment` consultaba el pago antes de esperar el bloqueo del cargo. Si no existía aún, el resultado vacío se conservaba aunque otra transacción creara y confirmara el pago durante la espera. Al volver a calcular saldo, el reintento encontraba el cargo pagado y se rechazaba como sobrepago.

## Cambio

La migración `20261214090000_b03_recheck_idempotency_after_charge_lock.sql` reemplaza solo `register_payment`, conservando firma, retorno, propietario y permisos. Después de bloquear cargo/matrícula y validar autorización, vuelve a consultar el pago si la primera consulta no lo encontró. Así puede devolver la respuesta idempotente antes de evaluar el saldo.

La segunda consulta no adquiere otro bloqueo de pago para evitar invertir el orden pago → cargo utilizado por `void_payment`. Las migraciones anteriores no se editan. El pago con identificador ya existente y datos distintos sigue sujeto al conflicto del contrato; el sobrepago con identificadores diferentes sigue rechazado.

## Comprobación independiente

Entorno descartable: Docker `postgres:18-alpine`, contenedor sin red externa, PostgreSQL 18 y esquemas `auth`/`storage` simulados. No usa el demo cloud ni credenciales reales. Este entorno no valida los servicios Auth/Storage de Supabase.

| Comprobación | Antes | Después |
|---|---|---|
| 18 migraciones existentes | Aplicadas desde cero | Compatibles con la migración adicional |
| Diez pruebas SQL existentes | Aprobadas | Diez aprobadas tras la corrección |
| Persistencia A01 en segunda conexión | Aprobada | No modificada por esta corrección |
| Misma clave de pago simultánea | Un éxito y un sobrepago: fallo | Dos éxitos, uno idempotente; una sola fila |
| Última vacante y sobrepago con claves distintas | Escenario de cupo aprobado; ejecución se detuvo en idempotencia | Ambos aprobados |
| Repeticiones del script concurrente | Fallo reproducido | Tres ejecuciones completas aprobadas |

Los scripts de Q01 sirven como prueba de regresión; no se afirma carga representativa, escalabilidad ni aceptación visual de A01/A03/A10/A13. Los logs sin secretos se conservan en el registro interno de revisión del equipo.

## Aplicación cloud

Recuperar primero el proyecto Supabase y comprobar su estado. Después, revisar el dry-run y aplicar exclusivamente la migración nueva por el procedimiento habitual de despliegue. No ejecutar el seed ni los scripts locales destructivos contra el demo compartido. Confirmar la firma de la RPC y realizar un recorrido de pago ficticio controlado desde HTTPS antes de declarar validada la corrección en cloud.
