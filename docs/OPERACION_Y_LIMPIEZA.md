# Operación y limpieza de comprobantes

## Despliegue del cambio de interfaz y privacidad

1. Aplicar `20261214210000_voucher_cleanup_claims.sql` y `20261214211000_student_contact_privacy.sql`.
2. Publicar el frontend que consulta `staff_students` y registra alumnos mediante `create_student`.
3. Aplicar `20261214212000_restrict_student_columns.sql`. Dirección y Secretaría conservan la información completa mediante la vista autorizada; el docente solo puede leer identificador, nombre, academia y grupo de sus alumnos.

Este orden permite cambiar la lectura sin interrumpir la versión anterior. Una reversión del frontend debe conservar el uso de la vista/RPC o coordinar expresamente los permisos; no abrir las columnas privadas al docente como solución temporal.

## Limpieza automática

El worker `cleanup-vouchers` acepta únicamente una credencial administrativa válida. No puede llamarlo el frontend. El bucket permanece privado y se conserva la verificación JWT del despliegue.

- Solo considera archivos sin ninguna fila de pago asociada, con creación y última modificación anteriores a 24 horas.
- Conserva los comprobantes de pagos confirmados **y anulados**.
- Antes de eliminar, reserva la ruta en PostgreSQL. `register_payment` toma el mismo bloqueo y rechaza una ruta reservada; así no puede confirmarse un pago mientras el archivo se elimina.
- El contenido se elimina mediante Storage API, nunca borrando directamente sus metadatos SQL.
- Un error conserva la reserva y permite reintentar después de diez minutos. El usuario puede adjuntar otra vez el comprobante en un intento nuevo.
- El modo predeterminado es simulación. La ejecución real exige `{"dry_run":false}`.
- Las ejecuciones y sus fallos quedan en `voucher_cleanup_runs`; cada objeto reclamado queda en `voucher_cleanup_jobs`. Ambas tablas son privadas para los clientes.

Desplegar la función y ejecutar `scripts/configure-voucher-cleanup.sql` desde una sesión propietaria, con los secretos `voucher_cleanup_project_url` y `voucher_cleanup_service_key` previamente configurados en Vault. No copiar sus valores a Git, al frontend ni a capturas. El horario configurado es 09:15 UTC, equivalente a 04:15 de Lima.

Consultar `cron.job`, `cron.job_run_details`, las respuestas de `net._http_response` y `voucher_cleanup_runs` para distinguir una tarea programada correctamente de una eliminación completada. Un error HTTP no debe presentarse como limpieza exitosa. Esta revisión deja registro de fallos; no configura avisos externos por correo.

El endpoint anterior `discard-voucher` mantiene el descarte inmediato deshabilitado. La limpieza diferida es el mecanismo seguro de mantenimiento y no compite con la confirmación de pagos.

## Respaldo y límites de las comprobaciones

Antes de sustituir los datos de presentación se guardó una copia lógica cifrada. Se ensayó la restauración de las 17 tablas públicas con comparación completa de registros en PostgreSQL aislado, y se verificaron por hash los contenidos de diez comprobantes tras descifrar la copia.

Esto no equivale a restaurar una instancia completa de Supabase: no reconstruye contraseñas de Auth, la configuración del proveedor ni un servicio Storage administrado. Es necesario conservar las cuentas y probar un respaldo gestionado antes de operar con información real.

La medición de rendimiento ejecutó 60 lecturas HTTPS en niveles de 1, 5 y 10 consultas concurrentes. No demuestra capacidad máxima, alta disponibilidad o escalabilidad horizontal. Deben medirse escrituras, volumen y recuperación en un entorno apropiado antes de prometer esos resultados.

Referencias: [eliminación mediante Storage API](https://supabase.com/docs/guides/storage/management/delete-objects), [programación de funciones](https://supabase.com/docs/guides/functions/schedule-functions), [Vault](https://supabase.com/docs/guides/database/vault).
