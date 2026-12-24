# frozen_string_literal: true

module Madmin
  module Fields
    class BelongsTo < Field
      # Takes a block that narrows the relation of records to choose from
      def options_for_select(record)
        current_value = record.send(attribute_name)
        choices = model.reflect_on_association(attribute_name).klass.excluding(current_value)
        choices = yield(choices) if block_given?
        records = [current_value].compact + choices.limit(25)
        records.map { [Madmin.resource_for(_1).display_name(_1), _1.id] }
      end

      def csv_value(record)
        csv_name(value(record))
      end

      def to_param
        "#{attribute_name}_id"
      end

      def links_allowed?(record, value, &accessible)
        return true if value.blank? || value.to_s == record.try(to_param).to_s

        association = model.reflect_on_association(attribute_name)
        reachable?(association.klass.all, association.association_primary_key, accessible) { [value] }
      end

      def index_path(format: :json)
        associated_resource&.index_path(format: format)
      rescue MissingRoute
      end

      def associated_resource
        Madmin.resource_by_name(model.reflect_on_association(attribute_name).klass)
      rescue MissingResource
      end

      def associated_resource_for(object)
        Madmin.resource_for(object)
      rescue MissingResource
      end
    end
  end
end
