/**
 * Usernames that stand for several accounts.
 *
 * The client wanted one username for the whole quality dashboard, with the
 * password deciding who you are. Each person still has their own Supabase
 * account underneath (Auth will not let two accounts share an email, and the
 * role lives on the account), so signing in tries these in order and keeps the
 * first whose password matches.
 *
 * That only works while every password in a list is different: if two ever
 * match, the earlier account always wins and the later one can never sign in.
 *
 * Anything containing "@" is still taken as an email, so an account added later
 * in Supabase can sign in before it is given a username here. The app never
 * shows an email anywhere.
 */
const SHARED_USERNAMES: Record<string, string[]> = {
  'adeem quality dashboard': [
    'employee@gmail.com',          // Recorder  -- uploads data
    'dexlanka+employee@gmail.com', // Reviewer  -- read only
    'info@adeemuniform.com',       // Admin     -- Madam
    'dexlanka@gmail.com'           // Manager
  ]
};

/** Forgiving about case and spacing: "Adeem  quality Dashboard " still matches. */
const normalise = (s: string): string => s.trim().replace(/\s+/g, ' ').toLowerCase();

/** The account emails to try for what was typed in the username box. */
export function accountsFor(login: string): string[] {
  const typed = login.trim();
  if (typed.includes('@')) return [typed];
  return SHARED_USERNAMES[normalise(typed)] ?? [];
}
