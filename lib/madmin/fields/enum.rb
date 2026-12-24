# frozen_string_literal: true

module Madmin
  module Fields
    class Enum < Field
      def self.filter_type = :select

      def options_for_select(record)
        model.defined_enums[attribute_name.to_s].keys
      end

      def filter_options(value)
        model.defined_enums[filter_column].keys.map { [_1, _1] }
      end

      private

      def filterable?
        model.try(:defined_enums)&.key?(filter_column) && super
      end
    end
  end
end
