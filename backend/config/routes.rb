Rails.application.routes.draw do
  namespace :api do
    namespace :v1 do
      # Authentication
      post   'auth/login',   to: 'auth#login'
      post   'auth/refresh', to: 'auth#refresh'
      delete 'auth/logout',  to: 'auth#logout'

      # Current user
      get 'me', to: 'users#me'

      # Smoke tests
      get 'smoke_test/anyone',           to: 'smoke_test#anyone'
      get 'smoke_test/manager_or_admin', to: 'smoke_test#manager_or_admin'
      get 'smoke_test/admin_only',       to: 'smoke_test#admin_only'

      # Expenses
      resources :expenses do
        member do
          patch :submit
          patch :approve
          patch :reject
          patch :reopen
          patch :reimburse
        end

        collection do
          get :review_queue
        end
      end

      # Categories
      resources :categories, only: %i[index create update]

      # Teams
      resources :teams, only: %i[index create update]

      # Users
      resources :users, only: %i[index create update] do
        member do
          patch :deactivate
        end
      end

      resources :notifications, only: %i[index] do
        collection do
          get   :unread_count
          patch :mark_all_as_read
        end
        member do
          patch :mark_as_read
        end
      end

      # Reports
      get 'reports/summary', to: 'reports#summary'
    end
  end
end