-- Execute após supabase.sql. Conceda acesso apenas pelo SQL Editor.
create table if not exists public.admin_users(user_id uuid primary key references auth.users on delete cascade);
create table if not exists public.credit_audit(id uuid primary key, admin_id uuid not null, user_id uuid not null, delta bigint not null, balance_after bigint not null, reason text not null, created_at timestamptz not null default now());
alter table public.admin_users enable row level security;
alter table public.credit_audit enable row level security;
revoke all on public.admin_users,public.credit_audit from public,anon,authenticated;
create or replace function public.is_admin() returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.admin_users where user_id=auth.uid()) $$;
create or replace function public.admin_list(kind text, term text default '', page_no integer default 0) returns jsonb language plpgsql security definer set search_path='' as $$
declare result jsonb; offst bigint:=greatest(0,coalesce(page_no,0))::bigint*50;
begin
if not public.is_admin() then raise exception 'Acesso negado'; end if;
if kind='users' then
select jsonb_agg(to_jsonb(x)) into result from (select u.id,split_part(u.email,'@',1) as username,u.created_at,coalesce(w.cash,0) as cash,exists(select 1 from public.admin_users a where a.user_id=u.id) as admin from auth.users u left join public.wallets w on w.user_id=u.id where split_part(u.email,'@',1) ilike '%'||coalesce(term,'')||'%' order by u.created_at desc,u.id limit 50 offset offst) x;
elsif kind='trades' then
select jsonb_agg(to_jsonb(x)) into result from (select split_part(u.email,'@',1) as username,t.code,t.side,t.qty,t.total,t.date from public.trades t join auth.users u on u.id=t.user_id where split_part(u.email,'@',1) ilike '%'||coalesce(term,'')||'%' order by t.date desc,t.request_id limit 50 offset offst) x;
elsif kind='audit' then
select jsonb_agg(to_jsonb(x)) into result from (select a.*,split_part(u.email,'@',1) as username from public.credit_audit a left join auth.users u on u.id=a.user_id where coalesce(split_part(u.email,'@',1),'') ilike '%'||coalesce(term,'')||'%' order by a.created_at desc,a.id limit 50 offset offst) x;
else raise exception 'Consulta inválida'; end if;
return coalesce(result,'[]'::jsonb); end $$;
create or replace function public.admin_credit(target uuid, delta_cents bigint, reason_in text, rid uuid) returns bigint language plpgsql security definer set search_path='' as $$
declare bal bigint; old public.credit_audit%rowtype;
begin
if not public.is_admin() then raise exception 'Acesso negado'; end if;
if target is null or rid is null or delta_cents is null or delta_cents=0 or delta_cents not between -100000000 and 100000000 or reason_in is null or length(trim(reason_in)) not between 3 and 300 then raise exception 'Dados inválidos'; end if;
insert into public.wallets(user_id) values(target) on conflict do nothing;
select cash into bal from public.wallets where user_id=target for update;
select * into old from public.credit_audit where id=rid;
if found then if old.admin_id<>auth.uid() or old.user_id<>target or old.delta<>delta_cents or old.reason<>trim(reason_in) then raise exception 'Identificador já utilizado'; end if; return old.balance_after; end if;
if bal+delta_cents<0 then raise exception 'Saldo insuficiente'; end if;
bal:=bal+delta_cents;
update public.wallets set cash=bal where user_id=target;
insert into public.credit_audit values(rid,auth.uid(),target,delta_cents,bal,trim(reason_in),now());
return bal; end $$;
revoke all on function public.is_admin(),public.admin_list(text,text,integer),public.admin_credit(uuid,bigint,text,uuid) from public,anon,authenticated;
grant execute on function public.is_admin(),public.admin_list(text,text,integer),public.admin_credit(uuid,bigint,text,uuid) to authenticated;
-- Após cadastrar sua conta, substitua SEU_USUARIO e execute separadamente:
-- insert into public.admin_users select id from auth.users where email='SEU_USUARIO@login.brasileiro-online.invalid' on conflict do nothing;
