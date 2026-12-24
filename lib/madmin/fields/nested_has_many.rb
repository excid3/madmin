# frozen_string_literal: true

module Madmin
  module Fields
    class NestedHasMany < HasMany
      include Nested

      DEFAULT_ATTRIBUTES = %w[_destroy id].freeze
      def nested_attributes
        resource.attributes.except(*skipped_fields)
      end

      def resource
        Madmin.resource_by_name(to_model)
      end

      def to_param
        permitted_param(:form)
      end

      def permitted_param(action)
        {"#{attribute_name}_attributes": permitted_fields(action)}
      end

      def to_partial_path(name)
        unless %w[index show form fields].include? name
          raise ArgumentError, "`partial` must be 'index', 'show', 'form' or 'fields'"
        end

        "/madmin/fields/#{self.class.field_type}/#{name}"
      end

      def to_model
        model.reflect_on_association(attribute_name).klass
      end

      def paginateable?
        true
      end

      private

      def permitted_fields(action)
        (without_skipped(resource.permitted_params_for(action), action) + DEFAULT_ATTRIBUTES).uniq
      end

      def skipped_fields
        options[:skip] || []
      end
    end
  end
end
