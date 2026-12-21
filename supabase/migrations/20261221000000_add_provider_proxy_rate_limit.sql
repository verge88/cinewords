create table if not exists public.provider_proxy_rate_limits (
  user_id uuid primary key references auth.users (id) on delete cascade,
  window_started_at timestamptz not null,
  request_count integer not null check (request_count > 0)
);

alter table public.provider_proxy_rate_limits enable row level security;

revoke all on table public.provider_proxy_rate_limits from anon, authenticated;
grant select, insert, update, delete
  on table public.provider_proxy_rate_limits to service_role;

create or replace function public.consume_provider_proxy_quota(
  p_user_id uuid,
  p_limit integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  allowed boolean;
begin
  insert into public.provider_proxy_rate_limits as existing (
    user_id,
    window_started_at,
    request_count
  )
  values (p_user_id, date_trunc('minute', now()), 1)
  on conflict (user_id) do update
  set
    window_started_at = case
      when existing.window_started_at <= now() - interval '1 minute'
        then date_trunc('minute', now())
      else existing.window_started_at
    end,
    request_count = case
      when existing.window_started_at <= now() - interval '1 minute' then 1
      else existing.request_count + 1
    end
  returning request_count <= p_limit into allowed;

  return allowed;
end;
$$;

revoke all on function public.consume_provider_proxy_quota(uuid, integer)
  from public, anon, authenticated;
grant execute on function public.consume_provider_proxy_quota(uuid, integer)
  to service_role;
