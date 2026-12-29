### Unreleased

### 3.6.1

* Security: linking a blob, such as to an attachment, now also needs `:update` on every record the blob is already attached to. Apps that restrict users with `authorized?` or `accessible_records` without limiting `ActiveStorage::Blob` let a user who can edit attachments put another record's file on their own record and open it. Only 3.6.0 is affected, and not apps that allow everything, which is the default. Thanks to Ugur Celik ([@ucsurf](https://github.com/ucsurf)) for reporting it. A blob attached to a record whose model was deleted no longer skips the check on its other records, and records hidden by a default scope are checked too #434

### 3.6.0

* Add per-user authorization. Override `authorized?(action, record)` in `Madmin::ApplicationController` to decide what the signed in user can do, and `accessible_records(records)` to limit the records they can reach. Links, buttons, the menu and every resource controller action follow them. Everything is allowed by default. See docs/authorization.md. If your `Madmin::ApplicationController` already has a method with either name, rename it. Views copied into your app keep showing links that are refused until you add the `authorized?` checks to them. Adds the `madmin.not_authorized` translations #428
* Add bulk actions to index pages. Checkboxes select individual records or the whole page, and "Select all" extends that to every record matching the current scope, search and filters. Turn on deleting per resource by drawing its route, `delete :bulk_destroy, on: :collection`, and add your own with `bulk_action :publish`, which calls `bulk_publish` in the resource's controller. Records that are refused or can't be changed are skipped and counted in an alert. Index views copied into your app need the new checkboxes and `bulk_actions` partial. Adds the `madmin.bulk` translations #430
* Add CSV export to index pages. The Export CSV button downloads every record in the list with the current columns, search, filters, scope and sorting. Return false from `Resource.exportable?` to turn it off, or refuse `:export` in `authorized?`. It's off for `countless?` resources. Custom fields can override `csv_value`. Apps that already added their own export button will show both. Views copied into your app need the button added. Adds the `csv` gem as a dependency, since apps on Ruby 3.4 and later can't load it otherwise, and the `madmin.actions.export` translation #431
* Search by an associated record by listing its columns on a `belongs_to` attribute, like `attribute :user, searchable: [:first_name, :last_name]`, or `searchable: true` for the associated resource's searchable attributes. Off by default. `Madmin::Search` customizations of `query_template` and `query_values` keep working, since associations are matched separately #429
* Filter index pages by enum columns and `belongs_to` associations. Enums list their values and associations search the associated resource. Turn it off for an attribute with `filter: false`. Custom fields can offer the same kind of filter by returning `:select` from `self.filter_type` and their choices from `filter_options(value)`. Apps that override the `_filter` or `_filters` partial need to copy both again: `_filter` renders the value with `filter_value_field` inside a `data-filter-value` element, and `_filters` has a `value` template for each column #429
* Add a `format:` option to `attribute` for changing how a value displays on the index and show pages without a custom field, e.g. `attribute :tax_rate, format: ->(value) { number_to_percentage(value) }`. The lambda runs in the view and can take the record as a second argument. Apps with their own copy of the index or show view need to display attributes with `render_field` for it to apply #426
* Index pages and CSV exports preload the `belongs_to`, polymorphic, `has_one`, single attachment and rich text columns they show, instead of running a query per row. Custom fields can do the same with `index_preload` #427
* Show a confirmation after creating, updating or deleting a record. Adds the `madmin.flash.created`, `madmin.flash.updated` and `madmin.flash.destroyed` translations #425
* Saving a record is all or nothing. A form with a validation error no longer adds or removes has many records
* `skip` on nested fields also refuses the skipped associations' ids. Only the inputs were left out, so a hand-made request could still change them
* Keep a polymorphic field's current value in its select when the `collection` doesn't include it, instead of selecting another record

### 3.5.0

