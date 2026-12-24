# frozen_string_literal: true

module Madmin
  module Fields
    class HasMany < Field
      include Madmin::Pagination

      def options_for_select(record)
        if (records = record.send(attribute_name))
          return [] unless records.first
          resource = Madmin.resource_for(records.first)
          records.map { |record| [resource.display_name(record), record.id] }
        else
          []
        end
      end

      def csv_value(record)
        value(record).size
      end

      def to_param
        {"#{attribute_name.to_s.singularize}_ids": []}
      end

      def links_allowed?(record, value, &accessible)
        association = model.reflect_on_association(attribute_name)
        column = association.klass.primary_key
        ids = Array(value).compact_blank

        reachable?(association.klass.all, column, ids, &accessible) ||
          reachable?(association.klass.all, column, ids.map(&:to_s) - record.public_send(param_name).map(&:to_s), &accessible)
      end

      def index_path(format: :json)
        associated_resource&.index_path(format: format)
      rescue MissingRoute
      end

      def associated_resource
        Madmin.resource_by_name(model.reflect_on_association(attribute_name).klass)
      rescue MissingResource
      end

      def associated_resource_for(object)
        Madmin.resource_for(object)
      rescue MissingResource
      end

      def paginateable?
        true
      end

      def paginated_value(record, params)
        page_key = "#{attribute_name}_page"
        per_page = Madmin::Page.per_page_for(params["#{attribute_name}_per_page"])

        paginate value(record), page: params[page_key], per_page: per_page, param: page_key, countless: associated_resource&.countless?
      end
    end
  end
end
