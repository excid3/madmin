# frozen_string_literal: true

module Madmin
  module Fields
    class RichText < Field
      def index_preload
        name = :"rich_text_#{attribute_name}"
        name if reflection(name)
      end
    end
  end
end
