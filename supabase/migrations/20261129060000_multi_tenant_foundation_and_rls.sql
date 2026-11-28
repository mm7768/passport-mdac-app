-- Multi-tenant strict peer isolation foundation (Part 1: Schema, Settings, Triggers, RLS, Storage)
-- Each peer OWNER account gets its own tenant_id (= profiles.id) with zero cross-tenant visibility.

BEGIN;

-- 1. Add tenant_id to profiles and backfill existing owner
ALTER TABLE public.profiles ADD COLUMN IF NOT EXISTS tenant_id uuid;
UPDATE public.profiles SET tenant_id = id WHERE tenant_id IS NULL;
ALTER TABLE public.profiles ALTER COLUMN tenant_id SET NOT NULL;
CREATE INDEX IF NOT EXISTS profiles_tenant_id_idx ON public.profiles (tenant_id);

CREATE OR REPLACE FUNCTION private.profiles_set_default_tenant_id()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF NEW.tenant_id IS NULL THEN
    NEW.tenant_id := NEW.id;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS profiles_set_default_tenant_id ON public.profiles;
CREATE TRIGGER profiles_set_default_tenant_id
BEFORE INSERT ON public.profiles
FOR EACH ROW EXECUTE FUNCTION private.profiles_set_default_tenant_id();

-- 2. Helper function: current authenticated active user's tenant_id
CREATE OR REPLACE FUNCTION private.current_tenant_id()
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT p.tenant_id
  FROM public.profiles p
  WHERE p.id = auth.uid()
    AND p.is_active
    AND p.deleted_at IS NULL
    AND (p.access_expires_at IS NULL OR p.access_expires_at > now());
$$;

GRANT EXECUTE ON FUNCTION private.current_tenant_id() TO authenticated, service_role;

-- 3. Add tenant_id to all public & private business tables and backfill to existing owner
DO $$
DECLARE
  v_default_tenant uuid;
  v_tbl text;
  v_tables text[] := ARRAY[
    'public.customers',
    'public.passports',
    'public.customer_cases',
    'public.automation_batches',
    'public.automation_items',
    'public.mdac_registrations',
    'public.email_pin_records',
    'public.registration_checks',
    'public.visit_pass_checks',
    'public.ocr_batches',
    'public.ocr_results',
    'public.operational_batches',
    'public.operational_batch_items',
    'public.audit_logs',
    'public.mdac_settings',
    'public.gmail_settings',
    'private.gmail_credentials',
    'private.customer_mdac_profiles',
    'private.customer_hard_delete_jobs',
    'private.automation_manual_retry_requests',
    'private.automation_manual_retry_history'
  ];
BEGIN
  SELECT tenant_id INTO v_default_tenant
  FROM public.profiles
  ORDER BY created_at ASC
  LIMIT 1;

  IF v_default_tenant IS NULL THEN
    RAISE EXCEPTION 'No base profile found for tenant backfill';
  END IF;

  FOREACH v_tbl IN ARRAY v_tables LOOP
    EXECUTE format('ALTER TABLE %s ADD COLUMN IF NOT EXISTS tenant_id uuid', v_tbl);
    EXECUTE format('UPDATE %s SET tenant_id = %L WHERE tenant_id IS NULL', v_tbl, v_default_tenant);
    EXECUTE format('ALTER TABLE %s ALTER COLUMN tenant_id SET NOT NULL', v_tbl);
    EXECUTE format(
      'CREATE INDEX IF NOT EXISTS %I ON %s (tenant_id)',
      replace(v_tbl, '.', '_') || '_tenant_id_idx',
      v_tbl
    );
  END LOOP;
END;
$$;

-- 4. Convert mdac_settings, gmail_settings, private.gmail_credentials from single-row (id=true)
--    to per-tenant PK (tenant_id), keeping id boolean NOT NULL DEFAULT true for Flutter App compatibility.
ALTER TABLE public.mdac_settings DROP CONSTRAINT IF EXISTS mdac_settings_pkey;
ALTER TABLE public.mdac_settings ALTER COLUMN id SET DEFAULT true;
ALTER TABLE public.mdac_settings ADD CONSTRAINT mdac_settings_pkey PRIMARY KEY (tenant_id);

