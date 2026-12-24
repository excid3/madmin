# frozen_string_literal: true

module Madmin
  module Fields
    class BelongsTo < Field
      def self.filter_type = :select

      def options_for_select(record)
        current_value = record.send(attribute_name)
        records = [current_value].compact + associated_class.excluding(current_value).limit(25)
        records.map { [Madmin.resource_for(_1).display_name(_1), _1.id] }
      end

      def to_param
        "#{attribute_name}_id"
      end

      # Columns of the associated record to search, from `searchable: [:name, :email]`.
      # `searchable: true` uses the searchable attributes of its resource
      def searchable_columns
        case options[:searchable]
        when true then associated_resource ? associated_resource.searchable_attributes.map(&:name) : []
        else Array(options[:searchable].presence)
        end
      end

      def filter_column
        model.reflect_on_association(attribute_name).foreign_key.to_s
      end

      # Only the current record, since the rest load from `filter_options_path`
      def filter_options(value)
        record = associated_class.find_by(associated_class.primary_key => value) if value.present?
        record ? [[associated_resource.display_name(record), record.id]] : []
      end

      def filter_options_path = index_path

      def index_path(format: :json)
        associated_resource&.index_path(format: format)
      rescue MissingRoute
      end

      def associated_class
        model.reflect_on_association(attribute_name).klass
      end

      def associated_resource
        Madmin.resource_by_name(associated_class)
      rescue MissingResource
      end

      def associated_resource_for(object)
        Madmin.resource_for(object)
      rescue MissingResource
      end

      private

      # The choices come from the associated resource's index, which identifies
      # records by primary key, so the foreign key has to hold that too
      def filterable?
        association = model.try(:reflect_on_association, attribute_name)
        return false if association.nil? || association.polymorphic? || !super

        [nil, associated_class.primary_key].include?(association.options[:primary_key]&.to_s) && index_path.present?
      end
    end
  end
end
