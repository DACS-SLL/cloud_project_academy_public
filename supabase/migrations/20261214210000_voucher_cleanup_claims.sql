-- Limpieza administrativa: reserva un objeto antes de borrarlo mediante Storage API.
create table public.voucher_cleanup_jobs (
  voucher_path text primary key,
  status text not null check (status in ('claimed', 'deleted', 'failed')),
  claimed_at timestamptz not null default now(),
  finished_at timestamptz,
  attempts integer not null default 1,
  last_error text
);
alter table public.voucher_cleanup_jobs enable row level security;
revoke all on public.voucher_cleanup_jobs from public, anon, authenticated;
grant select, insert, update on public.voucher_cleanup_jobs to service_role;

create table public.voucher_cleanup_runs (
  id uuid primary key,
  started_at timestamptz not null default now(),
  finished_at timestamptz,
  status text not null check(status in ('running','dry_run','complete','failed')),
  eligible integer not null default 0,
  deleted integer not null default 0,
  failed integer not null default 0
);
alter table public.voucher_cleanup_runs enable row level security;
revoke all on public.voucher_cleanup_runs from public,anon,authenticated;
grant select,insert,update on public.voucher_cleanup_runs to service_role;

create function public.claim_voucher_cleanup(p_dry_run boolean default true, p_limit integer default 50)
returns table(voucher_path text)
language plpgsql security definer set search_path = '' as $$
declare v_object record;
begin
  if p_limit is null or p_limit < 1 or p_limit > 100 then
    raise exception 'Límite inválido' using errcode='22023';
  end if;
  if p_dry_run is null then
    raise exception 'Modo de ejecución requerido' using errcode='22023';
  end if;
  for v_object in
    select o.name from storage.objects o
    left join public.voucher_cleanup_jobs j on j.voucher_path=o.name
    where o.bucket_id='vouchers'
      and greatest(o.created_at, o.updated_at) < now() - interval '24 hours'
      and o.name ~ '^[0-9a-fA-F-]{36}/[0-9a-fA-F-]{36}/[^/]+$'
      and not exists (select 1 from public.payments p where p.voucher_path=o.name)
      and (j.voucher_path is null or j.status='deleted' or j.claimed_at < now() - interval '10 minutes')
    order by o.created_at, o.name limit p_limit
  loop
    -- El registro de pagos usa exactamente el mismo bloqueo por ruta.
    if not pg_catalog.pg_try_advisory_xact_lock(pg_catalog.hashtextextended(v_object.name, 20261214)) then continue; end if;
    if exists (select 1 from public.payments p where p.voucher_path=v_object.name) then continue; end if;
    if not p_dry_run then
      insert into public.voucher_cleanup_jobs as j(voucher_path,status,claimed_at)
      values(v_object.name,'claimed',now())
      on conflict on constraint voucher_cleanup_jobs_pkey do update
        set status='claimed', claimed_at=now(), finished_at=null, attempts=j.attempts+1, last_error=null;
    end if;
    voucher_path := v_object.name; return next;
  end loop;
end;
$$;
revoke all on function public.claim_voucher_cleanup(boolean,integer) from public,anon,authenticated;
grant execute on function public.claim_voucher_cleanup(boolean,integer) to service_role;

create function public.finish_voucher_cleanup(p_path text,p_success boolean,p_error text default null)
returns void language plpgsql security definer set search_path='' as $$
begin
  update public.voucher_cleanup_jobs
    set status=case when p_success then 'deleted' else 'failed' end,
        finished_at=now(),last_error=left(p_error,300)
    where voucher_path=p_path and status='claimed';
end;
$$;
revoke all on function public.finish_voucher_cleanup(text,boolean,text) from public,anon,authenticated;
grant execute on function public.finish_voucher_cleanup(text,boolean,text) to service_role;

