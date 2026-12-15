-- Instancia descartable; fixtures propios y ROLLBACK.
\ir fixtures/staff.sql

select set_config('request.jwt.claims','{"sub":"d0000000-0000-4000-8000-000000000002","role":"authenticated"}',true);
select * from public.register_payment('55555555-5555-4555-8555-0000000000d1','55555555-5555-4555-8555-0000000000f1','55555555-5555-4555-8555-0000000000b1',200,'2026-12-04','bank_transfer','PRIVACY-FIXTURE','55555555-5555-4555-8555-555555555555/55555555-5555-4555-8555-0000000000d1/v.png');

select * from public.register_payment('55555555-5555-4555-8555-0000000000d7','55555555-5555-4555-8555-0000000000f4','55555555-5555-4555-8555-0000000000b4',200,'2026-12-04','bank_transfer','CLEANUP-FIXTURE','55555555-5555-4555-8555-555555555555/55555555-5555-4555-8555-0000000000d7/v.png');
select set_config('request.jwt.claims','{"sub":"d0000000-0000-4000-8000-000000000001","role":"authenticated"}',true);
select * from public.void_payment('55555555-5555-4555-8555-0000000000d1','Comprobante anulado que debe conservarse');

do $$
declare v_academy uuid; v_charge uuid; v_enrollment uuid; v_user uuid; v_path text; v_hint text; v_count integer;
begin
  select c.academy_id,c.id,c.enrollment_id,m.user_id into v_academy,v_charge,v_enrollment,v_user
    from public.charges c join public.memberships m on m.academy_id=c.academy_id and m.role='cashier' limit 1;
  if v_charge is null then raise exception 'Se requieren fixtures de cargos y secretaría'; end if;
  v_path:=v_academy::text || '/e5140000-0000-4000-8000-000000000001/orphan.png';
  insert into storage.objects(bucket_id,name,created_at,updated_at) values
    ('vouchers',v_path,now()-interval '2 days',now()-interval '2 days'),
    ('vouchers',v_academy::text || '/e5140000-0000-4000-8000-000000000002/recent.png',now(),now()),
    ('vouchers',v_academy::text || '/e5140000-0000-4000-8000-000000000003/updated.png',now()-interval '2 days',now());
  insert into storage.objects(bucket_id,name,created_at,updated_at)
    select 'vouchers',p.voucher_path,now()-interval '2 days',now()-interval '2 days' from public.payments p where p.id in ('55555555-5555-4555-8555-0000000000d1','55555555-5555-4555-8555-0000000000d7')
    on conflict(bucket_id,name) do nothing;
  select count(*) into v_count from public.claim_voucher_cleanup(true,100) where voucher_path=v_path;
  if v_count<>1 or exists(select 1 from public.voucher_cleanup_jobs) then raise exception 'El dry-run alteró el estado o no encontró el archivo'; end if;
  perform * from public.claim_voucher_cleanup(false,100);
  if not exists(select 1 from public.voucher_cleanup_jobs j where j.voucher_path=v_path and j.status='claimed') then raise exception 'No se reservó el huérfano antiguo'; end if;
  if exists(select 1 from public.voucher_cleanup_jobs j join public.payments p on p.voucher_path=j.voucher_path) then raise exception 'Se reservó un comprobante de pago'; end if;
  if exists(select 1 from public.voucher_cleanup_jobs j where j.voucher_path like '%/recent.png' or j.voucher_path like '%/updated.png') then raise exception 'Se reservó un archivo reciente'; end if;
  if has_function_privilege('authenticated','public.claim_voucher_cleanup(boolean,integer)','execute') or has_table_privilege('authenticated','public.voucher_cleanup_jobs','select') then raise exception 'La limpieza es accesible desde el navegador'; end if;
  perform pg_catalog.set_config('request.jwt.claims',jsonb_build_object('sub',v_user,'role','authenticated')::text,true);
  begin
    perform public.register_payment('e5140000-0000-4000-8000-000000000001',v_enrollment,v_charge,1,current_date,'bank_transfer','CLEANUP-REJECT',v_path);
    raise exception 'Se confirmó un pago sobre un objeto reservado';
  exception when check_violation then
    get stacked diagnostics v_hint=pg_exception_hint;
    if v_hint<>'PAYMENT_VOUCHER_EXPIRED' then raise exception 'Código inesperado: %',v_hint; end if;
  end;
  perform public.finish_voucher_cleanup(v_path,false,'Fallo de prueba');
  update public.voucher_cleanup_jobs set claimed_at=now()-interval '11 minutes' where voucher_path=v_path;
  perform * from public.claim_voucher_cleanup(false,100);
  if not exists(select 1 from public.voucher_cleanup_jobs j where j.voucher_path=v_path and j.attempts=2 and j.status='claimed') then raise exception 'No se reintentó el fallo'; end if;
  perform public.finish_voucher_cleanup(v_path,true,null);
  if not exists(select 1 from public.voucher_cleanup_jobs j where j.voucher_path=v_path and j.status='deleted') then raise exception 'No se registró el resultado'; end if;
end;
$$;
select 'PASS: edad, referencias, dry-run, reserva, permisos, rechazo de pago y reintento' as resultado;
rollback;
