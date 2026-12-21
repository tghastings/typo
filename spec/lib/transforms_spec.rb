# frozen_string_literal: true

require 'spec_helper'

# %excerpt% fills the meta description of every post (the default
# article_desc_template), so it is what search results show.
RSpec.describe 'String#to_title' do
  let!(:blog) { create(:blog) }

  describe '%excerpt%' do
    it 'is the opening of the post as a reader sees it, with no Markdown left in' do
      article = create(:article, text_filter: create(:markdown),
                                 body: 'Ruby 4.0 [was released](https://example.com/ruby) on **Christmas** day!')
      expect('%excerpt%'.to_title(article, blog, {})).to eq('Ruby 4.0 was released on Christmas day!')
    end

    it 'runs the lines of a long post together and stops at 160 characters' do
      article = create(:article, body: "<p>#{'word ' * 30}</p>\n\n<p>#{'more ' * 30}</p>")
      excerpt = '%excerpt%'.to_title(article, blog, {})
      expect(excerpt.length).to be <= 160
      expect(excerpt).not_to include("\n", '<p>')
    end

    it 'is empty for a post with no body' do
      article = create(:article, body: '')
      expect('%excerpt%'.to_title(article, blog, {})).to eq('')
    end
  end
end
