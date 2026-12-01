-- Scheduled Check Visit Pass support (Scenario A: PIN already received, run at scheduled date/time)
-- 100% backward-compatible with existing APKs and shared PC Visit Pass worker.

BEGIN;

ALTER TABLE public.automation_batches
  ADD COLUMN IF NOT EXISTS scheduled_for timestamptz NULL;

CREATE INDEX IF NOT EXISTS idx_automation_batches_scheduled_visit_pass
  ON public.automation_batches (tenant_id, task_type, status, scheduled_for)
  WHERE scheduled_for IS NOT NULL;

-- Replace 3-arg create_visit_pass_check_batch cleanly with 4-arg (default NULL) to avoid PostgREST overload ambiguity
DROP FUNCTION IF EXISTS public.create_visit_pass_check_batch(jsonb, jsonb, text);

CREATE OR REPLACE FUNCTION public.create_visit_pass_check_batch(
  p_items jsonb,
  p_settings_snapshot jsonb,
  p_note text DEFAULT NULL::text,
  p_scheduled_for timestamptz DEFAULT NULL::timestamptz
)
RETURNS public.automation_batches
LANGUAGE plpgsql
SET search_path TO 'public'
AS $function$
declare
  v_batch public.automation_batches;
  v_item jsonb;
  v_customer_id uuid;
  v_snapshot jsonb;
  v_email text := lower(trim(coalesce(p_settings_snapshot ->> 'email', '')));
  v_reg_cd text := trim(coalesce(p_settings_snapshot ->> 'region_code', ''));
  v_mobile text := trim(coalesce(p_settings_snapshot ->> 'mobile', ''));
  v_item_count integer;
  v_scheduled_for timestamptz := p_scheduled_for;
begin
  if not private.is_active_user() then
    raise exception 'active user required';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception 'items must be a JSON array';
  end if;
  if p_settings_snapshot is null or jsonb_typeof(p_settings_snapshot) <> 'object' then
    raise exception 'settings_snapshot must be a JSON object';
  end if;
  if v_email = ''
     or length(v_email) > 254
     or v_email !~* '^[a-z0-9._%+-]+@[a-z0-9.-]+[.][a-z]{2,}$' then
    raise exception 'valid email is required for Check Visit Pass';
  end if;
  if v_reg_cd = '' or length(v_reg_cd) > 6 or v_reg_cd !~ '^[0-9]+$' then
    raise exception 'valid country/region code is required for Check Visit Pass';
  end if;
  if v_mobile = '' or length(v_mobile) > 12 or v_mobile !~ '^[0-9+-]+$' then
    raise exception 'valid mobile number is required for Check Visit Pass';
  end if;

  if v_scheduled_for is not null then
    if v_scheduled_for < clock_timestamp() - interval '1 minute' then
      raise exception '预约时间不能早于当前时间';
    end if;
    if v_scheduled_for > clock_timestamp() + interval '30 days' then
      raise exception '预约时间不能超过未来 30 天';
    end if;
    if v_scheduled_for <= clock_timestamp() then
      v_scheduled_for := null;
    end if;
  end if;

  v_item_count := jsonb_array_length(p_items);
  if v_item_count < 1 or v_item_count > 200 then
    raise exception 'Visit Pass Check batch must contain between 1 and 200 items';
  end if;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    if jsonb_typeof(v_item) <> 'object' then
      raise exception 'each Visit Pass Check item must be a JSON object';
    end if;
    v_customer_id := nullif(v_item ->> 'customer_id', '')::uuid;
    v_snapshot := v_item -> 'customer_snapshot';
    if v_customer_id is null
       or v_snapshot is null
       or jsonb_typeof(v_snapshot) <> 'object' then
      raise exception 'each Visit Pass Check item requires customer_id and customer_snapshot';
    end if;
    if nullif(trim(v_snapshot ->> 'passport_number'), '') is null then
      raise exception 'each Visit Pass Check item requires passport_number';
    end if;
    if nullif(trim(v_snapshot ->> 'nationality'), '') is null then
      raise exception 'each Visit Pass Check item requires nationality';
    end if;
    if not exists (
      select 1 from public.customers c
       where c.id = v_customer_id and c.deleted_at is null
    ) then
      raise exception 'customer is missing or deleted: %', v_customer_id;
    end if;
    perform private.assert_enqueue_item(v_item);
    if not exists (
      select 1
      from public.email_pin_records p
      where p.status = 'RECEIVED'
        and nullif(trim(p.pin_value), '') is not null
        and (
          (nullif(v_item ->> 'case_id', '')::uuid is not null
            and p.case_id = nullif(v_item ->> 'case_id', '')::uuid)
          or
          (nullif(v_item ->> 'case_id', '')::uuid is null
            and p.customer_id = v_customer_id)
        )
    ) then
      raise exception 'customer or case has no received PIN: %', v_customer_id;
    end if;
    if exists (
      select 1 from public.automation_items i
       where i.customer_id = v_customer_id
         and i.status in ('QUEUED', 'CLAIMED', 'RUNNING', 'NEEDS_REVIEW')
    ) then
      raise exception 'customer already has an active automation item: %', v_customer_id;
    end if;
  end loop;

  insert into public.automation_batches (
    task_type, created_by, status, total_count, success_count, failed_count,
    visit_pass_settings_snapshot, note, scheduled_for
  ) values (
    'VISIT_PASS_CHECK', auth.uid(), 'QUEUED', v_item_count, 0, 0,
    jsonb_build_object('email', v_email, 'region_code', v_reg_cd, 'mobile', v_mobile),
    coalesce(
      nullif(trim(p_note), ''),
      case
        when v_scheduled_for is not null then '已预约 Check Visit Pass 定时查询，到点后由 Worker 自动执行'
        else '已保存 Check Visit Pass 查询快照，等待查询 Worker；不保存 PIN 到快照'
      end
    ),
    v_scheduled_for
  ) returning * into v_batch;

  insert into public.automation_items (
    batch_id, customer_id, case_id, customer_snapshot, status, next_attempt_at
  )
  select
    v_batch.id,
    (value ->> 'customer_id')::uuid,
    nullif(value ->> 'case_id', '')::uuid,
    jsonb_build_object(
      'full_name', coalesce(value -> 'customer_snapshot' ->> 'full_name', ''),
      'passport_number', trim(value -> 'customer_snapshot' ->> 'passport_number'),
      'nationality', upper(trim(value -> 'customer_snapshot' ->> 'nationality'))
    ),
    'QUEUED',
    v_scheduled_for
  from jsonb_array_elements(p_items);

  return v_batch;
