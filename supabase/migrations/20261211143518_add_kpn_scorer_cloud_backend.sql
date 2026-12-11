create table public.scorer_config (
  id text primary key check (id = 'main'),
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);
create table public.scorer_teams (
  id text primary key,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);
create table public.scorer_matches (
  id text primary key,
  data jsonb not null default '{}'::jsonb,
  lock_user_id uuid references auth.users(id),
  lock_device_id text,
  lock_name text,
  lock_expires_at timestamptz,
  updated_at timestamptz not null default now(),
  updated_by uuid references auth.users(id)
);

alter table public.scorer_config enable row level security;
alter table public.scorer_teams enable row level security;
alter table public.scorer_matches enable row level security;

grant select on public.scorer_config, public.scorer_teams, public.scorer_matches to anon, authenticated;
grant insert, update, delete on public.scorer_config, public.scorer_teams, public.scorer_matches to authenticated;

create policy "scorer config public read" on public.scorer_config for select to anon, authenticated using (true);
create policy "scorer teams public read" on public.scorer_teams for select to anon, authenticated using (true);
create policy "scorer matches public read" on public.scorer_matches for select to anon, authenticated using (true);

create policy "scorer config operator insert" on public.scorer_config for insert to authenticated with check ((select private.is_operator()));
create policy "scorer config operator update" on public.scorer_config for update to authenticated using ((select private.is_operator())) with check ((select private.is_operator()));
create policy "scorer config operator delete" on public.scorer_config for delete to authenticated using ((select private.is_operator()));

create policy "scorer teams operator insert" on public.scorer_teams for insert to authenticated with check ((select private.is_operator()));
create policy "scorer teams operator update" on public.scorer_teams for update to authenticated using ((select private.is_operator())) with check ((select private.is_operator()));
create policy "scorer teams operator delete" on public.scorer_teams for delete to authenticated using ((select private.is_operator()));

create policy "scorer matches operator insert" on public.scorer_matches for insert to authenticated
with check ((select private.is_operator()) and (data->>'status' is distinct from 'live' or lock_user_id = (select auth.uid())));
create policy "scorer matches operator update" on public.scorer_matches for update to authenticated
using ((select private.is_operator()) and ((data->>'status' is distinct from 'live') or lock_user_id = (select auth.uid()) or lock_expires_at <= now()))
with check ((select private.is_operator()) and ((data->>'status' is distinct from 'live') or lock_user_id = (select auth.uid())));
create policy "scorer matches operator delete" on public.scorer_matches for delete to authenticated using ((select private.is_operator()));

create or replace function public.scorer_patch_document(p_collection text, p_id text, p_patch jsonb)
returns jsonb language plpgsql security invoker set search_path = public, pg_temp as $$
declare v_data jsonb; v_key text; v_value jsonb;
begin
  if not (select private.is_operator()) then raise exception 'operator_required' using errcode = '42501'; end if;
  if p_collection not in ('scorer_config','scorer_teams','scorer_matches') then raise exception 'invalid_collection'; end if;
  if p_patch is null or jsonb_typeof(p_patch) <> 'object' then raise exception 'invalid_patch'; end if;
  execute format('select data from public.%I where id = $1', p_collection) into v_data using p_id;
  if v_data is null then raise exception 'document_not_found' using errcode = 'P0002'; end if;
  for v_key, v_value in select key, value from jsonb_each(p_patch) loop
    if v_value = '{"__delete__":true}'::jsonb then v_data := v_data - v_key;
    else v_data := jsonb_set(v_data, array[v_key], v_value, true); end if;
  end loop;
  execute format(
    'update public.%I set data = $2, updated_by = auth.uid(), updated_at = now()' ||
    case when p_collection = 'scorer_matches' then ', lock_expires_at = case when $2->>''status'' = ''live'' then now() + interval ''10 minutes'' else lock_expires_at end' else '' end ||
    ' where id = $1 returning data', p_collection
  ) into v_data using p_id, v_data;
  return v_data;
end;
$$;

create or replace function public.scorer_claim_match(p_match_id text, p_device_id text, p_owner_name text)
returns jsonb language plpgsql security invoker set search_path = public, pg_temp as $$
declare v_match public.scorer_matches%rowtype; v_lock jsonb;
begin
  if not (select private.is_operator()) then raise exception 'operator_required' using errcode = '42501'; end if;
  select * into v_match from public.scorer_matches where id = p_match_id for update;
  if not found then raise exception 'match_not_found' using errcode = 'P0002'; end if;
  if v_match.lock_user_id is not null and v_match.lock_expires_at > now()
     and (v_match.lock_user_id <> (select auth.uid()) or v_match.lock_device_id <> p_device_id) then
    return jsonb_build_object('ok', false, 'name', coalesce(v_match.lock_name,'another scorer'), 'expires_at', v_match.lock_expires_at);
  end if;
  v_lock := jsonb_build_object('id', (select auth.uid())::text || ':' || p_device_id,
    'name', coalesce(nullif(p_owner_name,''),'Scorer'), 'at', floor(extract(epoch from now()) * 1000)::bigint);
  update public.scorer_matches set lock_user_id = (select auth.uid()), lock_device_id = p_device_id,
    lock_name = coalesce(nullif(p_owner_name,''),'Scorer'), lock_expires_at = now() + interval '10 minutes',
    data = jsonb_set(data, '{lock}', v_lock, true), updated_by = (select auth.uid()), updated_at = now()
  where id = p_match_id;
  return jsonb_build_object('ok', true, 'lock', v_lock);
end;
$$;

revoke all on function public.scorer_patch_document(text,text,jsonb) from public;
revoke all on function public.scorer_claim_match(text,text,text) from public;
grant execute on function public.scorer_patch_document(text,text,jsonb) to authenticated;
grant execute on function public.scorer_claim_match(text,text,text) to authenticated;

do $$
begin
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='scorer_config') then alter publication supabase_realtime add table public.scorer_config; end if;
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='scorer_teams') then alter publication supabase_realtime add table public.scorer_teams; end if;
  if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='scorer_matches') then alter publication supabase_realtime add table public.scorer_matches; end if;
end $$;