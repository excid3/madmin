# frozen_string_literal: true

module Madmin
  module Fields
    # Shared by the fields that edit associated records inside their parent's form
    module Nested
      def param_name
        "#{attribute_name}_attributes"
      end

      # The nested records are edited through their parent, so only the records
      # they are linked to are checked
      def links_allowed?(record, value, &accessible)
        nested_records(value).all? do |attributes|
          limited = false
          tracked = ->(records) { accessible.call(records).tap { |narrowed| limited ||= !narrowed.equal?(records) } }

          allowed = nested_links_allowed?(to_model.new, attributes, &tracked)

          # Links are compared with those of the saved record, which is only
          # loaded when there is a limit
          if limited && (nested = saved_record(record, attributes["id"]))
            allowed = nested_links_allowed?(nested, attributes, &accessible)
          end

          allowed
        end
      end

      private

      def nested_links_allowed?(nested, attributes, &accessible)
        nested_attributes.values.filter_map(&:field).all? do |field|
          !attributes.key?(field.param_name) || field.links_allowed?(nested, attributes[field.param_name], &accessible)
        end
      end

      # Submitted as one record's attributes, a list of them, or a hash of them by index
      def nested_records(value)
        return Array(value) unless value.is_a?(Hash)

        value.values.all?(Hash) ? value.values : [value]
      end

      def saved_record(record, id)
        Array(record.public_send(attribute_name)).find { |nested| nested.id.to_s == id.to_s } if id.present?
      end

      # Skipped fields are named by attribute, and a param can have another name
      # or be a hash, like `user_id` or `{comment_ids: []}`
      def without_skipped(params)
        skipped = skipped_fields.map(&:to_s) + resource.attributes.slice(*skipped_fields).values.filter_map { |attribute| attribute.field&.param_name }
        skipped -= nested_attributes.values.filter_map { |attribute| attribute.field&.param_name }

        params.reject { |param| skipped.include?((param.is_a?(Hash) ? param.keys.first : param).to_s) }
      end
    end
  end
end
