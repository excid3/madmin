# frozen_string_literal: true

module Madmin
  module Fields
    # Shared by the fields that edit associated records inside their parent's form
    module Nested
      def param_name
        "#{attribute_name}_attributes"
      end

      private

      # Skipped fields are named by attribute, and a param can have another name
      # or be a hash, like `user_id` or `{comment_ids: []}`. A param that another
      # field on the form submits too is kept
      def without_skipped(params, action)
        skipped = resource.attributes.slice(*skipped_fields).values.filter_map { |attribute| attribute.field&.param_name }
        shown = nested_attributes.values.filter_map { |attribute| attribute.field.param_name if attribute.field&.visible?(action) }
        refused = skipped_fields.map(&:to_s) + skipped - shown

        params.reject { |param| refused.include?((param.is_a?(Hash) ? param.keys.first : param).to_s) }
      end
    end
  end
end