ALTER TABLE public.gmail_settings DROP CONSTRAINT IF EXISTS gmail_settings_pkey;
ALTER TABLE public.gmail_settings ALTER COLUMN id SET DEFAULT true;
ALTER TABLE public.gmail_settings ADD CONSTRAINT gmail_settings_pkey PRIMARY KEY (tenant_id);

ALTER TABLE private.gmail_credentials DROP CONSTRAINT IF EXISTS gmail_credentials_pkey;
ALTER TABLE private.gmail_credentials ALTER COLUMN id SET DEFAULT true;
ALTER TABLE private.gmail_credentials ADD CONSTRAINT gmail_credentials_pkey PRIMARY KEY (tenant_id);

-- 5. Scope ocr_batches content_hash unique index by tenant_id so peers don't collide
DROP INDEX IF EXISTS public.ocr_batches_uploaded_content_hash_uq;
CREATE UNIQUE INDEX ocr_batches_uploaded_content_hash_uq
  ON public.ocr_batches (tenant_id, ((metadata ->> 'content_hash'::text)))
  WHERE (
    status = ANY (ARRAY[
      'UPLOADED'::public.ocr_batch_status,
      'PROCESSING'::public.ocr_batch_status,
      'REVIEW_REQUIRED'::public.ocr_batch_status,
      'READY_TO_CREATE'::public.ocr_batch_status
    ])
    AND (metadata ? 'content_hash'::text)
  );

-- 6. Auto-populate tenant_id triggers on INSERT (supports both authenticated JWT & service_role workers)
CREATE OR REPLACE FUNCTION private.resolve_profile_tenant(p_profile_id uuid)
RETURNS uuid
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT tenant_id FROM public.profiles WHERE id = p_profile_id;
$$;

CREATE OR REPLACE FUNCTION private.set_tenant_id_from_context()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_tid uuid;
  v_j jsonb;
