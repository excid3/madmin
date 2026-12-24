# frozen_string_literal: true

module Madmin
  class ResourceController < Madmin::ApplicationController
    include SortHelper

    before_action :set_record, except: [:index, :new, :create]
    before_action :enforce_authorization
    before_action :enforce_readonly, only: [:new, :create, :edit, :update, :destroy]

    # Assign current_user for paper_trail gem
    before_action :set_paper_trail_whodunnit, if: -> { respond_to?(:set_paper_trail_whodunnit, true) }

    def index
      enforce_export if export_requested?

      respond_to do |format|
        format.html { load_page }
        format.json {
          load_page
          render json: @records.map { |r| {name: @resource.display_name(r), id: r.id} }
        }
        format.csv { export_csv }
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

    private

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

    def load_page
      @page, @records = paginate_collection(scoped_resources)
    end

    # Whether `index` will respond with the CSV, which the first type in the
    # Accept header doesn't always tell
    def export_requested?
      request.negotiate_mime([Mime[:html], Mime[:json], Mime[:csv]]) == Mime[:csv]
    end

    # Runs before `respond_to`, since the refusal has a response type of its own
    def enforce_export
      raise Madmin::NotAuthorized if resource.exportable? && !authorized?(:export, resource.model)
    end

    # Sends every record the index lists, on all of its pages, as a CSV file
    def export_csv
      return head(:not_acceptable) unless resource.exportable?

      send_data Madmin::CsvExport.new(resource, export_batches(scoped_resources)).to_csv,
        filename: "#{resource.model.model_name.plural.dasherize}-#{Date.current}.csv",
        type: "text/csv; charset=utf-8"
    end

    # Yields the records in groups, so a large export doesn't hold them all in
    # memory. The ids are read once up front, which keeps the order of the index
    # and means records added meanwhile can't repeat or push out others
    def export_batches(collection, size: 1000)
      return enum_for(:export_batches, collection, size: size) unless block_given?

      # The index breaks ties the same way
      collection = with_tiebreaker(collection) if collection.is_a?(::ActiveRecord::Relation)
      return yield(collection) unless batchable?(collection)

      key = collection.klass.primary_key
      ids = (collection.eager_loading? ? collection : collection.except(:includes)).pluck(collection.klass.arel_table[key]).uniq

      ids.each_slice(size) do |slice|
        # The query cache would keep the rows of every batch until the export is done
        records = collection.klass.uncached { collection.unscope(:order, :limit, :offset).where(key => slice).index_by(&:id) }
        yield records.values_at(*slice).compact
      end
    end

    # Reading only the ids would change the results of these, or break an
    # order that uses a custom select
    def batchable?(collection)
      collection.is_a?(::ActiveRecord::Relation) && collection.klass.primary_key.is_a?(String) &&
        collection.group_values.empty? && collection.select_values.empty? && !collection.distinct_value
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
      action = {"new" => :create, "edit" => :update}.fetch(action_name, action_name.to_sym)
      raise Madmin::NotAuthorized unless authorized?(action, @record || resource.model)
      authorize_attachment_owner if [:update, :destroy].include?(action)
    end

    # An attachment belongs to its record, so changing it is changing the
    # record. Asked again once attributes are assigned, for the new owner
    def authorize_attachment_owner
      return unless defined?(::ActiveStorage::Attachment) && @record.is_a?(::ActiveStorage::Attachment)

      owner = @record.record
      return if owner.nil?

      raise Madmin::NotAuthorized unless authorized?(:update, owner) && accessible?(owner)
    end

    def enforce_readonly
      if resource.readonly_for?(@record)
        redirect_back_or_to resource.index_path, alert: t("madmin.flash.readonly", name: resource.friendly_name), status: :see_other
      end
    end

    ActiveSupport.run_load_hooks(:madmin_resource_controller, self)
  end
end
