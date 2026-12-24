# frozen_string_literal: true

module Madmin
  module Fields
    class Attachments < Field
      def csv_value(record)
        value(record).size
      end

      def to_param
        {attribute_name => []}
      end
    end
  end
end
