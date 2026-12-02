-- Assertion helpers for supabase/tests/sql (local runner only).
create schema if not exists tests;
grant usage on schema tests to anon, authenticated;

-- Impersonate a user for the rest of the transaction (null = no JWT).
create or replace function tests.login(p_user uuid) returns void
language sql as $$ select set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true); $$;

-- Assert that a statement fails, optionally with a message containing p_like.
create or replace function tests.throws(p_sql text, p_like text default null) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if p_like is not null and sqlerrm not ilike '%' || p_like || '%' then
      raise exception 'Expected error like "%", got "%" for: %', p_like, sqlerrm, p_sql;
    end if;
    return;
  end;
  raise exception 'Expected an error (%) but the statement succeeded: %', coalesce(p_like, 'any'), p_sql;
end;
$$;

create or replace function tests.eq(p_actual anyelement, p_expected anyelement, p_message text) returns void
language plpgsql as $$
begin
  if p_actual is distinct from p_expected then
    raise exception 'FAIL %: expected %, got %', p_message, p_expected, p_actual;
  end if;
end;
$$;

create or replace function tests.ok(p_condition boolean, p_message text) returns void
language plpgsql as $$
begin
  if p_condition is distinct from true then
    raise exception 'FAIL %', p_message;
  end if;
end;
$$;

grant execute on all functions in schema tests to anon, authenticated;
