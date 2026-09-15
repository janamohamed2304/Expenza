Rails.application.routes.draw do
  namespace :api do
    namespace :v1 do
      post   'auth/login',  to: 'auth#login'
      delete 'auth/logout', to: 'auth#logout'
      get    'me',          to: 'users#me'

      resources :users, only: [:index, :create, :update]
      resources :teams
      resources :categories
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
      get 'reports/summary', to: 'reports#summary'
    end
  end
end