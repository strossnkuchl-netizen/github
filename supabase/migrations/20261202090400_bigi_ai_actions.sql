-- =============================================================================
-- BIGI — Migration 05: KI-Aktionsmodul (vorschlagen → bestätigen → ausführen → protokollieren)
--
-- Die KI schreibt nie direkt Geschäftsdaten. Sie kann über bigi_propose_action()
-- nur einen OFFENEN Vorschlag anlegen. Der Mensch bestätigt mit
-- bigi_decide_action(); dabei werden die Berechtigungen des AKTUELLEN Benutzers erneut geprüft
-- und die Aktion in einer Transaktion ausgeführt, in audit_logs mit origin = 'ai' markiert.
-- Ein Vorschlag wird höchstens einmal ausgeführt (Zeilensperre + Statusprüfung).
-- =============================================================================

create or replace function public.bigi_propose_action(
  p_action_type     text,
  p_summary         text,
  p_payload         jsonb,
  p_location_id     uuid default null,
  p_conversation_id uuid default null,
  p_idempotency_key text default null)
returns uuid
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if p_payload is null or jsonb_typeof(p_payload) <> 'object' or length(p_payload::text) > 20000 then
    raise exception 'Ungültige Nutzdaten' using errcode = '22023';
  end if;
  if p_summary is null or length(trim(p_summary)) = 0 or length(p_summary) > 1000 then
    raise exception 'Ungültige Zusammenfassung' using errcode = '22023';
  end if;

  -- Was jede Rolle überhaupt vorschlagen darf.
  if not public.bigi_is_admin() then
    if p_action_type = 'stock_movement' then
      if p_location_id is null or not (public.bigi_has_permission('warehouse.load', p_location_id)
                                       or public.bigi_has_permission('warehouse.unload', p_location_id)) then
        raise exception 'Zugriff verweigert' using errcode = '42501';
      end if;
    elsif p_action_type in ('create_reservation', 'cancel_reservation') then
      if p_location_id is null or not public.bigi_has_permission('reservations.manage', p_location_id) then
        raise exception 'Zugriff verweigert' using errcode = '42501';
      end if;
    elsif p_action_type in ('upsert_customer_table_preference', 'add_customer_preference') then
      if not public.bigi_has_permission('customers.preferences.write') then
        raise exception 'Zugriff verweigert' using errcode = '42501';
      end if;
    elsif p_action_type = 'floor_plan_update' then
      if p_location_id is null or not public.bigi_has_permission('floor_plan.edit', p_location_id) then
        raise exception 'Zugriff verweigert' using errcode = '42501';
      end if;
    else
      raise exception 'Aktion der Geschäftsleitung vorbehalten' using errcode = '42501';
    end if;
  end if;

  if p_idempotency_key is not null then
    select id into v_id from public.ai_action_proposals
     where idempotency_key = p_idempotency_key and profile_id = auth.uid();
    if v_id is not null then
      return v_id;
    end if;
  end if;

  insert into public.ai_action_proposals (profile_id, conversation_id, action_type, location_id, summary, payload, idempotency_key)
  values (auth.uid(), p_conversation_id, p_action_type, p_location_id, trim(p_summary), p_payload, p_idempotency_key)
  returning id into v_id;
  return v_id;
end;
$$;

-- Ausführung eines einzelnen Vorschlags. Jeder Zweig ruft dieselben geschützten RPCs auf,
-- die auch ein Mensch nutzen würde: Berechtigungen und Constraints sind identisch.
create or replace function public.bigi_execute_action(p public.ai_action_proposals)
returns jsonb
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  d jsonb := p.payload;
  v_id uuid;
  v_plan uuid;
  v_shift uuid;
  s jsonb;
  b jsonb;
  t jsonb;
