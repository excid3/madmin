# frozen_string_literal: true

module Madmin
  module Fields
    class RichText < Field
      def csv_value(record)
        value(record)&.to_plain_text
      end
    end
  end
end
