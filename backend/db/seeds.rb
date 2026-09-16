# frozen_string_literal: true
#
# Demo data for ExpenseFlow.
#
# Idempotent: `docker compose up` runs db:seed on every boot, so this script
# must be safe to run repeatedly. Records are looked up before creation, and
# expenses that already exist are skipped entirely (their history is immutable
# and must never be rebuilt).

PASSWORD = 'Password123!'

puts 'Seeding ExpenseFlow...'

ActiveRecord::Base.transaction do
  # ------------------------------------------------------------------ users
  def upsert_user!(email:, name:, role:, active: true)
    user = User.find_or_initialize_by(email: email)
    user.assign_attributes(
      name: name,
      role: role,
      active: active,
      password: PASSWORD,
      password_confirmation: PASSWORD
    )
    user.save!
    user
  end

  admin_one = upsert_user!(email: 'admin@expenseflow.test',     name: 'Amina Finance',   role: :admin)
  admin_two = upsert_user!(email: 'admin2@expenseflow.test',    name: 'Omar Finance',    role: :admin)

  manager_eng   = upsert_user!(email: 'manager@expenseflow.test',  name: 'Mona Manager',  role: :manager)
  manager_sales = upsert_user!(email: 'manager2@expenseflow.test', name: 'Karim Manager', role: :manager)

  employee_one   = upsert_user!(email: 'employee@expenseflow.test',  name: 'Eman Employee',    role: :employee)
  employee_two   = upsert_user!(email: 'employee2@expenseflow.test', name: 'Youssef Employee', role: :employee)
  employee_sales = upsert_user!(email: 'employee3@expenseflow.test', name: 'Sara Employee',    role: :employee)
  employee_ops   = upsert_user!(email: 'employee4@expenseflow.test', name: 'Nadia Employee',   role: :employee)

  deactivated = upsert_user!(email: 'inactive@expenseflow.test', name: 'Hassan Former',
                             role: :employee, active: false)

  # ------------------------------------------------------------------ teams
  # Note: teams.manager_id is NOT unique — a manager may run several teams.
  # Mona manages both Engineering and Operations to exercise that case.
  def upsert_team!(name:, manager:)
    team = Team.find_or_initialize_by(name: name)
    team.manager = manager
    team.save!
    team
  end

  engineering = upsert_team!(name: 'Engineering', manager: manager_eng)
  operations  = upsert_team!(name: 'Operations',  manager: manager_eng)
  sales       = upsert_team!(name: 'Sales',       manager: manager_sales)

  manager_eng.update!(team: engineering)
  employee_one.update!(team: engineering)
  employee_two.update!(team: engineering)
  deactivated.update!(team: engineering)

  employee_ops.update!(team: operations)

  manager_sales.update!(team: sales)
  employee_sales.update!(team: sales)

  # Admins intentionally belong to no team.

  # ------------------------------------------------------------- categories
  def upsert_category!(name:, auto_approve_limit:, active: true)
    category = Category.find_or_initialize_by(name: name)
    category.assign_attributes(auto_approve_limit: auto_approve_limit, active: active)
    category.save!
    category
  end

  travel    = upsert_category!(name: 'Travel',       auto_approve_limit: 200)
  meals     = upsert_category!(name: 'Meals',        auto_approve_limit: 50)
  equipment = upsert_category!(name: 'Equipment',    auto_approve_limit: 0)   # 0 => never auto-approves
  training  = upsert_category!(name: 'Training',     auto_approve_limit: 100)
  _legacy   = upsert_category!(name: 'Legacy Perks', auto_approve_limit: 0, active: false)

  # --------------------------------------------------------------- expenses
  #
  # Each expense is created as a draft, then advanced with update_columns so
  # the seed does not fight the workflow layer (which does not exist yet).
  # Every transition writes an expense_event and an owner notification, so the
  # seeded history matches what the real workflow will produce.
  #
  # `state` is the final state we want the expense to end up in.

  NOTIFICATION_MESSAGES = {
    'submitted'  => ->(e) { "Your expense \"#{e.title}\" was submitted for review." },
    'approved'   => ->(e) { "Your expense \"#{e.title}\" was approved." },
    'rejected'   => ->(e) { "Your expense \"#{e.title}\" was rejected." },
    'reimbursed' => ->(e) { "Your expense \"#{e.title}\" was reimbursed." },
    'draft'      => ->(e) { "Your expense \"#{e.title}\" was reopened as a draft." }
  }.freeze

  record_event = lambda do |expense:, actor:, from:, to:, action:, comment:, at:|
    ExpenseEvent.create!(
      expense: expense,
      actor: actor,                 # nil => system
      from_state: from,
      to_state: to,
      action: action,
      comment: comment,
      created_at: at
    )

    Notification.create!(
      user: expense.user,
      expense: expense,
      event_type: to,
      message: NOTIFICATION_MESSAGES.fetch(to).call(expense),
      created_at: at,
      updated_at: at
    )
  end

  build_expense = lambda do |owner:, category:, title:, amount:, days_ago:, state:,
                             reviewer: nil, comment: nil, payment_reference: nil,
                             system_approved: false, description: nil, reopened: false|

    existing = Expense.find_by(user: owner, title: title)
    next existing if existing   # already seeded; never rebuild immutable history

    expense = Expense.create!(
      user: owner,
      category: category,
      title: title,
      description: description,
      amount: amount,
      spent_on: days_ago.days.ago.to_date,
      status: :draft
    )

    next expense if state == 'draft' && !reopened

    submitted_at = [days_ago - 1, 0].max.days.ago

    # draft -> submitted
    expense.update_columns(
      status: Expense.statuses['submitted'],
      submitted_at: submitted_at,
      updated_at: submitted_at
    )
    record_event.call(expense: expense, actor: owner, from: 'draft', to: 'submitted',
                      action: 'submit', comment: nil, at: submitted_at)

    case state
    when 'approved', 'reimbursed'
      approved_at = submitted_at + 2.hours
      expense.update_columns(status: Expense.statuses['approved'], updated_at: approved_at)
      record_event.call(
        expense: expense,
        actor: system_approved ? nil : reviewer,
        from: 'submitted',
        to: 'approved',
        action: system_approved ? 'auto_approve' : 'approve',
        comment: system_approved ? 'Amount within the category auto-approve limit.' : comment,
        at: approved_at
      )

      if state == 'reimbursed'
        reimbursed_at = approved_at + 1.day
        expense.update_columns(
          status: Expense.statuses['reimbursed'],
          payment_reference: payment_reference,
          updated_at: reimbursed_at
        )
        record_event.call(expense: expense, actor: admin_one, from: 'approved', to: 'reimbursed',
                          action: 'reimburse', comment: "Payment reference: #{payment_reference}",
                          at: reimbursed_at)
      end

    when 'rejected', 'draft'
      rejected_at = submitted_at + 3.hours
      expense.update_columns(status: Expense.statuses['rejected'], updated_at: rejected_at)
      record_event.call(expense: expense, actor: reviewer, from: 'submitted', to: 'rejected',
                        action: 'reject', comment: comment, at: rejected_at)

      # `reopened: true` produces a draft that already carries a full history,
      # proving the rejected -> draft cycle and multiple review rounds.
      if state == 'draft'
        reopened_at = rejected_at + 4.hours
        expense.update_columns(
          status: Expense.statuses['draft'],
          submitted_at: nil,
          updated_at: reopened_at
        )
        record_event.call(expense: expense, actor: owner, from: 'rejected', to: 'draft',
                          action: 'reopen', comment: nil, at: reopened_at)
      end
    end

    expense.reload
  end

  # --- employees: every state represented ----------------------------------
  build_expense.call(owner: employee_one, category: equipment,
                     title: 'Mechanical keyboard', amount: 180.00, days_ago: 5,
                     state: 'draft', description: 'Replacement for a keyboard that stopped working.')

  build_expense.call(owner: employee_one, category: equipment,
                     title: 'Standing desk converter', amount: 420.00, days_ago: 9,
                     state: 'submitted')

  build_expense.call(owner: employee_one, category: meals,
                     title: 'Client lunch — Acme Corp', amount: 38.50, days_ago: 14,
                     state: 'approved', system_approved: true)

  build_expense.call(owner: employee_two, category: travel,
                     title: 'Taxi to airport', amount: 640.00, days_ago: 20,
                     state: 'approved', reviewer: manager_eng,
                     comment: 'Approved — receipt matches the trip.')

  build_expense.call(owner: employee_two, category: travel,
                     title: 'Hotel — Cairo conference', amount: 1_250.00, days_ago: 30,
                     state: 'reimbursed', reviewer: manager_eng,
                     comment: 'Approved.', payment_reference: 'PAY-2026-0031')

  build_expense.call(owner: employee_two, category: equipment,
                     title: 'Noise-cancelling headphones', amount: 890.00, days_ago: 25,
                     state: 'rejected', reviewer: manager_eng,
                     comment: 'Not covered by the current equipment policy.')

  # A reopened draft: rejected once, sent back to draft by its owner.
  build_expense.call(owner: employee_two, category: training,
                     title: 'Advanced SQL course', amount: 550.00, days_ago: 22,
                     state: 'draft', reopened: true, reviewer: manager_eng,
                     comment: 'Please attach the invoice and resubmit.')

  # --- second team managed by the same manager -----------------------------
  build_expense.call(owner: employee_ops, category: travel,
                     title: 'Warehouse site visit', amount: 260.00, days_ago: 7,
                     state: 'submitted')

  # --- manager's own expenses (reviewed by an admin, never by themselves) ---
  build_expense.call(owner: manager_eng, category: training,
                     title: 'Rails conference ticket', amount: 950.00, days_ago: 12,
                     state: 'submitted')

  build_expense.call(owner: manager_eng, category: travel,
                     title: 'Team offsite transport', amount: 780.00, days_ago: 40,
                     state: 'approved', reviewer: admin_one,
                     comment: 'Approved by finance.')

  # --- admins' own expenses (reviewed by a different admin) ----------------
  build_expense.call(owner: admin_one, category: equipment,
                     title: 'Finance laptop upgrade', amount: 2_400.00, days_ago: 18,
                     state: 'submitted')

  build_expense.call(owner: admin_two, category: meals,
                     title: 'Auditor dinner', amount: 45.00, days_ago: 8,
                     state: 'approved', system_approved: true)

  build_expense.call(owner: admin_two, category: travel,
                     title: 'Tax office trip', amount: 310.00, days_ago: 35,
                     state: 'reimbursed', reviewer: admin_one,
                     comment: 'Approved.', payment_reference: 'PAY-2026-0032')

  # --- other team, proving cross-team isolation ---------------------------
  build_expense.call(owner: employee_sales, category: travel,
                     title: 'Client visit — Alexandria', amount: 310.00, days_ago: 6,
                     state: 'submitted')

  build_expense.call(owner: employee_sales, category: meals,
                     title: 'Prospect coffee meeting', amount: 22.00, days_ago: 3,
                     state: 'approved', system_approved: true)

  # --- a deleted draft: hidden from every list, history preserved ---------
  abandoned = build_expense.call(owner: employee_one, category: travel,
                                 title: 'Cancelled trip to Aswan', amount: 410.00,
                                 days_ago: 16, state: 'draft', reopened: true,
                                 reviewer: manager_eng,
                                 comment: 'Trip was cancelled — please withdraw this.')

  if abandoned&.deleted_at.nil?
    deleted_at = 10.days.ago

    abandoned.update_columns(deleted_at: deleted_at, updated_at: deleted_at)

    ExpenseEvent.create!(
      expense:    abandoned,
      actor:      employee_one,
      from_state: 'draft',
      to_state:   'deleted',
      action:     'delete',
      created_at: deleted_at
    )
  end
  
end

puts "Users:          #{User.count} (#{User.group(:role).count})"
puts "Teams:          #{Team.count}"
puts "Categories:     #{Category.count} (#{Category.active.count} active)"
puts "Expenses:       #{Expense.count} #{Expense.group(:status).count}"
puts "Expense events: #{ExpenseEvent.count}"
puts "Notifications:  #{Notification.count}"
puts "Expenses:       #{Expense.count} (#{Expense.kept.count} live, #{Expense.deleted.count} deleted)"
puts 'Done.'