module Madmin
  class PostsController < Madmin::ResourceController
    def draft
      @record.update(state: :draft)
      redirect_to main_app.madmin_post_path(@record)
    end

    def publish
      @record.update(state: :published)
      redirect_to main_app.madmin_post_path(@record)
    end

    def bulk_publish
      run_bulk_action { |post| post.update(state: :published) }
    end

    def archive
      @record.update(state: :archived)
      redirect_to main_app.madmin_post_path(@record)
    end
  end
end
