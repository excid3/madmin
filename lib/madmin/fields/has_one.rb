# frozen_string_literal: true

module Madmin
  module Fields
    class HasOne < Field
      # A has_one can pick one of many, like the latest post. Preloading that
      # would load all of them, so it stays a query per row
      def index_preload
        attribute_name if reflection && !picks_one_of_many?(reflection)
      end

      def csv_value(record)
        csv_name(value(record))
      end

      def associated_resource_for(object)
        Madmin.resource_for(object)
      rescue MissingResource
      end

      private

      # Whether the association, or any it goes through, has a scope or is a collection
      def picks_one_of_many?(reflection)
        return true if reflection.scope || reflection.collection?
        return false unless reflection.options[:through]

        picks_one_of_many?(reflection.through_reflection) || picks_one_of_many?(reflection.source_reflection)
      end
    end
  end
end
