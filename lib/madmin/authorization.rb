# frozen_string_literal: true

module Madmin
  # What the signed in user can do and which records they can reach. Apps
  # override `authorized?` and `accessible_records` in Madmin::ApplicationController.
  #
  # Saving is checked by what would change rather than by which fields were
  # submitted, so it doesn't matter how a change was spelled:
  #
  # - `authorize_params` runs before assigning. Rails writes `comment_ids` as
  #   soon as it's assigned, and rules have to see nested records as they are
  #   saved, not as they were submitted
  # - `authorize_changes` runs between assigning and saving. It looks at the
  #   links and nested records that changed, whichever params changed them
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
      authorized?(action, record) && owners_changeable?(record) && !owner_readonly?(record)
    end

    def owners_changeable?(record)
      owners_of(record).all? { |owner| authorized?(:update, owner) && reachable?(owner) }
    end

    # Attachments can't be changed when their record's resource is read-only
    def owner_readonly?(record)
      return false unless record.is_a?(::ActiveRecord::Base) && attachment?(record)

      direct_owners(record).any? { |owner| resource_for(owner.class)&.readonly? }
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
      limited ? records.where(model.primary_key => limited.reselect(model.primary_key)) : records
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

    # The records this one is a part of, so changing it changes them. They can be
    # parts themselves, like the rich text a file is embedded in
    def owners_of(record)
      owners = []
      parts = [record]
      while (part = parts.shift)
        found = direct_owners(part) - owners - [record]
        owners.concat(found)
        parts.concat(found)
      end
      owners
    end

    def direct_owners(record)
      return [] unless record.is_a?(::ActiveRecord::Base)

      case record.class.base_class.name
      when "ActiveStorage::Attachment", "ActionText::RichText" then [record.record || unscoped_owner(record)].compact
      when "ActiveStorage::Blob" then record.attachments.flat_map { |attachment| direct_owners(attachment) }
      when "ActiveStorage::VariantRecord" then [record.blob].compact
      else []
      end
    rescue NameError # The owner's class doesn't exist anymore
      []
    end

    # An owner that its model's default scope hides, like a soft deleted one
    def unscoped_owner(part)
      load_unscoped_owners([part])
      @unscoped_owners[[part.record_type, part.record_id.to_s]]
    end

    # Looks up the hidden owners of parts with the same type of record at once
    def load_unscoped_owners(parts)
      @unscoped_owners ||= {}
      ids = parts.filter_map { |part| part.record_id.presence&.to_s }.uniq
      ids.reject! { |id| @unscoped_owners.key?([parts.first.record_type, id]) }
      return if ids.empty? || (klass = parts.first.association(:record).klass).nil?

      found = klass.unscoped.where(klass.primary_key => ids).index_by { |owner| owner.id.to_s }
      ids.each { |id| @unscoped_owners[[parts.first.record_type, id]] = found[id] }
    end

    # Linking a blob shows its file, so it needs permission for the records it's a part of
    def authorize_blob(blob)
      preload_owners([blob])
      check_reach(owners_of(blob))
      raise Madmin::NotAuthorized unless owners_changeable?(blob)
    end

    def attachment?(record)
      record.class.base_class.name == "ActiveStorage::Attachment"
    end

    def authorize_change(action, record)
      raise Madmin::NotAuthorized unless reachable?(record) && changeable?(action, record)
    end

    # Checks the records that the attributes link, unlink or nest, before any of
    # them change
    def authorize_params(record, attributes)
      return unless record.is_a?(::ActiveRecord::Base)

      # Rails assigns hashes last, so the links are known before the nested records
      attributes.partition { |_, value| !value.is_a?(Hash) }.flatten(1).each do |name, value|
        if (association = association_for_ids(record.class, name.to_s))
          authorize_ids(record, association, value)
        elsif (association = nested_association(record.class, name.to_s))
          authorize_nested_params(record, association, value, attributes)
        elsif (association = record.class.reflect_on_association(name)) && association.macro != :belongs_to
          # Submitted as ids or attributes by Madmin's fields, but a custom field can cast to records
          authorize_ids(record, association, Array(value).grep(::ActiveRecord::Base).filter_map(&:id))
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
      current = record.persisted? ? Array(record.public_send(association.name)) : []

      # The same record can be submitted twice, so what was linked to it before counts
      current |= linked_to(record, association)
      removed = current.reject { |linked| ids.include?(linked.id.to_s) }
      added = klass.where(klass.primary_key => ids - current.map { |linked| linked.id.to_s }).to_a

      check_reach(removed + added)
      added.each do |linked|
        authorize_link(linked, association)
        authorize_blob(linked.blob) if attachment?(linked) && linked.blob
      end
      removed.each { |linked| authorize_link(linked, association, action: deletes_removed?(association) ? :destroy : :update) }
      linked_to(record, association).concat(added)
    end

    # The records linked to this one so far in the request, by associations that
    # write the same foreign key. One with a join table shares nothing
    def linked_to(record, association)
      return [] unless writes_linked?(association)

      @linked ||= {}
      owner = record.persisted? ? [record.class.base_class, record.id] : record.object_id
      @linked[[owner, association.klass.base_class, association.foreign_key.to_s, association.type]] ||= []
    end

    # Linking or unlinking writes the other record, unless there is a join record
    def authorize_link(linked, association, action: :update)
      if writes_linked?(association)
        authorize_change(action, linked)
      else
        raise Madmin::NotAuthorized unless reachable?(linked) && owners_changeable?(linked)
      end
    end

    def writes_linked?(association)
      [:has_many, :has_one].include?(association.macro) && !association.through_reflection?
    end

    # With destroy_async, taking a record out only clears its foreign key
    def deletes_removed?(association)
      writes_linked?(association) && [:destroy, :delete, :delete_all].include?(association.options[:dependent])
    end

    def authorize_nested_params(record, association, value, siblings)
      if association.collection?
        # One record's attributes, an indexed hash or a list, as Rails takes them
        list = value
        list = list.key?("id") ? [list] : list.values if list.is_a?(Hash)
        list = Array(list).grep(Hash)
        saved = saved_records(association.klass, list.filter_map { |attributes| attributes["id"].presence })

        list.each do |attributes|
          authorize_nested_record(record, association, saved[nested_id(attributes["id"])], attributes)
        end
      elsif value.is_a?(Hash)
        update_only = record.class.nested_attributes_options[association.name][:update_only]
        saved = nested_candidates(record, association, siblings)

        if value["id"].present? || update_only
          saved.each { |nested| authorize_nested_record(record, association, nested, value) }
        elsif association.macro == :has_one
          saved.each { |nested| authorize_link(nested, association, action: deletes_removed?(association) ? :destroy : :update) }
        end
        authorize_nested_record(record, association, nil, value) if saved.empty? || !(value["id"].present? || update_only)
      end
    end

    # Checks a nested record as it's saved now. The submitted attributes could
    # change what a rule looks at
    def authorize_nested_record(record, association, saved, attributes)
      if saved
        destroy = record.class.nested_attributes_options[association.name][:allow_destroy] && ActiveModel::Type::Boolean.new.cast(attributes["_destroy"])
        authorize_saved_change(destroy ? :destroy : :update, saved)
      end

      saved ||= association.klass.new unless association.polymorphic?
      authorize_params(saved, attributes)
    end

    # The saved records a nested has_one or belongs_to could change. Other
    # params that link a different one are assigned before its attributes
    def nested_candidates(record, association, siblings)
      candidates = [record.public_send(association.name)]

      if association.macro == :has_one
        candidates.concat(linked_to(record, association))
      elsif siblings.key?(association.name.to_s)
        candidates = [siblings[association.name.to_s]]
      elsif siblings.key?(association.foreign_key.to_s) && !association.polymorphic?
        candidates = [association.klass.unscoped.find_by(association.association_primary_key => siblings[association.foreign_key.to_s])]
      end

      candidates.grep(::ActiveRecord::Base).select(&:persisted?).uniq
    end

    # Found by id alone, since other params can link one before it's looked up
    def saved_records(klass, ids)
      return {} if ids.empty?

      klass.unscoped.where(klass.primary_key => ids).index_by { |saved| nested_id(saved.id) }
    end

    def nested_id(id)
      id.is_a?(Array) ? id.map(&:to_s) : id.to_s
    end

    def authorize_saved_change(action, record, reload: false)
      @authorized_changes ||= Set.new
      change = [action, record.class.base_class, record.id]
      return if @authorized_changes.include?(change)

      authorize_change(action, reload ? record.class.unscoped.find(record.id) : record)
      @authorized_changes << change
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

    # Saved records are checked before assigning. One that was missed is checked
    # as it is in the database
    def authorize_nested_change(record)
      if record.new_record?
        raise Madmin::NotAuthorized unless authorized?(:create, record.class)
      elsif record.changed_for_autosave?
        action = record.marked_for_destruction? ? :destroy : :update
        authorize_saved_change(action, record, reload: true)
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
        next if klass.nil?

        limited = limited_records(resource_model(klass))
        blob = klass.base_class.name == "ActiveStorage::Blob"
        next unless limited || blob

        linked = record.public_send(association.name)
        next if linked.nil? && !limited # Left for the validations
        raise Madmin::NotAuthorized unless linked && reachable?(linked)
        authorize_blob(linked) if blob
      end

      # Moving an attachment to another record links its blob there
      authorize_blob(record.blob) if attachment?(record) && changed.any? { |association| association.name == :record } && record.blob

      # Its new owner changes too
      raise Madmin::NotAuthorized if changed.any? && (!owners_changeable?(record) || owner_readonly?(record))
    end

    # Looks up the records linked from a page of records together, so their
    # links don't take a query each
    def prepare_links(records)
      preload_owners(records.to_a)

      fields = resource.attributes.values.filter_map(&:field).select do |field|
        field.visible?(:index) && [Madmin::Fields::BelongsTo, Madmin::Fields::HasOne, Madmin::Fields::Polymorphic].any? { |type| field.is_a?(type) }
      end
      check_reach(records.flat_map { |record| owners_of(record) + fields.map { |field| field.value(record) } })
    end

    # Loads the owners of all the records together, one step up at a time
    def preload_owners(records)
      seen = Set.new

      while (records = records.grep(::ActiveRecord::Base).select { |record| seen.add?([record.class.base_class, record.id]) }).any?
        records.group_by { |record| record.class.base_class.name }.each do |name, parts|
          case name
          when "ActiveStorage::Attachment", "ActionText::RichText" then preload_owner_records(parts)
          when "ActiveStorage::Blob"
            preload_parts(parts, :attachments)
            preload_owner_records(parts.flat_map { |blob| blob.attachments.to_a })
          when "ActiveStorage::VariantRecord" then preload_parts(parts, :blob)
          end
        end
        records = records.flat_map { |record| direct_owners(record) }
      end
    end

    # One type at a time, since the preloader mixes up types that share a table before Rails 8.0
    def preload_owner_records(parts)
      parts.group_by(&:record_type).each_value do |group|
        preload_parts(group, :record)
        hidden = group.reject(&:record)
        load_unscoped_owners(hidden) if hidden.any?
      rescue NameError # The owner's class doesn't exist anymore
      end
    end

    def preload_parts(records, association)
      ::ActiveRecord::Associations::Preloader.new(records: records, associations: association).call
    end
  end
end
