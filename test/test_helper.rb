# Configure Rails Environment
ENV["RAILS_ENV"] = "test"

require_relative "../test/dummy/config/environment"
ActiveRecord::Migrator.migrations_paths = [File.expand_path("../test/dummy/db/migrate", __dir__)]
require "rails/test_help"

# Filter out the backtrace from minitest while preserving the one from other libraries.
Minitest.backtrace_filter = Minitest::BacktraceFilter.new

require "rails/test_unit/reporter"
Rails::TestUnitReporter.executable = "bin/test"

# Load fixtures from the engine
if ActiveSupport::TestCase.respond_to?(:fixture_paths=)
  ActiveSupport::TestCase.fixture_paths = [File.expand_path("fixtures", __dir__)]
  ActionDispatch::IntegrationTest.fixture_paths = ActiveSupport::TestCase.fixture_paths
  ActiveSupport::TestCase.file_fixture_path = File.expand_path("fixtures", __dir__) + "/files"
  ActiveSupport::TestCase.fixtures :all
elsif ActiveSupport::TestCase.respond_to?(:fixture_path=)
  ActiveSupport::TestCase.fixture_path = File.expand_path("fixtures", __dir__)
  ActionDispatch::IntegrationTest.fixture_path = ActiveSupport::TestCase.fixture_path
  ActiveSupport::TestCase.file_fixture_path = ActiveSupport::TestCase.fixture_path + "/files"
  ActiveSupport::TestCase.fixtures :all
end

class ActiveSupport::TestCase
  # Marks a resource read-only for the duration of the block
  def with_readonly(resource_class)
    resource_class.singleton_class.define_method(:readonly?) { true }
    yield
  ensure
    resource_class.singleton_class.remove_method(:readonly?)
  end

  # Overrides `authorized?` for the duration of the block, as an app would in
  # its Madmin::ApplicationController
  def with_authorized(rule, &block)
    with_controller_method(:authorized?, rule, &block)
  end

  # Overrides `accessible_records` for the duration of the block
  def with_accessible_records(rule, &block)
    with_controller_method(:accessible_records, rule, &block)
  end

  def with_controller_method(name, body)
    Madmin::ApplicationController.define_method(name, &body)
    yield
  ensure
    Madmin::ApplicationController.remove_method(name)
  end
end
