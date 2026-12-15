-- Ejecutar como propietario DESPUÉS de desplegar cleanup-vouchers y su migración.
-- Configurar en Vault los secretos voucher_cleanup_project_url y
-- voucher_cleanup_service_key desde una sesión administrativa privada.
-- Nunca añadir sus valores a este archivo ni al repositorio.
create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;
do $$
begin
  if not exists(select 1 from vault.decrypted_secrets where name='voucher_cleanup_project_url')
    or not exists(select 1 from vault.decrypted_secrets where name='voucher_cleanup_service_key') then
    raise exception 'Falta configurar los secretos privados del programador.';
  end if;
end;
$$;
-- 04:15 America/Lima = 09:15 UTC. No depende de un ordenador encendido.
select cron.schedule('voucher-cleanup-nightly','15 9 * * *', $job$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name='voucher_cleanup_project_url') || '/functions/v1/cleanup-vouchers',
    headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer ' || (select decrypted_secret from vault.decrypted_secrets where name='voucher_cleanup_service_key')),
    body := '{"dry_run":false,"limit":50}'::jsonb,
    timeout_milliseconds := 120000
  );
$job$);
