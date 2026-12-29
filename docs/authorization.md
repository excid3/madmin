# Authorizing Users

[Authentication](authentication.md) decides who can open Madmin. Authorization decides what each of those users can do. By default they can do everything.

Override two methods in `app/controllers/madmin/application_controller.rb`. No gem is needed:

```ruby
module Madmin
  class ApplicationController < Madmin::BaseController
    before_action :authenticate_admin_user

    private

    # What the user can do
    def authorized?(action, record)
      Current.user.admin? || [:index, :show].include?(action)
    end

    # Which records the user can reach
    def accessible_records(records)
      return records if Current.user.admin?

      records.klass.column_names.include?("account_id") ? records.where(account_id: Current.user.account_id) : records.none
    end
  end
end
```

Keep them in `Madmin::ApplicationController` rather than one resource's controller. The menu and the links between records are drawn on every page, and ask the controller of the page they're on.

## `authorized?(action, record)`

| Action | Asked for | `record` |
| --- | --- | --- |
| `:index` | The index page and the menu | The model class |
| `:show` | The show page and links to it | The record |
| `:create` | The new form and creating | The model class |
| `:update` | The edit form and updating | The record |
| `:destroy` | Deleting | The record |
| `:export` | Exporting the index as CSV | The model class |
| Any other name, like `:publish` | A custom action in the resource's controller | The record, or the model class when there isn't one |

To make a rule for one model that covers both, compare the class: `(record.is_a?(Class) ? record : record.class) == Post`.

[Bulk actions](../README.md#bulk-actions) ask for `:index`, then about each selected record by the action's own name: `:destroy` for `bulk_destroy` and `:publish` for `bulk_publish`. Refused records are skipped and counted in an alert, and the button is hidden when every record on the page is refused.

Links and buttons for refused actions are hidden, and requests for them get a 403 page. Saving a record goes to its show page, so allow `:show` along with `:create` and `:update`.

`authorized?` is also a helper, so your own buttons can use it:

```ruby
class PostResource < Madmin::Resource
  member_action do |record|
    button_to "Publish", main_app.publish_madmin_post_path(record), method: :patch if authorized?(:publish, record)
  end
end
```

Some changes ask about more than the record being saved:

- Records in a [nested form](../README.md#nested-forms) need `:create`, `:update` or `:destroy` of their own. Ones the user can't update are left out of the form.
  They are asked about as they are saved now, whether or not anything on them changed.
- Adding a record to a `has_many` or taking it out writes that record, so it needs `:update`, or `:destroy` when the association deletes it, as with `dependent: :destroy`. With a join table, as in `has_many :through`, the record only has to be one the user can reach.
- Attachments, blobs and rich texts are part of the record they belong to, so changing or deleting one also needs `:update` on that record. That goes all the way up, so a file embedded in a rich text also needs `:update` on the post. Linking a blob, such as to an attachment, needs `:update` on the records the blob is already attached to as well. Attachment fields and rich texts take a signed id instead, which already opens the file, so those aren't asked about.

Deleting a record still deletes its `dependent: :destroy` associations without asking about each one.

`readonly?` on a resource still applies to everyone, whatever `authorized?` returns.

## `accessible_records(records)`

Receives an ActiveRecord relation and returns it narrowed to what the user can reach. `records.klass` is the model. Return `records` itself for no limit, which also skips the extra checks.

- Index pages, CSV exports, search, filters and scopes only find these records.
- Opening, changing or deleting any other record responds with 404. Bulk actions skip it.
- `belongs_to` and polymorphic selects only offer these records. Requests that link to any other, or take one out of a `has_many`, get a 403 page. Links left as they are don't matter.

Records are still named where a record the user can reach links to them, so a post shows its author's name either way. It's only a link when they can reach the author too.

`records.klass` is the resource's model, so a rule for `Event` also covers its subclasses when they share `EventResource`.

Some things aren't limited, so check these if you rely on them:

- Attachments, blobs and rich texts have resources of their own, listing those of every record. Limit those models too. A file that isn't attached to anything has no record to ask about, so any user who can edit attachments can link it unless blobs are limited.
- Resources for models without a table never reach `accessible_records`. Limit those in `scoped_resources` and `authorized?`.
- A controller that overrides `scoped_resources` without calling `super` has to call `accessible_records` itself.
- Custom actions are asked about with `authorized?`, but what they change is up to them. Use `changeable?(:update, record)` to also ask about the record an attachment belongs to.
- Attributes with a setter of their own that saves something right away, before the record is saved.
- A custom field whose `cast` changes a record and returns it for a `has_one`.
- `update_only` nested attributes on a `belongs_to`, when the same request can also change or clear its foreign key.
- Searching an association with `searchable:` matches the linked records' columns whether or not the user can reach them, so only list columns that are fine to reveal.
- Items you add to `Madmin.menu` yourself are always shown.

## Using Pundit

```ruby
module Madmin
  class ApplicationController < Madmin::BaseController
    include Pundit::Authorization

    private

    def authorized?(action, record)
      policy(record).public_send(:"#{action}?")
    end

    def accessible_records(records)
      policy_scope(records)
    end
  end
end
```

Every model with a resource then needs a policy, including Active Storage and Action Text models. Policies also need an `export?` method, which `ApplicationPolicy` can define for all of them:

```ruby
class ApplicationPolicy
  def export? = index?
end
```

## Customizing the refusal

Refused requests raise `Madmin::NotAuthorized`. Handle it yourself to do something else:

```ruby
module Madmin
  class ApplicationController < Madmin::BaseController
    rescue_from Madmin::NotAuthorized do
      redirect_to main_app.root_path, alert: "Not authorized."
    end
  end
end
```

Raise it in your own actions to refuse something halfway through. To change only the page, create `app/views/madmin/application/not_authorized.html.erb`.
