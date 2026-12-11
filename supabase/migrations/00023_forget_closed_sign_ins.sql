-- MediMatch AI — Migration 00023: A Closed Account Forgets Its Google Sign In
--
-- Closing a patient account renames its email and bans it, but the Google link stayed. Signing in
-- with that Gmail again then found the banned account and failed with "User is banned", and the
-- Gmail address stayed stored. Now closing removes every sign-in link except the renamed email,
-- so the Gmail is forgotten and can make a new account.

CREATE OR REPLACE FUNCTION public.forget_sign_in_links(p_user_id UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    DELETE FROM auth.identities WHERE user_id = p_user_id AND provider <> 'email';
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.forget_sign_in_links(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.forget_sign_in_links(UUID) TO service_role;

-- Accounts closed before this keep no Google link either
DELETE FROM auth.identities i
USING auth.users u
WHERE i.user_id = u.id
  AND i.provider <> 'email'
  AND u.email LIKE 'deleted-%@deleted.medimatch.invalid';
