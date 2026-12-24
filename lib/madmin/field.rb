# frozen_string_literal: true

module Madmin
  class Field
    attr_reader :attribute_name, :model, :options, :resource

    def self.field_type
      to_s.split("::").last.underscore
    end

    # The kind of index filter a field offers (:string, :number, :date,
    # :datetime, :boolean or :select), or nil for none. Fields with a :select
    # filter list their choices with `filter_options`
    def self.filter_type = nil

    def initialize(attribute_name:, model:, resource:, options:)
      @attribute_name = attribute_name.to_sym
      @model = model
      @resource = resource
      @options = options
    end

    def value(record)
      record.try(attribute_name)
    end

    # The value in a CSV export. Override it when `value` isn't what belongs
    # in a spreadsheet, such as an object that needs a name
    def csv_value(record)
      value(record)
    end

    def to_partial_path(name)
      unless %w[index show form].include? name.to_s
        raise ArgumentError, "`partial` must be 'index', 'show', or 'form'"
      end

      "/madmin/fields/#{self.class.field_type}/#{name}"
    end

    def to_param
      attribute_name
    end

    # The key the field's value is submitted under
    def param_name
      param = to_param
      (param.is_a?(Hash) ? param.keys.first : param).to_s
    end

    # The param permitted when saving from the given action's form. Nested fields
    # override this, since their own fields can differ between forms
    def permitted_param(action)
      to_param
    end

    # Converts the submitted form value into the value assigned to the record
    def cast(value)
      value
    end

    # Whether the value returned by `cast` can be saved. The form is shown again with an error when it can't.
    def accepts?(value)
      true
    end

    def label
      options[:label].presence || model.human_attribute_name(attribute_name)
    end

    # Used for checking visibility of attribute on an view
    def visible?(action)
      action = action.to_sym
      options.fetch(action) do
        case action
        when :index
          default_index_attributes.include?(attribute_name)
        else
          true
        end
      end
    end

    def default_index_attributes
      [model.primary_key.to_sym, :avatar, :title, :name, :user, :created_at]
    end

    def required?
      model.validators_on(attribute_name).any? { |v| v.is_a? ActiveModel::Validations::PresenceValidator }
    end

    def searchable?
      false
    end

    def paginateable?
      false
    end

    # What the index should preload to show this field without a query per row,
    # as an association name or a hash of nested ones, or nil for nothing
    def index_preload
    end

    def filter_type
      self.class.filter_type if filterable?
    end

    # The database column the index filter compares
    def filter_column
      attribute_name.to_s
    end

    # The [label, value] choices of a :select filter, including the current value
    def filter_options(value)
      []
    end

    # Where a :select filter loads more choices from as you type, or nil when
    # `filter_options` has them all
    def filter_options_path
    end

    private

    # nil when the model has no such association, like ActiveModel classes
    def reflection(name = attribute_name)
      model.try(:reflect_on_association, name)
    end

    # Names a record like the links to it do
    def csv_name(object)
      Madmin.resource_for(object).display_name(object) if object
    rescue MissingResource
      "#{object.class} ##{object.id}"
    end

    # Only database columns can be filtered, and not encrypted ones since their
    # stored values can't be compared. `filter: false` turns it off
    def filterable?
      options.fetch(:filter, true) && resource.model_column_names.include?(filter_column) && !model.try(:encrypted_attributes)&.include?(filter_column.to_sym)
    end

    ActiveSupport.run_load_hooks(:madmin_field, self)
  end
end