BEGIN
  IF NEW.tenant_id IS NOT NULL THEN
    RETURN NEW;
  END IF;

  -- Try current authenticated user first
  v_tid := private.current_tenant_id();

  -- If running as service_role (worker) or system, infer from parent FK / actor columns
  IF v_tid IS NULL THEN
    v_j := to_jsonb(NEW);

    IF v_tid IS NULL AND (v_j ? 'batch_id') AND NULLIF(v_j ->> 'batch_id', '') IS NOT NULL THEN
      IF TG_TABLE_NAME = 'automation_items' THEN
        SELECT tenant_id INTO v_tid FROM public.automation_batches WHERE id = (v_j ->> 'batch_id')::uuid;
      ELSIF TG_TABLE_NAME = 'ocr_results' THEN
        SELECT tenant_id INTO v_tid FROM public.ocr_batches WHERE id = (v_j ->> 'batch_id')::uuid;
      ELSIF TG_TABLE_NAME = 'operational_batch_items' THEN
        SELECT tenant_id INTO v_tid FROM public.operational_batches WHERE id = (v_j ->> 'batch_id')::uuid;
      END IF;
    END IF;

    IF v_tid IS NULL AND (v_j ? 'batch_item_id') AND NULLIF(v_j ->> 'batch_item_id', '') IS NOT NULL THEN
      SELECT tenant_id INTO v_tid FROM public.automation_items WHERE id = (v_j ->> 'batch_item_id')::uuid;
    END IF;

    IF v_tid IS NULL AND (v_j ? 'case_id') AND NULLIF(v_j ->> 'case_id', '') IS NOT NULL THEN
      SELECT tenant_id INTO v_tid FROM public.customer_cases WHERE id = (v_j ->> 'case_id')::uuid;
    END IF;

    IF v_tid IS NULL AND (v_j ? 'order_id') AND NULLIF(v_j ->> 'order_id', '') IS NOT NULL THEN
      SELECT tenant_id INTO v_tid FROM public.customer_cases WHERE id = (v_j ->> 'order_id')::uuid;
    END IF;

    IF v_tid IS NULL AND (v_j ? 'customer_id') AND NULLIF(v_j ->> 'customer_id', '') IS NOT NULL THEN
      SELECT tenant_id INTO v_tid FROM public.customers WHERE id = (v_j ->> 'customer_id')::uuid;
    END IF;

    IF v_tid IS NULL AND (v_j ? 'created_by') AND NULLIF(v_j ->> 'created_by', '') IS NOT NULL THEN
      v_tid := private.resolve_profile_tenant((v_j ->> 'created_by')::uuid);
    END IF;

    IF v_tid IS NULL AND (v_j ? 'uploaded_by') AND NULLIF(v_j ->> 'uploaded_by', '') IS NOT NULL THEN
      v_tid := private.resolve_profile_tenant((v_j ->> 'uploaded_by')::uuid);
    END IF;

    IF v_tid IS NULL AND (v_j ? 'actor_id') AND NULLIF(v_j ->> 'actor_id', '') IS NOT NULL THEN
      v_tid := private.resolve_profile_tenant((v_j ->> 'actor_id')::uuid);
    END IF;

    IF v_tid IS NULL AND (v_j ? 'updated_by') AND NULLIF(v_j ->> 'updated_by', '') IS NOT NULL THEN
      v_tid := private.resolve_profile_tenant((v_j ->> 'updated_by')::uuid);
    END IF;

    IF v_tid IS NULL AND TG_TABLE_NAME = 'audit_logs' THEN
      -- Worker audit logs where actor_id is NULL: infer from metadata/entity_id
      IF NULLIF(v_j -> 'metadata' ->> 'customer_id', '') IS NOT NULL THEN
        SELECT tenant_id INTO v_tid FROM public.customers WHERE id = (v_j -> 'metadata' ->> 'customer_id')::uuid;
      END IF;
      IF v_tid IS NULL AND NULLIF(v_j -> 'metadata' ->> 'batch_id', '') IS NOT NULL THEN
        SELECT tenant_id INTO v_tid FROM public.automation_batches WHERE id = (v_j -> 'metadata' ->> 'batch_id')::uuid;
      END IF;
      IF v_tid IS NULL AND NULLIF(v_j ->> 'entity_id', '') IS NOT NULL THEN
        IF (v_j ->> 'entity_type') = 'automation_items' THEN
          SELECT tenant_id INTO v_tid FROM public.automation_items WHERE id = (v_j ->> 'entity_id')::uuid;
        ELSIF (v_j ->> 'entity_type') IN ('automation_batch', 'automation_batches') THEN
          SELECT tenant_id INTO v_tid FROM public.automation_batches WHERE id = (v_j ->> 'entity_id')::uuid;
        ELSIF (v_j ->> 'entity_type') = 'ocr_batch' THEN
          SELECT tenant_id INTO v_tid FROM public.ocr_batches WHERE id = (v_j ->> 'entity_id')::uuid;
        END IF;
      END IF;
    END IF;
  END IF;

  IF v_tid IS NULL THEN
    RAISE EXCEPTION 'Cannot resolve tenant_id for insert into %.%', TG_TABLE_SCHEMA, TG_TABLE_NAME;
  END IF;

  NEW.tenant_id := v_tid;
  RETURN NEW;
END;
$$;

DO $$
DECLARE
  v_tbl text;
  v_tables text[] := ARRAY[
    'public.customers',
    'public.passports',
    'public.customer_cases',
    'public.automation_batches',
    'public.automation_items',
    'public.mdac_registrations',
    'public.email_pin_records',
    'public.registration_checks',
    'public.visit_pass_checks',
    'public.ocr_batches',
    'public.ocr_results',
    'public.operational_batches',
    'public.operational_batch_items',
    'public.audit_logs',
    'public.mdac_settings',
    'public.gmail_settings',
    'private.gmail_credentials',
    'private.customer_mdac_profiles',
    'private.customer_hard_delete_jobs',
    'private.automation_manual_retry_requests',
    'private.automation_manual_retry_history'
  ];
