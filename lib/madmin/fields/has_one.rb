# frozen_string_literal: true

module Madmin
  module Fields
    class HasOne < Field
      # A scoped has_one can pick one of many, like the latest post. Preloading
      # that would load all of them, so it stays a query per row
      def index_preload
        attribute_name if reflection && !reflection.scope
      end

      def associated_resource_for(object)
        Madmin.resource_for(object)
      rescue MissingResource
      end
    end
  end
end
