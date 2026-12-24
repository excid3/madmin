# frozen_string_literal: true

module Madmin
  module FiltersHelper
    FILTER_INPUT_TYPES = {string: "text", number: "number", date: "date", datetime: "datetime-local", boolean: "text", array: "text"}.freeze

    # Operators that don't take a value are marked so the filters controller can hide the value input
    def filter_operator_options(type)
      Filter::OPERATORS.fetch(type).map do |operator|
        option = [t("madmin.filters.operators.#{type}.#{operator}"), operator]
        Filter::WITHOUT_VALUE.include?(operator) ? option << {data: {without_value: true}} : option
      end
    end

    def filter_column_options(resource)
      resource.filterable_attributes.map do |attribute|
        [attribute.field.label, attribute.name, {data: {filter_type: attribute.field.filter_type}}]
      end
    end

    def filter_input_type(type) = FILTER_INPUT_TYPES.fetch(type)

    # The input for a filter's value, or a select for columns with choices
    def filter_value_field(filter)
      html = {id: nil, aria: {label: t("madmin.filters.value")}}

      if filter.type == :select
        path = filter.field.filter_options_path
        html[:data] = {controller: "select", select_url_value: path} if path
        select_tag "filters[][value]", options_for_select(filter.field.filter_options(filter.value), filter.value), include_blank: true, **html
      else
        tag.input name: "filters[][value]", value: filter.value, type: filter_input_type(filter.type), step: ("any" if filter.type == :number), **html
      end
    end

    def filter_value_label(filter)
      case filter.type
      when :date, :datetime then l(filter.typed_value, format: :long)
      when :select then filter.field.filter_options(filter.value).find { |_, value| value.to_s == filter.value }&.first || filter.value
      else filter.value
      end
    end
  end
end