* Add Brazilian Portuguese (pt-BR) locale #417
* Add Vietnamese (vi) locale #420
* Search matches records by their exact primary key as well as their searchable text columns. If you customize `Madmin::Search` and override only one of `query_template` or `query_values`, update it to account for the primary key's extra condition and value #421
* Search by primary key on resources without searchable attributes, instead of ignoring the search. Text that matches nothing now returns no records there
* Permit params by the form being saved. `edit: false` only hid a field, so a crafted request could still change it, and `form: false, new: true` showed a field without saving it. The same goes for `new: false`, `form: false, edit: true` and fields in nested forms. Existing overrides of `Resource.permitted_params` still work, but permit the same params on every form until they accept the action: `def self.permitted_params(action = :form)` #424

### 3.4.2

* Add Japanese (ja) locale #414

### 3.4.1

* Let resources wrap models without a database table, like ActiveModel classes backed by an API. `attribute` infers types only from what the model responds to, and `Madmin::Search` passes through collections that can't be queried with SQL. Override `scoped_resources` and `paginate_collection` in the resource's controller to search and page the collection yourself #402
* An attachment belongs to its record, so the Remove link is hidden and writes to the attachment refused when either resource is read-only #398
* Refused writes to read-only resources redirect back to the referring page instead of always the index, with a 303 so browsers don't replay the write #398

### 3.4.0

* Add `Resource.countless?` for tables too large to count. Index and has many pages for a countless resource skip the `COUNT(*)` and load one record past the page size to detect a next page, showing Previous and Next links without page numbers or a total. Adds the `madmin.pagination.range` translation #400
* Only link index column headers for sorting when the column is in the resource's `sortable_columns`. Headers for associations and methods like `name` linked a sort the controller ignored, so clicking them re-sorted by the default column. Override `sortable_columns` to choose which headers can sort
* Prepare Madmin for Ractors, which Rails is working toward. Settings live in instance variables of the `Madmin` module instead of class variables, the memoized resource lists are frozen, and the menu builds its items on every render instead of caching them, so rendering no longer changes state shared between requests. `Madmin.menu.reset` is gone with the cache. `Madmin.ractorize!` makes the settings, menu and resources Ractor-shareable for apps that call `Rails.application.ractorize!`, see the README. Every Ruby file in the gem has `frozen_string_literal: true`
* Add `Resource.delete_confirmation(record)` to customize the delete confirmation per resource. The default looks up `madmin.resources.<model>.confirmations.delete` (e.g. `madmin.resources.rsvp.confirmations.delete`) before `madmin.confirmations.delete`, with the same `resource` and `name` values. Override the method for wording that needs the record, like "Delete the RSVP for Jane Smith?", or return nil to skip the confirmation #392

### 3.3.0

* Draw form field borders with `border` instead of an inset `box-shadow`, so fields stay outlined in forced colors (high contrast) mode and match Lexxy and Trix. Field sizes are unchanged. Fields that an app's `field_error_proc` marks with `.error` (inputs, selects, textareas and Lexxy/Trix editors) now get a red border instead of red text, which also tinted Lexxy's toolbar. `.error` messages are still red
* Pass `resource` and `name` to the `madmin.confirmations.delete` translation and `name` (the filename) to `madmin.confirmations.remove_with_changes`, so apps can say what is being deleted, e.g. `delete: "Delete %{name}?"`. The default messages are unchanged #392

### 3.2.0

* Add page size links to pagination. The index accepts a `per_page` param and has many fields accept `<attribute>_per_page`, capped at 200, or at `Madmin.per_page` when that is higher #390

### 3.1.2

* Fix filters on PostgreSQL UUID columns. "contains" and "starts with" no longer raise, and "is not empty" no longer matches nothing #386

### 3.1.1

* Show an alert when a record can't be deleted instead of redirecting as if it had been. A destroy halted by a callback shows the model's errors, or "could not be deleted" when there are none, and `dependent: :restrict_with_exception` and foreign key violations show an alert instead of raising. Adds the `madmin.flash.destroy_failed` and `madmin.flash.destroy_restricted` translations. Destroy redirects now respond with 303 See Other #385