end
$function$;

GRANT EXECUTE ON FUNCTION public.create_visit_pass_check_batch(jsonb, jsonb, text, timestamptz) TO authenticated;

-- Ensure worker only claims batches whose scheduled_for has arrived (or is NULL)
CREATE OR REPLACE FUNCTION public.claim_visit_pass_check_batch(
  p_worker_id text,
  p_lease_seconds integer DEFAULT 900,
  p_max_attempts integer DEFAULT 5
)
RETURNS SETOF public.automation_batches
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare b public.automation_batches;
begin
 perform private.mdac_require_fence(p_worker_id);
 if p_lease_seconds is null or p_max_attempts is null or p_lease_seconds not between 60 and 3600 or p_max_attempts not between 1 and 20 then raise exception 'Invalid lease or attempt bound'; end if;
 select * into b from public.automation_batches q where q.task_type::text='VISIT_PASS_CHECK'
 and (q.attempt_count<p_max_attempts or (q.status::text in ('CLAIMED','RUNNING') and q.lease_expires_at<=clock_timestamp())) and (
   (q.status::text='QUEUED' and (q.locked_by is null or q.lease_expires_at<=clock_timestamp())
    and (q.scheduled_for is null or q.scheduled_for<=clock_timestamp())
    and exists(select 1 from public.automation_items i where i.batch_id=q.id and i.status::text='QUEUED'
      and not i.result_unknown and i.attempt_count<p_max_attempts
      and (i.next_attempt_at is null or i.next_attempt_at<=clock_timestamp())))
   or (q.status::text in ('CLAIMED','RUNNING') and q.lease_expires_at<=clock_timestamp()))
 order by coalesce(q.scheduled_for, q.created_at), q.id limit 1 for update skip locked;
 if not found then return; end if;
 -- Any abandoned execution is uncertain, even if it crashed before recording a response.
 update public.automation_items set status='NEEDS_REVIEW',result_unknown=true,
   locked_by=null,locked_at=null,lease_expires_at=null,claim_token=null,
   error_code='LEASE_EXPIRED_REVIEW',error_message='Abandoned execution requires review; automatic replay is blocked'
 where batch_id=b.id and status::text in ('CLAIMED','RUNNING');
 if b.attempt_count>=p_max_attempts then
   update public.automation_items set status='NEEDS_REVIEW',result_unknown=false,
     error_code='BATCH_ATTEMPT_LIMIT',error_message='Unstarted item requires review after repeated batch startup failures'
   where batch_id=b.id and status::text='QUEUED';
 end if;
 if not exists(select 1 from public.automation_items i where i.batch_id=b.id and i.status::text='QUEUED'
   and not i.result_unknown and i.attempt_count<p_max_attempts
   and (i.next_attempt_at is null or i.next_attempt_at<=clock_timestamp())) then
   update public.automation_batches set locked_by=null,locked_at=null,lease_expires_at=null,claim_token=null where id=b.id;
   perform private.sync_batch_status_and_counts(b.id); return;
 end if;
 update public.automation_batches set status='CLAIMED',locked_by=p_worker_id,locked_at=clock_timestamp(),
   lease_expires_at=clock_timestamp()+make_interval(secs=>p_lease_seconds),attempt_count=attempt_count+1,
   claim_token=gen_random_uuid() where id=b.id returning * into b;
 return next b;