BEGIN
  FOREACH v_tbl IN ARRAY v_tables LOOP
    EXECUTE format('DROP TRIGGER IF EXISTS a00_set_tenant_id ON %s', v_tbl);
    EXECUTE format(
      'CREATE TRIGGER a00_set_tenant_id BEFORE INSERT ON %s FOR EACH ROW EXECUTE FUNCTION private.set_tenant_id_from_context()',
      v_tbl
    );
  END LOOP;
END;
$$;

-- 7. Rebuild RLS policies on ALL public tables to enforce strict tenant_id isolation

-- profiles
DROP POLICY IF EXISTS profiles_select_active ON public.profiles;
CREATE POLICY profiles_select_active ON public.profiles
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());

-- customers
DROP POLICY IF EXISTS customers_select_active ON public.customers;
DROP POLICY IF EXISTS customers_insert_active ON public.customers;
DROP POLICY IF EXISTS customers_update_active ON public.customers;
CREATE POLICY customers_select_active ON public.customers
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id() AND (deleted_at IS NULL OR private.is_owner()));
CREATE POLICY customers_insert_active ON public.customers
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY customers_update_active ON public.customers
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

-- passports
DROP POLICY IF EXISTS passports_select_active ON public.passports;
DROP POLICY IF EXISTS passports_insert_active ON public.passports;
DROP POLICY IF EXISTS passports_update_active ON public.passports;
CREATE POLICY passports_select_active ON public.passports
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY passports_insert_active ON public.passports
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY passports_update_active ON public.passports
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

-- customer_cases
DROP POLICY IF EXISTS customer_cases_select_active ON public.customer_cases;
DROP POLICY IF EXISTS customer_cases_insert_active ON public.customer_cases;
DROP POLICY IF EXISTS customer_cases_update_active ON public.customer_cases;
CREATE POLICY customer_cases_select_active ON public.customer_cases
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY customer_cases_insert_active ON public.customer_cases
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY customer_cases_update_active ON public.customer_cases
  FOR UPDATE TO authenticated
  USING (
    private.can_mutate_user()
    AND tenant_id = private.current_tenant_id()
    AND business_status IS NULL
    AND website_archived_at IS NULL
    AND (NOT private.order_has_unreleased_membership(id))
    AND EXISTS (
      SELECT 1 FROM public.customers c
      WHERE c.id = customer_cases.customer_id
        AND c.tenant_id = private.current_tenant_id()
        AND c.website_archived_at IS NULL
        AND c.deleted_at IS NULL
    )
  )
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

-- automation_batches
DROP POLICY IF EXISTS automation_batches_select_active ON public.automation_batches;
DROP POLICY IF EXISTS automation_batches_insert_active ON public.automation_batches;
DROP POLICY IF EXISTS automation_batches_update_active ON public.automation_batches;
CREATE POLICY automation_batches_select_active ON public.automation_batches
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY automation_batches_insert_active ON public.automation_batches
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY automation_batches_update_active ON public.automation_batches
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

-- automation_items
DROP POLICY IF EXISTS automation_items_select_active ON public.automation_items;
DROP POLICY IF EXISTS automation_items_insert_active ON public.automation_items;
DROP POLICY IF EXISTS automation_items_update_active ON public.automation_items;
CREATE POLICY automation_items_select_active ON public.automation_items
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY automation_items_insert_active ON public.automation_items
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY automation_items_update_active ON public.automation_items
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

-- mdac_registrations
DROP POLICY IF EXISTS mdac_registrations_select_active ON public.mdac_registrations;
DROP POLICY IF EXISTS mdac_registrations_insert_active ON public.mdac_registrations;
DROP POLICY IF EXISTS mdac_registrations_update_active ON public.mdac_registrations;
CREATE POLICY mdac_registrations_select_active ON public.mdac_registrations
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY mdac_registrations_insert_active ON public.mdac_registrations
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY mdac_registrations_update_active ON public.mdac_registrations
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

