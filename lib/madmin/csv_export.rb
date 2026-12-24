# frozen_string_literal: true

require "csv"

module Madmin
  # Writes the index columns of a resource as CSV, with values as they are
  # stored rather than how the index displays them
  class CsvExport
    # Excel reads a file without it in a legacy encoding, garbling accents
    BYTE_ORDER_MARK = "\uFEFF"

    # Spreadsheets run text that starts with these as a formula
    FORMULA = /\A[=+\-@\t\r\n＝＋－＠]/

    # Safe to start with a sign, unlike a phone number such as +1-555-0100,
    # which a spreadsheet would calculate
    SIGNED_NUMBER = /\A[+-]\d[\d.,]*\z/

    # `batches` yields groups of records
    def initialize(resource, batches)
      @resource = resource
      @batches = batches
    end

    def to_csv
      ::CSV.generate(+BYTE_ORDER_MARK) do |csv|
        csv << fields.map(&:label)

        @batches.each do |records|
          records.each do |record|
            csv << fields.map { |field| cell(field.csv_value(record)) }
          end
        end
      end
    end

    private

    # Asks with a string like the index page does, for fields that override `visible?`
    def fields
      @fields ||= @resource.attributes.values.filter_map(&:field).select { |field| field.visible?("index") }
    end

    def cell(value)
      return value if value.nil? || value.is_a?(Numeric)

      text = value.to_s
      (text.match?(FORMULA) && !text.match?(SIGNED_NUMBER)) ? "'#{text}" : text
    end
  end
end
