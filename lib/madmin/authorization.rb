# frozen_string_literal: true

module Madmin
  # What the signed in user can do and which records they can reach. Apps
  # override `authorized?` and `accessible_records` in Madmin::ApplicationController.
  #
  # Saving is checked by what would change rather than by which fields were
  # submitted, so it doesn't matter how a change was spelled:
  #
  # - `authorize_params` runs before assigning. Rails writes `comment_ids` and a
  #   replaced has_one as soon as they are assigned, so those are checked first
  # - `authorize_changes` runs between assigning and saving. It looks at the
  #   record and the records nested in it, whichever params changed them
  module Authorization
    extend ActiveSupport::Concern

    included do
      rescue_from Madmin::NotAuthorized, with: :render_not_authorized
      helper_method :authorized?, :accessible_records, :accessible_choices, :changeable?, :reachable?, :check_reach
    end

    private

    # Whether the signed in user may do the action. Override it in
    # Madmin::ApplicationController, so menus and links on every page follow it.
    #
    # `action` is :index, :show, :create (also asked for new), :update (also
    # asked for edit), :destroy, or the name of a custom controller action.
    # `record` is the model class when there is no record yet, as for :index
    # and :create, and the record otherwise
    def authorized?(action, record)
      true
    end

    # Limits a relation to the records the signed in user can reach. Override
    # it in Madmin::ApplicationController. Return the relation itself for no limit
    def accessible_records(records)
      records
    end

    def render_not_authorized
      respond_to do |format|
        format.html { render "madmin/application/not_authorized", status: :forbidden }
        format.any { head :forbidden }
      end
    end

    # Whether the user may update or destroy the record, including the records
    # it belongs to when it's a part of them, like an attachment
    def changeable?(action, record)
      authorized?(action, record) && owners_of(record).all? do |owner|
        authorized?(:update, owner) && reachable?(owner) && !(attachment?(record) && resource_for(owner.class)&.readonly?)
      end
    end

    # Whether the record is one of the `accessible_records`. Records without a
    # table are never narrowed, like in `scoped_resources`
    def reachable?(record, model = resource_model(record.class))
      return true if !record.is_a?(::ActiveRecord::Base) || record.new_record?

      check_reach([record], model)
      @reach[[model, record.id]]
    end

    # Looks up whether many records are reachable at once, for `reachable?`
    def check_reach(records, model = nil)
      @reach ||= {}
      records = records.grep(::ActiveRecord::Base).select(&:persisted?)

      records.group_by { |record| model || resource_model(record.class) }.each do |klass, group|
        ids = group.map(&:id).uniq.reject { |id| @reach.key?([klass, id]) }
        next if ids.empty?

        limited = limited_records(klass)
        reached = limited ? limited.where(klass.primary_key => ids).pluck(*klass.primary_key) : ids
        ids.each { |id| @reach[[klass, id]] = reached.include?(id) }
      end
    end

    # The accessible records of the model, or nil when they aren't limited
    def limited_records(model)
      records = model.unscoped
      accessible = accessible_records(records)
      accessible unless accessible.equal?(records)
    end

    # Narrows a relation of records to choose from to those `reachable?` allows
    def accessible_choices(records)
      model = resource_model(records.klass)
      return accessible_records(records) if model == records.klass

      limited = limited_records(model)
      limited ? records.where(model.primary_key => limited.select(model.primary_key)) : records
    end

    # Rules are asked about the model of the resource a record is shown in,
    # which can be a parent of the record's own class
    def resource_model(klass)
      @resource_models ||= {}
      @resource_models[klass] ||= resource_for(klass)&.model || klass
    end

    def resource_for(klass)
      Madmin.resource_by_name(klass)
    rescue Madmin::MissingResource
    end

    # The records this one is a part of, so changing it changes them
    def owners_of(record)
      return [] unless record.is_a?(::ActiveRecord::Base)

      case record.class.base_class.name
      when "ActiveStorage::Attachment", "ActionText::RichText" then [record.record].compact
      when "ActiveStorage::Blob" then record.attachments.filter_map(&:record)
      when "ActiveStorage::VariantRecord" then owners_of(record.blob)
      else []
      end
    rescue NameError # The owner's class doesn't exist anymore
      []
    end

    def attachment?(record)
      record.class.base_class.name == "ActiveStorage::Attachment"
    end

    def authorize_change(action, record)
      raise Madmin::NotAuthorized unless reachable?(record) && changeable?(action, record)
    end

    # Checks what assigning the attributes writes right away: records added to
    # and removed from a has_many by id, and a has_one that would be replaced
    def authorize_params(record, attributes)
      return unless record.is_a?(::ActiveRecord::Base)

      attributes.each do |name, value|
        if (association = association_for_ids(record.class, name.to_s))
          authorize_ids(record, association, value)
        elsif (association = nested_association(record.class, name.to_s))
          authorize_nested_params(record, association, value)
        end
      end
    end

    def association_for_ids(model, param)
      return unless param.end_with?("_ids")

      model.reflect_on_all_associations.find { |association| association.collection? && "#{association.name.to_s.singularize}_ids" == param }
    end

    def nested_association(model, param)
      name = param.delete_suffix("_attributes").to_sym
      model.reflect_on_association(name) if param.end_with?("_attributes") && model.nested_attributes_options.key?(name)
    end

    def authorize_ids(record, association, value)
      klass = association.klass
      ids = Array(value).compact_blank.map(&:to_s)
      current = record.persisted? ? record.public_send(association.name).to_a : []

      removed = current.reject { |linked| ids.include?(linked.id.to_s) }
      added = klass.where(klass.primary_key => ids - current.map { |linked| linked.id.to_s }).to_a

      check_reach(removed + added)
      added.each { |linked| authorize_link(linked) }
      removed.each { |linked| authorize_removal(linked, association) }
    end

    # Linking or unlinking a record needs it to be reachable. When it's a part
    # of another record, that is changed too
    def authorize_link(linked)
      raise Madmin::NotAuthorized unless reachable?(linked)
      authorize_change(:update, linked) if owners_of(linked).any?
    end

    def authorize_removal(linked, association)
      authorize_link(linked)
      authorize_change(:destroy, linked) if deletes_removed?(association)
    end

    # Removing from a has_many through only deletes the join record
    def deletes_removed?(association)
      [:has_many, :has_one].include?(association.macro) && !association.through_reflection? &&
        [:destroy, :destroy_async, :delete, :delete_all].include?(association.options[:dependent])
    end

    def authorize_nested_params(record, association, value)
      if association.collection?
        # An indexed hash, a list, or one record's attributes, as Rails takes them
        list = value.is_a?(Hash) ? [value, *value.values] : Array(value)
        list = list.grep(Hash).select { |attributes| attributes.keys.any? { |name| name.to_s.end_with?("_ids", "_attributes") } }
        return if list.empty?

        saved = nested_records_by_id(record, association, list)
        list.each { |attributes| authorize_params(saved[attributes["id"].to_s] || association.klass.new, attributes) }
      elsif value.is_a?(Hash)
        saved = record.public_send(association.name)
        replaced = saved&.persisted? && value["id"].blank? && !record.class.nested_attributes_options[association.name][:update_only]

        authorize_removal(saved, association) if replaced && association.macro == :has_one
        nested = (replaced || saved.nil?) ? (association.klass.new unless association.polymorphic?) : saved
        authorize_params(nested, value)
      end
    end

    def nested_records_by_id(record, association, list)
      ids = list.filter_map { |attributes| attributes["id"].presence if attributes["id"].is_a?(String) || attributes["id"].is_a?(Integer) }
      return {} if ids.empty? || record.new_record?

      record.association(association.name).scope.where(association.klass.primary_key => ids).index_by { |nested| nested.id.to_s }
    end

    # Checks the assigned but unsaved changes of the record and the records
    # nested in it. The action on the record itself is already authorized
    def authorize_changes(record, nested: false, seen: Set.new.compare_by_identity)
      return unless record.is_a?(::ActiveRecord::Base) && seen.add?(record)

      authorize_nested_change(record) if nested
      authorize_changed_links(record)

      record.class.nested_attributes_options.each_key do |name|
        Array(record.association(name).target).each { |child| authorize_changes(child, nested: true, seen: seen) }
      end
    end

    def authorize_nested_change(record)
      if record.new_record?
        raise Madmin::NotAuthorized unless authorized?(:create, record.class)
      elsif record.marked_for_destruction?
        authorize_change(:destroy, record)
      elsif record.changed_for_autosave?
        authorize_change(:update, record)
      end
    end

    def authorize_changed_links(record)
      # A new record can start out with links of its own, which nobody submitted
      initial = record.class.new if record.new_record?

      changed = record.class.reflect_on_all_associations(:belongs_to).select do |association|
        [*association.foreign_key, *association.foreign_type].any? do |column|
          initial ? record[column] != initial[column] : record.will_save_change_to_attribute?(column)
        end
      end

      changed.each do |association|
        next if Array(association.foreign_key).any? { |column| record[column].blank? }

        klass = record.association(association.name).klass
        next if klass.nil? || !limited_records(resource_model(klass))

        linked = record.public_send(association.name)
        raise Madmin::NotAuthorized unless linked && reachable?(linked)
      end

      # Its new owner changes too
      raise Madmin::NotAuthorized if changed.any? && owners_of(record).any? && !changeable?(record.new_record? ? :create : :update, record)
    end

    # Looks up the records linked from a page of records together, so their
    # links don't take a query each
    def prepare_links(records)
      preload_owners(records)

      fields = resource.attributes.values.filter_map(&:field).select do |field|
        field.visible?(:index) && [Madmin::Fields::BelongsTo, Madmin::Fields::HasOne, Madmin::Fields::Polymorphic].any? { |type| field.is_a?(type) }
      end
      check_reach(records.flat_map { |record| owners_of(record) + fields.map { |field| field.value(record) } })
    end

    def preload_owners(records)
      associations = case resource.model.try(:base_class)&.name
      when "ActiveStorage::Attachment", "ActionText::RichText" then :record
      when "ActiveStorage::Blob" then {attachments: :record}
      when "ActiveStorage::VariantRecord" then {blob: {attachments: :record}}
      end
      return unless associations

      ::ActiveRecord::Associations::Preloader.new(records: records.to_a, associations: associations).call
    rescue NameError # An owner's class doesn't exist anymore
    end
  end
end
