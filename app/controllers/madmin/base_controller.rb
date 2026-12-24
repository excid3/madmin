# frozen_string_literal: true

module Madmin
  class BaseController < ActionController::Base
    include ::ActiveStorage::SetCurrent if defined?(::ActiveStorage)

    include Madmin::Pagination

    protect_from_forgery with: :exception

    rescue_from Madmin::NotAuthorized, with: :render_not_authorized
    helper_method :authorized?, :accessible_records

    private

    # Whether the signed in user may do the action. Override it in
    # Madmin::ApplicationController, so menus and links on every page follow it.
    #
    # `action` is :index, :show, :create (also asked for new), :update (also
    # asked for edit), :destroy, or the name of a custom controller action.
    # `record` is the model class when there is no record yet, as for :index
    # and :create, and the record otherwise
    def authorized?(action, record)
      true
    end

    # Limits a relation to the records the signed in user can reach. Override
    # it in Madmin::ApplicationController. Return the relation itself for no limit
    def accessible_records(records)
      records
    end

    def render_not_authorized
      respond_to do |format|
        format.html { render "madmin/application/not_authorized", status: :forbidden }
        format.any { head :forbidden }
      end
    end

    ActiveSupport.run_load_hooks(:madmin_base_controller, self)
  end
end
