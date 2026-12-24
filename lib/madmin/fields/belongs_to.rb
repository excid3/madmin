# frozen_string_literal: true

module Madmin
  module Fields
    class BelongsTo < Field
      def self.filter_type = :select

      # Takes a block that narrows the relation of records to choose from
      def options_for_select(record)
        current_value = record.send(attribute_name)
        choices = associated_class.excluding(current_value)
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

      # Only the current record, since the rest load from `filter_options_path`.
      # The id comes from the URL, so the record is only named when a block
      # narrows the relation to look it up in, and is labeled by its id otherwise
      def filter_options(value)
        return [] if value.blank?

        record = yield(associated_class.all).find_by(associated_class.primary_key => value) if block_given?
        [[record ? associated_resource.display_name(record) : value, value]]
      end

      def filter_options_path = index_path

      def index_preload
        attribute_name if reflection
      end

      def index_path(format: :json)
        associated_resource&.index_path(format: format)
      rescue MissingRoute
      end

      def associated_class
        model.reflect_on_association(attribute_name).klass
      end

      # Records the association can load, following its scope
      def associated_records
        scope = model.reflect_on_association(attribute_name).scope
        return associated_class.all unless scope
        raise ArgumentError, "#{resource.name} can't search `#{attribute_name}` because the association's scope depends on the record" unless scope.arity.zero?

        associated_class.all.instance_exec(&scope) || associated_class.all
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

        [nil, associated_class.primary_key].include?(association.options[:primary_key]&.to_s) && routed_index?
      end

      # The path helper can exist for other actions, and a route named with `as:` lacks it
      def routed_index?
        associated_resource&.route?(:index) && index_path.present?
      end
    end
  end
end