### 3.1.0

* Add `direct_upload: true` for attachment and file fields to upload straight to the Active Storage service. Madmin's JavaScript now starts Active Storage; fields without the option keep uploading through the form
* Remove the unused `tailwindcss-stimulus-components` pin and its `dropdown` controller, which no Madmin view has used since the move to plain CSS. Custom views that use `data-controller="dropdown"` should pin and register it in their app

### 3.0.0

* Add an array field for PostgreSQL array columns. Values are shown and edited as comma separated text, and index filters offer "includes". Array columns were treated as strings before, so filters ran `ILIKE` against them and failed
* Add filters to index pages. A Filters button opens a form for conditions on string, text, number, date, datetime and boolean columns, like "Admin is true" or "Created at after Aug 15". Active filters show as removable chips and are kept in the URL, sorting, scopes, search and pagination. Datetime values are parsed in `Time.zone`. Use `filter: false` to leave out an attribute, and `Field.filter_type` for custom fields. Customized `index.html.erb` views can add `<%= render "filters" %>` and `<%= render "active_filters" %>` #227
* Index links keep the current search, scope, sort and filters through a new `index_path_with` helper. Clearing the search no longer drops the scope
* Add a `:nested_has_one` field for editing a has one association inside the parent's form. It shows an "Add" link until the record exists, so saving the parent doesn't create an empty one #207
* Fix `:nested_has_many` looking up the associated class and resource from the attribute name, which broke for associations with `class_name` or in a namespace. It now uses the association's class
* Replace Tom Select with a small Stimulus combobox, removing the `tom-select` importmap pin and its stylesheet. Belongs to and has many fields keep the same `data-controller="select"` and `data-select-url-value` attributes, loading `[{id, name}]` JSON from the URL when focused and as you type. Search terms are now URL encoded. Enum, select and polymorphic fields use native selects. Custom views that used Tom Select options or its CSS classes (`.ts-control`, `.ts-dropdown`) need updating; apps that use Tom Select directly should pin it themselves
* Add dark mode, following the system's light or dark setting. Colors are CSS variables on `:root` defined with `light-dark()`; set `color-scheme: light` on `:root` to opt out. Adds `--link-color` for links, while `--primary-color` stays the button background. Trix and Lexxy editors get dark colors too. Custom styles with hard-coded light colors may need a dark variant
* Remove the unused flatpickr stylesheet. Madmin replaced flatpickr with native date inputs in 2.0.1; apps that still use flatpickr in custom fields should include its stylesheet themselves
* **Breaking:** Replace Pagy with built-in pagination (`Madmin::Pagination` and `Madmin::Page`). The `pagy` gem is no longer a dependency.
  * Customized `index.html.erb` views should replace the `pagy_nav` / `@pagy.series_nav` block with `<%= render "pagination", page: @page %>`
  * `paginate_collection` overrides must return `[page, records]` where `page` responds to the `Madmin::Page` interface (`page`, `last`, `count`, `from`, `to`, `prev`, `next`, `series`, `param`)
  * Set the page size with `Madmin.per_page = 20` instead of Pagy's options
  * The `.pagy` CSS class is now `.pagination .pages`
  * Index queries append the primary key to the ordering so rows with equal sort values stay stable across pages
