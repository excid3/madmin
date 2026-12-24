# frozen_string_literal: true

module Madmin
  module Fields
    class Attachments < Field
      def index_preload
        name = :"#{attribute_name}_attachments"
        name if reflection(name)
      end

      def to_param
        {attribute_name => []}
      end
    end
  end
end
