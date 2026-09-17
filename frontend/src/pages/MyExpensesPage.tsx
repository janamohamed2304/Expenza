import React, { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { listExpenses } from "../api/expenses";
import { listCategories } from "../api/categories";
import { extractErrorMessage } from "../api/client";
import type { Category, Expense, ExpenseFilters, PaginationMeta } from "../types";
import StatusBadge from "../components/StatusBadge";
import Pagination from "../components/Pagination";

const STATUSES: { value: string; label: string }[] = [
  { value: "", label: "All statuses" },
  { value: "draft", label: "Draft" },
  { value: "submitted", label: "Submitted" },
  { value: "approved", label: "Approved" },
  { value: "rejected", label: "Rejected" },
  { value: "reimbursed", label: "Reimbursed" },
];

export default function MyExpensesPage() {
  const [expenses, setExpenses] = useState<Expense[]>([]);
  const [meta, setMeta] = useState<PaginationMeta | null>(null);
  const [categories, setCategories] = useState<Category[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const [filters, setFilters] = useState<ExpenseFilters>({
    status: "",
    category_id: "",
    from: "",
    to: "",
    sort_by: "spent_on",
    sort_dir: "desc",
    page: 1,
    per_page: 10,
  });

  useEffect(() => {
    listCategories().then(setCategories).catch(() => setCategories([]));
  }, []);

  useEffect(() => {
    let cancelled = false;
    setLoading(true);
    setError(null);

    listExpenses(filters)
      .then((res) => {
        if (cancelled) return;
        setExpenses(res.expenses);
        setMeta(res.meta);
      })
      .catch((err) => {
        if (cancelled) return;
        setError(extractErrorMessage(err, "Couldn't load expenses."));
      })
      .finally(() => {
        if (!cancelled) setLoading(false);
      });

    return () => {
      cancelled = true;
    };
  }, [filters]);

  const updateFilter = (patch: Partial<ExpenseFilters>) => {
    setFilters((prev) => ({ ...prev, ...patch, page: patch.page ?? 1 }));
  };

  return (
    <div className="page">
      <div className="page-header">
        <h1>My expenses</h1>
        <Link className="btn btn-primary" to="/expenses/new">
          New expense
        </Link>
      </div>

      <div className="filters-bar">
        <label className="field-inline">
          <span>Status</span>
          <select
            value={filters.status}
            onChange={(e) => updateFilter({ status: e.target.value as ExpenseFilters["status"] })}
          >
            {STATUSES.map((s) => (
              <option key={s.value} value={s.value}>
                {s.label}
              </option>
            ))}
          </select>
        </label>

        <label className="field-inline">
          <span>Category</span>
          <select
            value={filters.category_id}
            onChange={(e) =>
              updateFilter({ category_id: e.target.value ? Number(e.target.value) : "" })
            }
          >
            <option value="">All categories</option>
            {categories.map((c) => (
              <option key={c.id} value={c.id}>
                {c.name}
              </option>
            ))}
          </select>
        </label>

        <label className="field-inline">
          <span>From</span>
          <input
            type="date"
            value={filters.from}
            onChange={(e) => updateFilter({ from: e.target.value })}
          />
        </label>

        <label className="field-inline">
          <span>To</span>
          <input
            type="date"
            value={filters.to}
            onChange={(e) => updateFilter({ to: e.target.value })}
          />
        </label>

        <label className="field-inline">
          <span>Sort by</span>
          <select
            value={filters.sort_by}
            onChange={(e) =>
              updateFilter({ sort_by: e.target.value as ExpenseFilters["sort_by"] })
            }
          >
            <option value="spent_on">Date</option>
            <option value="amount">Amount</option>
          </select>
        </label>

        <label className="field-inline">
          <span>Direction</span>
          <select
            value={filters.sort_dir}
            onChange={(e) =>
              updateFilter({ sort_dir: e.target.value as ExpenseFilters["sort_dir"] })
            }
          >
            <option value="desc">Descending</option>
            <option value="asc">Ascending</option>
          </select>
        </label>
      </div>

      {error && <div className="alert alert-error">{error}</div>}

      {loading ? (
        <p className="page-loading">Loading expenses…</p>
      ) : expenses.length === 0 ? (
        <p className="empty-state">No expenses match these filters.</p>
      ) : (
        <table className="table">
          <thead>
            <tr>
              <th>Title</th>
              <th>Category</th>
              <th>Amount</th>
              <th>Spent on</th>
              <th>Status</th>
            </tr>
          </thead>
          <tbody>
            {expenses.map((expense) => (
              <tr key={expense.id}>
                <td>
                  <Link to={`/expenses/${expense.id}`}>{expense.title}</Link>
                </td>
                <td>{expense.category.name}</td>
                <td>{expense.amount}</td>
                <td>{expense.spent_on}</td>
                <td>
                  <StatusBadge status={expense.status} />
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      )}

      {meta && <Pagination meta={meta} onPageChange={(page) => updateFilter({ page })} />}
    </div>
  );
}
