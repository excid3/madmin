# frozen_string_literal: true

# based on Administrate Search: https://github.com/thoughtbot/administrate/blob/main/lib/administrate/search.rb

module Madmin
  class Search
    attr_reader :query, :filters

    def initialize(scoped_resource, resource, term, filters = [])
      @resource = resource
      @scoped_resource = scoped_resource
      @query = term
      @filters = filters
    end

    # Search and filters are SQL, so collections without a table pass through for `scoped_resources` to search
    def run
      return @scoped_resource unless @scoped_resource.respond_to?(:table_name)

      results = query.blank? ? @scoped_resource.all : search_results(@scoped_resource)
      filters.reduce(results) { |scope, filter| filter.apply(scope) }
    end

    private

    def search_results(resources)
      template = query_template
      results = [(resources.where(template, *query_values) if template.present?), *association_results(resources)].compact

      results.reduce(:or) || resources.all
    end

    # Records whose associated record matches, kept out of `query_template` so
    # that customizations of it only deal with the resource's own columns
    def association_results(resources)
      @resource.searchable_associations.map do |attr|
        klass = attr.field.associated_class
        clauses = attr.field.searchable_columns.map do |column|
          "LOWER(CAST(#{klass.quoted_table_name}.#{column_to_query(column)} AS CHAR(256))) LIKE ?"
        end

        # A select in the association's scope would replace the key the subquery returns
        resources.where(attr.name => attr.field.associated_records.unscope(:select).where(clauses.join(" OR "), *["%#{@query.downcase}%"] * clauses.size))
      end
    end

    def query_template
      clauses = search_attributes.map do |attr|
        table_name = query_table_name(attr)
        searchable_fields(attr).map do |field|
          column_name = column_to_query(field)
          "LOWER(CAST(#{table_name}.#{column_name} AS CHAR(256))) LIKE ?"
        end.join(" OR ")
      end

      clauses << primary_key_template if search_by_primary_key?
      clauses.join(" OR ")
    end

    def primary_key_template
      table_name = query_table_name(primary_key)
      column_name = column_to_query(primary_key)
      "LOWER(CAST(#{table_name}.#{column_name} AS CHAR(256))) = ?"
    end

    def searchable_fields(attr)
      [attr.name]
    end

    def query_values
      fields_count = search_attributes.sum do |attr|
        searchable_fields(attr).count
      end
      values = ["%#{@query.downcase}%"] * fields_count
      values << @query.downcase if search_by_primary_key?
      values
    end

    def search_by_primary_key?
      primary_key.present?
    end

    def primary_key
      key = @scoped_resource.primary_key
      key if key.is_a?(String) || key.is_a?(Symbol)
    end

    def search_attributes
      @resource.searchable_attributes
    end

    def query_table_name(attr)
      ::ActiveRecord::Base.connection.quote_table_name(@scoped_resource.table_name)
    end

    def column_to_query(attr)
      ::ActiveRecord::Base.connection.quote_column_name(attr)
    end

    ActiveSupport.run_load_hooks(:madmin_search, self)
  end
end