create or replace function public.register_payment(
  p_payment_id uuid,
  p_enrollment_id uuid,
  p_charge_id uuid,
  p_amount numeric,
  p_paid_at date,
  p_method text,
  p_reference text,
  p_voucher_path text
)
returns table (
  payment_id uuid,
  status text,
  amount numeric,
  charge_balance numeric,
  enrollment_status public.enrollment_status,
  idempotent boolean
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payment public.payments%rowtype;
  v_charge_amount numeric;
  v_charge_enrollment_id uuid;
  v_charge_type text;
  v_charge_academy_id uuid;
  v_enrollment_status public.enrollment_status;
  v_paid numeric;
  v_balance numeric;
  v_reference text;
  v_voucher_path text;
  v_existing_id uuid;
  v_hint text;
begin
  if (select auth.uid()) is null then
    raise exception 'Sesión no autenticada'
      using errcode = '28000', hint = 'SESSION_REQUIRED';
  end if;

  select p.*
    into v_payment
  from public.payments p
  where p.id = p_payment_id
  for update;

  select c.amount, c.enrollment_id, c.type, c.academy_id
    into v_charge_amount, v_charge_enrollment_id, v_charge_type, v_charge_academy_id
  from public.charges c
  where c.id = p_charge_id
  for update;

  if v_charge_academy_id is null then
    raise exception 'Cargo no encontrado'
      using errcode = '22023', hint = 'PAYMENT_CHARGE_NOT_FOUND';
  end if;

  if v_charge_enrollment_id <> p_enrollment_id then
    raise exception 'El cargo no pertenece a la matrícula'
      using errcode = '23514', hint = 'PAYMENT_CHARGE_MISMATCH';
  end if;

  if not public.has_academy_role(v_charge_academy_id, '{admin,cashier}'::public.membership_role[]) then
    raise exception 'Sin permiso para registrar pagos'
      using errcode = '42501', hint = 'ACCESS_DENIED';
  end if;

  select e.status
    into v_enrollment_status
  from public.enrollments e
  where e.id = p_enrollment_id
    and e.academy_id = v_charge_academy_id
  for update;

  if v_enrollment_status is null then
    raise exception 'Matrícula no encontrada'
      using errcode = '22023', hint = 'PAYMENT_ENROLLMENT_NOT_FOUND';
  end if;

  -- Una llamada concurrente pudo crear el pago mientras esta transacción
  -- esperaba el bloqueo del cargo. Releer con una instantánea nueva antes
  -- de evaluar saldo evita tratar un reintento idéntico como sobrepago.
  -- No se toma otro bloqueo de pago aquí: el cargo ya está bloqueado y
  -- void_payment adquiere los bloqueos en orden pago -> cargo.
  if v_payment.id is null then
    select p.*
      into v_payment
    from public.payments p
    where p.id = p_payment_id;
  end if;

  v_reference := btrim(coalesce(p_reference, ''));
  v_voucher_path := btrim(coalesce(p_voucher_path, ''));

  -- Una reserva es definitiva: no puede confirmarse un pago sobre un archivo
  -- que el proceso administrativo ya puede estar eliminando.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_voucher_path, 20261214));
  if exists (select 1 from public.voucher_cleanup_jobs j where j.voucher_path=v_voucher_path) then
    raise exception 'El comprobante ya no está disponible. Adjunta un archivo en un intento nuevo.'
      using errcode='23514', hint='PAYMENT_VOUCHER_EXPIRED';
  end if;


  if v_payment.id is not null then
    if v_payment.status = 'confirmed'
       and v_payment.charge_id = p_charge_id
       and v_payment.amount = p_amount
       and v_payment.paid_at = p_paid_at
       and v_payment.method = p_method
       and v_payment.reference = v_reference
       and v_payment.voucher_path = v_voucher_path then
      select coalesce(sum(p.amount), 0)
        into v_paid
      from public.payments p
      where p.charge_id = p_charge_id
        and p.status = 'confirmed';

      v_balance := v_charge_amount - v_paid;

      return query
      select
        v_payment.id,
        v_payment.status::text,
        v_payment.amount,
        v_balance,
        v_enrollment_status,
        true;
      return;
    end if;

    raise exception 'El identificador de pago ya existe con otros datos'
      using errcode = '23505', hint = 'PAYMENT_IDEMPOTENCY_CONFLICT';
  end if;

  if p_amount is null or p_amount <= 0 then
    raise exception 'El monto debe ser positivo'
      using errcode = '22023', hint = 'PAYMENT_INVALID_AMOUNT';
  end if;

  if p_paid_at is null then
    raise exception 'La fecha de pago es obligatoria'
      using errcode = '22023', hint = 'PAYMENT_INVALID_DATE';
  end if;

  if p_method is null or p_method not in ('bank_transfer', 'bank_deposit') then
    raise exception 'Solo se aceptan transferencia o depósito bancario'
      using errcode = '22023', hint = 'PAYMENT_METHOD_INVALID';
  end if;

  if v_reference = '' then
    raise exception 'La referencia bancaria es obligatoria'
      using errcode = '22023', hint = 'PAYMENT_REFERENCE_REQUIRED';
  end if;

  if v_voucher_path = '' then
    raise exception 'El voucher es obligatorio'
      using errcode = '22023', hint = 'PAYMENT_VOUCHER_REQUIRED';
  end if;

  if split_part(v_voucher_path, '/', 1) <> v_charge_academy_id::text
     or split_part(v_voucher_path, '/', 2) <> p_payment_id::text then
    raise exception 'La ruta del voucher no corresponde a la academia y al pago'
      using errcode = '22023', hint = 'PAYMENT_VOUCHER_PATH_INVALID';
  end if;

  if not exists (
    select 1
    from storage.objects o
    where o.bucket_id = 'vouchers'
      and o.name = v_voucher_path
  ) then
    raise exception 'El objeto del voucher no existe'
      using errcode = '22023', hint = 'PAYMENT_VOUCHER_OBJECT_NOT_FOUND';
  end if;

  select p.id
    into v_existing_id
  from public.payments p
  where p.academy_id = v_charge_academy_id
    and p.reference = v_reference
    and p.id <> p_payment_id;

  if v_existing_id is not null then
    raise exception 'La referencia bancaria ya fue registrada'
      using errcode = '23505', hint = 'PAYMENT_DUPLICATE_REFERENCE';
  end if;

  select coalesce(sum(p.amount), 0)
    into v_paid
  from public.payments p
  where p.charge_id = p_charge_id
    and p.status = 'confirmed';

  v_balance := v_charge_amount - v_paid;

  if p_amount > v_balance then
    raise exception 'El pago excede el saldo del cargo'
      using errcode = '23514', hint = 'PAYMENT_OVERPAY';
  end if;

  begin
    insert into public.payments (
      id, academy_id, charge_id, amount, paid_at, method, reference,
      voucher_path, status, created_by
    )
    values (
      p_payment_id, v_charge_academy_id, p_charge_id, p_amount, p_paid_at,
      p_method, v_reference, v_voucher_path, 'confirmed', (select auth.uid())
    );
  exception
    when unique_violation then
      select p.*
        into v_payment
      from public.payments p
      where p.id = p_payment_id;

      if v_payment.id is not null
         and v_payment.status = 'confirmed'
         and v_payment.charge_id = p_charge_id
         and v_payment.amount = p_amount
         and v_payment.paid_at = p_paid_at
         and v_payment.method = p_method
         and v_payment.reference = v_reference
         and v_payment.voucher_path = v_voucher_path then
        select coalesce(sum(p.amount), 0)
          into v_paid
        from public.payments p
        where p.charge_id = p_charge_id
          and p.status = 'confirmed';

        v_balance := v_charge_amount - v_paid;

        return query
        select
          v_payment.id,
          v_payment.status::text,
          v_payment.amount,
          v_balance,
          v_enrollment_status,
          true;
        return;
      end if;

      raise exception 'La referencia o el pago ya existen'
        using errcode = '23505', hint = 'PAYMENT_DUPLICATE_REFERENCE';
  end;

  if v_charge_type = 'registration'
     and (v_balance - p_amount) = 0
     and v_enrollment_status in ('pending', 'exception') then
    begin
      update public.enrollments e
      set status = 'active'
      where e.id = p_enrollment_id
      returning e.status into v_enrollment_status;
    exception
      when check_violation then
        get stacked diagnostics v_hint = pg_exception_hint;
        if v_hint = 'GROUP_FULL' then
          raise exception 'No hay cupo para activar la matrícula'
            using errcode = '23514', hint = 'PAYMENT_GROUP_FULL';
        end if;
        raise;
    end;
  end if;

  return query
  select
    p_payment_id,
    'confirmed'::text,
    p_amount,
    v_balance - p_amount,
    v_enrollment_status,
    false;
end;
$$;
