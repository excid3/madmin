# frozen_string_literal: true

module Madmin
  module Fields
    class Polymorphic < Field
      def options_for_select(record)
        if (collection = options[:collection])
          collection.call
        else
          [value(record)].compact
        end
      end

      # `type` is no longer used, but customized form partials may still submit it
      def to_param
        {attribute_name => %i[type value]}
      end

      def cast(value)
        GlobalID::Locator.locate(value[:value])
      end

      def index_preload
        attribute_name if reflection
      end

      def associated_resource_for(object)
        Madmin.resource_for(object)
      rescue MissingResource
      end
    end
  end
end
