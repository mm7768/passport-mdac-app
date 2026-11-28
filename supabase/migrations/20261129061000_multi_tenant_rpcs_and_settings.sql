-- Multi-tenant strict peer isolation (Part 2: All User SECDEF RPCs, Settings RPCs, Worker RPCs)

BEGIN;

-- ============================================================================
-- 1. Core tenant assertion helpers
-- ============================================================================

CREATE OR REPLACE FUNCTION private.assert_same_tenant_customers(p_customer_ids uuid[])
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tid uuid := private.current_tenant_id();
BEGIN
  IF auth.role() = 'service_role' THEN RETURN; END IF;
  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'active user required' USING ERRCODE = '42501';
  END IF;
  IF p_customer_ids IS NULL OR cardinality(p_customer_ids) = 0 THEN RETURN; END IF;
  IF EXISTS (
    SELECT 1
    FROM unnest(p_customer_ids) AS req(id)
    LEFT JOIN public.customers c ON c.id = req.id
    WHERE c.id IS NULL OR c.tenant_id IS DISTINCT FROM v_tid
  ) THEN
    RAISE EXCEPTION 'Customer not found in current workspace' USING ERRCODE = '42501';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.assert_same_tenant_orders(p_order_ids uuid[])
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tid uuid := private.current_tenant_id();
BEGIN
  IF auth.role() = 'service_role' THEN RETURN; END IF;
  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'active user required' USING ERRCODE = '42501';
  END IF;
  IF p_order_ids IS NULL OR cardinality(p_order_ids) = 0 THEN RETURN; END IF;
  IF EXISTS (
    SELECT 1
    FROM unnest(p_order_ids) AS req(id)
    LEFT JOIN public.customer_cases cc ON cc.id = req.id
    WHERE cc.id IS NULL OR cc.tenant_id IS DISTINCT FROM v_tid
  ) THEN
    RAISE EXCEPTION 'Order not found in current workspace' USING ERRCODE = '42501';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.assert_same_tenant_batches(p_batch_ids uuid[])
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tid uuid := private.current_tenant_id();
BEGIN
  IF auth.role() = 'service_role' THEN RETURN; END IF;
  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'active user required' USING ERRCODE = '42501';
  END IF;
  IF p_batch_ids IS NULL OR cardinality(p_batch_ids) = 0 THEN RETURN; END IF;
  IF EXISTS (
    SELECT 1
    FROM unnest(p_batch_ids) AS req(id)
    LEFT JOIN public.automation_batches b ON b.id = req.id
    WHERE b.id IS NULL OR b.tenant_id IS DISTINCT FROM v_tid
  ) THEN
    RAISE EXCEPTION 'Automation batch not found in current workspace' USING ERRCODE = '42501';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.assert_same_tenant_item(p_item_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tid uuid := private.current_tenant_id();
BEGIN
  IF auth.role() = 'service_role' THEN RETURN; END IF;
  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'active user required' USING ERRCODE = '42501';
  END IF;
  IF p_item_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.automation_items i
    WHERE i.id = p_item_id AND i.tenant_id = v_tid
  ) THEN
    RAISE EXCEPTION 'Automation item not found in current workspace' USING ERRCODE = '42501';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.assert_same_tenant_ocr_result(p_ocr_result_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tid uuid := private.current_tenant_id();
BEGIN
  IF auth.role() = 'service_role' THEN RETURN; END IF;
  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'active user required' USING ERRCODE = '42501';
  END IF;
  IF p_ocr_result_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.ocr_results r
    WHERE r.id = p_ocr_result_id AND r.tenant_id = v_tid
  ) THEN
    RAISE EXCEPTION 'OCR result not found in current workspace' USING ERRCODE = '42501';
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.assert_same_tenant_human_evidence(p_check_id uuid, p_type text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tid uuid := private.current_tenant_id();
  v_type text := upper(trim(coalesce(p_type, '')));
BEGIN
  IF auth.role() = 'service_role' THEN RETURN; END IF;
  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'active user required' USING ERRCODE = '42501';
  END IF;
  IF v_type = 'REGISTRATION_CHECK' THEN
    IF NOT EXISTS (SELECT 1 FROM public.registration_checks WHERE id = p_check_id AND tenant_id = v_tid) THEN
      RAISE EXCEPTION 'Registration check not found in current workspace' USING ERRCODE = '42501';
    END IF;
  ELSIF v_type = 'VISIT_PASS_CHECK' THEN
    IF NOT EXISTS (SELECT 1 FROM public.visit_pass_checks WHERE id = p_check_id AND tenant_id = v_tid) THEN
      RAISE EXCEPTION 'Visit pass check not found in current workspace' USING ERRCODE = '42501';
    END IF;
  ELSE
    IF NOT EXISTS (SELECT 1 FROM public.registration_checks WHERE id = p_check_id AND tenant_id = v_tid)
       AND NOT EXISTS (SELECT 1 FROM public.visit_pass_checks WHERE id = p_check_id AND tenant_id = v_tid) THEN
      RAISE EXCEPTION 'Evidence record not found in current workspace' USING ERRCODE = '42501';
    END IF;
  END IF;
END;
$$;

-- ============================================================================
-- 2. Harden shared guard functions (batch mutation + operational batch + hard delete)
-- ============================================================================

CREATE OR REPLACE FUNCTION private.assert_batch_mutation_access(p_batch_ids uuid[])
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_is_owner boolean;
  v_tid uuid;
begin
  if auth.role() = 'service_role' then return true; end if;

  select p.role = 'OWNER', p.tenant_id into v_is_owner, v_tid
  from public.profiles p
  where p.id = auth.uid() and p.is_active and p.deleted_at is null
    and p.access_mode = 'FULL'
    and (p.access_expires_at is null or p.access_expires_at > now());
  if not found then
    raise exception 'active full-access user required'
      using errcode = '42501';
  end if;

  perform 1 from public.automation_batches b
  where b.id = any(p_batch_ids)
  order by b.id for update;
  if exists (
    select 1 from unnest(p_batch_ids) as selected(batch_id)
    left join public.automation_batches b on b.id = selected.batch_id
    where b.id is null
       or b.tenant_id is distinct from v_tid
       or (not v_is_owner and b.created_by is distinct from auth.uid())
  ) then
    raise exception 'batch owner or Owner required' using errcode = '42501';
  end if;
  return v_is_owner;
end;
$function$;

CREATE OR REPLACE FUNCTION private.assert_operational_batch_mutation(p_batch_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := auth.uid();
  v_tid uuid := private.current_tenant_id();
  v_creator uuid;
  v_batch_tid uuid;
begin
  if v_actor is null or v_tid is null or not private.can_mutate_user() then
    raise exception 'active full-access user required' using errcode='42501';
  end if;
  perform 1 from public.customers c where c.id in (
    select cc.customer_id from public.customer_cases cc
    join public.operational_batch_items bi on bi.order_id=cc.id
    where bi.batch_id=p_batch_id
  ) order by c.id for update;
  select b.created_by, b.tenant_id into v_creator, v_batch_tid
  from public.operational_batches b
  where b.id=p_batch_id for update;
  if not found or v_batch_tid is distinct from v_tid then
    raise exception 'Operational Batch not found' using errcode='P0002';
  end if;
  if not private.is_owner() and v_creator is distinct from v_actor then
    raise exception 'Batch creator or Owner required' using errcode='42501';
  end if;

  perform 1 from public.customer_cases cc
  join public.operational_batch_items bi on bi.order_id=cc.id
  where bi.batch_id=p_batch_id order by cc.id for update of cc;
  if exists (
    select 1 from public.customer_cases cc
    join public.operational_batch_items bi on bi.order_id=cc.id
    where bi.batch_id=p_batch_id
      and (cc.tenant_id is distinct from v_tid or (not private.is_owner() and cc.created_by is distinct from v_actor))
  ) then
    raise exception 'Order creator or Owner required' using errcode='42501';
  end if;
end;
$function$;

-- Hard-delete tenant guard (covers preview, create job, complete)
DO $$
BEGIN
  IF to_regprocedure('private.preview_customer_hard_delete_internal_before_tenant_guard(uuid[],uuid)') IS NULL THEN
    ALTER FUNCTION private.preview_customer_hard_delete_internal(uuid[], uuid)
      RENAME TO preview_customer_hard_delete_internal_before_tenant_guard;
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION private.preview_customer_hard_delete_internal(p_customer_ids uuid[], p_actor uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tid uuid := private.resolve_profile_tenant(p_actor);
BEGIN
  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'active user required' USING ERRCODE = '42501';
  END IF;
  IF p_customer_ids IS NOT NULL AND EXISTS (
    SELECT 1
    FROM unnest(p_customer_ids) AS req(id)
    LEFT JOIN public.customers c ON c.id = req.id
    WHERE c.id IS NULL OR c.tenant_id IS DISTINCT FROM v_tid
  ) THEN
    RAISE EXCEPTION 'Customer not found in current workspace' USING ERRCODE = '42501';
  END IF;
  RETURN private.preview_customer_hard_delete_internal_before_tenant_guard(p_customer_ids, p_actor);
END;
$$;

-- ============================================================================
-- 3. Update Read SECDEF RPCs: get_latest_task_dashboard & get_mdac_batch_memberships
-- ============================================================================

CREATE OR REPLACE FUNCTION public.get_mdac_batch_memberships()
 RETURNS TABLE(batch_id uuid, name text, created_at timestamp with time zone, customer_ids uuid[])
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_tid uuid := private.current_tenant_id();
begin
  if v_tid is null then
    raise exception 'active user required' using errcode = '42501';
  end if;
  return query
    select b.id, coalesce(nullif(trim(b.note),''),'1'), b.created_at,
      array_agg(i.customer_id order by i.created_at)
    from public.automation_batches b
    join public.automation_items i on i.batch_id = b.id
    where b.task_type = 'MDAC_REGISTRATION'
      and b.tenant_id = v_tid
      and i.tenant_id = v_tid
    group by b.id, b.note, b.created_at
    order by b.created_at desc;
end;
$function$;

CREATE OR REPLACE FUNCTION public.get_latest_task_dashboard()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
WITH tenant_ctx AS (
    SELECT private.current_tenant_id() AS tid
),
latest_batches AS (
    SELECT DISTINCT ON (b.task_type)
        b.id,
        b.task_type::text AS task_type,
        b.status::text AS status,
        b.total_count,
        b.success_count,
        b.failed_count,
        b.entry_date,
        b.exit_date,
        b.mdac_settings_snapshot,
        b.note,
        b.created_by,
        b.created_at,
        b.updated_at, b.attempt_count, b.lease_expires_at
    FROM public.automation_batches b
    CROSS JOIN tenant_ctx tc
    WHERE tc.tid IS NOT NULL
      AND b.tenant_id = tc.tid
      AND b.task_type IN ('MDAC_REGISTRATION', 'GMAIL_PIN', 'REGISTRATION_CHECK', 'VISIT_PASS_CHECK')
    ORDER BY b.task_type, b.created_at DESC
),
batch_items AS (
    SELECT 
        i.batch_id,
        i.created_at AS item_created_at,
        jsonb_build_object(
            'id', i.id,
            'batch_id', i.batch_id,
            'customer_id', i.customer_id,
            'case_id', i.case_id,
            'submission_started_at', i.submission_started_at,
            'customer_snapshot', i.customer_snapshot,
            'status', i.status::text,
            'attempt_count', i.attempt_count,
            'error_code', i.error_code,
            'error_message', i.error_message,
            'result_unknown', i.result_unknown,
            'created_at', i.created_at,
            'updated_at', i.updated_at,
            'registration', CASE 
                WHEN lb.task_type = 'MDAC_REGISTRATION' AND reg.batch_item_id IS NOT NULL 
                THEN jsonb_build_object(
                    'batch_item_id', reg.batch_item_id,
                    'registration_no', reg.registration_no,
                    'registration_status', reg.registration_status,
                    'raw_summary', reg.raw_summary,
                    'screenshot_path', reg.screenshot_path,
                    'submitted_at', reg.submitted_at,
                    'result_confirmed_at', reg.result_confirmed_at,
                    'updated_at', reg.updated_at
                )
                ELSE NULL 
            END,
            'registration_check', CASE 
                WHEN lb.task_type = 'REGISTRATION_CHECK' AND rc.batch_item_id IS NOT NULL 
                THEN jsonb_build_object(
                    'batch_item_id', rc.batch_item_id,
                    'checked_at', rc.checked_at,
                    'result_status', rc.result_status,
                    'raw_summary', rc.raw_summary,
                    'normalized_status', rc.normalized_status,
                    'error_message', rc.error_message,
                    'screenshot_path', rc.screenshot_path,
                    'challenge_type', rc.challenge_type,
                    'submitted', rc.submitted,
                    'result_confirmed', rc.result_confirmed,
                    'updated_at', rc.updated_at
                )
                ELSE NULL 
            END,
            'visit_pass_check', CASE 
                WHEN lb.task_type = 'VISIT_PASS_CHECK' AND vpc.batch_item_id IS NOT NULL 
                THEN jsonb_build_object(
                    'batch_item_id', vpc.batch_item_id,
                    'checked_at', vpc.checked_at,
                    'result_status', vpc.result_status,
                    'raw_summary', vpc.raw_summary,
                    'normalized_status', vpc.normalized_status,
                    'error_message', vpc.error_message,
                    'screenshot_path', vpc.screenshot_path,
                    'challenge_type', vpc.challenge_type,
                    'submitted', vpc.submitted,
                    'result_confirmed', vpc.result_confirmed,
                    'updated_at', vpc.updated_at
                )
                ELSE NULL 
            END,
            'pin_record', CASE 
                WHEN lb.task_type = 'GMAIL_PIN' AND pin.batch_item_id IS NOT NULL 
                THEN jsonb_build_object(
                    'customer_id', pin.customer_id,
                    'batch_item_id', pin.batch_item_id,
                    'pin_value', pin.pin_value,
                    'status', pin.status,
                    'raw_summary', pin.raw_summary,
                    'received_at', pin.received_at,
                    'created_at', pin.created_at
                )
                ELSE NULL 
            END
        ) AS item_obj
    FROM public.automation_items i
    JOIN latest_batches lb ON lb.id = i.batch_id
    LEFT JOIN LATERAL (SELECT r.* FROM public.mdac_registrations r WHERE r.batch_item_id=i.id ORDER BY r.created_at DESC,r.id DESC LIMIT 1) reg ON true
    LEFT JOIN LATERAL (SELECT r.* FROM public.registration_checks r WHERE r.batch_item_id=i.id ORDER BY r.created_at DESC,r.id DESC LIMIT 1) rc ON true
    LEFT JOIN LATERAL (SELECT r.* FROM public.visit_pass_checks r WHERE r.batch_item_id=i.id ORDER BY r.created_at DESC,r.id DESC LIMIT 1) vpc ON true
    LEFT JOIN LATERAL (SELECT r.* FROM public.email_pin_records r WHERE r.batch_item_id=i.id ORDER BY r.created_at DESC,r.id DESC LIMIT 1) pin ON true
)
SELECT COALESCE(
    jsonb_agg(
        jsonb_build_object(
            'id', lb.id,
            'count_contract_version', 3,
            'attempt_count', lb.attempt_count,
            'lease_expires_at', lb.lease_expires_at,
            'task_type', lb.task_type,
            'status', lb.status,
            'total_count', counts.total_count,
            'success_count', counts.success_count,
            'failed_count', counts.failed_count,
            'entry_date', lb.entry_date,
            'exit_date', lb.exit_date,
            'mdac_settings_snapshot', lb.mdac_settings_snapshot,
            'note', lb.note,
            'created_by', lb.created_by,
            'created_at', lb.created_at,
            'updated_at', lb.updated_at,
            'items', COALESCE(
                (
                    SELECT jsonb_agg(bi.item_obj ORDER BY bi.item_created_at) 
                    FROM batch_items bi 
                    WHERE bi.batch_id = lb.id
                ),
                '[]'::jsonb
            )
        )
        ORDER BY lb.created_at DESC
    ),
    '[]'::jsonb
)
FROM latest_batches lb
CROSS JOIN LATERAL (
 SELECT count(*)::integer total_count,
 count(*) FILTER(WHERE i.status::text='SUCCEEDED')::integer success_count,
 count(*) FILTER(WHERE i.status::text='FAILED')::integer failed_count
 FROM public.automation_items i WHERE i.batch_id=lb.id
) counts;
$function$;

-- ============================================================================
-- 4. Update Per-Tenant Settings & Gmail Credentials RPCs
-- ============================================================================

CREATE OR REPLACE FUNCTION public.update_mdac_settings(
  p_mdac_email text,
  p_mdac_phone text,
  p_region_code text,
  p_travel_mode text,
  p_embark_country text,
  p_vessel text,
  p_accommodation_stay text,
  p_address1 text,
  p_address2 text DEFAULT ''::text,
  p_state_code text DEFAULT ''::text,
  p_city_code text DEFAULT ''::text,
  p_postcode text DEFAULT ''::text,
  p_pob_mode text DEFAULT 'NATIONALITY'::text
)
 RETURNS mdac_settings
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
declare
  v_tid uuid := private.current_tenant_id();
  v_settings public.mdac_settings;
  v_email text := trim(coalesce(p_mdac_email, ''));
  v_phone text := trim(coalesce(p_mdac_phone, ''));
  v_region text := trim(coalesce(p_region_code, ''));
  v_travel text := trim(coalesce(p_travel_mode, ''));
  v_embark text := upper(trim(coalesce(p_embark_country, '')));
  v_vessel text := trim(coalesce(p_vessel, ''));
  v_stay text := trim(coalesce(p_accommodation_stay, ''));
  v_address1 text := trim(coalesce(p_address1, ''));
  v_address2 text := trim(coalesce(p_address2, ''));
  v_state text := trim(coalesce(p_state_code, ''));
  v_city text := trim(coalesce(p_city_code, ''));
  v_postcode text := trim(coalesce(p_postcode, ''));
  v_pob text := upper(trim(coalesce(p_pob_mode, 'NATIONALITY')));
begin
  if v_tid is null or not private.can_mutate_user() then
    raise exception 'active user required';
  end if;
  if v_email = '' or v_email !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'valid MDAC email is required';
  end if;
  if v_phone = '' or length(v_phone) > 40 then
    raise exception 'valid MDAC phone is required';
  end if;
  if v_region !~ '^[0-9]{1,4}$' then
    raise exception 'valid region_code is required (1-4 digits)';
  end if;
  if v_travel not in ('1', '2', '3') then
    raise exception 'travel_mode must be 1, 2, or 3';
  end if;
  if v_embark !~ '^[A-Z]{3}$' then
    raise exception 'embark_country must be a three-letter uppercase code';
  end if;
  if v_vessel = '' or length(v_vessel) > 30 then
    raise exception 'vessel is required';
  end if;
  if v_stay not in ('01', '02', '99') then
    raise exception 'accommodation_stay must be 01, 02, or 99';
  end if;
  if v_address1 = '' or length(v_address1) > 100 then
    raise exception 'address1 is required';
  end if;
  if length(v_address2) > 100 then
    raise exception 'address2 cannot exceed 100 characters';
  end if;
  if v_state !~ '^[0-9]{2}$' then
    raise exception 'state_code must be a two-digit code';
  end if;
  if v_city !~ '^[0-9]{4}$' then
    raise exception 'city_code must be a four-digit code';
  end if;
  if length(v_postcode) > 5 then
    raise exception 'postcode cannot exceed 5 characters';
  end if;
  if v_pob not in ('NATIONALITY', 'CUSTOMER') then
    raise exception 'pob_mode must be NATIONALITY or CUSTOMER';
  end if;

  insert into public.mdac_settings (
    tenant_id, id, mdac_email, mdac_phone, region_code, travel_mode, embark_country,
    vessel, accommodation_stay, address1, address2, state_code, city_code,
    postcode, pob_mode, updated_by
  ) values (
    v_tid, true, v_email, v_phone, v_region, v_travel, v_embark,
    v_vessel, v_stay, v_address1, v_address2, v_state, v_city,
    v_postcode, v_pob, auth.uid()
  )
  on conflict (tenant_id) do update set
    id = true,
    mdac_email = excluded.mdac_email,
    mdac_phone = excluded.mdac_phone,
    region_code = excluded.region_code,
    travel_mode = excluded.travel_mode,
    embark_country = excluded.embark_country,
    vessel = excluded.vessel,
    accommodation_stay = excluded.accommodation_stay,
    address1 = excluded.address1,
    address2 = excluded.address2,
    state_code = excluded.state_code,
    city_code = excluded.city_code,
    postcode = excluded.postcode,
    pob_mode = excluded.pob_mode,
    updated_by = excluded.updated_by
  returning * into v_settings;

  insert into public.audit_logs (
    tenant_id, actor_id, action, entity_type, entity_id, metadata
  ) values (
    v_tid, auth.uid(), 'UPDATE_MDAC_SETTINGS', 'mdac_settings', null,
    jsonb_build_object(
      'email', v_email, 'phone', v_phone, 'region_code', v_region,
      'travel_mode', v_travel, 'embark_country', v_embark, 'pob_mode', v_pob
    )
  );

  return v_settings;
end;
$function$;

CREATE OR REPLACE FUNCTION public.update_gmail_settings(p_gmail_address text)
 RETURNS gmail_settings
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
declare
  v_tid uuid := private.current_tenant_id();
  v_settings public.gmail_settings;
  v_address text := lower(trim(coalesce(p_gmail_address, '')));
  v_current_address text;
  v_configured boolean;
begin
  if v_tid is null or not private.can_mutate_user() then
    raise exception 'active user required';
  end if;
  if v_address = '' or v_address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'valid Gmail address is required';
  end if;
  if length(v_address) > 160 then
    raise exception 'Gmail address is too long';
  end if;

  select gmail_address, credential_configured
    into v_current_address, v_configured
    from public.gmail_settings
   where tenant_id = v_tid;
  if coalesce(v_configured, false)
     and lower(trim(coalesce(v_current_address, ''))) <> v_address then
    raise exception 'changing Gmail address requires saving the new App Password in the App';
  end if;

  insert into public.gmail_settings (tenant_id, id, gmail_address, updated_by)
  values (v_tid, true, v_address, auth.uid())
  on conflict (tenant_id) do update set
    id = true,
    gmail_address = excluded.gmail_address,
    updated_by = auth.uid()
  returning * into v_settings;

  insert into public.audit_logs (
    tenant_id, actor_id, action, entity_type, entity_id, metadata
  ) values (
    v_tid, auth.uid(), 'GMAIL_SETTINGS_UPDATED', 'gmail_settings', null,
    jsonb_build_object(
      'gmail_address_present', true,
      'gmail_address_domain', split_part(v_address, '@', 2),
      'password_stored', coalesce(v_configured, false)
    )
  );

  return v_settings;
end;
$function$;

CREATE OR REPLACE FUNCTION public.save_gmail_credentials(p_gmail_address text, p_app_password text)
 RETURNS gmail_settings
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
declare
  v_tid uuid := private.current_tenant_id();
  v_settings public.gmail_settings;
  v_old_secret_id uuid;
  v_secret_id uuid;
  v_secret_name text;
  v_address text := lower(trim(coalesce(p_gmail_address, '')));
  v_password text := regexp_replace(coalesce(p_app_password, ''), '[[:space:]]+', '', 'g');
begin
  if v_tid is null or not private.can_mutate_user() then
    raise exception 'active user required';
  end if;
  if v_address = '' or v_address !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then
    raise exception 'valid Gmail address is required';
  end if;
  if length(v_address) > 160 then
    raise exception 'Gmail address is too long';
  end if;
  if length(v_password) < 8 or length(v_password) > 128 then
    raise exception 'Gmail App Password length is invalid';
  end if;

  v_secret_name := 'passport-mdac-gmail-app-password-' || v_tid::text;

  select vault_secret_id
    into v_old_secret_id
    from private.gmail_credentials
   where tenant_id = v_tid;

  if v_old_secret_id is null then
    select vault.create_secret(
      v_password,
      v_secret_name,
      'Gmail PIN Worker credential for tenant ' || v_tid::text
    ) into v_secret_id;
  else
    perform vault.update_secret(
      v_old_secret_id,
      v_password,
      v_secret_name,
      'Gmail PIN Worker credential for tenant ' || v_tid::text
    );
    v_secret_id := v_old_secret_id;
  end if;

  insert into private.gmail_credentials (
    tenant_id, id, gmail_address, vault_secret_id, updated_by
  ) values (
    v_tid, true, v_address, v_secret_id, auth.uid()
  )
  on conflict (tenant_id) do update set
    id = true,
    gmail_address = excluded.gmail_address,
    vault_secret_id = excluded.vault_secret_id,
    updated_by = auth.uid();

  insert into public.gmail_settings (
    tenant_id, id, gmail_address, credential_configured, updated_by
  ) values (
    v_tid, true, v_address, true, auth.uid()
  )
  on conflict (tenant_id) do update set
    id = true,
    gmail_address = excluded.gmail_address,
    credential_configured = true,
    updated_by = auth.uid();

  insert into public.audit_logs (
    tenant_id, actor_id, action, entity_type, entity_id, metadata
  ) values (
    v_tid, auth.uid(), 'GMAIL_CREDENTIALS_UPDATED', 'gmail_settings', null,
    jsonb_build_object(
      'gmail_address_present', true,
      'gmail_address_domain', split_part(v_address, '@', 2),
      'password_stored_in_vault', true,
      'password_returned_to_client', false
    )
  );

  select * into v_settings
    from public.gmail_settings
   where tenant_id = v_tid;
  return v_settings;
end;
$function$;

-- Shared Gmail Worker credentials lookup per batch's tenant_id
DROP FUNCTION IF EXISTS public.get_gmail_runtime_credentials(text);
CREATE OR REPLACE FUNCTION public.get_gmail_runtime_credentials(
  p_worker_id text,
  p_batch_id uuid DEFAULT NULL::uuid
)
 RETURNS TABLE(gmail_address text, gmail_app_password text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private', 'vault'
AS $function$
declare
  v_tid uuid;
  v_cred_count integer;
  v_address text;
  v_password text;
begin
  if p_worker_id is null or length(trim(p_worker_id)) = 0 then
    raise exception 'worker_id is required';
  end if;
  if not exists (
    select 1
      from public.worker_heartbeats
     where worker_id = trim(p_worker_id)
       and status in ('ONLINE', 'BUSY')
       and last_seen_at > now() - interval '10 minutes'
  ) then
    raise exception 'worker heartbeat is not active';
  end if;

  if p_batch_id is not null then
    select b.tenant_id into v_tid
      from public.automation_batches b
     where b.id = p_batch_id;
    if v_tid is null then
      raise exception 'batch not found for Gmail credentials lookup';
    end if;
  else
    select count(*)::integer into v_cred_count from private.gmail_credentials;
    if v_cred_count = 1 then
      select c.tenant_id into v_tid from private.gmail_credentials c limit 1;
    else
      raise exception 'p_batch_id is required when multiple tenant Gmail credentials exist';
    end if;
  end if;

  select c.gmail_address, d.decrypted_secret
    into v_address, v_password
    from private.gmail_credentials c
    join vault.decrypted_secrets d on d.id = c.vault_secret_id
   where c.tenant_id = v_tid;

  if v_address is null or v_address = '' or v_password is null or v_password = '' then
    raise exception 'Gmail credentials are not configured for this tenant';
  end if;

  return query select v_address, v_password;
end;
$function$;

REVOKE ALL ON FUNCTION public.get_gmail_runtime_credentials(text, uuid) FROM public, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.get_gmail_runtime_credentials(text, uuid) TO service_role;

-- ============================================================================
-- 5. Update finish_visit_pass_check_worker (DATA_INVALID auto-requeue per tenant)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.finish_visit_pass_check_worker(
  p_item_id uuid,
  p_worker_id text,
  p_outcome text,
  p_evidence_path text DEFAULT NULL::text,
  p_raw_summary jsonb DEFAULT '{}'::jsonb,
  p_error_code text DEFAULT NULL::text,
  p_error_message text DEFAULT NULL::text
)
 RETURNS automation_items
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
declare
  v_item public.automation_items;
  v_batch public.automation_batches;
  v_customer public.customers;
  v_now timestamptz := now();
  v_outcome text := upper(trim(coalesce(p_outcome, 'NEEDS_REVIEW')));
  v_item_status public.automation_item_status;
  v_check_status public.check_status;
  v_business public.business_status;
  v_normalized text;
  v_error_code text := p_error_code;
  v_error_message text := p_error_message;
  v_summary jsonb;
  v_today date := (v_now at time zone 'Asia/Kuala_Lumpur')::date;
  v_entry_date date;
  v_exit_date date;
  v_mdac_settings jsonb;
  v_snapshot jsonb;
  v_auto_batch_id uuid;
begin
  perform private.mdac_require_fence(p_worker_id, null, p_item_id);
  if p_item_id is null then
    raise exception 'item_id is required';
  end if;
  if p_worker_id is null or length(trim(p_worker_id)) = 0 then
    raise exception 'worker_id is required';
  end if;
  if v_outcome not in ('FOUND', 'NO_RECORD', 'PIN_INVALID', 'DATA_INVALID', 'PAGE_ERROR', 'NEEDS_REVIEW') then
    raise exception 'invalid check outcome: %', v_outcome;
  end if;

  select *
    into v_item
    from public.automation_items
   where id = p_item_id
     and locked_by = p_worker_id
     and status in ('CLAIMED', 'RUNNING')
   for update;

  if not found then
    raise exception 'item is not owned by worker or is no longer active';
  end if;

  select *
    into v_batch
    from public.automation_batches
   where id = v_item.batch_id;

  if not found then
    raise exception 'parent batch not found';
  end if;

  if v_outcome = 'FOUND' then
    v_item_status := 'SUCCEEDED';
    v_check_status := 'PARSED';
    v_normalized := 'FOUND';
    v_business := 'VISIT_PASS_CHECKED';
    v_error_code := null;
    v_error_message := null;
  elsif v_outcome = 'NO_RECORD' then
    v_item_status := 'SUCCEEDED';
    v_check_status := 'PARSED';
    v_normalized := 'NO_RECORD';
    v_business := 'VISIT_PASS_NOT_FOUND';
    v_error_code := coalesce(p_error_code, 'NO_RECORD');
    v_error_message := coalesce(p_error_message, '官方页面显示未出（未匹配记录）');
  elsif v_outcome = 'PIN_INVALID' then
    v_item_status := 'FAILED';
    v_check_status := 'FAILED';
    v_normalized := 'PIN_INVALID';
    v_business := 'ACTION_REQUIRED';
    v_error_code := coalesce(p_error_code, 'PIN_INVALID');
    v_error_message := coalesce(p_error_message, '官方页面提示 PIN 错误');
  elsif v_outcome = 'DATA_INVALID' then
    v_item_status := 'FAILED';
    v_check_status := 'FAILED';
    v_normalized := 'DATA_INVALID';
    v_business := 'ACTION_REQUIRED';
    v_error_code := coalesce(p_error_code, 'DATA_INVALID');
    v_error_message := coalesce(p_error_message, '资料/PIN 校验不通过（疑似客户重填），自动重排 MDAC 注册');
  else
    v_item_status := 'NEEDS_REVIEW';
    v_check_status := 'NEEDS_REVIEW';
    v_normalized := coalesce(p_error_code, 'PAGE_ERROR');
    v_business := null;
    v_error_code := coalesce(p_error_code, 'NEEDS_HUMAN_INTERVENTION');
    v_error_message := coalesce(p_error_message, 'Check Visit Pass 需要人工审核');
  end if;

  v_summary := coalesce(p_raw_summary, '{}'::jsonb)
    || jsonb_build_object(
      'worker_id', p_worker_id,
      'outcome', v_outcome,
      'auto_worker', true,
      'submitted', v_outcome in ('FOUND', 'NO_RECORD', 'PIN_INVALID', 'DATA_INVALID'),
      'result_confirmed', v_outcome in ('FOUND', 'NO_RECORD', 'PIN_INVALID', 'DATA_INVALID'),
      'completed_at', v_now
    );

  update public.automation_items
     set status = v_item_status,
         finished_at = case when v_item_status = 'NEEDS_REVIEW' then null else v_now end,
         locked_by = null,
         locked_at = null,
         lease_expires_at = null,
         error_code = v_error_code,
         error_message = v_error_message,
         result_unknown = (v_item_status = 'NEEDS_REVIEW')
   where id = v_item.id
  returning * into v_item;

  insert into public.visit_pass_checks (
    tenant_id,
    customer_id,
    case_id,
    batch_item_id,
    checked_at,
    result_status,
    raw_summary,
    normalized_status,
    error_message,
    screenshot_path,
    challenge_type,
    submitted,
    result_confirmed
  ) values (
    v_batch.tenant_id,
    v_item.customer_id,
    v_item.case_id,
    v_item.id,
    v_now,
    v_check_status,
    v_summary,
    v_normalized,
    v_error_message,
    nullif(trim(p_evidence_path), ''),
    'CAPTCHA_SLIDER',
    v_outcome in ('FOUND', 'NO_RECORD', 'PIN_INVALID', 'DATA_INVALID'),
    v_outcome in ('FOUND', 'NO_RECORD', 'PIN_INVALID', 'DATA_INVALID')
  )
  on conflict (batch_item_id) do update set
    checked_at = excluded.checked_at,
    result_status = excluded.result_status,
    raw_summary = excluded.raw_summary,
    normalized_status = excluded.normalized_status,
    error_message = excluded.error_message,
    screenshot_path = coalesce(excluded.screenshot_path, visit_pass_checks.screenshot_path),
    challenge_type = excluded.challenge_type,
    submitted = excluded.submitted,
    result_confirmed = excluded.result_confirmed,
    updated_at = v_now;

  if v_business is not null then
    update public.customers
       set business_status = v_business,
           updated_at = v_now
     where id = v_item.customer_id
       and deleted_at is null;
  end if;

  insert into public.audit_logs (tenant_id, actor_id, action, entity_type, entity_id, metadata)
  values (
    v_batch.tenant_id,
    null,
    'VISIT_PASS_CHECK_AUTO_WORKER',
    'automation_items',
    v_item.id,
    jsonb_build_object(
      'batch_id', v_batch.id,
      'customer_id', v_item.customer_id,
      'worker_id', p_worker_id,
      'outcome', v_outcome,
      'status', v_item_status
    )
  );

  update public.automation_batches b
     set locked_by = null,
         locked_at = null,
         lease_expires_at = null
   where b.id = v_item.batch_id
     and not exists (
       select 1
         from public.automation_items i
        where i.batch_id = b.id
          and i.status in ('QUEUED', 'CLAIMED', 'RUNNING')
     );

  if v_outcome = 'DATA_INVALID' and v_item.customer_id is not null then
    select *
      into v_customer
      from public.customers c
     where c.id = v_item.customer_id
       and c.tenant_id = v_batch.tenant_id
       and c.deleted_at is null
     for update;

    if found then
      if exists (
        select 1
          from public.automation_items ai
         where ai.customer_id = v_customer.id
           and ai.status in ('QUEUED', 'CLAIMED', 'RUNNING', 'NEEDS_REVIEW')
      ) then
        null;
      elsif exists (
        select 1
          from public.automation_items ai
          join public.automation_batches ab on ab.id = ai.batch_id
         where ai.customer_id = v_customer.id
           and ab.tenant_id = v_batch.tenant_id
           and ab.task_type = 'MDAC_REGISTRATION'
           and ab.note like '%[AUTO_DATA_INVALID]%'
           and ab.created_at > v_now - interval '2 hours'
      ) then
        insert into public.audit_logs (tenant_id, actor_id, action, entity_type, entity_id, metadata)
        values (
          v_batch.tenant_id,
          v_batch.created_by,
          'AUTO_MDAC_SKIPPED_COOLDOWN',
          'customers',
          v_customer.id,
          jsonb_build_object('source_batch_id', v_batch.id, 'source_item_id', v_item.id)
        );
      else
        if v_item.case_id is not null then
          select cc.arrival_date, cc.departure_date
            into v_entry_date, v_exit_date
            from public.customer_cases cc
           where cc.id = v_item.case_id
             and cc.tenant_id = v_batch.tenant_id;
        end if;

        if v_entry_date is null or v_exit_date is null then
          select b2.entry_date, b2.exit_date
            into v_entry_date, v_exit_date
            from public.automation_items i2
            join public.automation_batches b2 on b2.id = i2.batch_id
           where i2.customer_id = v_customer.id
             and b2.tenant_id = v_batch.tenant_id
             and b2.task_type = 'MDAC_REGISTRATION'
             and b2.entry_date is not null
             and b2.exit_date is not null
           order by b2.created_at desc
           limit 1;
        end if;

        v_entry_date := greatest(coalesce(v_entry_date, v_today), v_today);
        v_exit_date := greatest(coalesce(v_exit_date, v_entry_date + 3), v_entry_date);

        select jsonb_build_object(
          'mdac_email', s.mdac_email,
          'mdac_phone', s.mdac_phone,
          'region_code', s.region_code,
          'travel_mode', s.travel_mode,
          'embark_country', s.embark_country,
          'vessel', s.vessel,
          'accommodation_stay', s.accommodation_stay,
          'address1', s.address1,
          'address2', s.address2,
          'state_code', s.state_code,
          'city_code', s.city_code,
          'postcode', s.postcode,
          'pob_mode', s.pob_mode
        )
          into v_mdac_settings
          from public.mdac_settings s
         where s.tenant_id = v_batch.tenant_id;

        if v_mdac_settings is not null
           and nullif(trim(v_mdac_settings ->> 'mdac_email'), '') is not null
           and nullif(trim(v_mdac_settings ->> 'mdac_phone'), '') is not null then
          v_snapshot := jsonb_build_object(
            'full_name', trim(coalesce(v_customer.full_name, '')),
            'passport_number', trim(coalesce(v_customer.passport_number, '')),
            'date_of_birth', coalesce(to_char(v_customer.date_of_birth, 'YYYY-MM-DD'), ''),
            'place_of_birth', trim(coalesce(v_customer.place_of_birth, '')),
            'nationality', trim(coalesce(v_customer.nationality, '')),
            'gender', trim(coalesce(v_customer.gender, '')),
            'passport_expiry_date', coalesce(to_char(v_customer.passport_expiry_date, 'YYYY-MM-DD'), ''),
            'entry_date', to_char(v_entry_date, 'YYYY-MM-DD'),
            'exit_date', to_char(v_exit_date, 'YYYY-MM-DD')
          );

          select bq.id
            into v_auto_batch_id
            from public.automation_batches bq
           where bq.tenant_id = v_batch.tenant_id
             and bq.task_type = 'MDAC_REGISTRATION'
             and bq.status = 'QUEUED'
             and bq.created_by = v_batch.created_by
             and bq.entry_date = v_entry_date
             and bq.exit_date = v_exit_date
             and bq.note like '%[AUTO_DATA_INVALID]%'
             and bq.total_count < 200
           order by bq.created_at desc
           limit 1
           for update skip locked;

          if v_auto_batch_id is null then
            insert into public.automation_batches (
              tenant_id,
              task_type,
              created_by,
              status,
              total_count,
              success_count,
              failed_count,
              entry_date,
              exit_date,
              mdac_settings_snapshot,
              note
            ) values (
              v_batch.tenant_id,
              'MDAC_REGISTRATION',
              v_batch.created_by,
              'QUEUED',
              0,
              0,
              0,
              v_entry_date,
              v_exit_date,
              v_mdac_settings,
              '[AUTO_DATA_INVALID] Visit Pass 资料失效自动重排 MDAC 注册'
            ) returning id into v_auto_batch_id;
          end if;

          insert into public.automation_items (
            tenant_id,
            batch_id,
            customer_id,
            case_id,
            customer_snapshot,
            status
          ) values (
            v_batch.tenant_id,
            v_auto_batch_id,
            v_customer.id,
            v_item.case_id,
            v_snapshot,
            'QUEUED'
          );

          update public.customers
             set business_status = 'MDAC_REGISTERING',
                 updated_at = v_now
           where id = v_customer.id;

          insert into public.audit_logs (tenant_id, actor_id, action, entity_type, entity_id, metadata)
          values (
            v_batch.tenant_id,
            v_batch.created_by,
            'AUTO_REQUEUE_MDAC_ON_DATA_INVALID',
            'automation_batches',
            v_auto_batch_id,
            jsonb_build_object(
              'source_batch_id', v_batch.id,
              'source_item_id', v_item.id,
              'customer_id', v_customer.id,
              'entry_date', v_entry_date,
              'exit_date', v_exit_date
            )
          );
        end if;
      end if;
    end if;
  end if;

  return v_item;
end;
$function$;

-- ============================================================================
-- 6. Wrap ALL remaining user-callable SECDEF RPCs with airtight tenant guards
-- ============================================================================

-- 6.1 archive_customer
DO $$ BEGIN
  IF to_regprocedure('private.archive_customer_before_tenant_guard(uuid,text)') IS NULL THEN
    ALTER FUNCTION public.archive_customer(uuid, text) SET SCHEMA private;
    ALTER FUNCTION private.archive_customer(uuid, text) RENAME TO archive_customer_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.archive_customer_before_tenant_guard(uuid, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.archive_customer(p_customer_id uuid, p_reason text DEFAULT NULL::text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_customers(ARRAY[p_customer_id]);
  RETURN private.archive_customer_before_tenant_guard(p_customer_id, p_reason);
END; $$;
REVOKE ALL ON FUNCTION public.archive_customer(uuid, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.archive_customer(uuid, text) TO authenticated;

-- 6.2 archive_order
DO $$ BEGIN
  IF to_regprocedure('private.archive_order_before_tenant_guard(uuid,text)') IS NULL THEN
    ALTER FUNCTION public.archive_order(uuid, text) SET SCHEMA private;
    ALTER FUNCTION private.archive_order(uuid, text) RENAME TO archive_order_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.archive_order_before_tenant_guard(uuid, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.archive_order(p_order_id uuid, p_reason text DEFAULT NULL::text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_orders(ARRAY[p_order_id]);
  RETURN private.archive_order_before_tenant_guard(p_order_id, p_reason);
END; $$;
REVOKE ALL ON FUNCTION public.archive_order(uuid, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.archive_order(uuid, text) TO authenticated;

-- 6.3 restore_customer
DO $$ BEGIN
  IF to_regprocedure('private.restore_customer_before_tenant_guard(uuid,text)') IS NULL THEN
    ALTER FUNCTION public.restore_customer(uuid, text) SET SCHEMA private;
    ALTER FUNCTION private.restore_customer(uuid, text) RENAME TO restore_customer_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.restore_customer_before_tenant_guard(uuid, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.restore_customer(p_customer_id uuid, p_reason text DEFAULT NULL::text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_customers(ARRAY[p_customer_id]);
  RETURN private.restore_customer_before_tenant_guard(p_customer_id, p_reason);
END; $$;
REVOKE ALL ON FUNCTION public.restore_customer(uuid, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.restore_customer(uuid, text) TO authenticated;

-- 6.4 restore_order
DO $$ BEGIN
  IF to_regprocedure('private.restore_order_before_tenant_guard(uuid,text)') IS NULL THEN
    ALTER FUNCTION public.restore_order(uuid, text) SET SCHEMA private;
    ALTER FUNCTION private.restore_order(uuid, text) RENAME TO restore_order_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.restore_order_before_tenant_guard(uuid, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.restore_order(p_order_id uuid, p_reason text DEFAULT NULL::text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_orders(ARRAY[p_order_id]);
  RETURN private.restore_order_before_tenant_guard(p_order_id, p_reason);
END; $$;
REVOKE ALL ON FUNCTION public.restore_order(uuid, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.restore_order(uuid, text) TO authenticated;

-- 6.5 create_operational_batch
DO $$ BEGIN
  IF to_regprocedure('private.create_operational_batch_before_tenant_guard(uuid[],text)') IS NULL THEN
    ALTER FUNCTION public.create_operational_batch(uuid[], text) SET SCHEMA private;
    ALTER FUNCTION private.create_operational_batch(uuid[], text) RENAME TO create_operational_batch_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.create_operational_batch_before_tenant_guard(uuid[], text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.create_operational_batch(p_order_ids uuid[], p_batch_name text DEFAULT NULL::text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_orders(p_order_ids);
  RETURN private.create_operational_batch_before_tenant_guard(p_order_ids, p_batch_name);
END; $$;
REVOKE ALL ON FUNCTION public.create_operational_batch(uuid[], text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.create_operational_batch(uuid[], text) TO authenticated;

-- 6.6 reopen_cancelled_order
DO $$ BEGIN
  IF to_regprocedure('private.reopen_cancelled_order_before_tenant_guard(uuid,text)') IS NULL THEN
    ALTER FUNCTION public.reopen_cancelled_order(uuid, text) SET SCHEMA private;
    ALTER FUNCTION private.reopen_cancelled_order(uuid, text) RENAME TO reopen_cancelled_order_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.reopen_cancelled_order_before_tenant_guard(uuid, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.reopen_cancelled_order(p_order_id uuid, p_remark text DEFAULT NULL::text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_orders(ARRAY[p_order_id]);
  RETURN private.reopen_cancelled_order_before_tenant_guard(p_order_id, p_remark);
END; $$;
REVOKE ALL ON FUNCTION public.reopen_cancelled_order(uuid, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.reopen_cancelled_order(uuid, text) TO authenticated;

-- 6.7 create_order_from_ocr
DO $$ BEGIN
  IF to_regprocedure('private.create_order_from_ocr_before_tenant_guard(uuid,text,text,date,text,text,text,date,date,date,text,numeric,numeric,text)') IS NULL THEN
    ALTER FUNCTION public.create_order_from_ocr(uuid, text, text, date, text, text, text, date, date, date, text, numeric, numeric, text) SET SCHEMA private;
    ALTER FUNCTION private.create_order_from_ocr(uuid, text, text, date, text, text, text, date, date, date, text, numeric, numeric, text) RENAME TO create_order_from_ocr_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.create_order_from_ocr_before_tenant_guard(uuid, text, text, date, text, text, text, date, date, date, text, numeric, numeric, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.create_order_from_ocr(
  p_ocr_result_id uuid,
  p_full_name text,
  p_passport_number text,
  p_date_of_birth date,
  p_place_of_birth text,
  p_nationality text,
  p_gender text,
  p_passport_expiry_date date,
  p_arrival_date date DEFAULT NULL::date,
  p_departure_date date DEFAULT NULL::date,
  p_priority text DEFAULT 'NORMAL'::text,
  p_price numeric DEFAULT NULL::numeric,
  p_cost numeric DEFAULT NULL::numeric,
  p_remark text DEFAULT NULL::text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_ocr_result(p_ocr_result_id);
  RETURN private.create_order_from_ocr_before_tenant_guard(
    p_ocr_result_id, p_full_name, p_passport_number, p_date_of_birth,
    p_place_of_birth, p_nationality, p_gender, p_passport_expiry_date,
    p_arrival_date, p_departure_date, p_priority, p_price, p_cost, p_remark
  );
END; $$;
REVOKE ALL ON FUNCTION public.create_order_from_ocr(uuid, text, text, date, text, text, text, date, date, date, text, numeric, numeric, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.create_order_from_ocr(uuid, text, text, date, text, text, text, date, date, date, text, numeric, numeric, text) TO authenticated;

-- 6.8 bulk_update_customer_created_at
DO $$ BEGIN
  IF to_regprocedure('private.bulk_update_customer_created_at_before_tenant_guard(uuid[],timestamp with time zone)') IS NULL THEN
    ALTER FUNCTION public.bulk_update_customer_created_at(uuid[], timestamptz) SET SCHEMA private;
    ALTER FUNCTION private.bulk_update_customer_created_at(uuid[], timestamptz) RENAME TO bulk_update_customer_created_at_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.bulk_update_customer_created_at_before_tenant_guard(uuid[], timestamptz) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.bulk_update_customer_created_at(p_customer_ids uuid[], p_created_at timestamptz)
RETURNS TABLE(id uuid, created_at timestamptz) LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_customers(p_customer_ids);
  RETURN QUERY SELECT * FROM private.bulk_update_customer_created_at_before_tenant_guard(p_customer_ids, p_created_at);
END; $$;
REVOKE ALL ON FUNCTION public.bulk_update_customer_created_at(uuid[], timestamptz) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.bulk_update_customer_created_at(uuid[], timestamptz) TO authenticated;

-- 6.9 cancel_automation_batch
DO $$ BEGIN
  IF to_regprocedure('private.cancel_automation_batch_before_tenant_guard(uuid)') IS NULL THEN
    ALTER FUNCTION public.cancel_automation_batch(uuid) SET SCHEMA private;
    ALTER FUNCTION private.cancel_automation_batch(uuid) RENAME TO cancel_automation_batch_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.cancel_automation_batch_before_tenant_guard(uuid) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.cancel_automation_batch(p_batch_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_batches(ARRAY[p_batch_id]);
  RETURN private.cancel_automation_batch_before_tenant_guard(p_batch_id);
END; $$;
REVOKE ALL ON FUNCTION public.cancel_automation_batch(uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.cancel_automation_batch(uuid) TO authenticated;

-- 6.10 requeue_automation_batch
DO $$ BEGIN
  IF to_regprocedure('private.requeue_automation_batch_before_tenant_guard(uuid)') IS NULL THEN
    ALTER FUNCTION public.requeue_automation_batch(uuid) SET SCHEMA private;
    ALTER FUNCTION private.requeue_automation_batch(uuid) RENAME TO requeue_automation_batch_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.requeue_automation_batch_before_tenant_guard(uuid) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.requeue_automation_batch(p_batch_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_batches(ARRAY[p_batch_id]);
  RETURN private.requeue_automation_batch_before_tenant_guard(p_batch_id);
END; $$;
REVOKE ALL ON FUNCTION public.requeue_automation_batch(uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.requeue_automation_batch(uuid) TO authenticated;

-- 6.11 preview_automation_manual_retry
DO $$ BEGIN
  IF to_regprocedure('private.preview_automation_manual_retry_before_tenant_guard(uuid)') IS NULL THEN
    ALTER FUNCTION public.preview_automation_manual_retry(uuid) SET SCHEMA private;
    ALTER FUNCTION private.preview_automation_manual_retry(uuid) RENAME TO preview_automation_manual_retry_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.preview_automation_manual_retry_before_tenant_guard(uuid) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.preview_automation_manual_retry(p_batch_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_batches(ARRAY[p_batch_id]);
  RETURN private.preview_automation_manual_retry_before_tenant_guard(p_batch_id);
END; $$;
REVOKE ALL ON FUNCTION public.preview_automation_manual_retry(uuid) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.preview_automation_manual_retry(uuid) TO authenticated;

-- 6.12 request_automation_manual_retry
DO $$ BEGIN
  IF to_regprocedure('private.request_automation_manual_retry_before_tenant_guard(uuid,uuid,text,boolean)') IS NULL THEN
    ALTER FUNCTION public.request_automation_manual_retry(uuid, uuid, text, boolean) SET SCHEMA private;
    ALTER FUNCTION private.request_automation_manual_retry(uuid, uuid, text, boolean) RENAME TO request_automation_manual_retry_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.request_automation_manual_retry_before_tenant_guard(uuid, uuid, text, boolean) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.request_automation_manual_retry(
  p_batch_id uuid,
  p_request_id uuid,
  p_snapshot_token text,
  p_include_uncertain boolean DEFAULT false
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_batches(ARRAY[p_batch_id]);
  RETURN private.request_automation_manual_retry_before_tenant_guard(p_batch_id, p_request_id, p_snapshot_token, p_include_uncertain);
END; $$;
REVOKE ALL ON FUNCTION public.request_automation_manual_retry(uuid, uuid, text, boolean) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.request_automation_manual_retry(uuid, uuid, text, boolean) TO authenticated;

-- 6.13 rollback_customer_evidence
DO $$ BEGIN
  IF to_regprocedure('private.rollback_customer_evidence_before_tenant_guard(uuid[],text)') IS NULL THEN
    ALTER FUNCTION public.rollback_customer_evidence(uuid[], text) SET SCHEMA private;
    ALTER FUNCTION private.rollback_customer_evidence(uuid[], text) RENAME TO rollback_customer_evidence_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.rollback_customer_evidence_before_tenant_guard(uuid[], text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.rollback_customer_evidence(p_customer_ids uuid[], p_target_status text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_customers(p_customer_ids);
  RETURN private.rollback_customer_evidence_before_tenant_guard(p_customer_ids, p_target_status);
END; $$;
REVOKE ALL ON FUNCTION public.rollback_customer_evidence(uuid[], text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.rollback_customer_evidence(uuid[], text) TO authenticated, service_role;

-- 6.14 create_human_query_task
DO $$ BEGIN
  IF to_regprocedure('private.create_human_query_task_before_tenant_guard(uuid,public.automation_task_type,jsonb)') IS NULL THEN
    ALTER FUNCTION public.create_human_query_task(uuid, public.automation_task_type, jsonb) SET SCHEMA private;
    ALTER FUNCTION private.create_human_query_task(uuid, public.automation_task_type, jsonb) RENAME TO create_human_query_task_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.create_human_query_task_before_tenant_guard(uuid, public.automation_task_type, jsonb) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.create_human_query_task(
  p_customer_id uuid,
  p_task_type public.automation_task_type,
  p_settings_snapshot jsonb DEFAULT '{}'::jsonb
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_customers(ARRAY[p_customer_id]);
  RETURN private.create_human_query_task_before_tenant_guard(p_customer_id, p_task_type, p_settings_snapshot);
END; $$;
REVOKE ALL ON FUNCTION public.create_human_query_task(uuid, public.automation_task_type, jsonb) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.create_human_query_task(uuid, public.automation_task_type, jsonb) TO authenticated;

-- 6.15 finish_human_query_task
DO $$ BEGIN
  IF to_regprocedure('private.finish_human_query_task_before_tenant_guard(uuid,text,text)') IS NULL THEN
    ALTER FUNCTION public.finish_human_query_task(uuid, text, text) SET SCHEMA private;
    ALTER FUNCTION private.finish_human_query_task(uuid, text, text) RENAME TO finish_human_query_task_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.finish_human_query_task_before_tenant_guard(uuid, text, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.finish_human_query_task(
  p_item_id uuid,
  p_outcome text,
  p_screenshot_path text DEFAULT NULL::text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_item(p_item_id);
  RETURN private.finish_human_query_task_before_tenant_guard(p_item_id, p_outcome, p_screenshot_path);
END; $$;
REVOKE ALL ON FUNCTION public.finish_human_query_task(uuid, text, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.finish_human_query_task(uuid, text, text) TO authenticated;

-- 6.16 delete_customer_human_evidence
DO $$ BEGIN
  IF to_regprocedure('private.delete_customer_human_evidence_before_tenant_guard(uuid,text)') IS NULL THEN
    ALTER FUNCTION public.delete_customer_human_evidence(uuid, text) SET SCHEMA private;
    ALTER FUNCTION private.delete_customer_human_evidence(uuid, text) RENAME TO delete_customer_human_evidence_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.delete_customer_human_evidence_before_tenant_guard(uuid, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.delete_customer_human_evidence(p_check_id uuid, p_type text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_human_evidence(p_check_id, p_type);
  RETURN private.delete_customer_human_evidence_before_tenant_guard(p_check_id, p_type);
END; $$;
REVOKE ALL ON FUNCTION public.delete_customer_human_evidence(uuid, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.delete_customer_human_evidence(uuid, text) TO authenticated;

-- 6.17 delete_case_old_visit_pass_evidence (called by worker or authenticated user)
DO $$ BEGIN
  IF to_regprocedure('private.delete_case_old_visit_pass_evidence_before_tenant_guard(uuid,text)') IS NULL THEN
    ALTER FUNCTION public.delete_case_old_visit_pass_evidence(uuid, text) SET SCHEMA private;
    ALTER FUNCTION private.delete_case_old_visit_pass_evidence(uuid, text) RENAME TO delete_case_old_visit_pass_evidence_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.delete_case_old_visit_pass_evidence_before_tenant_guard(uuid, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.delete_case_old_visit_pass_evidence(p_case_id uuid, p_current_screenshot_path text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_orders(ARRAY[p_case_id]);
  RETURN private.delete_case_old_visit_pass_evidence_before_tenant_guard(p_case_id, p_current_screenshot_path);
END; $$;
REVOKE ALL ON FUNCTION public.delete_case_old_visit_pass_evidence(uuid, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.delete_case_old_visit_pass_evidence(uuid, text) TO authenticated, service_role;

-- 6.18 merge_customers_into_batch (both overloads) + split_customers_from_batch (ensure customers also match tenant!)
DO $$ BEGIN
  IF to_regprocedure('private.merge_customers_into_batch_c_first_before_tenant_guard(uuid[],uuid,text)') IS NULL THEN
    ALTER FUNCTION public.merge_customers_into_batch(uuid[], uuid, text) SET SCHEMA private;
    ALTER FUNCTION private.merge_customers_into_batch(uuid[], uuid, text) RENAME TO merge_customers_into_batch_c_first_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.merge_customers_into_batch_c_first_before_tenant_guard(uuid[], uuid, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.merge_customers_into_batch(
  p_customer_ids uuid[],
  p_target_batch_id uuid,
  p_actor text DEFAULT 'operator'::text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_customers(p_customer_ids);
  PERFORM private.assert_same_tenant_batches(ARRAY[p_target_batch_id]);
  RETURN private.merge_customers_into_batch_c_first_before_tenant_guard(p_customer_ids, p_target_batch_id, p_actor);
END; $$;
REVOKE ALL ON FUNCTION public.merge_customers_into_batch(uuid[], uuid, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.merge_customers_into_batch(uuid[], uuid, text) TO authenticated;

DO $$ BEGIN
  IF to_regprocedure('private.merge_customers_into_batch_b_first_before_tenant_guard(uuid,uuid[],text)') IS NULL THEN
    ALTER FUNCTION public.merge_customers_into_batch(uuid, uuid[], text) SET SCHEMA private;
    ALTER FUNCTION private.merge_customers_into_batch(uuid, uuid[], text) RENAME TO merge_customers_into_batch_b_first_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.merge_customers_into_batch_b_first_before_tenant_guard(uuid, uuid[], text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.merge_customers_into_batch(
  p_target_batch_id uuid,
  p_customer_ids uuid[],
  p_actor text DEFAULT 'operator'::text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_batches(ARRAY[p_target_batch_id]);
  PERFORM private.assert_same_tenant_customers(p_customer_ids);
  RETURN private.merge_customers_into_batch_b_first_before_tenant_guard(p_target_batch_id, p_customer_ids, p_actor);
END; $$;
REVOKE ALL ON FUNCTION public.merge_customers_into_batch(uuid, uuid[], text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.merge_customers_into_batch(uuid, uuid[], text) TO authenticated;

DO $$ BEGIN
  IF to_regprocedure('private.split_customers_from_batch_before_tenant_guard(uuid,uuid[],text,text)') IS NULL THEN
    ALTER FUNCTION public.split_customers_from_batch(uuid, uuid[], text, text) SET SCHEMA private;
    ALTER FUNCTION private.split_customers_from_batch(uuid, uuid[], text, text) RENAME TO split_customers_from_batch_before_tenant_guard;
    REVOKE ALL ON FUNCTION private.split_customers_from_batch_before_tenant_guard(uuid, uuid[], text, text) FROM public, anon, authenticated;
  END IF;
END; $$;

CREATE OR REPLACE FUNCTION public.split_customers_from_batch(
  p_source_batch_id uuid,
  p_customer_ids uuid[],
  p_new_batch_name text DEFAULT '1'::text,
  p_actor text DEFAULT 'operator'::text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  PERFORM private.assert_same_tenant_batches(ARRAY[p_source_batch_id]);
  PERFORM private.assert_same_tenant_customers(p_customer_ids);
  RETURN private.split_customers_from_batch_before_tenant_guard(p_source_batch_id, p_customer_ids, p_new_batch_name, p_actor);
END; $$;
REVOKE ALL ON FUNCTION public.split_customers_from_batch(uuid, uuid[], text, text) FROM public, anon;
GRANT EXECUTE ON FUNCTION public.split_customers_from_batch(uuid, uuid[], text, text) TO authenticated;

COMMIT;
