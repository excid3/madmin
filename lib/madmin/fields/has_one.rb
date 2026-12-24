# frozen_string_literal: true

module Madmin
  module Fields
    class HasOne < Field
      def csv_value(record)
        csv_name(value(record))
      end

      def associated_resource_for(object)
        Madmin.resource_for(object)
      rescue MissingResource
      end
    end
  end
end