begin
  case p.action_type
  when 'create_reservation' then
    v_id := public.bigi_create_reservation(
      p_location         => (d ->> 'location_id')::uuid,
      p_starts_at        => (d ->> 'starts_at')::timestamptz,
      p_party_size       => (d ->> 'party_size')::int,
      p_table_ids        => array(select jsonb_array_elements_text(coalesce(d -> 'table_ids', '[]'::jsonb))::uuid),
      p_guest_name       => d ->> 'guest_name',
      p_customer_id      => nullif(d ->> 'customer_id', '')::uuid,
      p_duration_minutes => nullif(d ->> 'duration_minutes', '')::int,
      p_guest_phone      => d ->> 'guest_phone',
      p_special_requests => d ->> 'special_requests',
      p_notes            => d ->> 'notes',
      p_source           => 'ai',
      p_idempotency_key  => 'ai:' || p.id::text);
    return jsonb_build_object('reservation_id', v_id);

  when 'cancel_reservation' then
    perform public.bigi_cancel_reservation((d ->> 'reservation_id')::uuid, d ->> 'reason');
    return jsonb_build_object('reservation_id', d ->> 'reservation_id', 'status', 'cancelled');

  when 'upsert_customer_table_preference' then
    if not public.bigi_has_permission('customers.preferences.write') then
      raise exception 'Zugriff verweigert' using errcode = '42501';
    end if;
    update public.customer_table_preferences
       set active = false
     where customer_id = (d ->> 'customer_id')::uuid
       and condition = coalesce(d ->> 'condition', 'any')
       and active
       and (rank = coalesce((d ->> 'rank')::smallint, 1) or table_id = (d ->> 'table_id')::uuid);
    insert into public.customer_table_preferences (customer_id, table_id, condition, rank, source, confirmed_at, confirmed_by)
    values ((d ->> 'customer_id')::uuid, (d ->> 'table_id')::uuid, coalesce(d ->> 'condition', 'any'),
            coalesce((d ->> 'rank')::smallint, 1), 'explicit', now(), auth.uid())
    returning id into v_id;
    return jsonb_build_object('customer_table_preference_id', v_id);

  when 'add_customer_preference' then
    if not public.bigi_has_permission('customers.preferences.write') then
      raise exception 'Zugriff verweigert' using errcode = '42501';
    end if;
    insert into public.customer_preferences (customer_id, location_id, category, value, condition, source, confirmed_at, confirmed_by)
    values ((d ->> 'customer_id')::uuid, nullif(d ->> 'location_id', '')::uuid, d ->> 'category', d ->> 'value',
            d ->> 'condition', coalesce(d ->> 'source', 'explicit'),
            case when coalesce(d ->> 'source', 'explicit') = 'explicit' then now() end,
            case when coalesce(d ->> 'source', 'explicit') = 'explicit' then auth.uid() end)
    returning id into v_id;
    return jsonb_build_object('customer_preference_id', v_id);

  when 'staff_plan' then
    if not public.bigi_is_admin() then
      raise exception 'Zugriff verweigert' using errcode = '42501';
    end if;
    insert into public.weekly_staff_plans (location_id, week_start, version, status, source, notes)
    values (nullif(d ->> 'location_id', '')::uuid, (d ->> 'week_start')::date,
            coalesce((select max(version) + 1 from public.weekly_staff_plans
                       where week_start = (d ->> 'week_start')::date
                         and location_id is not distinct from nullif(d ->> 'location_id', '')::uuid), 1),
            'proposed', 'ai', d ->> 'notes')
    returning id into v_plan;
    for t in select * from jsonb_array_elements(coalesce(d -> 'targets', '[]'::jsonb)) loop
      insert into public.weekly_staff_plan_targets (plan_id, employee_id, target_hours, rest_dates, note)
      values (v_plan, (t ->> 'employee_id')::uuid, nullif(t ->> 'target_hours', '')::numeric,
              array(select jsonb_array_elements_text(coalesce(t -> 'rest_dates', '[]'::jsonb))::date), t ->> 'note');
    end loop;
    for s in select * from jsonb_array_elements(coalesce(d -> 'shifts', '[]'::jsonb)) loop
      insert into public.employee_shifts (plan_id, employee_id, location_id, work_date, starts_at, ends_at, role, notes)
      values (v_plan, (s ->> 'employee_id')::uuid, (s ->> 'location_id')::uuid, (s ->> 'work_date')::date,
              (s ->> 'starts_at')::timestamptz, (s ->> 'ends_at')::timestamptz, s ->> 'role', s ->> 'notes')
      returning id into v_shift;
      for b in select * from jsonb_array_elements(coalesce(s -> 'breaks', '[]'::jsonb)) loop
        insert into public.employee_shift_breaks (shift_id, starts_at, ends_at, paid)
        values (v_shift, (b ->> 'starts_at')::timestamptz, (b ->> 'ends_at')::timestamptz, coalesce((b ->> 'paid')::boolean, false));
      end loop;
    end loop;
    return jsonb_build_object(
      'plan_id', v_plan,
      'validation', coalesce((select jsonb_agg(to_jsonb(v)) from public.bigi_validate_staff_plan(v_plan) v), '[]'::jsonb));

  else
    -- stock_movement, floor_plan_update, supplier_order, recipe: werden nach der
    -- Inventur der bestehenden RPCs angebunden (Signaturen von move_stock / apply_stock_movement).
    raise exception 'Aktion % kann noch nicht automatisch ausgeführt werden', p.action_type using errcode = '0A000';
  end case;
