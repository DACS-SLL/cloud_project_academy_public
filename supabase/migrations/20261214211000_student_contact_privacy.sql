-- Compatibilidad: desplegar la lectura de staff_students antes de restringir students.

create view public.staff_students with (security_barrier=true) as
  select s.* from public.students s
  where public.has_academy_role(s.academy_id,'{admin,cashier}'::public.membership_role[]);
revoke all on public.staff_students from public,anon;
grant select on public.staff_students to authenticated,service_role;

create function public.create_student(
  p_academy_id uuid,p_full_name text,p_document_id text,p_school text,p_grade text
) returns setof public.students
language plpgsql security definer set search_path='' as $$
begin
  if not public.has_academy_role(p_academy_id,'{admin,cashier}'::public.membership_role[]) then
    raise exception 'Sin permiso para registrar alumnos' using errcode='42501',hint='ACCESS_DENIED';
  end if;
  if char_length(btrim(coalesce(p_full_name,'')))=0 or coalesce(p_document_id,'') !~ '^[0-9]{8}$' then
    raise exception 'Nombre y DNI válidos son obligatorios' using errcode='22023',hint='INVALID_STUDENT';
  end if;
  return query insert into public.students(academy_id,full_name,document_id,school,grade)
    values(p_academy_id,btrim(p_full_name),p_document_id,btrim(p_school),btrim(p_grade)) returning *;
end;
$$;
revoke all on function public.create_student(uuid,text,text,text,text) from public,anon;
grant execute on function public.create_student(uuid,text,text,text,text) to authenticated;
