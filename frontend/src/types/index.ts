export type Role = "employee" | "manager" | "admin";

export interface User {
  id: number;
  name: string;
  email: string;
  role: Role;
  active: boolean;
  team_id: number | null;
  managed_team_ids: number[];
}

export interface Category {
  id: number;
  name: string;
  auto_approve_limit?: string;
  active?: boolean;
}

export type ExpenseStatus =
  | "draft"
  | "submitted"
  | "approved"
  | "rejected"
  | "reimbursed";

export interface ExpenseEventActor {
  id: number;
  name: string;
}

export interface ExpenseEvent {
  id: number;
  from_state: string | null;
  to_state: string;
  action: string;
  comment: string | null;
  actor: "system" | ExpenseEventActor;
  created_at: string;
}

export interface Expense {
  id: number;
  title: string;
  description: string | null;
  amount: string;
  spent_on: string;
  status: ExpenseStatus;
  category: { id: number; name: string };
  user: { id: number; name: string };
  submitted_at: string | null;
  payment_reference: string | null;
  created_at: string;
  updated_at: string;
  history?: ExpenseEvent[];
}

export interface PaginationMeta {
  current_page: number;
  total_pages: number;
  total_count: number;
  per_page: number;
}

export interface ExpenseListResponse {
  expenses: Expense[];
  meta: PaginationMeta;
}

export interface ApiErrorBody {
  error?: string;
  errors?: string[];
}

export interface ExpenseFilters {
  status?: ExpenseStatus | "";
  category_id?: number | "";
  from?: string;
  to?: string;
  sort_by?: "spent_on" | "amount";
  sort_dir?: "asc" | "desc";
  page?: number;
  per_page?: number;
  scope?: "mine" | "all";
}

export interface ReportRow {
  category: string;
  month: string; // e.g. "2026-08"
  approved_total: string;
  approved_count: number;
  reimbursed_total: string;
  reimbursed_count: number;
}

export interface Notification {
  id: number;
  expense_id: number;
  expense_title: string;
  event_type: string;
  message: string;
  read: boolean;
  created_at: string;
}

export interface NotificationsResponse {
  notifications: Notification[];
  unread_count: number;
  meta: PaginationMeta; // reuse whatever pagination type expenses.ts already defines
}