end;
$$;
revoke all on function public.bigi_execute_action(public.ai_action_proposals) from public, anon, authenticated;

create or replace function public.bigi_decide_action(p_proposal_id uuid, p_decision text, p_note text default null)
returns jsonb
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  p public.ai_action_proposals;
  v_result jsonb;
begin
  if p_decision not in ('approved', 'rejected') then
    raise exception 'Ungültige Entscheidung' using errcode = '22023';
  end if;

  select * into p from public.ai_action_proposals where id = p_proposal_id for update;
  if p.id is null or (p.profile_id <> auth.uid() and not public.bigi_is_admin()) then
    raise exception 'Vorschlag nicht gefunden' using errcode = 'P0002';
  end if;
  if p.status <> 'pending' then
    raise exception 'Vorschlag bereits bearbeitet (%)', p.status using errcode = '23514';
  end if;
  if p.expires_at < now() then
    update public.ai_action_proposals set status = 'expired' where id = p.id;
    return jsonb_build_object('status', 'expired');
  end if;

  insert into public.ai_action_approvals (proposal_id, decided_by, decision, note)
  values (p.id, auth.uid(), p_decision, p_note);

  if p_decision = 'rejected' then
    update public.ai_action_proposals set status = 'rejected' where id = p.id;
    return jsonb_build_object('status', 'rejected');
  end if;

  perform set_config('bigi.origin', 'ai', true);
  perform set_config('bigi.ai_proposal_id', p.id::text, true);
  begin
    v_result := public.bigi_execute_action(p);
    update public.ai_action_proposals
       set status = 'executed', executed_at = now(), result = v_result
     where id = p.id;
  exception when others then
    -- die Subtransaktion wird zurückgerollt: von der Aktion bleibt nichts bestehen
    update public.ai_action_proposals set status = 'failed', error = sqlerrm where id = p.id;
    v_result := jsonb_build_object('status', 'failed', 'error', sqlerrm);
    perform set_config('bigi.origin', 'manual', true);
    perform set_config('bigi.ai_proposal_id', '', true);
    return v_result;
  end;
  perform set_config('bigi.origin', 'manual', true);
  perform set_config('bigi.ai_proposal_id', '', true);
  return jsonb_build_object('status', 'executed', 'result', v_result);
end;
$$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'public.bigi_propose_action(text, text, jsonb, uuid, uuid, text)',
    'public.bigi_decide_action(uuid, text, text)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end;
$$;