end $function$;

-- Expose scheduled_for in get_latest_task_dashboard()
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
        b.updated_at,
        b.attempt_count,
        b.lease_expires_at,
        b.scheduled_for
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
            'scheduled_for', lb.scheduled_for,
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

-- List ALL pending scheduled Visit Pass batches for the current tenant (not limited to 1)
CREATE OR REPLACE FUNCTION public.get_scheduled_visit_pass_batches()
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
WITH tenant_ctx AS (
    SELECT private.current_tenant_id() AS tid
),
scheduled_batches AS (
    SELECT
        b.id,
        b.status::text AS status,
        b.scheduled_for,
        b.note,
        b.created_at,
        b.updated_at
    FROM public.automation_batches b
    CROSS JOIN tenant_ctx tc
    WHERE tc.tid IS NOT NULL
      AND b.tenant_id = tc.tid
      AND b.task_type = 'VISIT_PASS_CHECK'
      AND b.status = 'QUEUED'
      AND b.scheduled_for IS NOT NULL
    ORDER BY b.scheduled_for ASC, b.created_at ASC
)
SELECT COALESCE(
    jsonb_agg(
        jsonb_build_object(
            'id', sb.id,
            'status', sb.status,
            'scheduled_for', sb.scheduled_for,
            'note', sb.note,
            'created_at', sb.created_at,
            'updated_at', sb.updated_at,
            'total_count', (
                SELECT count(*)::integer FROM public.automation_items i WHERE i.batch_id = sb.id
            ),
            'items', COALESCE(
                (
                    SELECT jsonb_agg(
                        jsonb_build_object(
                            'id', i.id,
                            'customer_id', i.customer_id,
                            'case_id', i.case_id,
                            'status', i.status::text,
                            'full_name', coalesce(i.customer_snapshot ->> 'full_name', ''),
                            'passport_number', coalesce(i.customer_snapshot ->> 'passport_number', ''),
                            'nationality', coalesce(i.customer_snapshot ->> 'nationality', '')
                        )
                        ORDER BY i.created_at ASC, i.id ASC
                    )
                    FROM public.automation_items i
                    WHERE i.batch_id = sb.id
                ),
                '[]'::jsonb
            )
        )
        ORDER BY sb.scheduled_for ASC, sb.created_at ASC
    ),
    '[]'::jsonb
)
FROM scheduled_batches sb;
$function$;

GRANT EXECUTE ON FUNCTION public.get_scheduled_visit_pass_batches() TO authenticated;

-- Reschedule a pending scheduled Visit Pass batch, OR pass NULL to run immediately
CREATE OR REPLACE FUNCTION public.reschedule_visit_pass_batch(
  p_batch_id uuid,
  p_scheduled_for timestamptz DEFAULT NULL::timestamptz
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
declare
  v_batch public.automation_batches;
  v_scheduled_for timestamptz := p_scheduled_for;
begin
  if not private.is_active_user() then
    raise exception 'active user required' using errcode = '42501';
  end if;

  perform private.assert_same_tenant_batches(ARRAY[p_batch_id]);

  select * into v_batch
    from public.automation_batches
   where id = p_batch_id
   for update;

  if not found then
    raise exception '找不到对应的预约任务批次';
  end if;
  if v_batch.task_type::text <> 'VISIT_PASS_CHECK' then
    raise exception '仅支持修改 Visit Pass 预约任务';
  end if;
  if v_batch.status::text <> 'QUEUED' or v_batch.locked_by is not null then
    raise exception '该任务已开始执行或已结束，无法修改预约时间';
  end if;

  if v_scheduled_for is not null then
    if v_scheduled_for < clock_timestamp() - interval '1 minute' then
      raise exception '预约时间不能早于当前时间';
    end if;
    if v_scheduled_for > clock_timestamp() + interval '30 days' then
      raise exception '预约时间不能超过未来 30 天';
    end if;
    if v_scheduled_for <= clock_timestamp() then
      v_scheduled_for := null;
    end if;
  end if;

  update public.automation_batches
     set scheduled_for = v_scheduled_for,
         updated_at = clock_timestamp()
   where id = p_batch_id
   returning * into v_batch;

  update public.automation_items
     set next_attempt_at = v_scheduled_for,
         updated_at = clock_timestamp()
   where batch_id = p_batch_id
     and status::text = 'QUEUED';

  return jsonb_build_object(
    'id', v_batch.id,
    'status', v_batch.status::text,
    'scheduled_for', v_batch.scheduled_for,
    'updated_at', v_batch.updated_at
  );
end
$function$;

GRANT EXECUTE ON FUNCTION public.reschedule_visit_pass_batch(uuid, timestamptz) TO authenticated;

COMMIT;
