create table if not exists public.quotes(code text primary key, price numeric(8,2) not null check(price between 1 and 66), change numeric not null default 0, bonus integer not null default 0);
create table if not exists public.market_events(id text primary key, code text not null references public.quotes, kind text not null, before_price numeric not null, after_price numeric not null, created_at timestamptz default now());
create table if not exists public.market_status(id integer primary key, last_success timestamptz, message text);
insert into public.market_status(id,message) values(1,'Aguardando coleta') on conflict do nothing;
insert into public.quotes(code,price) values ('FLA',12.5),('PAL',14.7),('COR',9.8),('SAO',10.2),('SAN',7.8),('VAS',8.5),('FLU',9.2),('BOT',11.4),('GRE',8.9),('INT',9.4),('CRU',10.8),('ATL',11.2),('BAH',8.1),('VIT',5.4),('BRA',6.3),('CAP',7.1),('CFC',6.2),('CHA',4.8),('REM',5.1),('MIR',6.9) on conflict do nothing;
alter table public.quotes enable row level security;
alter table public.market_events enable row level security;
alter table public.market_status enable row level security;
create or replace function public.apply_market_event(eid text, club text, kind_in text, pct numeric, rank_bonus integer default null) returns boolean language plpgsql set search_path=public as $$
declare q public.quotes%rowtype; next_price numeric; actual_pct numeric;
begin
select * into q from public.quotes where code=club for update;
if not found then return false; end if;
if exists(select 1 from public.market_events where id=eid) then return false; end if;
actual_pct:=pct;
if rank_bonus is not null then actual_pct:=rank_bonus-q.bonus; if actual_pct=0 then return false; end if; end if;
next_price:=greatest(1,least(66,round(q.price*(1+actual_pct/100),2)));
insert into public.market_events(id,code,kind,before_price,after_price) values(eid,club,kind_in,q.price,next_price);
update public.quotes set price=next_price,change=(next_price/q.price-1)*100,bonus=coalesce(rank_bonus,q.bonus) where code=club;
return true; end $$;
revoke all on function public.apply_market_event(text,text,text,numeric,integer) from public,anon,authenticated;
grant execute on function public.apply_market_event(text,text,text,numeric,integer) to service_role;

create table if not exists public.wallets(user_id uuid primary key references auth.users on delete cascade, cash bigint not null default 0 check(cash>=0));
create table if not exists public.positions(user_id uuid references public.wallets on delete cascade, code text references public.quotes, qty bigint not null check(qty>=0), primary key(user_id,code));
create table if not exists public.trades(user_id uuid references public.wallets on delete cascade, request_id uuid, code text references public.quotes, side text not null, qty bigint not null, total bigint not null, date timestamptz default now(), primary key(user_id,request_id));
alter table public.wallets enable row level security;
alter table public.positions enable row level security;
alter table public.trades enable row level security;
revoke all on public.wallets,public.positions,public.trades from anon,authenticated;
create or replace function public.wallet_snapshot() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); result jsonb;
begin
if u is null then raise exception 'Login necessário'; end if;
insert into public.wallets(user_id) values(u) on conflict do nothing;
perform 1 from public.wallets where user_id=u for update;
select jsonb_build_object('cash',cash,'hold',coalesce((select jsonb_object_agg(code,qty) from public.positions where user_id=u),'{}'::jsonb),'history',coalesce((select jsonb_agg(to_jsonb(h) order by h.date desc) from (select code,side,qty,total,date from public.trades where user_id=u order by date desc limit 100) h),'[]'::jsonb)) into result from public.wallets where user_id=u;
return result; end $$;
create or replace function public.execute_trade(club text, direction text, amount integer, expected_price numeric, rid uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); p numeric; cost bigint; available bigint; owned bigint;
begin
if u is null then raise exception 'Login necessário'; end if;
if amount is null or amount<1 or amount>100000 or direction is null or direction not in ('buy','sell') or rid is null then raise exception 'Operação inválida'; end if;
perform public.wallet_snapshot();
if exists(select 1 from public.trades where user_id=u and request_id=rid) then return public.wallet_snapshot(); end if;
select price into p from public.quotes where code=club for share;
if p is null or expected_price is distinct from p then raise exception 'Cotação mudou. Atualize e confirme novamente.'; end if;
cost:=amount*(p*100)::bigint;
select cash into available from public.wallets where user_id=u;
owned:=coalesce((select qty from public.positions where user_id=u and code=club),0);
if direction='buy' then
if available<cost then raise exception 'Saldo insuficiente'; end if;
update public.wallets set cash=cash-cost where user_id=u;
insert into public.positions values(u,club,amount) on conflict(user_id,code) do update set qty=public.positions.qty+excluded.qty;
else
if owned<amount then raise exception 'Quantidade insuficiente'; end if;
update public.wallets set cash=cash+cost where user_id=u;
update public.positions set qty=qty-amount where user_id=u and code=club;
end if;
insert into public.trades(user_id,request_id,code,side,qty,total) values(u,rid,club,direction,amount,cost);
return public.wallet_snapshot(); end $$;
revoke all on function public.wallet_snapshot(),public.execute_trade(text,text,integer,numeric,uuid) from public,anon;
grant execute on function public.wallet_snapshot(),public.execute_trade(text,text,integer,numeric,uuid) to authenticated;

-- Migração: altera apenas o saldo inicial de novas carteiras.
alter table public.wallets alter column cash set default 0;

revoke all on public.quotes,public.market_events,public.market_status from anon,authenticated;
grant select,insert,update on public.quotes,public.market_events,public.market_status to service_role;
