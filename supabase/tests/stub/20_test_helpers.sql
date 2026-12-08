-- Prüfhilfen für supabase/tests/sql (nur lokaler Testlauf).
create schema if not exists tests;
grant usage on schema tests to anon, authenticated;

-- Für den Rest der Transaktion als Benutzer agieren (null = kein JWT).
create or replace function tests.login(p_user uuid) returns void
language sql as $$ select set_config('request.jwt.claim.sub', coalesce(p_user::text, ''), true); $$;

-- Prüft, dass eine Anweisung fehlschlägt, optional mit einer Meldung, die p_like enthält.
create or replace function tests.throws(p_sql text, p_like text default null) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if p_like is not null and sqlerrm not ilike '%' || p_like || '%' then
      raise exception 'Erwarteter Fehler wie „%“, erhalten „%“ bei: %', p_like, sqlerrm, p_sql;
    end if;
    return;
  end;
  raise exception 'Fehler erwartet (%), aber die Anweisung war erfolgreich: %', coalesce(p_like, 'beliebig'), p_sql;
end;
$$;

create or replace function tests.eq(p_actual anyelement, p_expected anyelement, p_message text) returns void
language plpgsql as $$
begin
  if p_actual is distinct from p_expected then
    raise exception 'FEHLGESCHLAGEN %: erwartet %, erhalten %', p_message, p_expected, p_actual;
  end if;
end;
$$;

create or replace function tests.ok(p_condition boolean, p_message text) returns void
language plpgsql as $$
begin
  if p_condition is distinct from true then
    raise exception 'FEHLGESCHLAGEN %', p_message;
  end if;
end;
$$;

grant execute on all functions in schema tests to anon, authenticated;
