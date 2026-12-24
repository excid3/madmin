# frozen_string_literal: true

module Madmin
  # One condition from the index filters, like `created_at gte 2026-08-15T09:00`
  class Filter
    OPERATORS = {
      string: %w[contains eq starts_with blank present].freeze,
      number: %w[eq gt gte lt lte blank].freeze,
      date: %w[eq gte lte blank].freeze,
      datetime: %w[gte lte blank].freeze,
      boolean: %w[true false].freeze,
      array: %w[includes].freeze,
      select: %w[eq blank present].freeze
    }.freeze

    WITHOUT_VALUE = %w[blank present true false].freeze

    # Operators that match the value as text instead of casting it to the column's type
    MATCHING_OPERATORS = %w[contains starts_with].freeze

    attr_reader :field, :operator, :value

    # Skips conditions for unknown columns, operators or choices, and values
    # that don't cast to the column's type
    def self.from_params(resource, params)
      params.map { |param| new(resource.get_attribute(param[:column].to_s.to_sym)&.field, param[:operator].to_s, param[:value].to_s) }.select(&:valid?)
    end

    # A new row in the filters form, for the first filterable column unless given one
    def self.blank(resource, field = resource.filterable_attributes.first.field)
      new(field, OPERATORS.fetch(field.filter_type).first, "")
    end

    def initialize(field, operator, value)
      @field = field
      @operator = operator
      @value = value
    end

    def column
      field.attribute_name.to_s
    end

    # The database column, which has another name than the attribute for associations
    def db_column
      field.filter_column
    end

    def type
      @type ||= field&.filter_type
    end

    def value?
      WITHOUT_VALUE.exclude?(operator)
    end

    def valid?
      type.present? && OPERATORS[type].include?(operator) &&
        (!value? || (matching_operator? ? value.present? : (typed_value.present? || typed_value == false) && known_choice?))
    end

    def apply(scope)
      attribute = scope.arel_table[db_column]

      case operator
      when "contains" then scope.where(as_text(attribute).matches("%#{escaped_value}%"))
      when "starts_with" then scope.where(as_text(attribute).matches("#{escaped_value}%"))
      when "eq" then scope.where(db_column => typed_value)
      when "gt" then scope.where(attribute.gt(typed_value))
      when "gte" then scope.where(attribute.gteq(typed_value))
      when "lt" then scope.where(attribute.lt(typed_value))
      when "lte" then scope.where(attribute.lteq(typed_value))
      when "blank" then scope.where(db_column => blank_values)
      when "present" then scope.where.not(db_column => blank_values)
      when "true" then scope.where(db_column => true)
      when "false" then scope.where(db_column => false)
      when "includes" then scope.where(Arel::Nodes.build_quoted(typed_value).eq(Arel::Nodes::NamedFunction.new("ANY", [attribute])))
      end
    end

    # The params for this filter, used to keep it in links
    def to_h
      {column: column, operator: operator, value: value}
    end

    # The value in the column's type, or its element type for arrays. Datetimes are parsed in Time.zone, like form input
    def typed_value
      @typed_value ||= value.presence && value_type.cast(value)
    end

    private

    # Arrays filter by their elements
    def value_type
      attribute_type = field.model.type_for_attribute(db_column)
      (type == :array) ? attribute_type.subtype : attribute_type
    end

    def matching_operator?
      MATCHING_OPERATORS.include?(operator)
    end

    # Choices loaded from a path aren't all known here
    def known_choice?
      type != :select || field.filter_options_path.present? || field.filter_options(value).any? { |_, choice| choice.to_s == value }
    end

    def uuid?
      value_type.type == :uuid
    end

    def as_text(attribute)
      uuid? ? Arel::Nodes::NamedFunction.new("CAST", [attribute.as("CHAR(36)")]) : attribute
    end

    def escaped_value
      field.model.sanitize_sql_like(value)
    end

    def blank_values
      text_column? ? [nil, ""] : nil
    end

    # Whether the column can hold "". UUIDs cast it to NULL, which would match nothing
    def text_column?
      (type == :select) ? value_type.type.in?([:string, :text, :citext]) : type == :string && !uuid?
    end
  end
end
