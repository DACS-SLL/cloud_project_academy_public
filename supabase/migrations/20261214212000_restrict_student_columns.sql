-- Aplicar después de publicar el frontend que usa staff_students/create_student.
-- Las filas siguen limitadas por academia y asignación mediante RLS.
revoke select on public.students from authenticated;
grant select (id, academy_id, full_name, group_id) on public.students to authenticated;
