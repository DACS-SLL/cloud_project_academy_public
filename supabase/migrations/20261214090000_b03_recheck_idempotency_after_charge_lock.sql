-- B03: reintentos simultáneos del mismo payment_id.
-- Conserva firma, permisos y códigos del contrato; no modifica migraciones previas.
-- CREATE OR REPLACE conserva el propietario y ACL de la función existente.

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
