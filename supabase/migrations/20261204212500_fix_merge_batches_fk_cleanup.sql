-- Clean up or re-point child references before deleting duplicate automation_items during batch/customer merge.

CREATE OR REPLACE FUNCTION private.cleanup_duplicate_automation_items(p_dup_item_ids uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
BEGIN
    IF p_dup_item_ids IS NULL OR cardinality(p_dup_item_ids) = 0 THEN
        RETURN;
    END IF;

    UPDATE public.email_pin_records
       SET batch_item_id = NULL
     WHERE batch_item_id = ANY(p_dup_item_ids);

    DELETE FROM public.mdac_registrations
     WHERE batch_item_id = ANY(p_dup_item_ids);

    DELETE FROM public.registration_checks
     WHERE batch_item_id = ANY(p_dup_item_ids);

    DELETE FROM public.visit_pass_checks
     WHERE batch_item_id = ANY(p_dup_item_ids);
END;
$function$;


CREATE OR REPLACE FUNCTION private.merge_automation_batches_before_owner_guard(
  p_source_batch_id uuid,
  p_target_batch_id uuid,
  p_actor text DEFAULT 'operator'::text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
DECLARE
    v_source public.automation_batches%ROWTYPE;
    v_target public.automation_batches%ROWTYPE;
    v_dup_item_ids uuid[];
    v_moved_count int := 0;
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' AND NOT private.is_active_user() THEN
        RAISE EXCEPTION 'active user required';
    END IF;

    IF p_source_batch_id = p_target_batch_id THEN
        RAISE EXCEPTION '源批次与目标批次不能相同';
    END IF;

    SELECT * INTO v_source FROM public.automation_batches WHERE id = p_source_batch_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION '源批次不存在';
    END IF;

    SELECT * INTO v_target FROM public.automation_batches WHERE id = p_target_batch_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION '目标批次不存在';
    END IF;

    -- Collect duplicate items in source where target already has that customer
    SELECT coalesce(array_agg(id), array[]::uuid[])
      INTO v_dup_item_ids
      FROM public.automation_items
     WHERE batch_id = p_source_batch_id
       AND customer_id IN (
           SELECT customer_id FROM public.automation_items WHERE batch_id = p_target_batch_id
       );

    IF cardinality(v_dup_item_ids) > 0 THEN
        PERFORM private.cleanup_duplicate_automation_items(v_dup_item_ids);
        DELETE FROM public.automation_items
         WHERE id = ANY(v_dup_item_ids);
    END IF;

    -- Move remaining items from source to target
    UPDATE public.automation_items
    SET batch_id = p_target_batch_id,
        updated_at = clock_timestamp()
    WHERE batch_id = p_source_batch_id;

    GET DIAGNOSTICS v_moved_count = ROW_COUNT;

    -- Re-evaluate target batch
    PERFORM private.sync_batch_status_and_counts(p_target_batch_id);

    -- Delete empty source batch
    DELETE FROM public.automation_batches WHERE id = p_source_batch_id;

    RETURN jsonb_build_object(
        'success', true,
        'moved_count', v_moved_count,
        'target_batch_id', p_target_batch_id
    );
END;
$function$;


CREATE OR REPLACE FUNCTION private.merge_customers_into_batch_before_owner_guard(
  p_customer_ids uuid[],
  p_target_batch_id uuid,
  p_actor text DEFAULT 'operator'::text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
DECLARE
    v_target public.automation_batches%ROWTYPE;
    v_source_batch_ids uuid[];
    v_dup_item_ids uuid[];
    v_moved_count int := 0;
    v_cid uuid;
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' AND NOT private.is_active_user() THEN
        RAISE EXCEPTION 'active user required';
    END IF;

    SELECT * INTO v_target FROM public.automation_batches WHERE id = p_target_batch_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION '目标批次不存在';
    END IF;

    SELECT coalesce(array_agg(DISTINCT i.batch_id), array[]::uuid[]) INTO v_source_batch_ids
    FROM public.automation_items i
    JOIN public.automation_batches b ON b.id = i.batch_id
    WHERE i.customer_id = ANY(p_customer_ids)
      AND b.task_type = 'MDAC_REGISTRATION'
      AND i.batch_id <> p_target_batch_id;

    FOREACH v_cid IN ARRAY p_customer_ids LOOP
        IF EXISTS (SELECT 1 FROM public.automation_items WHERE batch_id = p_target_batch_id AND customer_id = v_cid) THEN
            CONTINUE;
        ELSIF EXISTS (
            SELECT 1 FROM public.automation_items i
            JOIN public.automation_batches b ON b.id = i.batch_id
            WHERE i.customer_id = v_cid AND b.task_type = 'MDAC_REGISTRATION'
        ) THEN
            SELECT coalesce(array_agg(sub.id), array[]::uuid[])
              INTO v_dup_item_ids
              FROM (
                  SELECT i.id FROM public.automation_items i
                  JOIN public.automation_batches b ON b.id = i.batch_id
                  WHERE i.customer_id = v_cid AND b.task_type = 'MDAC_REGISTRATION'
                  ORDER BY i.created_at DESC
                  OFFSET 1
              ) sub;

            IF cardinality(v_dup_item_ids) > 0 THEN
                PERFORM private.cleanup_duplicate_automation_items(v_dup_item_ids);
                DELETE FROM public.automation_items WHERE id = ANY(v_dup_item_ids);
            END IF;

            UPDATE public.automation_items
            SET batch_id = p_target_batch_id,
                updated_at = clock_timestamp()
            WHERE id IN (
                SELECT i.id FROM public.automation_items i
                JOIN public.automation_batches b ON b.id = i.batch_id
                WHERE i.customer_id = v_cid AND b.task_type = 'MDAC_REGISTRATION'
            );
            v_moved_count := v_moved_count + 1;
        ELSE
            INSERT INTO public.automation_items (
                batch_id, customer_id, status, created_at, updated_at
            ) VALUES (
                p_target_batch_id, v_cid, 'SUCCEEDED', clock_timestamp(), clock_timestamp()
            );
            v_moved_count := v_moved_count + 1;
        END IF;
    END LOOP;

    UPDATE public.customers
    SET business_status = 'MDAC_REGISTERED',
        updated_at = clock_timestamp()
    WHERE id = ANY(p_customer_ids)
      AND business_status IN ('PENDING', 'ACTION_REQUIRED');

    UPDATE public.automation_batches
    SET total_count = (SELECT count(*) FROM public.automation_items WHERE batch_id = p_target_batch_id),
        success_count = (SELECT count(*) FROM public.automation_items WHERE batch_id = p_target_batch_id AND status = 'SUCCEEDED'),
        failed_count = (SELECT count(*) FROM public.automation_items WHERE batch_id = p_target_batch_id AND status IN ('FAILED', 'NEEDS_REVIEW')),
        updated_at = clock_timestamp()
    WHERE id = p_target_batch_id;

    IF array_length(v_source_batch_ids, 1) > 0 THEN
        DELETE FROM public.automation_batches
        WHERE id = ANY(v_source_batch_ids)
          AND id NOT IN (SELECT DISTINCT batch_id FROM public.automation_items WHERE batch_id IS NOT NULL);
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'moved_count', v_moved_count,
        'target_batch_id', p_target_batch_id
    );
END;
$function$;


CREATE OR REPLACE FUNCTION private.merge_customers_target_first_before_owner_guard(
  p_target_batch_id uuid,
  p_customer_ids uuid[],
  p_actor text DEFAULT 'operator'::text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'private'
AS $function$
DECLARE
    v_target public.automation_batches%ROWTYPE;
    v_source_batch_ids uuid[];
    v_dup_item_ids uuid[];
    v_moved_count int := 0;
    v_cid uuid;
    v_s_bid uuid;
BEGIN
    IF auth.role() IS DISTINCT FROM 'service_role' AND NOT private.is_active_user() THEN
        RAISE EXCEPTION 'active user required';
    END IF;

    SELECT * INTO v_target FROM public.automation_batches WHERE id = p_target_batch_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION '目标批次不存在';
    END IF;

    SELECT coalesce(array_agg(DISTINCT i.batch_id), array[]::uuid[]) INTO v_source_batch_ids
    FROM public.automation_items i
    JOIN public.automation_batches b ON b.id = i.batch_id
    WHERE i.customer_id = ANY(p_customer_ids)
      AND b.task_type = 'MDAC_REGISTRATION'
      AND i.batch_id <> p_target_batch_id;

    FOREACH v_cid IN ARRAY p_customer_ids LOOP
        IF EXISTS (SELECT 1 FROM public.automation_items WHERE batch_id = p_target_batch_id AND customer_id = v_cid) THEN
            CONTINUE;
        ELSIF EXISTS (
            SELECT 1 FROM public.automation_items i
            JOIN public.automation_batches b ON b.id = i.batch_id
            WHERE i.customer_id = v_cid AND b.task_type = 'MDAC_REGISTRATION'
        ) THEN
            SELECT coalesce(array_agg(sub.id), array[]::uuid[])
              INTO v_dup_item_ids
              FROM (
                  SELECT i.id FROM public.automation_items i
                  JOIN public.automation_batches b ON b.id = i.batch_id
                  WHERE i.customer_id = v_cid AND b.task_type = 'MDAC_REGISTRATION'
                  ORDER BY i.created_at DESC
                  OFFSET 1
              ) sub;

            IF cardinality(v_dup_item_ids) > 0 THEN
                PERFORM private.cleanup_duplicate_automation_items(v_dup_item_ids);
                DELETE FROM public.automation_items WHERE id = ANY(v_dup_item_ids);
            END IF;

            UPDATE public.automation_items
            SET batch_id = p_target_batch_id,
                updated_at = clock_timestamp()
            WHERE id IN (
                SELECT i.id FROM public.automation_items i
                JOIN public.automation_batches b ON b.id = i.batch_id
                WHERE i.customer_id = v_cid AND b.task_type = 'MDAC_REGISTRATION'
            );
            v_moved_count := v_moved_count + 1;
        ELSE
            INSERT INTO public.automation_items (
                batch_id, customer_id, status, created_at, updated_at
            ) VALUES (
                p_target_batch_id, v_cid, 'SUCCEEDED', clock_timestamp(), clock_timestamp()
            );
            v_moved_count := v_moved_count + 1;
        END IF;
    END LOOP;

    UPDATE public.customers
    SET business_status = 'MDAC_REGISTERED',
        updated_at = clock_timestamp()
    WHERE id = ANY(p_customer_ids)
      AND business_status IN ('PENDING', 'ACTION_REQUIRED');

    PERFORM private.sync_batch_status_and_counts(p_target_batch_id);

    IF array_length(v_source_batch_ids, 1) > 0 THEN
        FOREACH v_s_bid IN ARRAY v_source_batch_ids LOOP
            IF (SELECT count(*) FROM public.automation_items WHERE batch_id = v_s_bid) = 0 THEN
                DELETE FROM public.automation_batches WHERE id = v_s_bid;
            ELSE
                PERFORM private.sync_batch_status_and_counts(v_s_bid);
            END IF;
        END LOOP;
    END IF;

    RETURN jsonb_build_object(
        'success', true,
        'moved_count', v_moved_count,
        'target_batch_id', p_target_batch_id
    );
END;
$function$;
