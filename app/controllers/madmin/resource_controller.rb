# frozen_string_literal: true

module Madmin
  class ResourceController < Madmin::ApplicationController
    include SortHelper

    # What the bulk form sends for itself. Its other params are the index's
    BULK_PARAMS = %w[bulk_all bulk_ids _method authenticity_token].freeze

    before_action :set_record, except: [:index, :new, :create], unless: :bulk_action
    before_action :enforce_authorization
    before_action :enforce_readonly, only: [:new, :create, :edit, :update, :destroy, :bulk_destroy]

    # Assign current_user for paper_trail gem
    before_action :set_paper_trail_whodunnit, if: -> { respond_to?(:set_paper_trail_whodunnit, true) }

    def index
      @page, @records = paginate_collection(scoped_resources)

      respond_to do |format|
        format.html
        format.json {
          render json: @records.map { |r| {name: @resource.display_name(r), id: r.id} }
        }
      end
    end

    def show
    end

    def new
      attributes = new_resource_params
      attributes = attributes.except(*unreachable_links(resource.model.new, attributes).map(&:param_name))
      @record = resource.model.new(attributes)
    end

    def create
      @record = resource.model.new
      if save_record(resource_params)
        redirect_to resource.show_path(@record)
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      if save_record(resource_params)
        redirect_to resource.show_path(@record)
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      if @record.destroy
        redirect_to resource.index_path, status: :see_other
      else
        destroy_failed destroy_errors
      end
    rescue ActiveRecord::DeleteRestrictionError, ActiveRecord::InvalidForeignKey
      destroy_failed t("madmin.flash.destroy_restricted", name: resource.friendly_name)
    end

    def bulk_destroy
      run_bulk_action { |record| record.destroy }
    end

    private

    # Yields each record selected on the index, then returns there with a count
    # of the records that changed and the ones that didn't. Records are skipped
    # when the user isn't authorized for the action, and count as unchanged when
    # the block returns false or the record can't be saved or deleted.
    #
    #   def bulk_publish
    #     run_bulk_action { |post| post.update(state: :published) }
    #   end
    def run_bulk_action
      ids = bulk_ids
      changed = 0

      # Looked up like the index, so ids from elsewhere are never reached
      ids.each_slice(1000) do |batch|
        scoped_resources.where(resource.model.primary_key => batch).to_a.uniq.each do |record|
          changed += 1 if bulk_allowed?(bulk_action, record) && yield(record)
        rescue ::ActiveRecord::RecordInvalid, ::ActiveRecord::RecordNotSaved, ::ActiveRecord::RecordNotDestroyed,
          ::ActiveRecord::ReadOnlyRecord, ::ActiveRecord::StaleObjectError,
          ::ActiveRecord::DeleteRestrictionError, ::ActiveRecord::InvalidForeignKey
          next
        end
      end

      unchanged = ids.size - changed
      done, failed = (bulk_action == :destroy) ? [:deleted, :not_deleted] : [:updated, :not_updated]
      flash[:notice] = t("madmin.bulk.#{done}", count: changed) if changed > 0
      flash[:alert] = t("madmin.bulk.#{failed}", count: unchanged) if unchanged > 0
      redirect_to bulk_return_path, status: :see_other
    end

    # The checked ids, or with `bulk_all`, the ids of every record matching the
    # index's scope, search and filters. Read up front, so changing a record
    # can't move others in or out of the selection
    def bulk_ids
      return Array.wrap(params[:bulk_ids]).map(&:to_s).uniq unless params[:bulk_all] == "1"

      records = scoped_resources
      records = records.unscope(:order) unless records.limit_value
      # Reading ids joins what's included, which polymorphic associations can't do
      records = records.unscope(:includes) unless records.eager_loading?
      records.ids.uniq
    end

    # The index with the params the bulk form carried, to return to the same list
    def bulk_return_path
      [resource.index_path, request.request_parameters.except(*BULK_PARAMS).to_query.presence].compact.join("?")
    end

    # The bulk action being requested, like :publish for `bulk_publish`
    def bulk_action
      resource.bulk_actions.find { |name| action_name == "bulk_#{name}" }
    end

    # Bulk actions with a route that the user can do to any of the records on the page
    def available_bulk_actions
      @available_bulk_actions ||= resource.routed_bulk_actions.select do |name|
        @records.any? { |record| bulk_allowed?(name, record) }
      end
    end
    helper_method :available_bulk_actions

    def bulk_allowed?(name, record)
      return false if name == :destroy && (resource.readonly_for?(record) || !attachment_owner_allowed?(record))
      authorized?(name, record)
    end

    def destroy_failed(message)
      redirect_back_or_to resource.index_path, alert: message, status: :see_other
    end

    def destroy_errors
      @record.errors.full_messages.to_sentence.presence || t("madmin.flash.destroy_failed", name: resource.friendly_name)
    end

    def set_record
      record = resource.model_find(params[:id])
      raise ActiveRecord::RecordNotFound, "Couldn't find #{resource.friendly_name}" unless accessible?(record, resource.model)
      @record = record
    end

    # Records without a table are never narrowed, like in `scoped_resources`
    def accessible?(record, model = record.class)
      return true unless record.is_a?(::ActiveRecord::Base)

      records = model.unscoped
      accessible = accessible_records(records)
      accessible.equal?(records) || accessible.exists?(model.primary_key => [record.id])
    end

    def resource
      @resource ||= resource_name.constantize
    end
    helper_method :resource

    def resource_name
      "#{controller_path.singularize}_resource".delete_prefix("madmin/").classify
    end

    def scoped_resources
      resources = resource.model.send(valid_scope)
      resources = accessible_records(resources) if resources.respond_to?(:table_name)
      resources = Madmin::Search.new(resources, resource, search_term, filters).run

      return resources if sort_column.blank?

      resources.reorder(sort_column => sort_direction)
    end

    # Returns [page, records]. Override for non-ActiveRecord collections and
    # return an object responding to the Madmin::Page interface.
    def paginate_collection(collection)
      paginate(collection, page: params[:page], per_page: Madmin::Page.per_page_for(params[:per_page]), countless: resource.countless?)
    end

    def valid_scope
      scope = params.fetch(:scope, "all")
      resource.scopes.include?(scope.to_sym) ? scope : :all
    end

    def resource_params
      cast_fields params.require(resource.param_key).permit(*resource.permitted_params_for(form_action))
    end

    def new_resource_params
      cast_fields params.fetch(resource.param_key, {}).permit!.permit(*resource.permitted_params_for(form_action))
    end

    # The action whose form decides which params are permitted. Custom actions
    # have no visibility option of their own, so they use the `form` option
    def form_action
      %w[new create edit update].include?(action_name) ? action_name.to_sym : :form
    end

    # Lets each field convert its submitted value, such as parsing JSON
    def cast_fields(attributes)
      attributes.to_h.to_h do |name, value|
        field = field_for(name)
        [name, field ? field.cast(value) : value]
      end
    end

    # Assigns the attributes and saves, unless a field doesn't accept its value.
    # Assigning a has_many writes right away, so that is undone when not saving
    def save_record(attributes)
      return assign_and_save(attributes) unless @record.is_a?(::ActiveRecord::Base)

      saved = false
      @record.class.transaction(requires_new: true) do
        saved = assign_and_save(attributes)
        raise ActiveRecord::Rollback unless saved
      end
      saved
    end

    def assign_and_save(attributes)
      unreachable = unreachable_links(@record, attributes)
      @record.assign_attributes(attributes.except(*unreachable.map(&:param_name)))
      authorize_attachment_owner

      rejected = attributes.select { |name, value| field_for(name)&.accepts?(value) == false }.keys
      rejected |= unreachable.map(&:attribute_name)

      if rejected.any?
        @record.validate
        rejected.each { |name| @record.errors.add(name, :invalid) }
        false
      else
        @record.save
      end
    end

    # Fields whose submitted value links the record to one outside `accessible_records`
    def unreachable_links(record, attributes)
      resource.attributes.values.filter_map(&:field).select do |field|
        attributes.key?(field.param_name) && !field.links_allowed?(record, attributes[field.param_name]) { |records| accessible_records(records) }
      end
    end

    def field_for(name)
      resource.get_attribute(name.to_sym)&.field
    end

    def search_term
      @search_term ||= params[:q].to_s.strip
    end

    # The index filters from `filters[][column]`, `filters[][operator]` and `filters[][value]`
    def filters
      @filters ||= Madmin::Filter.from_params(resource, params.slice(:filters).permit(filters: [:column, :operator, :value]).fetch(:filters, []))
    end
    helper_method :filters

    def enforce_authorization
      # Bulk actions work on the index's records, and ask about each one as they run
      action = bulk_action ? :index : {"new" => :create, "edit" => :update}.fetch(action_name, action_name.to_sym)
      raise Madmin::NotAuthorized unless authorized?(action, @record || resource.model)
      authorize_attachment_owner if [:update, :destroy].include?(action)
    end

    # Asked again once attributes are assigned, for the new owner
    def authorize_attachment_owner
      raise Madmin::NotAuthorized unless attachment_owner_allowed?(@record)
    end

    # An attachment belongs to its record, so changing it is changing the record
    def attachment_owner_allowed?(attachment)
      return true unless defined?(::ActiveStorage::Attachment) && attachment.is_a?(::ActiveStorage::Attachment)

      owner = attachment.record
      owner.nil? || (authorized?(:update, owner) && accessible?(owner))
    end

    def enforce_readonly
      if resource.readonly_for?(@record)
        redirect_back_or_to resource.index_path, alert: t("madmin.flash.readonly", name: resource.friendly_name), status: :see_other
      end
    end

    ActiveSupport.run_load_hooks(:madmin_resource_controller, self)
  end
end
