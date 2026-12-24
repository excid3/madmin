# frozen_string_literal: true

module Madmin
  class Resource
    Attribute = Data.define(:name, :type, :field)

    class_attribute :attributes, default: ActiveSupport::OrderedHash.new
    class_attribute :member_actions, default: []
    class_attribute :collection_actions, default: []
    class_attribute :bulk_actions, default: [:destroy]
    class_attribute :scopes, default: []
    class_attribute :menu_options, instance_reader: false

    class << self
      def inherited(base)
        base.attributes = attributes.dup
        base.member_actions = member_actions.dup
        base.collection_actions = collection_actions.dup
        base.bulk_actions = bulk_actions.dup
        base.scopes = scopes.dup
        super
      end

      def model(value = nil)
        if value
          @model = value
        else
          @model ||= model_name.constantize
        end
      end

      def model_find(id)
        friendly_model? ? model.friendly.find(id) : model.find(id)
      end

      def model_name
        to_s.chomp("Resource").classify
      end

      def scope(name)
        scopes << name
      end

      # Label for a scope button on the index. Looks up
      # madmin.scopes.<param_key>.<name>, then madmin.scopes.<name> in I18n,
      # falling back to the humanized scope name. Override for custom labels.
      def scope_label(name)
        I18n.t("madmin.scopes.#{param_key}.#{name}", default: [:"madmin.scopes.#{name}", name.to_s.humanize])
      end

      def get_attribute(name)
        attributes[name]
      end

      def attribute(name, type = nil, **options)
        type ||= infer_type(name)
        field = options.delete(:field) || field_for_type(type)

        if field.nil?
          Rails.logger.warn <<~MESSAGE
            WARNING: Madmin could not infer a field type for `#{name}` attribute in `#{self.name}`. Defaulting to a String type.
            #{caller.find { _1.start_with? Rails.root.to_s }}
          MESSAGE
          field = Fields::String
        end

        config = ActiveSupport::OrderedOptions.new.merge(options)
        yield config if block_given?

        # Form is an alias for new & edit but shouldn't override their values if explicitly set (true/false)
        config.new = config[:form] if config[:new].nil?
        config.edit = config[:form] if config[:edit].nil?

        # New/create and edit/update need to match
        config.create = config.new
        config.update = config.edit

        # Remove any nil values to use the defaults
        config.compact!

        attributes[name] = Attribute.new(
          name: name,
          type: type,
          field: field.new(attribute_name: name, model: model, resource: self, options: config)
        )
      end

      # Returns singular name
      # For example: "Forum::Post" -> "Forum / Post"
      #
      # Uses the model's translation (`activerecord.models.forum/post`) when there is one
      def friendly_name
        translated_name || model_name.split("::").map { |part| part.underscore.humanize }.join(" / ").titlecase
      end

      # Returns plural name
      # For example: "Forum::Post" -> "Forum / Posts"
      def friendly_plural_name
        singular = translated_name
        return friendly_name.pluralize unless singular

        # A translation without `one` / `other` forms is the same for every count
        return translated_name(count: 2) if plural_translation? || !locale_inflections?
        singular.pluralize(I18n.locale)
      end

      # Support for isolated namespaces
      # Finds parent module class to include in polymorphic urls
      def route_namespace
        return @route_namespace if instance_variable_defined?(:@route_namespace)
        namespace = model.module_parents.detect do |n|
          n.respond_to?(:use_relative_model_naming?) && n.use_relative_model_naming?
        end
        @route_namespace = (namespace ? namespace.name.underscore.to_sym : nil)
      end

      def index_path(options = {})
        route_path([:madmin, route_namespace, model], options)
      end

      def new_path
        route_path([:madmin, route_namespace, model], action: :new)
      end

      def show_path(record)
        route_path([:madmin, route_namespace, becomes(record)])
      end

      def edit_path(record)
        route_path([:madmin, route_namespace, becomes(record)], action: :edit)
      end

      # Whether a route is drawn for the given action on this resource's controller
      # For example: PostResource.route?(:destroy)
      def route?(action)
        find_route(action).present?
      end

      def bulk_action_path(name)
        route_path([:madmin, route_namespace, model], action: :"bulk_#{name}")
      end

      # The HTTP method the bulk action's route is drawn with, like "patch"
      def bulk_action_method(name)
        find_route("bulk_#{name}").verb.split("|").first.downcase
      end

      def becomes(record)
        record.instance_of?(model) ? record : record.becomes(model)
      end

      def param_key
        model.model_name.param_key
      end

      # The params that can be saved for an action, which are those of the fields
      # its form shows
      def permitted_params(action = :form)
        attributes.values.filter { |a| a.field.visible?(action) }.map { |a| a.field.permitted_param(action) }
      end

      # Calls permitted_params for an action. Overrides written before it took
      # one still work, permitting the same params for every form
      def permitted_params_for(action)
        method(:permitted_params).arity.zero? ? permitted_params : permitted_params(action)
      end

      def display_name(record)
        "#{record.class} ##{record.id}"
      end

      # Override for wording that needs more than the display name. Return nil to skip the confirmation.
      def delete_confirmation(record)
        I18n.t("madmin.resources.#{model.model_name.i18n_key}.confirmations.delete",
          default: :"madmin.confirmations.delete",
          resource: friendly_name,
          name: display_name(record))
      end

      def friendly_model?
        model.respond_to? :friendly
      end

      def readonly?
        false
      end

      # Whether a write to `record` through this resource is refused. Attachments
      # defer to the resource of the record they belong to, and that check lives
      # here because ActiveStorage::AttachmentResource is generated into the host app
      def readonly_for?(record)
        return true if readonly?
        return false unless defined?(::ActiveStorage::Attachment) && record.is_a?(::ActiveStorage::Attachment) && record.record

        Madmin.resource_for(record.record).readonly?
      rescue MissingResource
        # No resource, or several to choose from, where any read-only one counts
        record.record.class.ancestors.any? { |model| Madmin.resources_by_model[model]&.any?(&:readonly?) }
      end

      # Override to return true for tables too large to count. Index and has many
      # pages then page with Previous and Next links and no page numbers or total
      def countless?
        false
      end

      # Whether the index can be exported as CSV. Off by default for tables too
      # large to count, and for models without a table since their collection
      # may only hold one page. Override to change it
      def exportable?
        !countless? && model.respond_to?(:arel_table)
      end

      def sortable_columns
        model_column_names
      end

      def model_column_names
        model.column_names
      end

      def searchable_attributes
        attributes.values.select { |a| a.field.searchable? }
      end

      # Attributes that search the columns of an associated record
      def searchable_associations
        attributes.values.select { |a| a.field.try(:searchable_columns).present? }
      end

      def filterable_attributes
        attributes.values.select { |a| a.field&.filter_type }
      end

      # Associations to load along with the records on the index, as pairs of
      # an association and what to load on its records
      def index_preloads
        preloads = attributes.values.filter_map { |a| a.field.index_preload if a.field&.visible?(:index) }
        preloads.flatten.flat_map { |preload| preload.is_a?(Hash) ? preload.to_a : [[preload, []]] }
      end

      def member_action(collection: false, &block)
        member_actions << MemberAction.new(collection: collection, &block)
      end

      # Member actions that should also render in each row on the index page
      def collection_member_actions
        member_actions.select { |action| action.respond_to?(:collection?) && action.collection? }
      end

      def collection_action(&block)
        collection_actions << block
      end

      # Adds a button for the records checked on the index. It calls `bulk_<name>`
      # on the resource's controller and shows once that route is drawn:
      # `resources :posts do patch :bulk_publish, on: :collection end`
      #
      # :destroy is built in and only needs its route
      def bulk_action(name)
        self.bulk_actions |= [name.to_sym]
      end

      # Bulk actions to offer, with deleting last. None for composite primary
      # keys, which a checkbox can't submit
      def routed_bulk_actions
        return [] if model.try(:primary_key).is_a?(::Array)

        bulk_actions.select { |name| route?("bulk_#{name}") }.partition { |name| name != :destroy }.flatten
      end

      # Looks up madmin.bulk_actions.<param_key>.<name>, then
      # madmin.bulk_actions.<name> in I18n, falling back to the humanized name.
      # Override for custom labels.
      def bulk_action_label(name)
        defaults = [:"madmin.bulk_actions.#{name}", (:"madmin.actions.delete" if name == :destroy), name.to_s.humanize]
        I18n.t("madmin.bulk_actions.#{param_key}.#{name}", default: defaults.compact)
      end

      # Override for custom wording, where %{count} is replaced with the number
      # of selected records. Return nil to skip the confirmation.
      def bulk_action_confirmation(name)
        key = (name == :destroy) ? "madmin.bulk.confirm_delete" : "madmin.bulk.confirm"
        I18n.t(key, action: bulk_action_label(name), count: "%{count}")
      end

      def field_for_type(type)
        {
          array: Fields::Array,
          binary: Fields::String,
          blob: Fields::Text,
          boolean: Fields::Boolean,
          currency: Fields::Currency,
          date: Fields::Date,
          datetime: Fields::DateTime,
          decimal: Fields::Decimal,
          enum: Fields::Enum,
          float: Fields::Float,
          hstore: Fields::Json,
          integer: Fields::Integer,
          json: Fields::Json,
          jsonb: Fields::Json,
          primary_key: Fields::String,
          select: Fields::Select,
          string: Fields::String,
          text: Fields::Text,
          time: Fields::Time,
          timestamp: Fields::Time,
          timestamptz: Fields::Time,
          password: Fields::Password,
          file: Fields::File,

          # Postgres specific types
          bit: Fields::String,
          bit_varying: Fields::String,
          box: Fields::String,
          cidr: Fields::String,
          circle: Fields::String,
          citext: Fields::Text,
          daterange: Fields::String,
          inet: Fields::String,
          int4range: Fields::String,
          int8range: Fields::String,
          interval: Fields::String,
          line: Fields::String,
          lseg: Fields::String,
          ltree: Fields::String,
          macaddr: Fields::String,
          money: Fields::String,
          numrange: Fields::String,
          oid: Fields::String,
          path: Fields::String,
          point: Fields::String,
          polygon: Fields::String,
          tsrange: Fields::String,
          tstzrange: Fields::String,
          tsvector: Fields::String,
          uuid: Fields::String,
          xml: Fields::Text,

          # Associations
          attachment: Fields::Attachment,
          attachments: Fields::Attachments,
          belongs_to: Fields::BelongsTo,
          polymorphic: Fields::Polymorphic,
          has_many: Fields::HasMany,
          has_one: Fields::HasOne,
          rich_text: Fields::RichText,
          nested_has_many: Fields::NestedHasMany,
          nested_has_one: Fields::NestedHasOne
        }[type]
      end

      # Plain ActiveModel classes have no columns or associations to ask, so their unknown attributes default to a String field
      def infer_type(name)
        name_string = name.to_s

        if model_attribute_types.include?(name_string)
          column_type = model_attribute_types[name_string]
          if column_type.is_a? ::ActiveRecord::Enum::EnumType
            :enum
          elsif model_column(name_string).try(:array?)
            :array
          else
            column_type.type || :string
          end
        elsif (association = model.try(:reflect_on_association, name))
          type_for_association(association)
        elsif model.try(:reflect_on_association, :"rich_text_#{name_string}")
          :rich_text
        elsif model.try(:reflect_on_association, :"#{name_string}_attachment")
          :attachment
        elsif model.try(:reflect_on_association, :"#{name_string}_attachments")
          :attachments

        # has_secure_password
        elsif model_attribute_types.include?("#{name_string}_digest") || name_string.ends_with?("_confirmation")
          :password

          # ActiveRecord Store
        elsif model_store_accessors.include?(name)
          :string
        end
      end

      def type_for_association(association)
        if association.has_one?
          :has_one
        elsif association.collection?
          :has_many
        elsif association.polymorphic?
          :polymorphic
        else
          :belongs_to
        end
      end

      # Not memoized: Rails already memoizes it, and a Ractor other than the
      # main one can't write instance variables of a class
      def url_helpers
        Rails.application.routes.url_helpers
      end

      # Raises MissingRoute with instructions instead of a NoMethodError for
      # the undefined route helper when the resource's routes aren't drawn
      def route_path(components, options = {})
        url_helpers.polymorphic_path(components, options)
      rescue NoMethodError => error
        raise unless error.name.to_s.end_with?("_path")

        *namespaces, resources = model.model_name.collection.split("/")
        routes = namespaces.reverse.inject("resources :#{resources}") do |body, namespace|
          "namespace :#{namespace} do\n#{body.indent(2)}\nend"
        end

        raise MissingRoute, [
          "`#{error.name}` is not defined, so #{name} has no route for this page.",
          "Add the route inside `namespace :madmin` in your routes:",
          routes.indent(4),
          "To hide the resource from the menu instead, add `menu false` to #{name}."
        ].join("\n\n")
      end

      def model_store_accessors
        return [] unless model.respond_to?(:stored_attributes)

        store_accessors = model.stored_attributes.values
        store_accessors.flatten
      end

      def menu(options)
        @menu_options = options
      end

      def menu_options
        return false if @menu_options == false
        @menu_options ||= {}
        # The default label follows the locale, so the menu tracks the item by resource instead
        @menu_options.with_defaults(key: @menu_options[:label] || name, label: friendly_plural_name, url: index_path)
      end

      # Settles what the class memoizes and freezes the attributes and actions
      # so the resource can be used from any Ractor. See Madmin.ractorize!
      def ractorize!
        model
        route_namespace
        menu_options
        Ractor.make_shareable([attributes, scopes, member_actions, collection_actions, bulk_actions, @menu_options])
        self
      end

      private

      def find_route(action)
        controller = "madmin/#{model.model_name.collection}"
        Rails.application.routes.routes.find do |route|
          route.defaults[:controller] == controller && route.defaults[:action] == action.to_s
        end
      end

      def model_attribute_types
        model.try(:attribute_types) || {}
      end

      def model_column(name)
        model.columns_hash[name] if model.respond_to?(:columns_hash)
      end

      def translated_name(count: 1)
        model.model_name.human(count: count, default: "").presence
      end

      # Whether the model's translation spells out its own `one` / `other` forms
      def plural_translation?
        model.lookup_ancestors.each do |klass|
          translation = I18n.t(klass.model_name.i18n_key, scope: [klass.i18n_scope, :models], default: "")
          return translation.is_a?(Hash) if translation.present?
        end
        false
      end

      # Locales without inflection rules of their own (most non-English ones) are left unpluralized
      def locale_inflections?
        ActiveSupport::Inflector::Inflections.instance(I18n.locale).plurals.any?
      end
    end

    ActiveSupport.run_load_hooks(:madmin_resource, self)
  end
end