* Fix belongs_to, has_one and polymorphic index cells raising `Madmin::MissingResource` for a target with no resource. They now go through `associated_resource_for` and render the same missing-resource notice the show partials already do, so one unresolvable row no longer 500s the whole index #367
* Raise `Madmin::MissingRoute` with the route to add when a resource's routes aren't drawn, instead of a `NoMethodError` for the undefined path helper
* Association fields render the record's name without a link when the associated resource has no show route, and belongs_to / has_many selects skip remote search when it has no index route
* Resource names in the menu, headings and buttons use the model's `activerecord.models` translation when it has one. Adds `Resource.friendly_plural_name`; customized views can replace `resource.friendly_name.pluralize` with it to get translated plurals
* Fix JSON fields saving the submitted text as a string instead of parsing it, and showing a Ruby hash instead of JSON on the form and show page. Invalid JSON re-renders the form with a validation error and a blank field saves `nil`. Adds `Field#cast` for fields that convert their submitted value and `Field#accepts?` to reject it with a validation error #301
* Fix `Madmin.resource_by_name` raising `NameError` instead of `Madmin::MissingResource`
* Fix attachment fields raising on show and edit pages when the `ActiveStorage::AttachmentResource` or its routes have been removed. The remove link is now only rendered when the attachment can be deleted through Madmin. Adds `Resource.route?(action)`
* `Madmin.resource_for` now falls back to the resource that declares the object's class with `model`, so a resource named differently from its model (`ArticleResource` for `Blog::Post`) resolves in association cells and form selects without a name-matching alias subclass. `Madmin.resource_by_name` has the same fallback, and both also match a subclass of the declared model. Name-derived and STI lookups still win; two differently-named resources declaring the same model raise `MissingResource` with both names rather than guessing

### 2.6.0

* Add read-only resource support. Override `readonly?` on a resource to redirect write actions back to the index and hide the New/Edit/Delete links #348
* Add extension seams and guards for non-ActiveRecord models: `Resource.model_column_names`, a `paginate_collection` seam in `ResourceController`, skip reorder when there's no sort column, and `respond_to?` guards around `reflections`, `stored_attributes`, `attribute_types`, and `inheritance_column` #352
* Add Greek (el) locale #354
* Add Korean (ko) locale #342
* Fix double bottom border on empty index tables #353

### 2.5.1

* Align index row actions on a single row #351

### 2.5.0

* Add `collection: true` option to `member_action` to also render the action in each row on the index page
* Fix `member_actions` being overwritten with `scopes` on subclassed resources
* Add `ActiveSupport` load hooks for extending Madmin: `:madmin_resource`, `:madmin_field`, `:madmin_search`, `:madmin_base_controller`, and `:madmin_resource_controller`

### 2.4.0

* Add `collection_action` for resources
* Remove unused `propshaft` dependency. Madmin uses the Rails app's asset pipeline which could be propshaft or sprockets.

### 2.3.3

* Fix `new:` and `edit:` options setting. Fixes #332

### 2.3.2

- Support plural module names #313

### 2.3.1

- Fix Trix import for apps not using `action_text-trix`
- Add and require `stimulus-rails`  and `turbo-rails` dependencies

### 2.3.0

- Add support for Lexxy
- Refactor Trix to be detected and included if found
- Import activestorage JavaScript by default
- Automatically add main Rails app's madmin Stimulus controllers

### 2.2.1

- Automatically add engines to resource locations and load path
- Quote table name correctly in search. Fixes #308

### 2.2.0

- Add `Madmin.resource_locations` configuration
  This allows you to specify other directories for finding resources in your application.

### 2.1.3

- Pass `params` instead of `query` to Pagy v43 for has_many fields

### 2.1.2

- Fix pagy v43.0.2 compatibility
- Remove deprecated `mb_chars` usage in search
- Improve button affordances by updating cursor behavior (pointer on hover, not-allowed when disabled) [@anthony0030]
- Fix `root_url` link in navbar if app doesn't have a root

### 2.1.1

- Fix STI fallback resource lookup #295
- Fix overflow scroll on main element
- Preload more than the currently selected value #296
- Singularlize resource names for buttons #294

### 2.1.0

- Add support for Pagy `~> 43.0.0.rc1`

### 2.0.5

- Safely handle missing resources and provide instructions on how to fix them.
- Fix flash messages with layout

### 2.0.4

- Fix sorting with search queries #277

### 2.0.3

