# Madmin

### 🛠 A robust Admin Interface for Ruby on Rails apps

[![Build Status](https://github.com/excid3/madmin/workflows/Tests/badge.svg)](https://github.com/excid3/madmin/actions) [![Gem Version](https://badge.fury.io/rb/madmin.svg)](https://badge.fury.io/rb/madmin)

Why another Ruby on Rails admin? We wanted an admin that was:

- Familiar and customizable like Rails scaffolds (less DSL)
- Supports Rails features out of the box (Action Text, Active Storage, Action Mailbox, has_secure_password, etc)
- Built with Hotwire: Turbo, Stimulus and import maps, with no Node or build step
- Search, filters and scopes on index pages, and dark mode
- Works with Propshaft and Sprockets

![Madmin index page with filters](docs/images/index.png)

![Madmin edit form in dark mode, searching for a user](docs/images/edit-dark.png)

## Installation

Add `madmin` to your application's Gemfile:

```bash
bundle add madmin
```

Then run the madmin generator:

```bash
rails g madmin:install
```

This will install Madmin and generate resources for each of the models it finds.

## Resources

Madmin uses `Resource` classes to add models to the admin area.

### Generate a Resource

To generate a resource for a model, you can run:

```bash
rails g madmin:resource ActionText::RichText
```

### Avoid N+1 queries

Index pages and CSV exports preload the `belongs_to`, polymorphic, `has_one`, single attachment and rich text columns they show. These still run a query per row, since preloading them could load far more records than the page shows:

- `has_many` and multiple attachment columns, which `COUNT` each row's records. A counter cache avoids it for `has_many`.
- A `has_one` with a scope, or one that goes through a scoped association or a `has_many`.

To preload anything else, such as an association used in `display_name`, override the `scoped_resources` method in the controller:

```ruby
module Madmin
  class PostsController < Madmin::ResourceController
    private

    def scoped_resources
      super.includes(user: :account)
    end
  end
end

```

### Read-only Resources

To expose a resource in the admin without allowing writes, override `readonly?` in the resource:

```ruby
class AuditLogResource < Madmin::Resource
  def self.readonly?
    true
  end
end
```

The new, edit, and delete links are hidden for read-only resources, and the built-in create, update, delete and bulk delete actions redirect back to the referring page. An attachment belongs to its record, so these are refused for it when either resource is read-only.

Actions you add yourself still run, so a read-only resource can offer the few that make sense. For example, admins might not edit users, but still resend their confirmation email:

```ruby
class UserResource < Madmin::Resource
  def self.readonly?
    true
  end

  member_action do |record|
    button_to "Resend confirmation", main_app.resend_confirmation_madmin_user_path(record), class: "btn btn-secondary"
  end
end
```

This goes for [member actions](#member-actions), [collection actions](#collection-actions) and your own [bulk actions](#bulk-actions). Leave out the ones that shouldn't run.

### Large Tables

Index pages count the records to show page numbers and a total. On tables with tens of millions of rows that count alone can take long enough that the page never loads. Override `countless?` to skip it:

```ruby
class SubmissionEventResource < Madmin::Resource
  def self.countless?
    true
  end
end
```

The index and has many listings for that resource then show Previous and Next links without page numbers or a total. Madmin loads one record more than the page size to tell whether there is a next page. Pairing this with `sortable_columns` limited to indexed columns keeps sorting cheap too.

### Scopes

Declare scopes on a resource to render filter buttons on the index page. Each scope must be a scope or class method on the model:

```ruby
class PostResource < Madmin::Resource
  scope :published
  scope :draft
end
```

Button labels default to the humanized scope name. To customize or translate them, define an I18n key — `madmin.scopes.<param_key>.<scope>` for one resource, or `madmin.scopes.<scope>` shared across resources:

```yaml
en:
  madmin:
    scopes:
      post:
        published: Live
```

### Search

The index search matches a record's primary key and its string and text columns. Leave a column out with `searchable: false`.

To search by an associated record, list its columns on a `belongs_to` attribute:

```ruby
class PostResource < Madmin::Resource
  attribute :user, searchable: [:first_name, :last_name]
end
```

Searching posts for "Chris" now also finds the posts written by Chris. `searchable: true` uses every searchable attribute of the associated resource instead. Associations aren't searched by default, since it makes each search slower on large tables. Polymorphic associations can't be searched.

### Filters

Index pages have a Filters button for narrowing records by their columns, like "Admin is true" or "Created at after Aug 15". Filters combine with search, scopes and sorting, and they're kept in the URL so filtered lists can be bookmarked and shared.

String, text, number, date, datetime, boolean and enum columns can be filtered, and so can `belongs_to` associations, by picking a record. Encrypted columns and attributes that aren't database columns are left out. Turn filtering off for an attribute with `filter: false`:

```ruby
class UserResource < Madmin::Resource
  attribute :api_token, filter: false
end
```

Custom fields can offer a filter by returning `:string`, `:number`, `:date`, `:datetime`, `:boolean` or `:select` from `self.filter_type`. A `:select` filter gets its choices from the field's `filter_options(value)`, as `[label, value]` pairs.

### CSV Export

Index pages have an Export CSV button that downloads every record in the list, on all pages, with the same columns, search, filters, scope and sorting.

Cells hold the value itself rather than how the index displays it: text isn't truncated, currencies are plain numbers, associated records are written as their `display_name`, and `has_many` columns as a count. Text that a spreadsheet would run as a formula, like `=1+1` or the phone number `+1-555-0100`, gets a `'` in front. Custom fields can choose what to write with [`csv_value`](docs/custom_fields.md#csv-export).

Resources that are `countless?`, or whose model has no table, don't have an export by default. Override `exportable?` to change that for a resource:

```ruby
class AuditLogResource < Madmin::Resource
  def self.exportable?
    false
  end
end
```

To decide it per user, check for `:export` in [`authorized?`](docs/authorization.md). The file is built during the request, so filter very large tables before exporting them.

### Resource Names

Resource names in the menu, headings and buttons come from the model's translation when it has one, so they follow Rails' own `activerecord.models` keys:

```yaml
en:
  activerecord:
    models:
      post:
        one: Article
        other: Articles
```

Models without a translation keep their default names, like `Posts` and `Active Storage / Blobs`.

For labels that need logic (e.g. looking up a record name), override `scope_label`:

```ruby
class PostResource < Madmin::Resource
  def self.scope_label(name)
    name.to_s.titleize
  end
end
```

## Configuring Views

The views packaged within the gem are a great starting point, but inevitably people will need to be able to customize those views.

You can use the included generator to create the appropriate view files, which can then be customized.

For example, running the following will copy over all of the views into your application that will be used for every resource:

```bash
rails generate madmin:views
```

The view files that are copied over in this case includes all of the standard Rails action views (index, new, edit, show, and \_form), as well as:

- `application.html.erb` (layout file)
- `_javascript.html.erb` (default JavaScript setup)
- `_navigation.html.erb` (renders the navigation/sidebar menu)

As with the other views, you can specifically run the views generator for only the navigation or application layout views:

```bash
rails g madmin:views:navigation
 # -> app/views/madmin/_navigation.html.erb

rails g madmin:views:layout  # Note the layout generator includes the layout, javascript, and navigation files.
 # -> app/views/madmin/application.html.erb
 # -> app/views/madmin/_javascript.html.erb
 # -> app/views/madmin/_navigation.html.erb
```

If you only need to customize specific views, you can restrict which views are copied by the generator:

```bash
rails g madmin:views:index
 # -> app/views/madmin/application/index.html.erb
```

You might want to make some of your model's attributes visible in some views but invisible in others.
The `attribute` method in model_resource.rb gives you that flexibility.

```bash
 # -> app/madmin/resources/book_resource.rb
```

```ruby
class BookResource < Madmin::Resource
  attribute :id, form: false
  attribute :title
  attribute :subtitle, index: false
  attribute :author
  attribute :genre
  attribute :pages, show: false
end
```

You can also scope the copied view(s) to a specific Resource/Model:

```bash
rails generate madmin:views:index Book
 # -> app/views/madmin/books/index.html.erb
```

### Specifying Field Types

You can set a field type as the second argument. Field types may have additional options to render the field UI.


For example, we can use a select for the genre attribute and specify the collection of options to choose from.

```ruby
class BookResource < Madmin::Resource
  attribute :genre, :select, collection: ["Fiction", "Mystery", "Thriller"]
end
```

### Formatting Values

Change how a value is displayed on the index and show pages with `format`, a lambda that can use any view helper:

```ruby
class BookResource < Madmin::Resource
  attribute :discount, format: ->(value) { number_to_percentage(value, precision: 0) }
end
```

It can also take the record as a second argument. See [Resources](docs/resources.md#formatting-values).

### Nested Forms

Use `:nested_has_many` or `:nested_has_one` to edit associated records inside the parent's form. The model needs `accepts_nested_attributes_for`, with `allow_destroy: true` for the Remove link to work, and the associated model needs a resource. Use `skip` to leave out attributes of the associated resource:

```ruby
class User < ApplicationRecord
  has_many :posts
  has_one :profile
  accepts_nested_attributes_for :posts, :profile, allow_destroy: true
end

class UserResource < Madmin::Resource
  attribute :posts, :nested_has_many, skip: %I[user]
  attribute :profile, :nested_has_one, skip: %I[user]
end
```

A nested has one shows its fields when the record exists, or an "Add" link when it doesn't, so saving the parent doesn't create an empty record.

### Direct Uploads

File fields upload through the form by default. Add `direct_upload: true` to upload straight from the browser to your Active Storage service instead, which keeps large files off your app servers and avoids request timeouts:

```ruby
class PostResource < Madmin::Resource
  attribute :image, direct_upload: true
  attribute :attachments, direct_upload: true
end
```

Cloud services like S3 need CORS configured to accept uploads from the browser. See the [Active Storage guide](https://guides.rubyonrails.org/active_storage_overview.html#cross-origin-resource-sharing-cors-configuration).

## Custom Fields

You can generate a custom field with:

```bash
rails g madmin:field Custom
```

This will create a `CustomField` class in `app/madmin/fields/custom_field.rb`
And the related views:

```bash
# -> app/views/madmin/fields/custom_field/_form.html.erb
# -> app/views/madmin/fields/custom_field/_index.html.erb
# -> app/views/madmin/fields/custom_field/_show.html.erb
```

You can then use this field on our resource:

```ruby
class PostResource < Madmin::Resource
  attribute :title, field: CustomField
end
```

## Actions

### Member Actions

`member_action` lets you add custom buttons to a resource's **show** page. Each block receives the current `record` and is rendered in the header's `.actions` div:

```ruby
class PostResource < Madmin::Resource
  member_action do |record|
    link_to "Publish", publish_admin_post_path(record), class: "btn btn-secondary"
  end
end
```

Pass `collection: true` to also render the action on the **index** page, in each row next to the built-in "View" and "Edit" links:

```ruby
class PostResource < Madmin::Resource
  member_action collection: true do |record|
    link_to "Publish", publish_admin_post_path(record), class: "btn btn-secondary"
  end
end
```

### Collection Actions

`collection_action` is the index-page counterpart to `member_action`. Blocks are rendered in the index header's `.actions` div, immediately before the built-in "New \<Resource\>" link.

Unlike `member_action`, blocks receive **no** arguments. Each block is `instance_exec`-ed on the index view context, so `link_to`, route helpers, `policy`, `current_user`, `params`, `resource`, and `@records` are all available. Multiple blocks render in registration order.

Each block is responsible for its own authorization gating — if a button should be hidden for some users, guard it inside the block, for example with [`authorized?`](docs/authorization.md).

```ruby
class PostResource < Madmin::Resource
  collection_action do
    link_to "Bulk Import", bulk_import_admin_posts_path, class: "btn btn-secondary"
  end

  collection_action do
    link_to "Sync Posts", sync_admin_posts_path, class: "btn btn-secondary"
  end
end
```

### Bulk Actions

Bulk actions run on the records checked on the **index** page. Once a whole page is checked, "Select all" extends that to every record matching the current scope, search and filters.

Deleting is built in. Draw its route to turn it on:

```ruby
resources :posts do
  delete :bulk_destroy, on: :collection
end
```

For your own, name the action in the resource, draw a route with `bulk_` in front of the name, and add that action to the controller:

```ruby
class PostResource < Madmin::Resource
  bulk_action :publish
end
```

```ruby
resources :posts do
  patch :bulk_publish, on: :collection
end
```

```ruby
module Madmin
  class PostsController < Madmin::ResourceController
    def bulk_publish
      run_bulk_action { |post| post.update(state: :published) }
    end
  end
end
```

`run_bulk_action` yields each selected record, then returns to the index with a count of the records that changed. A record counts as not updated when the block returns `false` or `nil`, when it can't be saved or deleted, or when [`authorized?(:publish, record)`](docs/authorization.md) refuses it. The rest still go through. Everything runs during the request, so for slow work enqueue a job for each record in the block.

A button only shows once its route is drawn. Change its label with the `madmin.bulk_actions.post.publish` or `madmin.bulk_actions.publish` translation, and its confirmation by overriding `bulk_action_confirmation`:

```ruby
class PostResource < Madmin::Resource
  # %{count} is replaced with the number of selected records. Return nil to skip the confirmation.
  def self.bulk_action_confirmation(name)
    (name == :publish) ? "Publish %{count} posts and email subscribers?" : super
  end
end
```

[`readonly?`](#read-only-resources) turns off bulk delete, but not the bulk actions you add.

Models with a composite primary key don't get bulk actions. Resources for models without a database table have to override `bulk_ids` and `run_bulk_action` in their controller.

## Extending Madmin

Madmin runs `ActiveSupport` load hooks on its core classes so you can extend them from an initializer without reopening or monkey patching them. This is the recommended way for engines and gems to add behavior to Madmin.

| Hook | Base | Use it for |
| --- | --- | --- |
| `:madmin_resource` | `Madmin::Resource` | Adding to the resource DSL |
| `:madmin_field` | `Madmin::Field` | Shared behavior across every field type |
| `:madmin_search` | `Madmin::Search` | Customizing how the search query is built |
| `:madmin_base_controller` | `Madmin::BaseController` | Layouts, helpers, `rescue_from`, authentication |
| `:madmin_resource_controller` | `Madmin::ResourceController` | CRUD callbacks, scoping records, audit logging |

Blocks are `class_eval`-ed on the base class, so `self` is the class itself:

```ruby
# config/initializers/madmin.rb
ActiveSupport.on_load(:madmin_resource) do
  # self == Madmin::Resource, so `extend` adds class-level DSL to every resource
  extend MyAdmin::ResourceExtensions
end

ActiveSupport.on_load(:madmin_base_controller) do
  # self == Madmin::BaseController
  rescue_from Pundit::NotAuthorizedError, with: :admin_not_authorized
end
```

Hooks registered after a class has already loaded run immediately, so ordering in your initializers doesn't matter. The controllers live in the engine's `app/` directory and are reloadable, which means their hooks re-run on every reload in development — keep the blocks idempotent.

## Ractors

Rails is working toward serving requests from Ractors, and Madmin keeps up: its settings are readable from any Ractor, nothing memoized is written during a request, and rendering the menu changes nothing shared. Once Rails' experimental `Rails.application.ractorize!` has run, make Madmin's state shareable too:

```ruby
Rails.application.ractorize!
Madmin.ractorize!
```

This freezes the settings, the menu and every resource's attributes and actions. Member and collection action blocks are shared as well, as is the menu's `before_render` block on Ruby 4.0, which works as long as they don't capture something unshareable like a mutable local variable, and raises `Ractor::IsolationError` for one that does. Earlier Rubies can't share a `before_render` block at all, since `Ractor.shareable_proc` is what detaches it from the initializer it was written in. `Madmin.importmap` is left to importmap-rails, as `Rails.application.importmap` is.

## Authentication

You can use a couple of strategies to authenticate users who are trying to
access your madmin panel: [Authentication Docs](docs/authentication.md)

## Authorization

Everyone who can sign in to Madmin can do everything by default. Override `authorized?` and `accessible_records` in `Madmin::ApplicationController` to decide what each user can do and which records they can reach: [Authorization Docs](docs/authorization.md)

## Dark Mode

Madmin follows the system's light or dark setting. To always use one, add a stylesheet with `Madmin.stylesheets << "madmin_overrides"` (see [Assets](docs/assets.md)) and set `color-scheme`:

```css
:root {
  color-scheme: light;
}
```

Madmin's colors are CSS variables on `:root`, defined with `light-dark()` so each has a light and a dark value. Custom fields and views can use them to match both modes, and you can override them to change the theme:

```css
:root {
  --primary-color: rgb(79 70 229); /* Button backgrounds */
  --link-color: light-dark(rgb(79 70 229), rgb(129 140 248));
}
```

The variables are `--primary-color`, `--link-color`, `--text-color`, `--light-text-color`, `--surface-color` (page and input backgrounds), `--background-color` (table headers), `--hover-color`, `--border-color`, `--input-border-color` and `--danger-color`.

## Assets
You can customize the JavaScript and CSS assets used by Madmin for your application. To learn how
see the [Assets Doc](docs/assets.md)

## 🙏 Contributing

This project uses Standard for formatting Ruby code. Please make sure to run standardrb before submitting pull requests.

## 📝 License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
