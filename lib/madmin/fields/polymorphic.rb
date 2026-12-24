# frozen_string_literal: true

module Madmin
  module Fields
    class Polymorphic < Field
      # Takes a block that narrows a relation to the records to choose from. The
      # current value is always one of them, so saving the form doesn't change it
      def options_for_select(record, &accessible)
        records = options[:collection] ? options[:collection].call : []
        records = narrow(records, &accessible) if accessible
        [value(record)].compact.difference(records.to_a) + records.to_a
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

        reachable?(value.class.all, value.class.primary_key, accessible) { [value.id] }
      end

      def cast(value)
        GlobalID::Locator.locate(value[:value])
      end

      def associated_resource_for(object)
        Madmin.resource_for(object)
      rescue MissingResource
      end

      private

      # A collection can also be an array, of more than one model
      def narrow(records)
        return yield(records) if records.is_a?(::ActiveRecord::Relation)

        ids = records.grep(::ActiveRecord::Base).group_by(&:class).to_h do |klass, group|
          relation = klass.all
          narrowed = yield(relation)
          [klass, narrowed.equal?(relation) ? group.map(&:id) : narrowed.where(klass.primary_key => group.map(&:id)).ids]
        end
        records.select { |record| !record.is_a?(::ActiveRecord::Base) || ids[record.class].include?(record.id) }
      end
    end
  end
end
