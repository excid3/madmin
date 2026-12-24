# Resources
Madmin uses Resource classes to add models to the admin area.

## Generate a Resource
To generate a resource for a model, you can run:

rails g madmin:resource ActionText::RichText

## Attribute Options

Each attribute supports visibility options to control where it appears:

| Option        | Description                            |
|---------------|----------------------------------------|
| `index`       | Show on the index (list) page          |
| `show`        | Show on the show (detail) page         |
| `form`        | Show on both new and edit forms        |
| `new`         | Show on the new form                   |
| `edit`        | Show on the edit form                  |
| `label`       | Custom label for the attribute         |
| `description` | Help text displayed with the attribute |
| `format`      | Lambda that formats the value on the index and show pages |

Attributes hidden from the new or edit form can't be saved from it either. For example, `edit: false` lets an attribute be set when creating a record but not changed afterwards.

## Formatting Values

Pass a lambda as `format` to change how a value is displayed on the index and show pages, without writing a custom field:

```ruby
class ProductResource < Madmin::Resource
  attribute :tax_rate, format: ->(value) { number_to_percentage(value, precision: 1) }
  attribute :archived_at, format: ->(value) { value ? l(value, format: :short) : "Never" }
  attribute :price, format: ->(value, record) { number_to_currency(value, unit: record.currency_symbol) }
end
```

The lambda runs in the view, so it can use any view helper. It receives the value, and the record too if it takes a second argument. A missing value is passed as `nil`.

What it returns replaces everything the field would have displayed, including links to associated records, and is HTML escaped unless it comes from a helper like `tag` or `link_to`. Forms, searching, sorting and filters keep using the original value.

If you generated the index or show view into your app, display attributes with `render_field(attribute.field, record, "index")`, or `"show"`, for `format` to apply there.