-- email_pin_records
DROP POLICY IF EXISTS email_pin_records_select_active ON public.email_pin_records;
DROP POLICY IF EXISTS email_pin_records_insert_active ON public.email_pin_records;
DROP POLICY IF EXISTS email_pin_records_update_active ON public.email_pin_records;
CREATE POLICY email_pin_records_select_active ON public.email_pin_records
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY email_pin_records_insert_active ON public.email_pin_records
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY email_pin_records_update_active ON public.email_pin_records
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

-- registration_checks
DROP POLICY IF EXISTS registration_checks_select_active ON public.registration_checks;
DROP POLICY IF EXISTS registration_checks_insert_active ON public.registration_checks;
DROP POLICY IF EXISTS registration_checks_update_active ON public.registration_checks;
DROP POLICY IF EXISTS registration_checks_delete_active ON public.registration_checks;
CREATE POLICY registration_checks_select_active ON public.registration_checks
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY registration_checks_insert_active ON public.registration_checks
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY registration_checks_update_active ON public.registration_checks
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY registration_checks_delete_active ON public.registration_checks
  FOR DELETE TO authenticated
  USING (private.is_owner() AND tenant_id = private.current_tenant_id());

-- visit_pass_checks
DROP POLICY IF EXISTS visit_pass_checks_select_active ON public.visit_pass_checks;
DROP POLICY IF EXISTS visit_pass_checks_insert_active ON public.visit_pass_checks;
DROP POLICY IF EXISTS visit_pass_checks_update_active ON public.visit_pass_checks;
DROP POLICY IF EXISTS visit_pass_checks_delete_active ON public.visit_pass_checks;
CREATE POLICY visit_pass_checks_select_active ON public.visit_pass_checks
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY visit_pass_checks_insert_active ON public.visit_pass_checks
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY visit_pass_checks_update_active ON public.visit_pass_checks
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY visit_pass_checks_delete_active ON public.visit_pass_checks
  FOR DELETE TO authenticated
  USING (private.is_owner() AND tenant_id = private.current_tenant_id());

-- ocr_batches
DROP POLICY IF EXISTS ocr_batches_select_active ON public.ocr_batches;
DROP POLICY IF EXISTS ocr_batches_insert_active ON public.ocr_batches;
DROP POLICY IF EXISTS ocr_batches_update_active ON public.ocr_batches;
CREATE POLICY ocr_batches_select_active ON public.ocr_batches
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY ocr_batches_insert_active ON public.ocr_batches
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY ocr_batches_update_active ON public.ocr_batches
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

-- ocr_results
DROP POLICY IF EXISTS ocr_results_select_active ON public.ocr_results;
DROP POLICY IF EXISTS ocr_results_insert_active ON public.ocr_results;
DROP POLICY IF EXISTS ocr_results_update_active ON public.ocr_results;
CREATE POLICY ocr_results_select_active ON public.ocr_results
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY ocr_results_insert_active ON public.ocr_results
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY ocr_results_update_active ON public.ocr_results
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

-- operational_batches & operational_batch_items (drop any existing policies dynamically and recreate cleanly)
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT tablename, policyname FROM pg_policies WHERE schemaname = 'public' AND tablename IN ('operational_batches', 'operational_batch_items') LOOP
    EXECUTE format('DROP POLICY IF EXISTS %I ON public.%I', r.policyname, r.tablename);
  END LOOP;
END;
$$;

CREATE POLICY operational_batches_select_tenant ON public.operational_batches
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY operational_batches_insert_tenant ON public.operational_batches
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY operational_batches_update_tenant ON public.operational_batches
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

CREATE POLICY operational_batch_items_select_tenant ON public.operational_batch_items
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY operational_batch_items_insert_tenant ON public.operational_batch_items
  FOR INSERT TO authenticated
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY operational_batch_items_update_tenant ON public.operational_batch_items
  FOR UPDATE TO authenticated
  USING (private.can_mutate_user() AND tenant_id = private.current_tenant_id())
  WITH CHECK (private.can_mutate_user() AND tenant_id = private.current_tenant_id());

