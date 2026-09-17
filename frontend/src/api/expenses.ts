import client from "./client";
import type{Expense, ExpenseFilters, ExpenseListResponse } from "../types";

export interface ExpenseDraftPayload {
  title: string;
  description?: string;
  amount: string | number;
  category_id: number;
  spent_on: string;
}

function toParams(filters: ExpenseFilters) {
  const params: Record<string, string | number> = {};
  if (filters.scope) params.scope = filters.scope;
  if (filters.status) params.status = filters.status;
  if (filters.category_id) params.category_id = filters.category_id;
  if (filters.from) params.from = filters.from;
  if (filters.to) params.to = filters.to;
  if (filters.sort_by) params.sort_by = filters.sort_by;
  if (filters.sort_dir) params.sort_dir = filters.sort_dir;
  if (filters.page) params.page = filters.page;
  if (filters.per_page) params.per_page = filters.per_page;
  return params;
}

export async function listExpenses(filters: ExpenseFilters): Promise<ExpenseListResponse> {
  const res = await client.get<ExpenseListResponse>("/expenses", { params: toParams(filters) });
  return res.data;
}

export async function reviewQueue(page = 1, perPage = 20): Promise<ExpenseListResponse> {
  const res = await client.get<ExpenseListResponse>("/expenses/review_queue", {
    params: { page, per_page: perPage },
  });
  return res.data;
}

export async function getExpense(id: number | string): Promise<Expense> {
  const res = await client.get<Expense>(`/expenses/${id}`);
  return res.data;
}

export async function createExpense(payload: ExpenseDraftPayload): Promise<Expense> {
  const res = await client.post<Expense>("/expenses", { expense: payload });
  return res.data;
}

export async function updateExpense(
  id: number | string,
  payload: Partial<ExpenseDraftPayload>
): Promise<Expense> {
  const res = await client.patch<Expense>(`/expenses/${id}`, { expense: payload });
  return res.data;
}

export async function deleteExpense(id: number | string): Promise<void> {
  await client.delete(`/expenses/${id}`);
}

export async function submitExpense(id: number | string): Promise<Expense> {
  const res = await client.patch<Expense>(`/expenses/${id}/submit`);
  return res.data;
}

export async function approveExpense(id: number | string, comment?: string): Promise<Expense> {
  const res = await client.patch<Expense>(`/expenses/${id}/approve`, { comment });
  return res.data;
}

export async function rejectExpense(id: number | string, comment: string): Promise<Expense> {
  const res = await client.patch<Expense>(`/expenses/${id}/reject`, { comment });
  return res.data;
}

export async function reopenExpense(id: number | string): Promise<Expense> {
  const res = await client.patch<Expense>(`/expenses/${id}/reopen`);
  return res.data;
}

export async function reimburseExpense(
  id: number | string,
  payment_reference: string
): Promise<Expense> {
  const res = await client.patch<Expense>(`/expenses/${id}/reimburse`, { payment_reference });
  return res.data;
}
