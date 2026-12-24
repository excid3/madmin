# frozen_string_literal: true

module Madmin
  module Fields
    class Polymorphic < Field
      # Takes a block that narrows the collection, when it's a relation
      def options_for_select(record)
        if (collection = options[:collection])
          records = collection.call
          (block_given? && records.is_a?(::ActiveRecord::Relation)) ? yield(records) : records
        else
          [value(record)].compact
        end
      end

      def csv_value(record)
        csv_name(value(record))
      end

      # `type` is no longer used, but customized form partials may still submit it
      def to_param
        {attribute_name => %i[type value]}
      end

      def links_allowed?(record, value, &accessible)
        return true if !value.is_a?(::ActiveRecord::Base) || value == record.public_send(attribute_name)

        reachable?(value.class.all, value.class.primary_key, [value.id], &accessible)
      end

      def cast(value)
        GlobalID::Locator.locate(value[:value])
      end

      def associated_resource_for(object)
        Madmin.resource_for(object)
      rescue MissingResource
      end
    end
  end
end
