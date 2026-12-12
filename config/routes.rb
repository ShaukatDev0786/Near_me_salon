Rails.application.routes.draw do
  get "discover_salons/index"
  get "discover_salons/show"
  get "home/index"
  root "home#index"

  devise_for :users, controllers: {
    registrations: "users/registrations"
  }

  get "customer/dashboard", to: "customer/dashboard#index", as: :customer_dashboard
  get "salon_owner/dashboard", to: "salon_owner/dashboard#index", as: :salon_owner_dashboard
  get "admin/dashboard", to: "admin/dashboard#index", as: :admin_dashboard

  get "search", to: "discover_salons#index", as: :search_salons
  get "discover/salons/:id", to: "discover_salons#show", as: :discover_salon

  resources :salons, except: [ :destroy ] do
    resources :services, except: [ :show ]
    resources :appointments, only: [ :new, :create ]
    resource :availability, only: [ :show ]
  end

  resources :appointments, only: [ :index, :show ] do
    member do
      patch :cancel
    end
  end

  namespace :salon_owner do
    get "dashboard/index"
    get   "today_board",          to: "today_boards#show",     as: :today_board
    patch "today_board/complete", to: "today_boards#complete", as: :today_board_complete

    resources :appointments, only: [ :index, :show ] do
      collection do
        get :calendar
      end

      member do
        patch :confirm
        patch :complete
        patch :cancel
        patch :update_attendance
        patch :record_payment
      end
    end

    resources :salons, only: [ :destroy ] do
      resources :staff_members, except: [ :show ] do
        member do
          get :working_hours
          patch :update_working_hours
        end
      end
    end
  end

  namespace :customer do
    get "dashboard/index"
  end

  namespace :admin do
    get "dashboard/index"

    resources :salons, only: [ :index, :destroy ] do
      member do
        patch :approve
        patch :reject
      end
    end
  end

  resources :reviews, only: [ :create, :destroy ]
end
