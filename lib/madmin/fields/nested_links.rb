# frozen_string_literal: true

module Madmin
  module Fields
    # Checks the links submitted for records edited inside their parent's form
    module NestedLinks
      # The nested records are edited through their parent, so only the records
      # they are linked to are checked
      def links_allowed?(record, value, &accessible)
        nested_records(value).all? do |attributes|
          fields = nested_attributes.values.filter_map(&:field).select { |field| attributes.key?(field.param_name) }
          allowed = ->(nested) { fields.all? { |field| field.links_allowed?(nested, attributes[field.param_name], &accessible) } }

          # The saved record is only loaded when a link might be one it already has
          allowed.call(to_model.new) || (attributes["id"].present? && allowed.call(saved_record(record, attributes["id"]) || to_model.new))
        end
      end

      private

      # Submitted as one record's attributes, a list of them, or a hash of them by index
      def nested_records(value)
        return Array(value) unless value.is_a?(Hash)

        value.values.all?(Hash) ? value.values : [value]
      end

      def saved_record(record, id)
        Array(record.public_send(attribute_name)).find { |nested| nested.id.to_s == id.to_s }
      end
    end
  end
end
