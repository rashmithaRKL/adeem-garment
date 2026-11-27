const MESSAGES: Record<string, string> = {
  // Postgres
  '23505': 'This record already exists and may be a duplicate.',
  '23503': 'A related record is missing. Check the line or order referenced by this row.',
  '23514': 'A value in this record is outside the allowed range.',
  '42501': 'You do not have permission to perform this action.',
  PGRST301: 'Your session has expired. Please sign in again.',

  // Supabase Auth. These arrive as string codes on an AuthError, and without them
  // the raw wording leaks through to a supervisor who cannot act on it. Sign-in
  // is by username, so none of these may mention an email address.
  over_request_rate_limit: 'Too many attempts in a short time. Wait a minute and try again.',
  over_email_send_rate_limit: 'Too many attempts in a short time. Wait a minute and try again.',
  user_already_exists: 'That account already exists.',
  email_exists: 'That account already exists.',
  weak_password: 'That password is too weak. Use at least six characters.',
  invalid_credentials: 'Incorrect username or password.',
  email_not_confirmed: 'This account has not been activated yet, so it cannot sign in. '
    + 'Ask the administrator to confirm it in the Supabase dashboard.'
};

/** Turns database, auth and parser failures into something a supervisor can act on. */
export function friendlyError(error: unknown): string {
  if (!error) return 'Something went wrong.';

  if (typeof error === 'object' && error !== null) {
    for (const key of ['code', 'error_code'] as const) {
      if (key in error) {
        const code = String((error as Record<string, unknown>)[key]);
        if (MESSAGES[code]) return MESSAGES[code]!;
      }
    }
  }

  const raw = error instanceof Error ? error.message : String(error);

  // Matched before the generic rules below, because the wording overlaps: an
  // "email rate limit exceeded" used to trip the file-size rule and tell an admin
  // adding an employee that their file was too large.
  if (/rate limit|too many requests/i.test(raw)) {
    return MESSAGES.over_request_rate_limit!;
  }
  if (/already registered|already exists/i.test(raw)) {
    return MESSAGES.user_already_exists!;
  }
  if (/unexpected token|corrupt|zip|central directory/i.test(raw)) {
    return 'The Excel file could not be read. Please verify that the file is a valid Excel document.';
  }
  if (/network|fetch failed/i.test(raw)) {
    return 'The connection dropped. Check your network and try again.';
  }
  // Anchored to file wording. The old rule was a bare /exceeded|too large/, which
  // swallowed any unrelated message containing the word "exceeded".
  if (/file (is |size )?(too large|larger than)|payload too large|exceeds the .*(size|limit)/i.test(raw)) {
    return 'That file is larger than the 25 MB limit.';
  }
  return raw;
}