-- audit_logs
DROP POLICY IF EXISTS audit_logs_select_active ON public.audit_logs;
DROP POLICY IF EXISTS audit_logs_insert_active ON public.audit_logs;
CREATE POLICY audit_logs_select_active ON public.audit_logs
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());
CREATE POLICY audit_logs_insert_active ON public.audit_logs
  FOR INSERT TO authenticated
  WITH CHECK (private.is_active_user() AND tenant_id = private.current_tenant_id());

-- mdac_settings & gmail_settings
DROP POLICY IF EXISTS mdac_settings_select_active ON public.mdac_settings;
CREATE POLICY mdac_settings_select_active ON public.mdac_settings
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());

DROP POLICY IF EXISTS gmail_settings_select_active ON public.gmail_settings;
CREATE POLICY gmail_settings_select_active ON public.gmail_settings
  FOR SELECT TO authenticated
  USING (private.is_active_user() AND tenant_id = private.current_tenant_id());

-- 8. Storage RLS: tenant-scoped access on passport-documents (keep passports bucket for personal edition)
CREATE OR REPLACE FUNCTION private.can_access_passport_document(p_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT
    private.current_tenant_id() IS NOT NULL
    AND (
      -- Direct user-scoped upload prefix: <auth.uid()>/..., <tenant_id>/..., or human-query-evidence/<auth.uid()>/...
      p_name LIKE (auth.uid()::text || '/%')
      OR p_name LIKE (private.current_tenant_id()::text || '/%')
      OR p_name LIKE ('human-query-evidence/' || auth.uid()::text || '/%')
      -- Or any record owned by this tenant referencing this path
      OR EXISTS (SELECT 1 FROM public.customers c WHERE c.tenant_id = private.current_tenant_id() AND c.passport_image_path = p_name)
      OR EXISTS (SELECT 1 FROM public.ocr_batches b WHERE b.tenant_id = private.current_tenant_id() AND b.file_path = p_name)
      OR EXISTS (SELECT 1 FROM public.mdac_registrations m WHERE m.tenant_id = private.current_tenant_id() AND m.screenshot_path = p_name)
      OR EXISTS (SELECT 1 FROM public.registration_checks r WHERE r.tenant_id = private.current_tenant_id() AND r.screenshot_path = p_name)
      OR EXISTS (SELECT 1 FROM public.visit_pass_checks v WHERE v.tenant_id = private.current_tenant_id() AND v.screenshot_path = p_name)
    );
$$;

DROP POLICY IF EXISTS "Allow public storage upload" ON storage.objects;
CREATE POLICY "Allow public storage upload" ON storage.objects
  FOR ALL
  USING (bucket_id = 'passports')
  WITH CHECK (bucket_id = 'passports');

DROP POLICY IF EXISTS passport_documents_select_active ON storage.objects;
CREATE POLICY passport_documents_select_active ON storage.objects
  FOR SELECT TO authenticated
  USING (bucket_id = 'passport-documents' AND private.can_access_passport_document(name));

DROP POLICY IF EXISTS passport_documents_insert_active ON storage.objects;
CREATE POLICY passport_documents_insert_active ON storage.objects
  FOR INSERT TO authenticated
  WITH CHECK (
    bucket_id = 'passport-documents'
    AND private.can_mutate_user()
    AND (
      name LIKE (auth.uid()::text || '/%')
      OR name LIKE (private.current_tenant_id()::text || '/%')
      OR name LIKE ('human-query-evidence/' || auth.uid()::text || '/%')
    )
  );

DROP POLICY IF EXISTS passport_documents_update_active ON storage.objects;
CREATE POLICY passport_documents_update_active ON storage.objects
  FOR UPDATE TO authenticated
  USING (bucket_id = 'passport-documents' AND private.can_mutate_user() AND private.can_access_passport_document(name))
  WITH CHECK (bucket_id = 'passport-documents' AND private.can_mutate_user() AND private.can_access_passport_document(name));

DROP POLICY IF EXISTS passport_documents_delete_owner ON storage.objects;
CREATE POLICY passport_documents_delete_owner ON storage.objects
  FOR DELETE TO authenticated
  USING (bucket_id = 'passport-documents' AND private.is_owner() AND private.can_access_passport_document(name));

COMMIT;
