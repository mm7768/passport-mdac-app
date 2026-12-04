-- After [AUTO_DATA_INVALID] MDAC_REGISTRATION succeeds, automatically re-enqueue
-- the customer into a QUEUED VISIT_PASS_CHECK batch using their existing bound PIN
-- (no GMAIL_PIN re-fetch needed).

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
    v_check_status := 'SUCCEEDED';
    v_normalized := 'FOUND';
    v_business := 'VISIT_PASS_CHECKED';
    v_error_code := null;
    v_error_message := null;
  elsif v_outcome = 'NO_RECORD' then
    v_item_status := 'SUCCEEDED';
    v_check_status := 'SUCCEEDED';
    v_normalized := 'NO_RECORD';
    v_business := 'VISIT_PASS_CHECKED';
    v_error_code := null;
    v_error_message := null;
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
            'exit_date', to_char(v_exit_date, 'YYYY-MM-DD'),
            '__source_vp_batch_id', v_batch.id::text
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
              visit_pass_settings_snapshot,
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
              coalesce(v_batch.visit_pass_settings_snapshot, '{}'::jsonb),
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


CREATE OR REPLACE FUNCTION public.finish_mdac_registration_worker(
  p_item_id uuid,
  p_worker_id text,
  p_status text,
  p_registration_number text DEFAULT NULL::text,
  p_screenshot_path text DEFAULT NULL::text,
  p_raw_summary jsonb DEFAULT '{}'::jsonb,
  p_error_code text DEFAULT NULL::text,
  p_error_message text DEFAULT NULL::text,
  p_registration_no text DEFAULT NULL::text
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
  v_status text := upper(trim(coalesce(p_status, 'NEEDS_REVIEW')));
  v_item_status public.automation_item_status;
  v_reg_status public.registration_status;
  v_error_code text := p_error_code;
  v_error_message text := p_error_message;
  v_summary jsonb;
  v_has_more boolean;
  v_reg_number text := coalesce(nullif(trim(p_registration_number), ''), nullif(trim(p_registration_no), ''));
  v_has_pin boolean := false;
  v_vp_settings jsonb;
  v_vp_batch_id uuid;
  v_snapshot jsonb;
  v_source_vp_batch_id text;
begin
  perform private.mdac_require_fence(p_worker_id, null, p_item_id);
  if p_item_id is null then
    raise exception 'item_id is required';
  end if;
  if p_worker_id is null or length(trim(p_worker_id)) = 0 then
    raise exception 'worker_id is required';
  end if;
  if v_status not in ('SUCCEEDED', 'NEEDS_REVIEW', 'FAILED') then
    raise exception 'invalid finish status: %', v_status;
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

  if v_status = 'SUCCEEDED' then
    v_item_status := 'SUCCEEDED';
    v_reg_status := 'SUCCEEDED';
    v_error_code := null;
    v_error_message := null;
  elsif v_status = 'FAILED' then
    v_item_status := 'FAILED';
    v_reg_status := 'FAILED';
    v_error_code := coalesce(p_error_code, 'MDAC_REGISTRATION_FAILED');
    v_error_message := coalesce(p_error_message, 'MDAC 官方注册失败');
  else
    v_item_status := 'NEEDS_REVIEW';
    v_reg_status := 'NEEDS_REVIEW';
    v_error_code := coalesce(p_error_code, 'NEEDS_HUMAN_INTERVENTION');
    v_error_message := coalesce(p_error_message, '需要人工核对/提交');
  end if;

  v_summary := coalesce(p_raw_summary, '{}'::jsonb)
    || jsonb_build_object(
      'worker_id', p_worker_id,
      'auto_worker', true,
      'submitted', (v_status = 'SUCCEEDED'),
      'result_confirmed', (v_status = 'SUCCEEDED'),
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

  insert into public.mdac_registrations (
    customer_id,
    batch_item_id,
    entry_date,
    exit_date,
    registration_no,
    registration_status,
    raw_summary,
    screenshot_path,
    submitted_at,
    result_confirmed_at
  ) values (
    v_item.customer_id,
    v_item.id,
    v_batch.entry_date,
    v_batch.exit_date,
    v_reg_number,
    v_reg_status,
    v_summary,
    nullif(trim(p_screenshot_path), ''),
    case when v_status = 'SUCCEEDED' then v_now else null end,
    case when v_status = 'SUCCEEDED' then v_now else null end
  )
  on conflict (batch_item_id) do update set
    entry_date = excluded.entry_date,
    exit_date = excluded.exit_date,
    registration_no = coalesce(excluded.registration_no, mdac_registrations.registration_no),
    registration_status = excluded.registration_status,
    raw_summary = excluded.raw_summary,
    screenshot_path = coalesce(excluded.screenshot_path, mdac_registrations.screenshot_path),
    submitted_at = case when v_status = 'SUCCEEDED' then v_now else mdac_registrations.submitted_at end,
    result_confirmed_at = case when v_status = 'SUCCEEDED' then v_now else mdac_registrations.result_confirmed_at end,
    updated_at = v_now;

  if v_status = 'SUCCEEDED' then
    update public.customers
       set business_status = 'MDAC_REGISTERED',
           updated_at = v_now
     where id = v_item.customer_id
       and deleted_at is null;
  elsif v_status = 'FAILED' then
    update public.customers
       set business_status = 'ACTION_REQUIRED',
           updated_at = v_now
     where id = v_item.customer_id
       and deleted_at is null;
  end if;

  insert into public.audit_logs (tenant_id, actor_id, action, entity_type, entity_id, metadata)
  values (
    v_batch.tenant_id,
    null,
    'MDAC_AUTO_WORKER_SUBMIT',
    'automation_items',
    v_item.id,
    jsonb_build_object(
      'batch_id', v_batch.id,
      'customer_id', v_item.customer_id,
      'worker_id', p_worker_id,
      'status', v_status,
      'registration_number', v_reg_number
    )
  );

  select exists (
    select 1 from public.automation_items i
     where i.batch_id = v_item.batch_id
       and i.status in ('QUEUED', 'CLAIMED', 'RUNNING')
  ) into v_has_more;

  update public.automation_batches b
     set locked_by = case when v_has_more then b.locked_by else null end,
         locked_at = case when v_has_more then b.locked_at else null end,
         lease_expires_at = case when v_has_more then now() + interval '15 minutes' else null end,
         success_count = (
           select count(*) from public.automation_items i
            where i.batch_id = b.id and i.status in ('SUCCEEDED', 'NEEDS_REVIEW')
         ),
         failed_count = (
           select count(*) from public.automation_items i
            where i.batch_id = b.id and i.status = 'FAILED'
         ),
         status = case
           when not v_has_more then case
             when exists (
               select 1 from public.automation_items i
                where i.batch_id = b.id and i.status = 'FAILED'
             ) then 'FAILED'::public.automation_status
             when exists (
               select 1 from public.automation_items i
                where i.batch_id = b.id and i.status = 'NEEDS_REVIEW'
             ) then 'NEEDS_REVIEW'::public.automation_status
             else 'SUCCEEDED'::public.automation_status
           end
           else b.status
         end,
         updated_at = now()
   where b.id = v_item.batch_id
     and b.locked_by = p_worker_id;

  -- Auto-return to Check Visit Pass when [AUTO_DATA_INVALID] MDAC re-registration succeeds.
  -- Existing bound PIN in email_pin_records is reused without re-running GMAIL_PIN.
  if v_status = 'SUCCEEDED'
     and coalesce(v_batch.note, '') like '%[AUTO_DATA_INVALID]%'
     and v_item.customer_id is not null then
    select *
      into v_customer
      from public.customers c
     where c.id = v_item.customer_id
       and c.tenant_id = v_batch.tenant_id
       and c.deleted_at is null
     for update;

    if found then
      if not exists (
        select 1
          from public.automation_items ai
         where ai.customer_id = v_customer.id
           and ai.status in ('QUEUED', 'CLAIMED', 'RUNNING', 'NEEDS_REVIEW')
      ) then
        select exists (
          select 1
            from public.email_pin_records p
           where p.status = 'RECEIVED'
             and nullif(trim(p.pin_value), '') is not null
             and (
               (v_item.case_id is not null and p.case_id = v_item.case_id)
               or
               (v_item.case_id is null and p.customer_id = v_customer.id)
             )
        ) into v_has_pin;

        if v_has_pin then
          v_vp_settings := coalesce(v_batch.visit_pass_settings_snapshot, '{}'::jsonb);
          if nullif(trim(v_vp_settings ->> 'email'), '') is null
             or nullif(trim(v_vp_settings ->> 'region_code'), '') is null
             or nullif(trim(v_vp_settings ->> 'mobile'), '') is null then
            select jsonb_build_object(
              'email', lower(trim(coalesce(s.mdac_email, ''))),
              'region_code', trim(coalesce(s.region_code, '')),
              'mobile', trim(coalesce(s.mdac_phone, ''))
            )
              into v_vp_settings
              from public.mdac_settings s
             where s.tenant_id = v_batch.tenant_id;
          end if;

          if v_vp_settings is not null
             and nullif(trim(v_vp_settings ->> 'email'), '') is not null
             and nullif(trim(v_vp_settings ->> 'region_code'), '') is not null
             and nullif(trim(v_vp_settings ->> 'mobile'), '') is not null then
            v_snapshot := jsonb_build_object(
              'full_name', trim(coalesce(v_customer.full_name, '')),
              'passport_number', trim(coalesce(v_customer.passport_number, '')),
              'date_of_birth', coalesce(to_char(v_customer.date_of_birth, 'YYYY-MM-DD'), ''),
              'place_of_birth', trim(coalesce(v_customer.place_of_birth, '')),
              'nationality', trim(coalesce(v_customer.nationality, '')),
              'gender', trim(coalesce(v_customer.gender, '')),
              'passport_expiry_date', coalesce(to_char(v_customer.passport_expiry_date, 'YYYY-MM-DD'), '')
            );
            v_source_vp_batch_id := nullif(trim(coalesce(v_item.customer_snapshot ->> '__source_vp_batch_id', '')), '');
            if v_source_vp_batch_id is not null then
              v_snapshot := v_snapshot || jsonb_build_object('__source_vp_batch_id', v_source_vp_batch_id);
            end if;

            select bq.id
              into v_vp_batch_id
              from public.automation_batches bq
             where bq.tenant_id = v_batch.tenant_id
               and bq.task_type = 'VISIT_PASS_CHECK'
               and bq.status = 'QUEUED'
               and bq.scheduled_for is null
               and bq.created_by is not distinct from v_batch.created_by
               and bq.entry_date is not distinct from v_batch.entry_date
               and bq.note like '%[AUTO_DATA_INVALID]%'
               and bq.total_count < 200
             order by bq.created_at desc
             limit 1
             for update skip locked;

            if v_vp_batch_id is null then
              insert into public.automation_batches (
                tenant_id,
                task_type,
                created_by,
                status,
                total_count,
                success_count,
                failed_count,
                entry_date,
                visit_pass_settings_snapshot,
                scheduled_for,
                note
              ) values (
                v_batch.tenant_id,
                'VISIT_PASS_CHECK',
                v_batch.created_by,
                'QUEUED',
                0,
                0,
                0,
                v_batch.entry_date,
                v_vp_settings,
                null,
                '[AUTO_DATA_INVALID] MDAC 重注册成功后自动回归 Check Visit Pass'
              ) returning id into v_vp_batch_id;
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
              v_vp_batch_id,
              v_customer.id,
              v_item.case_id,
              v_snapshot,
              'QUEUED'
            );

            insert into public.audit_logs (tenant_id, actor_id, action, entity_type, entity_id, metadata)
            values (
              v_batch.tenant_id,
              v_batch.created_by,
              'AUTO_REQUEUE_VISIT_PASS_AFTER_DATA_INVALID',
              'automation_batches',
              v_vp_batch_id,
              jsonb_build_object(
                'source_mdac_batch_id', v_batch.id,
                'source_mdac_item_id', v_item.id,
                'customer_id', v_customer.id,
                'entry_date', v_batch.entry_date
              )
            );
          end if;
        end if;
      end if;
    end if;
  end if;

  return v_item;
end;
$function$;