- Improve warning when an attribute type can't be inferred

### 2.0.2

- Use `try` so field doesn't raise error when retrieving invalid values
- Don't cast model on find. Let ActiveRecord handle STI.

### 2.0.1

- Add pagination to has_many and nested_has_many fields
- Resource generator now matches the madmin namespace with customizations
  For example: `namespace :madmin, path: :admin do`
- Safely handle missing `config/routes/madmin.rb` for Rails 6.1+
  If this file does not exist, `config/routes.rb` will be used
- Replace flatpickr with date and datetime fields for better accessibility

### 2.0.0

- Remove Tailwind CDN
- Add styles through asset pipeline
- Refactor JavaScript into an Import map (separate from the Rails app)
- Include Rails route helpers in Madmin controllers and views for better integration with the main app
- Add `menu` to resources to allow customizing navigation sort order and add headers for grouping

```ruby
# config/initializers/madmin.rb

# Add a Payments header at the first position in the menu
Madmin.menu.add label: "Payments", position: 0
```

```ruby
class SubscriptionResource < Madmin::Resource
  # Add Subscriptions under the Payments header
  menu parent: "Payments"
end
```

- `member_action` now yields the record to the block

```ruby
class UserResource < Madmin::Resource
  member_action do |user|
    button_to "Impersonate", impersonate_user_path(user)
  end
end
```

### 1.2.10

- Fix compatibility with Pagy 8.x

### 1.2.9

- Fix enum and constant lookup

### 1.2.8

- Relax pagy version dependency - @excid3
- Fix unpermitted params on search - @excid3

### 1.2.7

- Fix importmaps for JS - @excid3

### 1.2.6

- Use stimulus-flatpickr beta 3

### 1.2.5

- Add `Madmin::Fields::File` type for Shrine, Carrierwave, etc - @excid3
- Support isolated namespace models - @excid3
- Use `polymorphic_path` for generating URLs - @excid3
- Automatically link `id` column to show action - @excid3
- Add `Edit` link to index - @excid3
- Fix install generator by adding an ApplicationController to the gem - @excid3

### 1.2.4

- Fix controller inheritance for Rails 6 by making it explicit - @excid3

### 1.2.3

- Upgraded to Stimulus 3.0 - @excid3
- Fix nested forms - @excid3
- Add scrollbar on index for wide tables - @jacobdaddario

### 1.2.2

- Rails 7 support 🚀 - @excid3
- Add support for store_accessors - @jacobdaddario

### 1.2.1

- Handle records not having `created_at` columns when setting the default_sort column - @afomera / @excid3
- Reset page on search submit - @jitingcn
- Catch Pagy overflow errors - @excid3
- Add custom field support - @excid3
- Refactor `Resource.attributes` from an array to hash for faster lookup - @excid3

### 1.2.0

- Allow users to override default sort column and direction on resources
- Add sortable columns on the index for resources
- Don't include `form: false` fields from nested resources in nested resource field params

# 1.1.0

- Add `has_secure_password` support
- Add `madmin:views:javascript` generator
- Fix `madmin:views` generator to copy all templates

# 1.0.2

- Use unpkg for assets instead of skypack. Skypack was missing slimselect css
- Check if Rails UJS is loaded before starting it

# 1.0.1

- Fix belongs_to when nil - @excid3
- Improve support for enums - @excid3

### 1.0.0

- Add view generators - @esmale
- Releasing 1.0.0 to prevent confusion - @excid3

### 1.0.0.beta2

- Ignore autogenerated HABTM models - @excid3

### 1.0.0.beta1

- Use Skypack for CSS & JS - @excid
- Add support for all the Postgres, MySQL, and SQLite types supported by Rails - @excid3
- Add decimal support - @excid3
- Add HABTM example - @excid3
- Added `scope` support to Resources and filtering on index page - @excid3

### 0.1.1

- Open sourced for the first time

### 0.1.0

- Registering the gem
