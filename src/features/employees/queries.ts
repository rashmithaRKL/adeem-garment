import { supabase } from '@/lib/supabase';
import type { Database } from '@/types/database';
import type { UserRole } from '@/types/domain';

export type ProfileRow = Database['public']['Tables']['profiles']['Row'] & {
  uploadCount?: number;
};

/** Admin only in practice: RLS returns just the caller's own row for an employee. */
export async function fetchEmployees(): Promise<ProfileRow[]> {
  const [{ data: profiles, error }, { data: uploads }] = await Promise.all([
    supabase.from('profiles').select('*').order('full_name'),
    supabase.from('excel_uploads').select('uploaded_by')
  ]);
  if (error) throw error;

  const counts = new Map<string, number>();
  for (const u of uploads ?? []) {
    counts.set(u.uploaded_by, (counts.get(u.uploaded_by) ?? 0) + 1);
  }
  return (profiles ?? []).map((p) => ({ ...p, uploadCount: counts.get(p.id) ?? 0 }));
}

export async function setEmployeeStatus(id: string, status: 'active' | 'disabled') {
  const { error } = await supabase.from('profiles').update({ status }).eq('id', id);
  if (error) throw error;
}

export async function setEmployeeRole(id: string, role: UserRole) {
  const { error } = await supabase.from('profiles').update({ role }).eq('id', id);
  if (error) throw error;
}

export interface EmployeeEdit {
  full_name: string;
  employee_id: string;
  role: UserRole;
  status: 'active' | 'disabled';
}

/**
 * Email is deliberately absent. It is the identity Supabase Auth signs the user
 * in with, and changing profiles.email alone would leave the two out of step —
 * the profile would say one thing and the login accept another. Changing it for
 * real requires the Auth admin API and a service-role key.
 */
export async function updateEmployee(id: string, patch: EmployeeEdit) {
  const { error } = await supabase
    .from('profiles')
    .update({
      full_name: patch.full_name.trim(),
      employee_id: patch.employee_id.trim(),
      role: patch.role,
      status: patch.status
    })
    .eq('id', id);
  if (error) throw new Error(error.message);
}

/**
 * Removes the profile, which is what every screen in this app reads from. The
 * auth.users row survives, because deleting it needs the service role — so the
 * person can still sign in, and handle_new_user will not fire again for them
 * (it only runs on insert). They would land on the "profile unavailable" screen.
 * Deactivating is the reversible option and is what the UI recommends.
 */
export async function deleteEmployee(id: string) {
  const { error } = await supabase.from('profiles').delete().eq('id', id);
  if (error) throw new Error(error.message);
}
