namespace :madmin do
  resources :events
  namespace :paper_trail do
    resources :versions
  end
  namespace :active_storage do
    resources :variant_records
  end
  resources :numericals
  resources :habtms
  resources :teams
  resources :users
  resources :comments do
    delete :bulk_destroy, on: :collection
  end
  resources :posts do
    collection do
      patch :bulk_publish
      delete :bulk_destroy
    end
    member do
      patch :draft
      patch :publish
      patch :archive
    end
  end
  namespace :action_text do
    resources :rich_texts
  end
  namespace :user do
    resources :connected_accounts
    resources :profiles
  end
  namespace :active_storage do
    resources :blobs
  end
  namespace :active_storage do
    resources :attachments do
      delete :bulk_destroy, on: :collection
    end
  end
  namespace :action_mailbox do
    resources :inbound_emails
  end

  root to: "dashboard#show"
end
