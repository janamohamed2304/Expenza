module Api
  module V1
    class ReportsController < ApplicationController
      before_action { require_role!(:admin) }

      # GET /api/v1/reports/summary?from=YYYY-MM-DD&to=YYYY-MM-DD
      #
      # Per spec §3.7: "for a given date range, the total amount and number
      # of approved and reimbursed expenses per category per month." Grouped
      # by category and the month of `spent_on` (not `submitted_at` — this is
      # a spending report, not a workflow-throughput report). Defaults to the
      # trailing 90 days if no range is given. Soft-deleted expenses are
      # excluded via Expense.kept, same as everywhere else.
      #
      # "Approved" here means currently-approved (not yet reimbursed) and
      # "reimbursed" means currently-reimbursed — an expense that moved
      # approved -> reimbursed only counts once, under reimbursed, since it's
      # no longer in the approved state. This intentionally does NOT include
      # rejected or draft/submitted expenses, per the spec's wording.
      def summary
        from = safe_date(params[:from]) || 90.days.ago.to_date
        to   = safe_date(params[:to])   || Date.current

        base = Expense.kept.where(spent_on: from..to)

        approved   = aggregate(base.where(status: :approved))
        reimbursed = aggregate(base.where(status: :reimbursed))

        keys = (approved.keys + reimbursed.keys).uniq

        rows = keys.map do |key|
          category, month = key
          a = approved[key]   || { total: 0, count: 0 }
          r = reimbursed[key] || { total: 0, count: 0 }

          {
            category: category,
            month: month,
            approved_total: format_amount(a[:total]),
            approved_count: a[:count],
            reimbursed_total: format_amount(r[:total]),
            reimbursed_count: r[:count]
          }
        end.sort_by { |row| [row[:month], row[:category]] }

        render json: rows
      end

      private

      def aggregate(scope)
        rows = scope
               .joins(:category)
               .group("categories.name")
               .group(Arel.sql("to_char(expenses.spent_on, 'YYYY-MM')"))
               .pluck(
                 Arel.sql("categories.name"),
                 Arel.sql("to_char(expenses.spent_on, 'YYYY-MM')"),
                 Arel.sql("COALESCE(SUM(expenses.amount), 0)"),
                 Arel.sql("COUNT(*)")
               )

        rows.each_with_object({}) do |(category, month, total, count), acc|
          acc[[category, month]] = { total: total, count: count }
        end
      end

      def format_amount(value)
        BigDecimal(value.to_s).to_s("F")
      end

      def safe_date(value)
        return nil if value.blank?

        Date.parse(value)
      rescue ArgumentError, TypeError
        nil
      end
    end
  end
end
