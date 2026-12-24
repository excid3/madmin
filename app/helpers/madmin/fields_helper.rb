# frozen_string_literal: true

module Madmin
  module FieldsHelper
    # Renders a field's value on the index or show page. A `format:` proc on the
    # attribute replaces the field's partial and runs in the view, like the
    # blocks of member actions, so it can use any helper
    def render_field(field, record, page)
      format = field.options[:format]

      if format.is_a?(Proc)
        instance_exec(*field_format_arguments(format, field, record), &format)
      else
        render partial: field.to_partial_path(page), locals: {field: field, record: record, resource: resource}
      end
    end

    private

    # Lambdas are strict about their arguments, so one that only takes the value
    # isn't given the record. Composed procs only report a splat, and take the value
    def field_format_arguments(format, field, record)
      types = format.parameters.map(&:first)
      accepted = types.count { |type| type.in?([:req, :opt]) }
      accepted = 1 if accepted.zero? && types.include?(:rest)
      return [] if accepted.zero? # Reading the value could run a query

      [field.value(record), record].first(accepted)
    end
  end
end
