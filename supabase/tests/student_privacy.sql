\ir fixtures/staff.sql

select set_config('request.jwt.claims','{"sub":"d0000000-0000-4000-8000-000000000002","role":"authenticated"}',true);
select * from public.register_payment('55555555-5555-4555-8555-0000000000d1','55555555-5555-4555-8555-0000000000f1','55555555-5555-4555-8555-0000000000b1',200,'2026-12-04','bank_transfer','PRIVACY-FIXTURE','55555555-5555-4555-8555-555555555555/55555555-5555-4555-8555-0000000000d1/v.png');

insert into public.subjects(id,academy_id,name) values('e5140000-0000-4000-8000-000000000010','55555555-5555-4555-8555-555555555555','Privacidad');
insert into public.teacher_assignments(academy_id,teacher_id,group_id,subject_id) values('55555555-5555-4555-8555-555555555555','d0000000-0000-4000-8000-000000000003','55555555-5555-4555-8555-0000000000a1','e5140000-0000-4000-8000-000000000010');
insert into public.academies(id,name) values('e5140000-0000-4000-8000-000000000020','Otra academia de privacidad');

do $$
declare v_teacher uuid;v_cashier uuid;v_academy uuid;v_other uuid;v_count integer;v_id uuid;
begin
 select m.user_id,m.academy_id into v_teacher,v_academy from public.memberships m where role='teacher' and academy_id='55555555-5555-4555-8555-555555555555' limit 1;
 select user_id into v_cashier from public.memberships where academy_id=v_academy and role='cashier';
 select id into v_other from public.academies where id<>v_academy limit 1;
 perform set_config('test.teacher',v_teacher::text,true);perform set_config('test.cashier',v_cashier::text,true);perform set_config('test.academy',v_academy::text,true);perform set_config('test.other',v_other::text,true);
end $$;
set local role authenticated;
select set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('test.teacher'),'role','authenticated')::text,true);
do $$ begin
 begin perform document_id from public.students limit 1;raise exception 'El docente leyó el DNI';exception when insufficient_privilege then null;end;
 if (select count(*) from public.staff_students)<>0 then raise exception 'El docente accedió al directorio privado'; end if;
 if not exists(select 1 from public.students) then raise exception 'La lista mínima del docente quedó vacía'; end if;
 begin perform public.create_student(current_setting('test.academy')::uuid,'Prueba privacidad','88990011','Colegio','5to');raise exception 'El docente creó alumno';exception when insufficient_privilege then null;end;
end $$;
select set_config('request.jwt.claims',jsonb_build_object('sub',current_setting('test.cashier'),'role','authenticated')::text,true);
do $$ begin
 if not exists(select 1 from public.staff_students) then raise exception 'Secretaría perdió datos privados'; end if;
 if exists(select 1 from public.staff_students where academy_id<>current_setting('test.academy')::uuid) then raise exception 'Hay datos de otra academia'; end if;
 perform public.create_student(current_setting('test.academy')::uuid,'Prueba privacidad','88990011','Colegio','5to');
 if not exists(select 1 from public.staff_students where document_id='88990011') then raise exception 'No persistió el registro autorizado'; end if;
 begin perform public.create_student(current_setting('test.other')::uuid,'Prueba cruzada','88990012','Colegio','5to');raise exception 'Se creó alumno cruzado';exception when insufficient_privilege then null;end;
end $$;
reset role;
select 'PASS: datos privados, lista mínima, alta autorizada y aislamiento' as resultado;
rollback;
