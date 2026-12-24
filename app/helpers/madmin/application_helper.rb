# frozen_string_literal: true

module Madmin
  module ApplicationHelper
    include Rails.application.routes.url_helpers

    # Links to the record's page in its resource. Renders the name without a
    # link when the user isn't authorized to see it, can't reach it, or the
    # resource's show route isn't drawn.
    def link_to_record(resource, record, **options)
      return resource.display_name(record) unless authorized?(:show, record) && reachable?(record)

      link_to resource.display_name(record), resource.show_path(record), **options
    rescue Madmin::MissingRoute
      resource.display_name(record)
    end

    # Where an association's select searches for records. Without it, the select
    # filters its own options
    def select_url(field)
      model = field.associated_resource&.model
      field.index_path if model.nil? || authorized?(:index, model)
    end

    # The nested records the user may change. The others are left out of the
    # form, so saving it doesn't touch them
    def editable_nested_records(field, record)
      records = field.value(record)
      return records if records.nil?

      check_reach(Array(records))
      editable = Array(records).select { |nested| nested.new_record? || (reachable?(nested) && changeable?(:update, nested)) }
      records.respond_to?(:to_ary) ? editable : editable.first
    end

    def clear_search_params
      index_path_with(q: nil)
    end

    # The current index URL with some params changed, keeping the search,
    # scope, sort and filters. Any change goes back to the first page
    def index_path_with(**changes)
      resource.index_path(request.query_parameters.symbolize_keys.except(:page).merge(changes))
    end

    # The current URL with some params changed, or removed when nil. Works on
    # any page, unlike index_path_with
    def current_path_with(changes)
      "#{request.path}?#{request.query_parameters.merge(changes).compact.to_query}"
    end

    # Hidden fields carrying the current index params through a GET form, so
    # submitting it keeps what index_path_with keeps. Pass the params the form
    # sets itself in except
    def index_params_fields(except: [])
      query = request.query_parameters.except("page", *except.map(&:to_s)).to_query
      fields = query.split("&").map do |pair|
        name, value = pair.split("=", 2).map { |part| CGI.unescape(part) }
        hidden_field_tag name, value, id: nil
      end
      safe_join(fields, "\n")
    end
  end
end
